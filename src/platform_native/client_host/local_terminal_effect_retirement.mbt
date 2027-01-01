///|
/// The exact waiting review exited by the original cancellation Write.
struct NativeCancelledCheckpoint {
  request : @host.ClientRequestIdentity
  checkpoint_id : String
  checkpoint_cid : String
  namespace_id : String
  revision : Int64
  model_sources : @host.ClientCompletedModelSourceRetirement?
}

///|
fn cancelled_checkpoint_retirement(
  before : NativeClientRunRecord,
  after : NativeClientRunRecord,
  namespace_id : String,
  model_producer_stop : @host.ClientRetainedRunStateOriginal?,
  fund_inventory : (Int32, Int32, Int32) -> Bool,
) -> NativeCancelledCheckpoint? {
  guard before.checkpoint is Some(waiting) &&
    waiting.state.status is @publication.WaitingCheckpoint &&
    after.checkpoint is Some(closed) &&
    closed.state.status is @publication.Cancelled &&
    closed.artifact.checkpoint_cid == waiting.artifact.checkpoint_cid else {
    return None
  }
  let model_sources = model_producer_stop
    .bind(producer => {
      closed.cancelled_model_source_retirement(producer, before.revision)
    })
    .filter(_ => {
      // Only an authenticated empty body selection can omit maintenance. An
      // unavailable inventory must not suppress the original cleanup witness.
      !(original_run_source_body_inventory(
        after.source_progress,
        fund_inventory,
      )
      is Ok(None))
    })
  guard @host.client_effect_run_checkpoint(waiting.artifact) ||
    model_sources is Some(_) else {
    return None
  }
  Some({
    request: after.request,
    checkpoint_id: closed.artifact.checkpoint.checkpoint_id,
    checkpoint_cid: closed.artifact.checkpoint_cid,
    namespace_id,
    revision: after.revision,
    model_sources,
  })
}

///|
pub fn NativeCancelledCheckpoint::has_model_sources(self : Self) -> Bool {
  self.model_sources is Some(_)
}

///|
pub fn NativeCancelledCheckpoint::retire_in_original_read(
  self : Self,
  journal : NativeLocalJournalCapture,
  store : @publication_store.Store,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  if self.model_sources is Some(source) {
    return journal.retire_cancelled_model_sources_in_original_read(
      store, self, source,
    )
  }
  journal.retire_exact_terminal_effect_in_original_read(
    store,
    self.namespace_id,
    self.request,
    self.checkpoint_id,
    self.checkpoint_cid,
  )
}

///|
// Return the exact answered Checkpoint on the Store that already owns the
// operation. The indexed lookup neither discovers other Runs nor opens a Store.
fn NativeLocalJournalCapture::retire_selected_terminal_effect_in_original_read(
  self : Self,
  store : @publication_store.Store,
  namespace_id : String,
  selected : NativeLocalCheckpointSelection,
  stopped_refusal~ : NativeClientSavedRunState? = None,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  self.retire_exact_terminal_effect_in_original_read(
    store,
    namespace_id,
    selected.request,
    selected.checkpoint_id,
    selected.checkpoint_cid,
    stopped_refusal~,
  )
}

///|
fn NativeLocalJournalCapture::retire_exact_terminal_effect_in_original_read(
  self : Self,
  store : @publication_store.Store,
  namespace_id : String,
  request : @host.ClientRequestIdentity,
  checkpoint_id : String,
  checkpoint_cid : String,
  stopped_refusal~ : NativeClientSavedRunState? = None,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  self
  .retain_effect_journal_route_controls()
  .bind(_ => {
    self.with_borrowed_journal_in_original_read(
      () => Err(OriginalResourceScopePending),
      (host, _, operations, borrowed) => {
        let scope = @host.client_request_authority_scope_cid(request)
        let index = @host.client_checkpoint_locator_key(scope, checkpoint_id)
        let row = match
          (operations.reads.read_bounded)(
            "client_checkpoint_id_index",
            index,
            @host.CLIENT_CHECKPOINT_LOCATOR_BYTES.to_int64(),
          ) {
          Ok(value) if value.revision == 0L => value
          Ok(_) => return Err(CustodyLost)
          Err(issue) => return Err(Journal(Physical(issue)))
        }
        guard @host.decode_client_checkpoint_locator({
            key: index,
            body: row.body,
            revision: row.revision,
          })
          is Ok(location) &&
          location.state is @host.ActiveCheckpointLocator &&
          location.checkpoint_cid == checkpoint_cid &&
          location.request == request else {
          return Err(CustodyLost)
        }
        let (authority, device, inode) = match store.custody_location() {
          Ok(value) => value
          Err(issue) => return Err(Journal(PublicationObservation(issue)))
        }
        installed_publication_binding(namespace_id, authority, device, inode)
        .bind(binding => {
          host.retire_terminal_effect_review(
            self,
            store,
            binding,
            authority,
            namespace_id,
            location,
            row.body,
            operations,
            borrowed.rows,
            stopped_refusal~,
          )
        })
        .map_err(issue => Journal(issue))
      },
    )
  })
}

///|
fn unsent_terminal_effect_successor(
  run_revision : Int64,
  waiting_revision : Int64,
  stopped_revision : Int64?,
  checkpoint : NativeClientCheckpointRecord,
) -> Bool {
  waiting_revision < 9007199254740991L &&
  run_revision == waiting_revision + 1L &&
  stopped_revision == Some(waiting_revision) &&
  checkpoint.is_unsent_cancelled_effect()
}

///|
fn completed_effect_approval_for_retirement(
  checkpoint : NativeClientCheckpointRecord,
) -> Bool {
  checkpoint.artifact.checkpoint.kind == @checkpoint.EffectSet &&
  checkpoint.resume_intent_id is Some(_) &&
  checkpoint.resume_intent is Some({ state: @checkpoint.ResumeCompleted, .. }) &&
  checkpoint.source_read_entered_generation is None &&
  !checkpoint.settlement_only &&
  checkpoint.resolution_cid is Some(cid) &&
  checkpoint.verified_wire is Some(wire) &&
  @checkpoint.inspect_stored_checkpoint_decision(
    wire,
    native_checkpoint_limits(),
  )
  is Ok(decision) &&
  decision.decision == @checkpoint.Approved &&
  decision.approval is Some(_) &&
  decision.checkpoint_cid == checkpoint.artifact.checkpoint_cid &&
  decision.resolution_cid == cid
}

///|
fn completed_unsent_effect_approval(
  checkpoint : NativeClientCheckpointRecord,
) -> Bool {
  checkpoint.unknown_effects.is_empty() &&
  checkpoint.effect_ledger.all(entry => entry.state is @effect.Prepared) &&
  completed_effect_approval_for_retirement(checkpoint)
}

///|
// The saved Run read already checked the companion Ledger against the
// independent witness and the original responses and receipts.
fn stopped_effect_with_definitive_failure(
  run : NativeClientRunRecord,
  checkpoint : NativeClientCheckpointRecord,
  stopped_revision : Int64?,
) -> Bool {
  stopped_revision == Some(run.revision) &&
  !run.cancellation_requested() &&
  checkpoint.state.status == @publication.Failed &&
  checkpoint.effect_ledger.any(entry => {
    entry.state == @effect.Failed && entry.has_definite_receipt()
  }) &&
  !save_cancellation_has_unresolved_effects(checkpoint) &&
  completed_effect_approval_for_retirement(checkpoint) &&
  @host.complete_unpublished_effect_checkpoint(
    checkpoint,
    checkpoint.updated_at,
    [],
  )
  is Ok(original) &&
  original.state.wire == checkpoint.state.wire
}

///|
// The live registered owner classified the refusal and returned its Work.
fn stopped_registered_unsent_refusal(
  run : NativeClientRunRecord,
  checkpoint : NativeClientCheckpointRecord,
  expected : NativeClientSavedRunState,
  stopped_revision : Int64?,
) -> Bool {
  run.revision == expected.control_revision &&
  stopped_revision == Some(run.revision) &&
  !run.cancellation_requested() &&
  completed_unsent_effect_approval(checkpoint) &&
  @checkpoint.issue_revalidation_failed_run_state(
    checkpoint.state.run_id,
    checkpoint.updated_at,
    checkpoint.declared_results,
    [],
    native_checkpoint_limits(),
  ) ==
  Ok(checkpoint.state.wire)
}

///|
// Only the saved terminal observation for this revision proves application
// return. The earlier waiting producer's stop belongs to another phase.
fn stopped_unpublished_effect_observation(
  run : NativeClientRunRecord,
  checkpoint : NativeClientCheckpointRecord,
  retained : @host.ClientRetainedRunStateOriginal?,
) -> Bool {
  guard retained is Some(saved) &&
    saved.original.is_unpublished_terminal() &&
    saved.control == Some((run.revision, true)) &&
    saved.observation is Some((revision, key)) &&
    run.work_control(true) is Some(control) &&
    @publication.prepare_run_state_observation(
      checkpoint.state.wire,
      checkpoint.state.run_id,
      revision,
      65536,
      8192,
      64,
      control=Some(control),
    )
    is Ok(expected) else {
    return false
  }
  expected.key() == key
}

///|
fn stopped_approved_effect_cancellation(
  run : NativeClientRunRecord,
  checkpoint : NativeClientCheckpointRecord,
  retained : @host.ClientRetainedRunStateOriginal?,
) -> Bool {
  run.cancellation_head is Some(head) &&
  head.observed_revision == run.revision - 1L &&
  checkpoint.state.status == @publication.Cancelled &&
  completed_unsent_effect_approval(checkpoint) &&
  stopped_unpublished_effect_observation(run, checkpoint, retained)
}

///|
fn stopped_unsent_application_capacity(
  run : NativeClientRunRecord,
  checkpoint : NativeClientCheckpointRecord,
  retained : @host.ClientRetainedRunStateOriginal?,
) -> Bool {
  !run.cancellation_requested() &&
  checkpoint.state.status == @publication.Failed &&
  completed_unsent_effect_approval(checkpoint) &&
  @checkpoint.issue_unsent_effect_capacity_run_state(
    checkpoint.state.run_id,
    checkpoint.updated_at,
    checkpoint.declared_results,
    native_checkpoint_limits(),
  ) ==
  Ok(checkpoint.state.wire) &&
  stopped_unpublished_effect_observation(run, checkpoint, retained)
}

///|
pub fn NativeLocalSavedEffectAnswer::has_returned_registered_unsent_refusal(
  self : Self,
  stopped : NativeClientSavedRunState,
) -> Bool {
  guard self.application is None else { return false }
  match (self.registered_unsent_stop, self.registered_terminal) {
    (Some({ reason: EffectApplicationCapacityRefused, .. }), _) =>
      stopped.is_unpublished_terminal()
    (None, Some(RegisteredUnsentRefusal(terminal))) =>
      terminal.control_revision < 9007199254740991L &&
      stopped.control_revision == terminal.control_revision + 1L
    _ => false
  }
}

///|
pub fn NativeLocalSavedEffectAnswer::retire_returned_registered_unsent_refusal_in_original_read(
  self : Self,
  journal : NativeLocalJournalCapture,
  store : @publication_store.Store,
  namespace_id : String,
  selected : NativeLocalCheckpointSelection,
  stopped : NativeClientSavedRunState,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard self.has_returned_registered_unsent_refusal(stopped) else {
    return Ok(())
  }
  journal.retire_selected_terminal_effect_in_original_read(
    store,
    namespace_id,
    selected,
    stopped_refusal=Some(stopped),
  )
}

///|
priv enum NativeTerminalEffectRetirement {
  RetireUnsentReview(NativeClientRunRecord)
  RetireFailedCapture(NativeClientRunRecord)
  RetirePublishedReview(NativeClientRunRecord)
}

///|
fn NativeLocalHostConnection::select_terminal_effect_retirement(
  self : Self,
  binding : String,
  namespace_id : String,
  max_record_bytes : Int32,
  location : @host.ClientCheckpointLocator,
  locator_body : Bytes,
  operations : NativeClientJournalOperationAccess,
  stopped_refusal~ : NativeClientSavedRunState? = None,
) -> Result[NativeTerminalEffectRetirement?, NativeClientRunJournalIssue] {
  let reads = Some(operations.reads)
  self.journal.transaction_with_reads(
    () => {
      self.journal.invalidate_operation_observations()
      let selected = match self.journal.retained(location.request, reads~) {
        Ok(Some(value)) => value
        Ok(None) => return Ok(None)
        Err(issue) => return Err(issue)
      }
      guard selected.publication_binding == Some(binding) &&
        selected.checkpoint is Some(checkpoint) &&
        checkpoint.state.status
        is (@publication.Succeeded
        | @publication.Failed
        | @publication.Cancelled) &&
        checkpoint.artifact.checkpoint_cid == location.checkpoint_cid &&
        location.matches_active(
          locator_body,
          selected.request,
          checkpoint.artifact,
          selected.revision,
        ) else {
        return Ok(None)
      }
      let scope = @host.client_request_authority_scope_cid(selected.request)
      let index = @host.client_checkpoint_locator_key(
        scope,
        location.checkpoint_id,
      )
      match
        (operations.reads.read_bounded)(
          "client_checkpoint_id_index",
          index,
          @host.CLIENT_CHECKPOINT_LOCATOR_BYTES.to_int64(),
        ) {
        Ok(row) if row.revision == 0L && row.body == locator_body => ()
        Ok(_) | Err(@sqlite.NotFound) => return Ok(None)
        Err(issue) => return Err(Physical(issue))
      }
      let (reference, request, definition) = match
        self.journal.select_saved_state_run_id_locked(
          self.epoch,
          scope,
          checkpoint.state.run_id,
          reads~,
        ) {
        Ok(Some(value)) => value
        Ok(None) => return Ok(None)
        Err(issue) => return Err(issue)
      }
      guard request == selected.request &&
        @publication.publication_contract_identity(definition) ==
        @publication.publication_contract_identity(selected.definition) else {
        return Err(CustodyLost)
      }
      let (submitted, run) = match
        self.journal.saved_run_state_locked(reference, request, reads~) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      guard run.revision == selected.revision else { return Ok(None) }
      let stopped_revision = submitted.restored_state_original.bind(saved => {
        saved.checkpoint_producer_stopped_revision(checkpoint)
      })
      if stopped_unsent_application_capacity(
          run,
          checkpoint,
          submitted.restored_state_original,
        ) {
        return confirm_unsent_effect_without_save(
          self.database,
          run,
          checkpoint,
          namespace_id,
          max_record_bytes,
          operations.reads,
        ).map(_ => Some(RetireUnsentReview(run)))
      }
      if stopped_refusal is None &&
        checkpoint.state.status is @publication.Succeeded {
        guard completed_effect_approval_for_retirement(checkpoint) &&
          checkpoint.unknown_effects.is_empty() else {
          return Ok(None)
        }
        return observe_combined_original_commit(
          run,
          namespace_id,
          max_record_bytes,
          operations.reads,
        ).map(committed => {
          if committed {
            Some(RetirePublishedReview(run))
          } else {
            None
          }
        })
      }
      if stopped_refusal is None &&
        checkpoint.state.status is @publication.Failed {
        guard stopped_effect_with_definitive_failure(
          run, checkpoint, stopped_revision,
        ) else {
          return Ok(None)
        }
        let key = @publication.publication_contract_identity(run.definition)
        match
          (operations.reads.read_bounded)(
            @publication_store.CANCELLABLE_SAVE_NAMESPACE,
            key,
            @publication_store.CANCELLABLE_SAVE_MAX_BYTES,
          ) {
          Err(@sqlite.NotFound) => ()
          Ok(_) => return Ok(None)
          Err(issue) => return Err(Physical(issue))
        }
        return observe_combined_original_commit(
          run,
          namespace_id,
          max_record_bytes,
          operations.reads,
        ).map(committed => {
          if committed {
            None
          } else {
            Some(RetireFailedCapture(run))
          }
        })
      }
      if stopped_refusal is None && checkpoint.resume_intent is Some(_) {
        guard stopped_approved_effect_cancellation(
          run,
          checkpoint,
          submitted.restored_state_original,
        ) else {
          return Ok(None)
        }
        return self.journal
          .confirmed_save_cancellation(run, namespace_id, operations.reads)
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
          .map(_ => Some(RetireUnsentReview(run)))
      }
      let retired = if stopped_refusal is Some(expected) {
        stopped_registered_unsent_refusal(
          run, checkpoint, expected, stopped_revision,
        )
      } else {
        guard unsent_terminal_effect_successor(
          run.revision,
          location.waiting_revision,
          stopped_revision,
          checkpoint,
        ) else {
          return Ok(None)
        }
        match
          (
            checkpoint.resolution_cid,
            checkpoint.verified_wire,
            run.cancellation_head,
          ) {
          (Some(cid), Some(wire), None) =>
            @checkpoint.inspect_stored_checkpoint_decision(
              wire,
              native_checkpoint_limits(),
            )
            is Ok(decision) &&
            decision.decision == @checkpoint.Rejected &&
            decision.checkpoint_cid == location.checkpoint_cid &&
            decision.resolution_cid == cid
          (None, None, Some(head)) =>
            head.observed_revision == run.revision &&
            self.journal.confirmed_save_cancellation(
              run,
              namespace_id,
              operations.reads,
            )
            is Ok(_)
          (None, None, None) =>
            @checkpoint.checkpoint_expired_at(
              checkpoint.artifact,
              checkpoint.updated_at,
            ) ==
            Ok(true) &&
            native_expired_effect_review_marker(
              self.database,
              reads,
              checkpoint.artifact,
            )
            is Ok(true)
          _ => false
        }
      }
      if !retired {
        return Ok(None)
      }
      match
        @host.confirm_client_unsent_effect_ledger_witness(
          run.request,
          run.definition,
          checkpoint,
          (table, key) => client_journal_read(self.database, table, key, reads~),
          NativeClientRunJournalIssue::CustodyLost,
        ) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
      observe_combined_original_commit(
        run,
        namespace_id,
        max_record_bytes,
        operations.reads,
      ).map(committed => {
        if committed {
          None
        } else {
          Some(RetireUnsentReview(run))
        }
      })
    },
    reads~,
  )
}

///|
/// Reconcile retirements on the same exact Store and Journal already borrowed
/// for Checkpoint review maintenance. No Store-wide Result recovery is used.
fn NativeLocalHostConnection::retire_terminal_effect_review(
  self : Self,
  capture : NativeLocalJournalCapture,
  store : @publication_store.Store,
  binding : String,
  authority : String,
  namespace_id : String,
  location : @host.ClientCheckpointLocator,
  locator_body : Bytes,
  operations : NativeClientJournalOperationAccess,
  write : @sqlite.NativeStoreWrite,
  stopped_refusal~ : NativeClientSavedRunState? = None,
) -> Result[Unit, NativeClientRunJournalIssue] {
  let (run, retain_review, reclaim_private_payloads) = match
    self.select_terminal_effect_retirement(
      binding,
      namespace_id,
      capture.max_snapshot_bytes.to_int(),
      location,
      locator_body,
      operations,
      stopped_refusal~,
    ) {
    Ok(Some(RetireUnsentReview(run))) => (run, false, true)
    Ok(Some(RetireFailedCapture(run))) => (run, true, false)
    // Private capture generations and published Result generations have
    // different owners. Release the private ones before retiring the proof
    // that identifies them.
    Ok(Some(RetirePublishedReview(run))) => (run, false, true)
    Ok(None) => return Ok(())
    Err(issue) => return Err(issue)
  }
  let artifact = run.checkpoint.unwrap().artifact
  let key = match native_content_evidence_key(self, operations.reads) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  let retire_sources = fn() -> Result[Unit, NativeClientRunJournalIssue] {
    let current = () => capture.check_original_read_lifetime() is Ok(_)
    self.journal
    .retained(run.request, reads=Some(operations.reads), observe_fresh_run=true)
    .bind(selected => {
      guard selected is Some(original) &&
        original.revision == run.revision &&
        original.publication_binding == Some(binding) &&
        original.source_progress == run.source_progress &&
        original.checkpoint is Some(checkpoint) &&
        checkpoint.artifact == artifact else {
        return Err(CustodyLost)
      }
      retire_proven_run_sources(
        capture,
        store,
        Some(write),
        operations.reads,
        original,
        () => Ok(key),
        current,
      )
    })
  }
  if artifact.checkpoint.kind == @checkpoint.ReadAccess {
    guard !retain_review && reclaim_private_payloads else {
      return Err(CustodyLost)
    }
    return self.journal.transaction_with_reads(
      () => {
        store
        .retire_terminal_read_checkpoint_in_journal_write(
          write,
          artifact,
          run.definition,
          capture.crypto,
          key,
          layout => {
            capture.prepare_private_store_layouts_construction(1, _ => {
              Some(layout)
            })
            is Ok(_)
          },
          bytes => {
            capture.prepare_private_store_layouts_construction(
              0,
              _ => None,
              initial_workspace=bytes,
              initial_block=bytes,
            )
            is Ok(_)
          },
        )
        .map_err(issue => PublicationObservation(issue))
        .bind(_ => retire_sources())
      },
      reads=Some(operations.reads),
    )
  }
  let (continuation, retained) = match
    store.observe_restored_effect_checkpoint(
      artifact,
      authority,
      capture.crypto,
      layout => {
        capture
        .prepare_private_store_layouts_construction(1, _ => Some(layout))
        .map(bytes => (key, bytes))
      },
      operations.publication_read,
    ) {
    Ok(Ok(((_, _, continuation), bytes))) => (continuation, bytes)
    Ok(Err(_)) => return Err(CapacityExceeded)
    // A retired pair has no continuation. If an original is missing,
    // preserve any surviving material until its custody can be authenticated.
    Err(Database(@sqlite.NotFound)) => return Ok(())
    Err(issue) => return Err(PublicationObservation(issue))
  }
  guard checkpoint_cursor(continuation) is Some(cursor) &&
    @decode.open_object(cursor) is Ok(fields) &&
    epoch_text(fields, "request_scope_cid") ==
    Some(@host.client_request_scope_cid(run.request)) &&
    epoch_text(fields, "run_definition_wire") ==
    Some(@publication.publication_contract_json(run.definition)) &&
    epoch_text(fields, "review_projection_cid") ==
    Some(artifact.checkpoint.review_projection_cid) &&
    epoch_text(fields, "authoring_context_cid") is Some(authoring) &&
    epoch_text(fields, "captured_run_cid") is Some(cid) &&
    saved_effect_preview_wire_cid(fields) is Ok(preview_wire_cid) else {
    return Err(CustodyLost)
  }
  let mut capture_retained = retained
  let wire = match
    store.observe_effect_capture(
      run.definition,
      cid,
      capture.crypto,
      layout => {
        capture
        .prepare_private_store_layouts_construction(
          1,
          _ => Some(layout),
          additional_retained=retained,
        )
        .map(bytes => {
          capture_retained = bytes
          key
        })
      },
      operations.publication_read,
    ) {
    Ok(Ok(value)) => value
    Ok(Err(_)) => return Err(CapacityExceeded)
    Err(Database(@sqlite.NotFound)) if retain_review => return Ok(())
    Err(issue) => return Err(PublicationObservation(issue))
  }
  // Use the existing capture wire decoder and construction shape.
  let limits = saved_effect_review_wire_limits(
    capture.max_snapshot_bytes.to_int(),
  )
  guard saved_effect_capture_geometry(wire, limits) is Ok(geometry) &&
    @local.installed_effect_contract_response_construction_capacity(
      geometry.input_bytes,
      geometry.node_upper,
      geometry.depth_upper,
    )
    is Some(construction) &&
    native_saved_material_input_raw(geometry.input_utf16_units) is Some(block) &&
    @execution.checked_preparation_add_product(
      capture_retained,
      construction.retained_bytes,
      1L,
    )
    is Some(captured_retained) &&
    capture.prepare_private_store_layouts_construction(
      0,
      _ => None,
      additional_retained=captured_retained,
      initial_workspace=construction.execution_bytes,
      initial_block=block,
    )
    is Ok(_) &&
    @publication.admit_publication_contract(
      "captured_run",
      wire,
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    is Ok(captured) &&
    @publication.publication_contract_identity(captured) == cid &&
    @publication.publication_contract_json(captured) == wire else {
    return Err(CustodyLost)
  }
  if reclaim_private_payloads {
    match
      store.reclaim_terminal_effect_results_in_journal_write(
        write,
        run.definition,
        run.request,
        artifact,
        captured,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(PublicationObservation(issue))
    }
  }
  self.journal.transaction_with_reads(
    () => {
      store
      .retire_terminal_effect_ciphertext_in_journal_write(
        write,
        artifact,
        run.definition,
        captured,
        authoring,
        capture.crypto,
        key,
        layout => {
          capture.prepare_private_store_layouts_construction(
            1,
            _ => Some(layout),
            additional_retained=captured_retained,
          )
          is Ok(_)
        },
        preview_wire_cid,
        bytes => {
          capture.prepare_private_store_layouts_construction(
            0,
            _ => None,
            additional_retained=captured_retained,
            initial_workspace=bytes,
            initial_block=bytes,
          )
          is Ok(_)
        },
        retain_review~,
      )
      .map_err(issue => PublicationObservation(issue))
      .bind(_ => retire_sources())
    },
    reads=Some(operations.reads),
  )
}
