///|
// A completed Run can still carry the historical claimed Checkpoint. Check
// terminal state at the originating Submission and committed publication.
fn NativeLocalHostConnection::expire_model_review(
  self : NativeLocalHostConnection,
  capture : NativeLocalJournalCapture,
  store : @publication_store.Store,
  namespace_id : String,
  binding : String,
  policy : NativeLocalRunPolicyBinding,
  location : @host.ClientCheckpointLocator,
  locator : @host.ClientJournalPhysicalRow,
  now : String,
  queries : NativeLocalJournalReadQueries,
  subject : (String, Bytes)?,
  write : @sqlite.NativeStoreWrite,
  selected_current~ : (() -> Bool)? = None,
) -> Result[Unit, NativeClientRunJournalIssue] {
  match
    write
    .read_access()
    .observe_body_extent("effect_review_custody", location.checkpoint_cid) {
    Ok(_) => ()
    Err(@sqlite.NotFound) => return Ok(())
    Err(issue) => return Err(Physical(issue))
  }
  let operations = queries.operation_access()
  let reads = Some(operations.reads)
  let request = location.request
  let run = match self.journal.retained(request, reads~) {
    Ok(Some(run)) => run
    Ok(None) => return Err(CustodyLost)
    Err(issue) => return Err(issue)
  }
  guard run.publication_binding == Some(binding) else { return Ok(()) }
  self.journal.transaction_with_reads(
    () => {
      let original = match
        self.journal.retained(request, reads~, observe_fresh_run=true) {
        Ok(Some(value)) if value.revision == run.revision => value
        Ok(_) => return Err(Checkpoint(StaleRevision))
        Err(issue) => return Err(issue)
      }
      let limits = native_checkpoint_limits()
      let checkpoint = match location.state {
        @host.ActiveCheckpointLocator => {
          guard original.checkpoint is Some(value) &&
            location.matches_active(
              locator.body,
              request,
              value.artifact,
              original.revision,
            ) else {
            return Err(CustodyLost)
          }
          value
        }
        @host.PreparationCheckpointLocator(_) => return Err(CustodyLost)
        @host.CheckpointArchiveReference(_) => {
          let wire = match
            @host.read_client_checkpoint_archive(
              location,
              (table, key) => {
                client_journal_read(self.database, table, key, reads~)
              },
              (bytes, nodes, depth) => {
                capture
                .prepare_model_entry_construction(Some(bytes), nodes~, depth~)
                .map_err(_ => CustodyLost)
              },
              CustodyLost,
            ) {
            Ok(wire) => wire
            Err(issue) => return Err(issue)
          }
          guard location.waiting_revision < original.revision &&
            capture.prepare_model_entry_construction(
              Some(wire.length() * 3),
              nodes=limits.max_nodes,
              depth=limits.max_depth,
            )
            is Ok(_) else {
            return Err(CustodyLost)
          }
          match
            @host.decode_client_checkpoint_journal_row(
              wire,
              original.definition,
              limits,
            ) {
            Ok(value) => value
            Err(_) => return Err(CustodyLost)
          }
        }
      }
      let current = selected_current.unwrap_or(() => {
        policy.current_in_original_read(capture, Some(request), false) &&
        (match subject {
          Some((peer, account)) =>
            capture.configured_checkpoint_resolution_current(
              peer,
              policy.scope,
              account,
            )
          None => true
        })
      })
      if checkpoint.state.status == @publication.Cancelled &&
        checkpoint.resolution_cid is None {
        guard location.state is @host.ActiveCheckpointLocator &&
          checkpoint.artifact.checkpoint.kind == @checkpoint.ModelInvocation &&
          original.cancellation_requested() &&
          policy.scope == @host.client_request_authority_scope_cid(request) else {
          return Ok(())
        }
        let source_pending = match
          @publication_store.model_waiting_source_holdings_present(
            write.read_access(),
            location.checkpoint_cid,
          ) {
          Ok(value) => value
          Err(issue) => return Err(PublicationObservation(issue))
        }
        let review_expired = @checkpoint.checkpoint_expired_at(
            checkpoint.artifact,
            now,
          )
          is Ok(true)
        if !source_pending && !review_expired {
          return Ok(())
        }
        guard current() else { return Err(AuthorizationDenied) }
        // A lost cancellation reply leaves the same Run and stopped producer
        // in the Journal. Recover their original receipt before releasing.
        return self.journal
          .saved_cancellation_original(original, namespace_id, operations.reads)
          .bind(cancellation => {
            guard cancellation.expected_revision.to_int64() ==
              location.waiting_revision else {
              return Err(CustodyLost)
            }
            policy
            .restore_read_original(original, reads~, capture=Some(capture))
            .bind(pair => {
              self.journal.saved_run_state_locked(pair.0, request, reads~)
            })
            .bind(pair => {
              guard pair.0.restored_state_original is Some(producer) &&
                checkpoint.cancelled_model_source_retirement(
                  producer,
                  location.waiting_revision,
                )
                is Some(source) else {
                return Err(CustodyLost)
              }
              if review_expired {
                let (fund, fund_task_read) = capture.model_review_funding()
                return stage_expired_model_review(
                  self,
                  capture,
                  store,
                  write,
                  operations,
                  checkpoint,
                  now,
                  fund,
                  fund_task_read,
                  current,
                  cancelled_source=Some(source),
                )
              }
              native_content_evidence_key(self, operations.reads)
              .map_err(_ => NativeClientRunJournalIssue::CustodyLost)
              .bind(key => {
                retire_proven_model_sources(
                  capture, store, write, source, key, current,
                )
              })
            })
          })
      }
      if checkpoint.resolution_cid is None {
        guard location.state is @host.ActiveCheckpointLocator &&
          checkpoint.state.status == @publication.WaitingCheckpoint &&
          !original.cancellation_requested() &&
          @checkpoint.checkpoint_expired_at(checkpoint.artifact, now) ==
          Ok(true) &&
          policy.scope == @host.client_request_authority_scope_cid(request) else {
          return Ok(())
        }
        guard current() else { return Err(AuthorizationDenied) }
        let (fund, fund_task_read) = capture.model_review_funding()
        let review = match
          @host.read_client_checkpoint_review_original(
            namespace_id,
            policy.scope,
            binding,
            locator,
            (table, key) => {
              client_journal_read(self.database, table, key, reads~)
            },
            row => read_native_model_checkpoint_run(self.database, row, reads),
            NativeClientRunJournalIssue::CustodyLost,
            fund,
            fund_task_read,
            before_submission=submitted_decode_construction(
              self.database,
              reads,
            ),
          ) {
          Ok(Some(value)) => value
          Ok(None) => return Err(CustodyLost)
          Err(issue) => return Err(issue)
        }
        guard review is @host.ModelReview(waiting) &&
          waiting.submission.state_original is Some(state) &&
          run_decode_construction(self.database, reads) is Some(before_decode) else {
          return Err(CustodyLost)
        }
        let stopped = state.checkpoint_producer_stopped_revision(checkpoint) ==
          Some(location.waiting_revision)
        guard stopped else { return Err(CustodyLost) }
        let (plan, pending) = match
          review.prepare_exit(now, stopped, before_decode, (bytes, nodes, depth) => {
            fund(bytes, nodes, depth).map_err(_ => {
              @host.ClientJournalEncodingIssue::CapacityExceeded
            })
          }) {
          Ok(Some(value)) => value
          Ok(None) => return Ok(())
          Err(_) => return Err(CustodyLost)
        }
        if stage_expired_model_review(
            self, capture, store, write, operations, checkpoint, now, fund, fund_task_read,
            current,
          )
          is Err(issue) {
          return Err(issue)
        }
        match queries.stage_journal_write_plan(plan) {
          Ok(_) => ()
          Err(JournalStageConflict(issue)) | Err(JournalStageFailed(issue)) =>
            return Err(issue)
        }
        guard current() else { return Err(AuthorizationDenied) }
        return retire_registered_model_answer_pending(operations, pending)
      }
      guard checkpoint.resolution_cid is Some(_) &&
        checkpoint.artifact.checkpoint.kind == @checkpoint.ModelInvocation &&
        checkpoint.artifact.checkpoint.checkpoint_id == location.checkpoint_id &&
        checkpoint.artifact.checkpoint_cid == location.checkpoint_cid else {
        return Ok(())
      }
      let source_pending = match
        @publication_store.model_waiting_source_holdings_present(
          write.read_access(),
          location.checkpoint_cid,
        ) {
        Ok(value) => value
        Err(issue) => return Err(PublicationObservation(issue))
      }
      if !source_pending &&
        original.local_run_policy_originals is Some(policy_wire) &&
        @host.client_saved_run_retention_delete_by(
          @utf8.encode(policy_wire),
          request,
          original.definition,
        )
        is Ok(deadline) &&
        now < deadline {
        return Ok(())
      }
      let (reference, retention) = match
        policy.restore_read_original(original, reads~, capture=Some(capture)) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let review_expired = @publication.result_retention_delete_by(
          @host.client_local_run_policy_original_retention(retention),
        )
        is Some(deadline) &&
        now >= deadline
      if !source_pending && !review_expired {
        return Ok(())
      }
      let submission = match
        self.journal.retained_submission(reference, reads~) {
        Ok(Some(value)) => value
        Ok(None) => return Err(CustodyLost)
        Err(issue) => return Err(issue)
      }
      guard submission.restored_state_original is Some(state) &&
        state.resolve() is Ok(terminal) else {
        return Ok(())
      }
      let published = terminal.original_manifest() is Some(_)
      let failed_source = if published {
        None
      } else {
        guard checkpoint.failed_model_source_retirement(
            state,
            original.revision,
          )
          is Some(source) &&
          checkpoint.artifact.checkpoint.subject
          is @checkpoint.RunUnit(run_definition_cid~, ..) else {
          return Ok(())
        }
        let (_, fund_task_read) = capture.model_review_funding()
        match
          model_scope_has_no_saved_entry(
            run_definition_cid,
            checkpoint.artifact.checkpoint.required_artifact_cid,
            write.read_access(),
            bytes => fund_task_read(bytes) is Ok(_),
          ) {
          Ok(true) => Some(source)
          Ok(false) => return Ok(())
          Err(issue) => return Err(issue)
        }
      }
      // A publication receipt alone cannot prove the returned Model Work.
      let source_retirement = if source_pending {
        if published {
          checkpoint.completed_model_source_retirement(state, original.revision)
        } else {
          failed_source
        }
      } else {
        None
      }
      if !review_expired && source_retirement is None {
        return Ok(())
      }
      let publication = match
        install_native_client_cancellation_publication(
          store,
          namespace_id,
          limits.max_wire_bytes,
          limits.max_nodes,
          limits.max_depth,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      match (publication.observe)(original, operations) {
        Ok(present) if present == published => ()
        Ok(_) => return Err(CustodyLost)
        Err(issue) => return Err(issue)
      }
      native_content_evidence_key(self, operations.reads)
      .map_err(_ => NativeClientRunJournalIssue::CustodyLost)
      .bind(key => {
        if source_retirement is Some(source) {
          guard current() else { return Err(AuthorizationDenied) }
          if retire_proven_model_sources(
              capture, store, write, source, key, current,
            )
            is Err(issue) {
            return Err(issue)
          }
          guard current() else { return Err(AuthorizationDenied) }
        }
        if !review_expired {
          return Ok(())
        }
        store
        .retire_answered_model_review_in_journal_write(
          write,
          checkpoint.artifact,
          capture.crypto,
          key,
          bytes => {
            bytes <= 2147483647L &&
            capture.prepare_model_entry_construction(
              Some(bytes.to_int()),
              nodes=16,
              depth=2,
            )
            is Ok(_)
          },
        )
        .map_err(issue => PublicationObservation(issue))
      })
    },
    reads~,
  )
}

///|
fn retire_proven_model_sources(
  capture : NativeLocalJournalCapture,
  store : @publication_store.Store,
  write : @sqlite.NativeStoreWrite,
  source : @host.ClientCompletedModelSourceRetirement,
  key : Bytes,
  current : () -> Bool,
) -> Result[Unit, NativeClientRunJournalIssue] {
  let (fund, fund_task_read) = capture.model_review_funding()
  store
  .retire_completed_model_sources_in_journal_write(
    write,
    source,
    capture.crypto,
    key,
    bytes => fund_task_read(bytes) is Ok(_),
    (bytes, nodes, depth) => fund(bytes, nodes, depth) is Ok(_),
    current,
  )
  .map_err(issue => PublicationObservation(issue))
}

///|
/// Retire the completed Model's transient inputs while its original Store
/// is still lent to cleanup. The Result and stop have already been saved.
fn NativeLocalJournalCapture::retire_published_model_sources_in_original_read(
  self : Self,
  reference : NativeClientSubmissionReference,
  observed : NativeLocalObservedRunState,
  checkpoint_cid : String,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  self
  .retain_effect_journal_route_controls()
  .bind(_ => {
    self.with_borrowed_journal_in_original_read(
      () => Err(OriginalResourceScopePending),
      (host, material, operations, borrowed) => {
        guard physical_equal(host, observed.host) else {
          return Err(Journal(ForeignRun))
        }
        let store = observed.publisher.store
        let write = borrowed.rows
        let reads = Some(operations.reads)
        let current = () => {
          observed.publication_current_after_return(host, material)
        }
        host.journal
        .transaction_with_reads(
          () => {
            guard current() else { return Err(AuthorizationDenied) }
            let (submission, run) = match
              host.journal.saved_run_state_locked(
                reference,
                observed.request,
                reads~,
              ) {
              Ok(value) => value
              Err(issue) => return Err(issue)
            }
            guard run.publication_binding ==
              Some(observed.publisher.store_binding) &&
              !run.cancellation_requested() &&
              run.checkpoint is Some(checkpoint) &&
              checkpoint.artifact.checkpoint_cid == checkpoint_cid &&
              submission.restored_state_original is Some(saved) &&
              saved.original.original_manifest() is Some(manifest) &&
              @publication.publication_contract_identity(manifest) ==
              @publication.publication_contract_identity(
                observed.original_manifest(),
              ) &&
              checkpoint.completed_model_source_retirement(saved, run.revision)
              is Some(source) else {
              return Err(CustodyLost)
            }
            match
              @publication_store.model_waiting_source_holdings_present(
                write.read_access(),
                checkpoint_cid,
              ) {
              Ok(false) => return Ok(())
              Ok(true) => ()
              Err(issue) => return Err(PublicationObservation(issue))
            }
            native_content_evidence_key(host, operations.reads)
            .map_err(_ => NativeClientRunJournalIssue::CustodyLost)
            .bind(key => {
              retire_proven_model_sources(
                self, store, write, source, key, current,
              )
            })
            .bind(_ => if current() { Ok(()) } else { Err(AuthorizationDenied) })
          },
          reads~,
        )
        .map_err(issue => Journal(issue))
      },
    )
  })
}

///|
fn NativeLocalJournalCapture::retire_cancelled_model_sources_in_original_read(
  self : Self,
  store : @publication_store.Store,
  cancelled : NativeCancelledCheckpoint,
  source : @host.ClientCompletedModelSourceRetirement,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  self
  .retain_effect_journal_route_controls()
  .bind(_ => {
    self.with_borrowed_journal_in_original_read(
      () => Err(OriginalResourceScopePending),
      (host, _, operations, borrowed) => {
        let write = borrowed.rows
        let reads = Some(operations.reads)
        host.journal
        .transaction_with_reads(
          () => {
            match
              @publication_store.model_waiting_source_holdings_present(
                write.read_access(),
                cancelled.checkpoint_cid,
              ) {
              Ok(false) => return Ok(())
              Ok(true) => ()
              Err(issue) => return Err(PublicationObservation(issue))
            }
            let (authority, device, inode) = match store.custody_location() {
              Ok(value) => value
              Err(issue) => return Err(PublicationObservation(issue))
            }
            let binding = match
              installed_publication_binding(
                cancelled.namespace_id,
                authority,
                device,
                inode,
              ) {
              Ok(value) => value
              Err(issue) => return Err(issue)
            }
            let run = match
              host.journal.retained(
                cancelled.request,
                reads~,
                observe_fresh_run=true,
              ) {
              Ok(Some(value)) => value
              Ok(None) => return Err(CustodyLost)
              Err(issue) => return Err(issue)
            }
            guard run.revision == cancelled.revision &&
              run.publication_binding == Some(binding) &&
              run.cancellation_requested() &&
              run.checkpoint is Some(checkpoint) &&
              checkpoint.state.status == @publication.Cancelled &&
              checkpoint.artifact == source.artifact else {
              return Err(CustodyLost)
            }
            let current = () => self.check_original_read_lifetime() is Ok(_)
            guard current() else { return Err(AuthorizationDenied) }
            native_content_evidence_key(host, operations.reads)
            .map_err(_ => NativeClientRunJournalIssue::CustodyLost)
            .bind(key => {
              retire_proven_model_sources(
                self, store, write, source, key, current,
              )
            })
          },
          reads~,
        )
        .map_err(issue => Journal(issue))
      },
    )
  })
}
