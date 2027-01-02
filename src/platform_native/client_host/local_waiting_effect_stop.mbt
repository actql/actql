///|
priv struct NativeWaitingCheckpointProducer {
  request : @host.ClientRequestIdentity
  definition_cid : String
  store_binding : String
  revision : Int64
  checkpoint_cid : String
  state_wire : String
  kind : @checkpoint.CheckpointKind
  prior_waiting_revision : Int64?
}

///|
fn NativeWaitingCheckpointProducer::from_waiting_effect(
  waiting : NativeClientRunRecord,
  request : @host.ClientRequestIdentity,
  definition_cid : String,
  prior_waiting_revision : Int64?,
) -> NativeWaitingCheckpointProducer? {
  guard waiting.checkpoint is Some(checkpoint) &&
    @host.client_effect_run_checkpoint(checkpoint.artifact) &&
    checkpoint.state.status == @publication.WaitingCheckpoint &&
    checkpoint.resolution_cid is None &&
    waiting.publication_binding is Some(store_binding) else {
    return None
  }
  Some({
    request,
    definition_cid,
    store_binding,
    revision: waiting.revision,
    checkpoint_cid: checkpoint.artifact.checkpoint_cid,
    state_wire: checkpoint.state.wire,
    kind: checkpoint.artifact.checkpoint.kind,
    prior_waiting_revision,
  })
}

///|
fn NativeLocalJournalCapture::retain_waiting_effect_stop_after_return(
  self : Self,
  reference : NativeClientSubmissionReference,
  start : NativeClientWorkFirstStart,
  waiting : NativeClientRunRecord,
  store : @publication_store.Store,
  policy : NativeLocalRunPolicyBinding,
  returned_source_credentials : Array[
    @credential_resource.NativeReturnedSourceReadGrant,
  ],
) -> Result[NativeStoppedRun?, NativeLocalAdoptionIssue] {
  guard self.opening is JournalAcquired(host) &&
    physical_equal(host.journal, start.journal) &&
    NativeWaitingCheckpointProducer::from_waiting_effect(
      waiting,
      start.request,
      start.definition_cid,
      None,
    )
    is Some(producer) else {
    return Err(Journal(CustodyLost))
  }
  let prior_waiting_revision = match start.target_claim() {
    None => None
    Some(claim) => {
      guard physical_equal(claim.lease.journal, host.journal) &&
        claim.lease.request == start.request &&
        claim.replaced_wait is Some((revision, cid)) &&
        cid == producer.checkpoint_cid &&
        producer.revision == start.observed_revision + 1L else {
        return Err(Journal(CustodyLost))
      }
      Some(revision)
    }
  }
  self.retain_waiting_checkpoint_stop_after_return(
    reference,
    { ..producer, prior_waiting_revision, },
    store,
    policy.subjects(),
    policy.configured_https_write().map(pair => pair.1),
    returned_source_credentials,
    source_handoff=if start.recorded_source_handoff() {
      Some(start)
    } else {
      None
    },
  )
}

///|
/// The same Business returns its Work and Request before this callback can
/// retain the producer stop. The waiting Checkpoint keeps its own lifecycle.
fn NativeLocalJournalCapture::retain_waiting_checkpoint_stop_after_return(
  self : Self,
  reference : NativeClientSubmissionReference,
  waiting : NativeWaitingCheckpointProducer,
  store : @publication_store.Store,
  subjects : (String, String),
  https_write : NativeLocalConfiguredHttpsWrite?,
  returned_source_credentials : Array[
    @credential_resource.NativeReturnedSourceReadGrant,
  ],
  configured_model_reviewer~ : (String, () -> Bytes?)? = None,
  source_handoff~ : NativeClientWorkFirstStart? = None,
) -> Result[NativeStoppedRun?, NativeLocalAdoptionIssue] {
  self
  .with_original_read(_ => {
    self
    .prepare_unpublished_terminal_state_construction(65536, 8192, 64)
    .bind(_ => {
      self.with_original_journal_loan((host, queries, write) => {
        let material = match
          self.current_original_adoption_material(host, queries) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        let (principal, connection) = subjects
        let authority = match https_write {
          Some(write) => {
            let authority = write.authority
            // The previous Account memo ended with its Read. Keep the original
            // authenticated principal and reobserve its Account in current_for.
            guard authority.capture is Some(owner) &&
              physical_equal(owner, self) &&
              physical_equal(authority.host, host) &&
              authority.principal == principal &&
              authority.connection == connection else {
              return Err(Journal(AuthorizationDenied))
            }
            authority
          }
          None =>
            match
              self.original_publication_submit_authority(
                host,
                principal,
                connection,
                waiting.request,
                None,
              ) {
              Ok(value) => { ..value, material: Some(material), }
              Err(issue) => return Err(Journal(issue))
            }
        }
        let operations = queries
          .operation_access()
          .with_terminal_source_store(
            {
              capture: self,
              host,
              store,
              request: waiting.request,
              definition_cid: waiting.definition_cid,
              store_binding: waiting.store_binding,
            },
            write,
          )
        host.journal
        .retain_waiting_checkpoint_stop(
          reference,
          waiting,
          () => {
            configured_model_reviewer.map_or(true, reviewer => {
              self.configured_model_resume_account_in_original_read(
                reviewer,
                authority.scope,
              )
              is Some(_)
            }) &&
            authority.current_for(host.journal, waiting.request)
          },
          operations,
          returned_source_credentials,
          source_producer_revision=source_handoff.map(start => {
            (submitted, run) => {
              self.returned_source_handoff_producer_revision(
                host, queries, start, run, submitted,
              )
            }
          }),
        )
        .map_err(issue => Journal(issue))
      })
    })
  })
  .bind(value => value)
}

///|
fn NativeClientRunJournal::retain_waiting_checkpoint_stop(
  self : Self,
  reference : NativeClientSubmissionReference,
  waiting : NativeWaitingCheckpointProducer,
  current : () -> Bool,
  operations : NativeClientJournalOperationAccess,
  returned_source_credentials : Array[
    @credential_resource.NativeReturnedSourceReadGrant,
  ],
  source_producer_revision~ : ((
    NativeClientSubmittedIntentRecord,
    NativeClientRunRecord,
  ) -> Result[Int64, NativeClientRunJournalIssue])? = None,
) -> Result[NativeStoppedRun?, NativeClientRunJournalIssue] {
  let reads = Some(operations.reads)
  self.transaction_with_reads(
    () => {
      guard current() else { return Err(AuthorizationDenied) }
      self.invalidate_operation_record()
      let (submitted, run) = match
        self.saved_run_state_locked(reference, waiting.request, reads~) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      guard @publication.publication_contract_identity(run.definition) ==
        waiting.definition_cid &&
        run.publication_binding == Some(waiting.store_binding) &&
        run.dispatch_reserved &&
        run.physical_start_claimed &&
        run.revision >= waiting.revision else {
        return Err(CustodyLost)
      }
      let waiting_checkpoint = run.checkpoint.filter(checkpoint => {
        checkpoint.artifact.checkpoint.kind == waiting.kind &&
        checkpoint.artifact.checkpoint_cid == waiting.checkpoint_cid &&
        checkpoint.state.wire == waiting.state_wire &&
        checkpoint.state.status == @publication.WaitingCheckpoint &&
        checkpoint.resolution_cid is None &&
        checkpoint.resume_intent is None
      })
      if run.revision > waiting.revision {
        if waiting.kind == @checkpoint.ModelInvocation &&
          waiting_checkpoint is Some(checkpoint) &&
          run.cancellation_head is Some(head) &&
          head.observed_revision == run.revision &&
          run.revision - 1L == waiting.revision {
          return self
            .retain_returned_waiting_model_cancellation(
              submitted,
              run,
              checkpoint,
              waiting.revision,
              current,
              operations,
              returned_source_credentials,
            )
            .map(_ => None)
        }
        // An intervening Write supersedes the waiting observation. The
        // physically returned grants still belong to this same Run.
        return self
          .retire_returned_source_credentials_in_write(
            returned_source_credentials, operations,
          )
          .map(_ => None)
      }
      guard !run.cancellation_requested() &&
        waiting_checkpoint is Some(checkpoint) else {
        return Err(CustodyLost)
      }
      let finish = () => {
        self
        .retire_returned_source_credentials_in_write(
          returned_source_credentials, operations,
        )
        .bind(_ => {
          guard run.work_control(true) is Some(control) else {
            return Err(CustodyLost)
          }
          @host.checkpoint_journal_status_wire(
            checkpoint.state,
            run.revision,
            control=Some(control),
          )
          .map_err(_ => NativeClientRunJournalIssue::CustodyLost)
          .map(wire => Some(NativeStoppedRun::WaitingRun(wire)))
        })
      }
      if submitted.restored_state_original.bind(saved => {
          saved.checkpoint_producer_stopped_revision(checkpoint)
        }) ==
        Some(run.revision) {
        return finish()
      }
      // A resumed target read can stop again at the next preflight or
      // EffectSet. Only replace the Running observation of the archived
      // producer whose locator was checked by that exact replacement.
      if submitted.run_state_original is Some(_) ||
        source_producer_revision is Some(_) {
        let prior_waiting_revision = match source_producer_revision {
          None => waiting.prior_waiting_revision
          Some(read) =>
            match read(submitted, run) {
              Ok(revision) => Some(revision)
              Err(issue) => return Err(issue)
            }
        }
        guard prior_waiting_revision is Some(prior) &&
          prior < waiting.revision &&
          submitted.restored_state_original.bind(saved => {
            saved.checkpoint_producer_stopped_revision(checkpoint)
          }) ==
          Some(prior) else {
          return Err(CustodyLost)
        }
      }
      guard @values.epoch_milliseconds_timestamp(
          @env.now().reinterpret_as_int64(),
        )
        is Some(at) else {
        return Err(CustodyLost)
      }
      self
      .retain_checkpoint_producer_stop_locked(
        submitted, run, checkpoint, at, current, operations,
      )
      .bind(_ => finish())
    },
    reads~,
  )
}

///|
/// A cancellation may win the Write while the waiting Model's producer is
/// returning. Consume that same accepted intent with the returned producer
/// in one Write, leaving a confirmed terminal observation for a cold reader.
fn NativeClientRunJournal::retain_returned_waiting_model_cancellation(
  self : Self,
  submitted : NativeClientSubmittedIntentRecord,
  run : NativeClientRunRecord,
  checkpoint : NativeClientCheckpointRecord,
  waiting_revision : Int64,
  current : () -> Bool,
  operations : NativeClientJournalOperationAccess,
  returned_source_credentials : Array[
    @credential_resource.NativeReturnedSourceReadGrant,
  ],
) -> Result[Unit, NativeClientRunJournalIssue] {
  guard @publication.run_definition_namespace(run.definition)
    is Some(namespace_id) &&
    @values.epoch_milliseconds_timestamp(@env.now().reinterpret_as_int64())
    is Some(at) else {
    return Err(CustodyLost)
  }
  self
  .saved_cancellation_original(run, namespace_id, operations.reads)
  .bind(cancellation => {
    guard cancellation.expected_revision.to_int64() == waiting_revision else {
      return Err(CustodyLost)
    }
    match
      @host.client_cancel_paused_checkpoint_record(
        checkpoint,
        () => @host.client_cancellation_intent_cid(cancellation.identity),
        () => at,
        () => true,
      ) {
      Ok(Some(exited)) =>
        self
        .save_observed_run(
          { ..run, checkpoint: Some(exited), },
          run,
          operations,
        )
        .bind(saved => {
          self.retain_run_state_locked(
            submitted,
            saved,
            exited.state.wire,
            None,
            current,
            operations~,
            control=saved.work_control(true),
            advance_stop_revision=false,
            returned_source_credentials~,
          )
        })
        .map(_ => ())
      Ok(None) =>
        self.retire_returned_source_credentials_in_write(
          returned_source_credentials, operations,
        )
      Err(CapacityExceeded) => Err(CapacityExceeded)
      Err(Encoding) => Err(Encoding)
    }
  })
}

///|
/// Retain the exact terminal checkpoint after the application and transport
/// return, while the same Store still owns its Write.
pub fn NativeLocalSavedEffectAnswer::retain_effect_stop_before_store_return(
  self : Self,
  operation : NativeLocalStoreOperation?,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard self.terminal_source
    is Some((owner, selected, answer_origin, namespace_id)) else {
    return Ok(())
  }
  guard operation is Some(operation) else {
    return Err(OriginalResourceScopePending)
  }
  let capture = owner.capture
  guard physical_equal(operation.receiver.capture, capture) &&
    !operation.receiver.closing &&
    self.application.map_or(true, work => {
      work.child is None &&
      work.ledger is None &&
      work.reservation is None &&
      work.response_pending is None &&
      work.publication is None
    }) else {
    return Err(OriginalResourceScopePending)
  }
  operation.with_returned_business_stop_read(() => {
    capture
    .with_original_read(_ => {
      if self.returned_effect_stop is None {
        match
          self.retain_original_effect_stop(
            owner, operation, selected, answer_origin,
          ) {
          Ok(stopped) => self.returned_effect_stop = stopped
          Err(issue) => return Err(issue)
        }
      }
      let stopped_refusal = self.returned_effect_stop.filter(stopped => {
        self.has_returned_registered_unsent_refusal(stopped)
      })
      let retirement = if stopped_refusal is Some(_) {
        Some((selected, namespace_id))
      } else {
        self.terminal_review
      }
      // The required stop is durable before maintenance can consume Read
      // capacity. The existing retirement checks the current Run and locator.
      if retirement is Some((selected, namespace_id)) {
        let retired = capture.retire_selected_terminal_effect_in_original_read(
          owner.store,
          namespace_id,
          selected,
          stopped_refusal~,
          optional_limit=stopped_refusal is None,
        )
        if stopped_refusal is Some(_) && retired is Err(issue) {
          return Err(issue)
        }
        self.terminal_review = None
      }
      self.terminal_source = None
      self.registered_unsent_stop = None
      self.registered_terminal = None
      Ok(())
    })
    .bind(value => value)
  })
}

///|
/// Project the state retained before Store return without reopening its Write.
pub fn NativeLocalSavedEffectAnswer::returned_effect_stop(
  self : Self,
) -> NativeClientSavedRunState? {
  self.returned_effect_stop
}

///|
fn NativeLocalSavedEffectAnswer::retain_original_effect_stop(
  self : Self,
  owner : NativeTerminalSourceOwner,
  operation : NativeLocalStoreOperation,
  selected : NativeLocalCheckpointSelection,
  answer_origin : NativeLocalCheckpointAnswerOrigin,
) -> Result[NativeClientSavedRunState?, NativeLocalAdoptionIssue] {
  let capture = owner.capture
  let unsent = self.registered_unsent_stop
  let terminal = self.registered_terminal
  if unsent is None && terminal is None {
    return Ok(None)
  }
  capture
  .prepare_unpublished_terminal_state_construction(65536, 8192, 64)
  .bind(_ => {
    let subject = match answer_origin {
      AdoptedLocalCheckpointAnswer => None
      ConfiguredHttpsCheckpointAnswer(_, account, _) => {
        let policy = match
          capture.bind_adopted_sdk_run_policy_in_original_read() {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        let (principal, _) = policy.subjects()
        guard account(principal) is Some(wire) else {
          return Err(Journal(AuthorizationDenied))
        }
        Some((principal, wire))
      }
    }
    let (authority, _) = match
      capture.select_installed_run_read_policy(subject) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if subject is Some((principal, wire)) &&
      !capture.configured_checkpoint_resolution_current(
        principal,
        authority.scope,
        wire,
      ) {
      return Err(Journal(AuthorizationDenied))
    }
    capture.with_borrowed_journal_in_original_read(
      () => Err(OriginalResourceScopePending),
      (host, _, operations, write) => {
        guard physical_equal(host, owner.host) &&
          capture.original_resources is Some(original) &&
          original.bound_journal_route(host.database) is Some(route) &&
          physical_equal(route, operation) else {
          return Err(Journal(ForeignRun))
        }
        let operations = operations.with_terminal_source_store(
          owner,
          Some(write),
        )
        let current = () => {
          authority.current_for(host.journal, selected.request)
        }
        let saved = match (unsent, terminal) {
          (Some(stop), _) =>
            host.journal.retain_returned_unsent_effect_stop(
              selected,
              stop,
              capture.max_snapshot_bytes.to_int(),
              current,
              operations,
            )
          (None, Some(terminal)) =>
            host.journal
            .retain_registered_effect_stop(
              selected,
              terminal.state(),
              current,
              operations,
            )
            .map(value => Some(value))
          (None, None) => Ok(None)
        }
        saved.map_err(issue => Journal(issue))
      },
    )
  })
}

///|
/// The original Work, physical transport and Store have acknowledged return.
/// Close its exact claim only while the independent Effect ledger proves
/// that no dispatch was entered and no publication was committed.
fn NativeClientRunJournal::retain_returned_unsent_effect_stop(
  self : Self,
  selected : NativeLocalCheckpointSelection,
  stop : NativeRegisteredUnsentEffectStop,
  max_record_bytes : Int32,
  current : () -> Bool,
  operations : NativeClientJournalOperationAccess,
) -> Result[NativeClientSavedRunState?, NativeClientRunJournalIssue] {
  let { claim, binding, reason, } = stop
  guard physical_equal(self, claim.journal) &&
    claim.request == selected.request &&
    claim.checkpoint_cid == selected.checkpoint_cid else {
    return Err(CustodyLost)
  }
  let reads = Some(operations.reads)
  self.transaction_with_reads(
    () => {
      guard current() else { return Err(AuthorizationDenied) }
      let (submitted, run) = match
        self.saved_run_state_locked(selected.reference, claim.request, reads~) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      guard @publication.publication_contract_identity(run.definition) ==
        selected.run_definition_cid &&
        run.publication_binding == Some(binding) &&
        @publication.run_definition_namespace(run.definition)
        is Some(namespace_id) &&
        run.checkpoint is Some(checkpoint) &&
        checkpoint.artifact.checkpoint_cid == claim.checkpoint_cid &&
        checkpoint.resolution_cid == Some(claim.resolution_cid) else {
        return Err(CustodyLost)
      }
      guard !checkpoint.settlement_only &&
        checkpoint.source_read_entered_generation is None else {
        return Ok(None)
      }
      let now = @env.now().reinterpret_as_int64()
      let successor = match reason {
        CancelledRegisteredEffect => {
          guard run.cancellation_head is Some(head) &&
            head.observed_revision == run.revision else {
            return Ok(None)
          }
          @host.client_effect_unsent_checkpoint_successor(
            checkpoint,
            claim.intent_id,
            claim.claim,
            now,
            true,
            false,
          )
        }
        EffectApplicationCapacityRefused => {
          guard !run.cancellation_requested() else { return Ok(None) }
          @host.client_effect_unsent_capacity_successor(
            checkpoint,
            claim.intent_id,
            claim.claim,
            now,
          )
        }
      }
      let next = match successor {
        Ok((ClosedUnsentEffect(_), Some(value))) => value
        Ok(_) | Err(ResumeFenceStale) => return Ok(None)
        Err(_) => return Err(CustodyLost)
      }
      let ready = match reason {
        CancelledRegisteredEffect =>
          self.confirmed_save_cancellation(run, namespace_id, operations.reads)
        EffectApplicationCapacityRefused => Ok(())
      }
      ready
      .bind(_ => {
        confirm_unsent_effect_without_save(
          self.database,
          run,
          checkpoint,
          namespace_id,
          max_record_bytes,
          operations.reads,
        )
      })
      .bind(_ => {
        self.save_observed_run(
          { ..run, checkpoint: Some(next), },
          run,
          operations,
        )
      })
      .bind(saved => {
        self.retain_run_state_locked(
          submitted,
          saved,
          next.state.wire,
          None,
          current,
          operations~,
          control=saved.work_control(true),
          advance_stop_revision=false,
          returned_source_credentials=[],
        )
      })
      .map(value => Some(value))
    },
    reads~,
  )
}

///|
fn NativeClientRunJournal::retain_registered_effect_stop(
  self : Self,
  selected : NativeLocalCheckpointSelection,
  expected : NativeClientSavedRunState,
  current : () -> Bool,
  operations : NativeClientJournalOperationAccess,
) -> Result[NativeClientSavedRunState, NativeClientRunJournalIssue] {
  let reads = Some(operations.reads)
  self.transaction_with_reads(
    () => {
      guard current() else { return Err(AuthorizationDenied) }
      let (submitted, run) = match
        self.saved_run_state_locked(
          selected.reference,
          selected.request,
          reads~,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      guard @publication.publication_contract_identity(run.definition) ==
        selected.run_definition_cid &&
        run.revision >= expected.control_revision else {
        return Err(CustodyLost)
      }
      let state = match
        restore_native_saved_run_state(submitted, run, operations.reads) {
        Ok((Some(value), _)) => value
        Ok(_) => return Err(CustodyLost)
        Err(issue) => return Err(issue)
      }
      if run.revision != expected.control_revision ||
        state.state_wire != expected.state_wire ||
        run.cancellation_requested() {
        // A concurrent writer owns the later observation.
        return Ok(state)
      }
      guard run.checkpoint is Some(checkpoint) &&
        checkpoint.artifact.checkpoint_cid == selected.checkpoint_cid &&
        checkpoint.resume_intent
        is Some({ state: @checkpoint.ResumeCompleted, .. }) else {
        return Ok(state)
      }
      if checkpoint.state.status == @publication.Succeeded {
        guard submitted.restored_state_original is Some(saved) else {
          return Err(CustodyLost)
        }
        if saved.control is Some((_, true)) {
          return Ok(state)
        }
        return self.retain_stopped_published_state_locked(
          submitted,
          run,
          saved.original,
          current,
          operations,
        )
      }
      guard checkpoint.state.status
        is (@publication.Failed | @publication.NeedsReconciliation) else {
        return Ok(state)
      }
      let acknowledged = match self.save_observed_run(run, run, operations) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      self
      .retain_checkpoint_producer_stop_locked(
        submitted,
        acknowledged,
        checkpoint,
        checkpoint.updated_at,
        current,
        operations,
      )
      .bind(_ => {
        self
        .saved_run_state_locked(selected.reference, selected.request, reads~)
        .bind(pair => {
          restore_native_saved_run_state(pair.0, pair.1, operations.reads)
        })
        .bind(restored => {
          match restored.0 {
            Some(state) => Ok(state)
            None => Err(CustodyLost)
          }
        })
      })
    },
    reads~,
  )
}

///|
fn NativeClientRunJournal::retain_checkpoint_producer_stop_locked(
  self : Self,
  submitted : NativeClientSubmittedIntentRecord,
  run : NativeClientRunRecord,
  checkpoint : NativeClientCheckpointRecord,
  at : String,
  current : () -> Bool,
  operations : NativeClientJournalOperationAccess,
) -> Result[Unit, NativeClientRunJournalIssue] {
  guard run.work_control(true) is Some(control) &&
    @publication.issue_effect_free_unpublished_run_state_wire(
      checkpoint.state.run_id,
      at,
      checkpoint.declared_results,
      true,
      false,
      65536,
      8192,
      64,
    )
    is Ok(wire) else {
    return Err(CustodyLost)
  }
  self
  .retain_run_state_locked(
    submitted,
    run,
    wire,
    None,
    current,
    operations~,
    control=Some(control),
    advance_stop_revision=false,
    returned_source_credentials=[],
  )
  .map(_ => ())
}

///|
/// A resumed owner can supersede only the stop recorded by the producer
/// that installed the active checkpoint on this Run.
fn NativeClientSubmittedIntentRecord::require_waiting_producer_stop(
  self : Self,
  run : NativeClientRunRecord,
  reads : NativeClientJournalReadAccess,
) -> Result[Unit, NativeClientRunJournalIssue] {
  self.waiting_producer_stop_row(run, reads).map(_ => ())
}

///|
fn NativeClientSubmittedIntentRecord::waiting_producer_stop_row(
  self : Self,
  run : NativeClientRunRecord,
  reads : NativeClientJournalReadAccess,
) -> Result[@host.ClientJournalPhysicalRow, NativeClientRunJournalIssue] {
  guard run.checkpoint is Some(checkpoint) &&
    self.restored_state_original.bind(original => {
      original.checkpoint_producer_stopped_revision(checkpoint)
    })
    is Some(waiting_revision) &&
    waiting_revision < run.revision else {
    return Err(CustodyLost)
  }
  let artifact = checkpoint.artifact
  let key = @host.client_checkpoint_locator_key(
    @host.client_request_authority_scope_cid(run.request),
    artifact.checkpoint.checkpoint_id,
  )
  let row = match
    (reads.read_bounded)(
      "client_checkpoint_id_index",
      key,
      @host.CLIENT_CHECKPOINT_LOCATOR_BYTES.to_int64(),
    ) {
    Ok(value) => value
    Err(issue) => return Err(Physical(issue))
  }
  guard row.revision == 0L &&
    @host.client_checkpoint_locator_body(
      run.request,
      artifact,
      waiting_revision,
    ) ==
    Ok(row.body) else {
    return Err(CustodyLost)
  }
  Ok({ key, body: row.body, revision: row.revision, })
}
