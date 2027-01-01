///|
/// Sample a fresh revision of the exact Run row during an admitted save.
/// Only a changed revision requires reading and verifying the accepted head.
fn NativeLocalStoreOperation::observe_save_cancellation(
  self : Self,
  host : NativeLocalHostConnection,
  request : @host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  binding : String,
  namespace_id : String,
  observed : Ref[Int64?],
) -> Result[Bool, @publication_store.NativePublicationStoreIssue] {
  let receiver = self.receiver
  let capture = receiver.capture
  let unavailable = @publication_store.InvalidConfiguration
  guard self.bridge is Some(bridge) &&
    capture.opening is JournalAcquired(original_host) &&
    physical_equal(host, original_host) &&
    host.database.matches_original_store_operation(bridge) &&
    !receiver.observing_save_cancellation &&
    capture.read_operation.may_reuse() &&
    host.journal.operation_active &&
    !host.journal.transaction_active &&
    receiver.original is Some(original) &&
    original.store_operation is None else {
    return Err(unavailable)
  }
  receiver.observing_save_cancellation = true
  defer {
    receiver.observing_save_cancellation = false
  }
  if host.database.enter_store_operation(Some(bridge)) is Err(issue) {
    return Err(@publication_store.Database(issue))
  }
  let result = capture.with_original_journal_queries((loan, queries) => {
    guard physical_equal(loan, host) &&
      receiver.origin is Some(StoreFromRead | StoreFromBusiness) &&
      original.has_combined_journal_read(host.database, self) &&
      host.observe_database_file_original() is Ok(_) else {
      return Err(CustodyLost)
    }
    let key = @host.client_request_scope_cid(request)
    let target = @host.ReadKey({ namespace_name: "client_runs", key, })
    let read_header = fn() -> Result[
      @host.ClientJournalPhysicalHeader,
      NativeLocalAdoptionIssue,
    ] {
      match queries.physical_header(target) {
        Ok(Some(value)) if value.body_bytes > 0L && value.revision >= 0L =>
          Ok(value)
        Ok(_) => Err(CustodyLost)
        Err(issue) => Err(Physical(issue))
      }
    }
    @host.poll_client_save_cancellation_revision(
      observed,
      () => {
        read_header().map(header => {
          if observed.val is None {
            native_save_header_race_barrier()
          }
          header.revision
        })
      },
      revision => {
        queries.with_original_journal_snapshot(queries.access(), () => {
          let header = match read_header() {
            Ok(header) if header.revision >= revision => header
            Ok(_) => return Err(CustodyLost)
            Err(issue) => return Err(issue)
          }
          if queries.fund_retained_row(target, header, ()) is Err(_) {
            return Err(CustodyLost)
          }
          let row = match queries.physical_exact_body(target, header) {
            Ok(value) => value
            Err(issue) => return Err(Physical(issue))
          }
          guard @host.decode_native_client_run_journal_row_with_checkpoint_companion(
              row.body,
              Some((request, definition)),
              before_construction=queries.access().before_run_decode,
            )
            is Ok((run, _, _, _, None)) &&
            @host.client_request_identity_relation(request, run.request) ==
            @host.SameRequest &&
            @publication.publication_contract_identity(run.definition) ==
            @publication.publication_contract_identity(definition) &&
            run.publication_binding == Some(binding) &&
            run.physical_start_claimed else {
            return Err(CustodyLost)
          }
          guard run.cancellation_head is Some(head) else {
            return Ok((row.revision, false))
          }
          @host.observe_client_accepted_cancellation_head(
            head,
            namespace_id,
            {
              request,
              definition,
              revision: row.revision,
              cancellation_requested: true,
              publication_binding: Some(binding),
            },
            (table, key) => {
              queries
              .physical_read_row(@host.ReadKey({ namespace_name: table, key, }))
              .map_err(issue => NativeLocalAdoptionIssue::Physical(issue))
            },
            CustodyLost,
          ).map(_ => (row.revision, true))
        })
      },
      CustodyLost,
    )
  })
  match bridge.leave_store() {
    Err(issue) => Err(@publication_store.Database(issue))
    Ok(_) =>
      result.map_err(issue => {
        match issue {
          Physical(physical) => @publication_store.Database(physical)
          _ => @publication_store.StateCollision
        }
      })
  }
}

///|
fn NativeClientRunJournal::confirmed_save_cancellation(
  self : Self,
  run : NativeClientRunRecord,
  namespace_id : String,
  reads : NativeClientJournalReadAccess,
) -> Result[Unit, NativeClientRunJournalIssue] {
  self.saved_cancellation_original(run, namespace_id, reads).map(_ => ())
}

///|
fn NativeClientRunJournal::saved_cancellation_original(
  self : Self,
  run : NativeClientRunRecord,
  namespace_id : String,
  reads : NativeClientJournalReadAccess,
) -> Result[
  @host.ClientCancellationJournalEncoding,
  NativeClientRunJournalIssue,
] {
  guard run.cancellation_head is Some(head) else { return Err(CustodyLost) }
  @host.observe_client_accepted_cancellation_head(
    head,
    namespace_id,
    cancellation_run_operation_facts(run),
    (table, key) => {
      match read_client_journal_value(self.database, table, key, Some(reads)) {
        Ok(value) =>
          Ok(Some({ key, revision: value.revision, body: value.body, }))
        Err(@sqlite.NotFound) => Ok(None)
        Err(issue) => Err(NativeClientRunJournalIssue::Physical(issue))
      }
    },
    NativeClientRunJournalIssue::CustodyLost,
  )
}

///|
/// Settle the original Effect-free save after the output producer has stopped.
/// Reclamation retains the writer lock throughout both Journal observations.
/// The terminal revision is written only by the same original Submission.
pub fn NativeLocalJournalCapture::finish_cancelled_local_values_in_original_read(
  self : Self,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  compiled : @host.ClientCompiledRun,
  model~ : NativeClientMockModelWork? = None,
  returned_source_credentials~ : Array[
    @credential_resource.NativeReturnedSourceReadGrant,
  ],
) -> Result[NativeClientSavedRunState, NativeLocalAdoptionIssue] {
  guard @host.check_client_compiled_run_definition(
      compiled,
      publisher.definition,
    )
    is Ok(_) else {
    return Err(CustodyLost)
  }
  let model_settled = @host.client_compiled_run_has_infers(compiled)
  if model_settled {
    guard model is Some(original) &&
      physical_equal(original.capture, self) &&
      physical_equal(original.compiled, compiled) &&
      physical_equal(original.definition, publisher.definition) &&
      @host.client_request_identity_relation(
        original.request,
        publisher.request,
      ) ==
      @host.SameRequest &&
      original.publication_inputs is Some(_) &&
      original.observation_original() is Some(_) else {
      return Err(CustodyLost)
    }
  }
  guard @values.epoch_milliseconds_timestamp(@env.now().reinterpret_as_int64())
    is Some(updated_at) else {
    return Err(Journal(CustodyLost))
  }
  self
  .retain_cancelled_save_in_original_read(
    publisher,
    reference,
    updated_at,
    @host.client_compiled_run_result_names(compiled),
    (_, run, _) => {
      if run.checkpoint is None && run.effect_material_originals is None {
        Ok(false)
      } else {
        Err(CustodyLost)
      }
    },
    model_settled~,
    returned_source_credentials~,
  )
  .map(result => result.state())
}

///|
priv enum CancelledEffectSaveRecovery {
  PendingEffectOnly
  PendingOrEnteredEffect
}

///|
fn retained_cancelled_save_terminal(
  submitted : NativeClientSubmittedIntentRecord,
  run : NativeClientRunRecord,
) -> NativeClientSavedRunState? {
  guard submitted.restored_state_original is Some(saved) &&
    saved.original.is_unpublished_terminal() else {
    return None
  }
  Some({
    original: Some(saved.original),
    checkpoint_terminal: false,
    state_wire: saved.original.state_wire(),
    owner_observation: saved.owner_observation(),
    control_revision: run.revision,
    cancellation_requested: run.cancellation_requested(),
  })
}

///|
priv enum CancelledSaveResult {
  ExistingStop(NativeClientSavedRunState)
  CommittedStop(NativeClientSavedRunState)
}

///|
fn CancelledSaveResult::state(self : Self) -> NativeClientSavedRunState {
  match self {
    ExistingStop(state) | CommittedStop(state) => state
  }
}

///|
fn NativeLocalJournalCapture::retain_cancelled_save_in_original_read(
  self : Self,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  updated_at : String,
  declared_results : Array[String],
  observe_effects : (
    NativeClientRunJournal,
    NativeClientRunRecord,
    NativeClientJournalReadAccess,
  ) -> Result[Bool, NativeClientRunJournalIssue],
  require_allocated~ : Bool = false,
  model_settled~ : Bool = false,
  effect_recovery~ : CancelledEffectSaveRecovery? = None,
  returned_source_credentials~ : Array[
    @credential_resource.NativeReturnedSourceReadGrant,
  ],
) -> Result[CancelledSaveResult, NativeLocalAdoptionIssue] {
  guard self.opening is JournalAcquired(host) &&
    physical_equal(publisher.authority.host, host) &&
    publisher.authority.capture is Some(capture) &&
    physical_equal(capture, self) &&
    publisher.store.uses_combined_publication() &&
    self.admit_run_read_in_original_read(
      publisher.authority.principal,
      publisher.authority.connection,
    )
    is Ok(read) &&
    read.scope == publisher.authority.scope &&
    publisher.current() else {
    return Err(CustodyLost)
  }
  let journal = host.journal
  let request = publisher.request
  let namespace_id = publisher.namespace_id
  let definition = @publication.publication_contract_identity(
    publisher.definition,
  )
  let (revision, unresolved_effects, before_claim, terminal) = match
    self.with_original_journal_queries((actual, queries) => {
      guard physical_equal(actual, host) else { return Err(CustodyLost) }
      let operations = queries.operation_access()
      let reads = operations.reads
      journal
      .transaction_with_reads(
        () => {
          journal.invalidate_operation_run()
          journal
          .saved_run_state_locked(reference, request, reads=Some(reads))
          .bind(pair => {
            let (submitted, run) = pair
            guard run.publication_binding == Some(publisher.store_binding) &&
              run.physical_start_claimed else {
              return Err(CustodyLost)
            }
            journal
            .confirmed_save_cancellation(run, namespace_id, reads)
            .bind(_ => observe_effects(journal, run, reads))
            .bind(unresolved => {
              if effect_recovery is Some(_) &&
                cancelled_effect_before_original_resume_claim(run) {
                if retained_cancelled_save_terminal(submitted, run)
                  is Some(terminal) {
                  return Ok((run.revision, unresolved, true, Some(terminal)))
                }
                return journal
                  .confirm_cancelled_effect_before_save(
                    run,
                    submitted.restored_state_original.bind(saved => {
                      run.checkpoint.bind(checkpoint => {
                        saved.checkpoint_producer_stopped_revision(checkpoint)
                      })
                    }),
                    namespace_id,
                    self.max_snapshot_bytes.to_int(),
                    reads,
                  )
                  .map(_ => (run.revision, false, true, None))
              }
              if effect_recovery is Some(PendingEffectOnly) {
                return Err(Checkpoint(NeedsOriginalContinuation))
              }
              Ok((run.revision, unresolved, false, None))
            })
          })
        },
        reads=Some(reads),
      )
      .map_err(issue => Journal(issue))
    }) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if terminal is Some(saved) {
    return Ok(ExistingStop(saved))
  }
  if !before_claim {
    // The same original Store owns its writer lock. A live writer or a lost
    // cleanup acknowledgement keeps the Run at its last confirmed observation.
    match
      publisher.store.reclaim_cancelled_save(
        namespace_id,
        publisher.authority.scope,
        @host.client_request_caller_id(request),
        definition,
        { wire_bytes: 65536, nodes: 8192, depth: 64, },
      ) {
      Ok(0) if require_allocated =>
        if confirmed_cancelled_save_without_allocation(unresolved_effects, () => {
            publisher.store.confirm_cancelled_save_before_allocation(
              definition,
              publisher.store_binding,
            )
          })
          is Err(issue) {
          return Err(issue)
        }
      Ok(_) => ()
      Err(issue) => return Err(Journal(PublicationObservation(issue)))
    }
  }

  self.with_original_journal_loan((actual, queries, write) => {
    guard physical_equal(actual, host) else { return Err(CustodyLost) }
    let operations = queries
      .operation_access()
      .with_terminal_source_owner(self, publisher, write)
    let reads = operations.reads
    journal
    .transaction_with_reads(
      () => {
        journal.invalidate_operation_run()
        journal.invalidate_operation_submission()
        let (original, run) = match
          journal.saved_run_state_locked(reference, request, reads=Some(reads)) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        if retained_cancelled_save_terminal(original, run) is Some(saved) {
          return Ok(ExistingStop(saved))
        }
        let facts : @host.ClientRunCancellationFacts = {
          cancellation_requested: run.cancellation_requested(),
          model_fence_required: model_settled,
          model_fenced: model_settled,
          unresolved_model_calls: false,
          unresolved_effects,
          reconciliation_required: unresolved_effects,
          publication_committed: false,
          physical_stop_confirmed: true,
          cleanup_confirmed: true,
          revision_unchanged: run.revision == revision,
        }
        guard @host.prepare_client_save_cancellation_observation(
            facts,
            run.definition,
            updated_at,
            declared_results,
          )
          is Ok(Some(wire)) else {
          return Err(CustodyLost)
        }
        journal
        .retain_run_state_locked(
          original,
          run,
          wire,
          None,
          () => publisher.current_in_mode(true, reads=Some(reads)),
          operations~,
          control=if unresolved_effects { None } else { run.work_control(true) },
          // Approval superseded the producer stop with unknown current
          // control. Publish the terminal stop at a fresh Run revision.
          supersede_producer_stop=before_claim,
          returned_source_credentials~,
        )
        .map(saved => {
          // Only the observer that advances the revision can report a new stop.
          if saved.control_revision > run.revision {
            CommittedStop(saved)
          } else {
            ExistingStop(saved)
          }
        })
      },
      reads=Some(reads),
    )
    .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
  })
}

///|
fn confirmed_cancelled_save_without_allocation(
  unresolved_effects : Bool,
  confirm_entry : () -> Result[
    Bool,
    @publication_store.NativePublicationStoreIssue,
  ],
) -> Result[Unit, NativeLocalAdoptionIssue] {
  if !unresolved_effects && confirm_entry() is Ok(true) {
    Ok(())
  } else {
    Err(Journal(PublicationObservation(@publication_store.RecoveryRequired)))
  }
}

///|
// Retire only this Run's bounded internal evidence in its terminal Write.
fn NativeClientRunJournal::retire_cancellable_save_entry_locked(
  self : Self,
  definition : @publication.PublicationContract,
  operations : NativeClientJournalOperationAccess,
) -> Result[Unit, NativeClientRunJournalIssue] {
  guard self.transaction_active else { return Err(CustodyLost) }
  let table = @publication_store.CANCELLABLE_SAVE_NAMESPACE
  let key = @publication.publication_contract_identity(definition)
  let bound = @publication_store.CANCELLABLE_SAVE_MAX_BYTES
  match (operations.reads.read_bounded)(table, key, bound) {
    Ok(row) if row.revision == 0L || row.revision == 1L =>
      remove_exact_client_journal_value(
        self.database,
        table,
        key,
        row.revision,
        row.body,
        operations,
      ).map_err(issue => Physical(issue))
    Ok(_) => Err(CustodyLost)
    Err(@sqlite.NotFound) => Ok(())
    Err(issue) => Err(Physical(issue))
  }
}

///|
fn NativeClientSubmittedIntentRecord::with_saved_work_recovery(
  self : Self,
  run : NativeClientRunRecord?,
) -> Self {
  let needs_cancelled_save_recovery = run is Some(original) &&
    self.cancelled_save_definition(original) is Some(_)
  let unstarted_run_replay = run is Some(original) &&
    self.can_replay_unstarted_run(original)
  if needs_cancelled_save_recovery == self.needs_cancelled_save_recovery &&
    unstarted_run_replay == self.unstarted_run_replay {
    return self
  }
  { ..self, needs_cancelled_save_recovery, unstarted_run_replay, }
}

///|
fn NativeClientSubmittedIntentRecord::can_replay_unstarted_run(
  self : Self,
  run : NativeClientRunRecord,
) -> Bool {
  !run.physical_start_claimed &&
  !run.cancellation_requested() &&
  run.checkpoint is None &&
  run.debug_park is None &&
  // Binding the publisher may commit before entry. Re-entry checks the
  // saved binding against the original Store before reserving dispatch.
  (
    @host.client_submitted_intent_execution_profile(self.intent) != Debug ||
    !run.dispatch_reserved
  ) &&
  run.effect_material_originals is None &&
  self.run_state_original is None &&
  self.run_state_observation == Some((0L, None))
}

///|
fn NativeClientSubmittedIntentRecord::cancelled_save_definition(
  self : Self,
  run : NativeClientRunRecord,
) -> @publication.PublicationContract? {
  if !run.physical_start_claimed ||
    !run.cancellation_requested() ||
    run.checkpoint is Some(_) ||
    run.effect_material_originals is Some(_) ||
    (
      self.restored_state_original is Some(state) &&
      state.original.is_unpublished_terminal()
    ) {
    None
  } else {
    Some(run.definition)
  }
}

///|
/// Select the exact previous submission that still needs save recovery.
/// The ordinary write owner may open its existing Store only after this read.
fn NativeLocalJournalCapture::select_cancelled_save_recovery_in_original_read(
  self : Self,
  authority : NativeLocalPolicyAuthority,
  reference : NativeClientSubmissionReference,
  request : @host.ClientRequestIdentity,
) -> Result[@publication.PublicationContract?, NativeLocalAdoptionIssue] {
  guard authority.belongs_to_original_run_read(self) &&
    authority.scope == @host.client_request_authority_scope_cid(request) else {
    return Err(CustodyLost)
  }
  self.with_original_journal_queries((host, queries) => {
    let reads = queries.access()
    let journal = host.journal
    journal
    .transaction_with_reads(
      () => {
        journal.invalidate_operation_run()
        journal.invalidate_operation_submission()
        journal
        .saved_run_state_locked(reference, request, reads=Some(reads))
        .map(pair => pair.0.cancelled_save_definition(pair.1))
      },
      reads=Some(reads),
    )
    .map_err(issue => Journal(issue))
  })
}

///|
/// Both installed entrypoints reconcile only a cancelled, previously admitted
/// Save. The original Store may be opened after RunRead selects that Save.
fn[Failure] NativeLocalJournalCapture::recover_cancelled_local_submission(
  self : Self,
  authority : NativeLocalPolicyAuthority,
  reference : NativeClientSubmissionReference,
  admission : NativeClientSubmittedRunAdmission,
  preparation : NativeClientSubmittedPreparation,
  clock : () -> String,
  bind : (@host.ClientRequestIdentity, @publication.PublicationContract) -> Result[
    NativeLocalPublisherBinding,
    Failure,
  ],
  read_error : (NativeLocalAdoptionIssue) -> Failure,
  save_error : (NativeLocalAdoptionIssue) -> Failure,
) -> Result[NativeClientSavedRunState?, Failure] {
  guard native_client_submitted_preparation(preparation)
    is Computation(prepared) &&
    @host.prepared_client_composed_infer_count(prepared) == Some(0) else {
    return Ok(None)
  }
  let request = admission.request
  let recovery = match
    self.select_cancelled_save_recovery_in_original_read(
      authority, reference, request,
    ) {
    Ok(Some(value)) => value
    Ok(None) => return Ok(None)
    Err(issue) => return Err(read_error(issue))
  }
  bind(request, recovery).bind(publisher => {
    self
    .retain_recovered_cancelled_save_in_original_read(
      publisher,
      reference,
      prepared,
      clock(),
    )
    .map(value => Some(value))
    .map_err(save_error)
  })
}

///|
/// A reopened save uses only declarations matching the original Request.
/// Its retained generation supplies durable evidence of the save boundary.
fn NativeLocalJournalCapture::retain_recovered_cancelled_save_in_original_read(
  self : Self,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  prepared : @host.PreparedClientProgram,
  updated_at : String,
) -> Result[NativeClientSavedRunState, NativeLocalAdoptionIssue] {
  let identity = @host.prepared_client_identity(prepared)
  guard identity.program_definition_cid ==
    @host.client_request_program_cid(publisher.request) &&
    identity.parameter_values_cid ==
    @host.client_request_parameters_cid(publisher.request) else {
    return Err(CustodyLost)
  }
  let graph = @strategy.graph_result_count(
    @host.prepared_client_graph(prepared),
  )
  let names : Array[String] = []
  for index in 0..<graph {
    guard @strategy.graph_result_name(
        @host.prepared_client_graph(prepared),
        index,
      )
      is Some(name) else {
      return Err(CustodyLost)
    }
    names.push(name)
  }
  self
  .retain_cancelled_save_in_original_read(
    publisher,
    reference,
    updated_at,
    names,
    (_, run, _) => {
      if run.checkpoint is None && run.effect_material_originals is None {
        Ok(false)
      } else {
        Err(CustodyLost)
      }
    },
    require_allocated=true,
    returned_source_credentials=[],
  )
  .map(result => result.state())
}

///|
/// Observe an accepted Run without a saved outcome in the same Journal
/// snapshot. Acceptance, dispatch reservation and physical start commit separately.
fn NativeClientRunJournal::observe_unpublished_accepted_run(
  self : Self,
  submission : NativeClientSubmittedIntentRecord,
  run : NativeClientRunRecord,
  reads : NativeClientJournalReadAccess,
  reconcile_unobserved_start~ : Bool = false,
) -> Result[NativeClientSavedRunState?, NativeClientRunJournalIssue] {
  // The first accepted Write retains its policy before Store binding.
  let accepted_before_reservation = !run.dispatch_reserved &&
    run.local_run_policy_originals is Some(_)
  let reserved = run.dispatch_reserved && run.publication_binding is Some(_)
  guard submission.run_state_original is None &&
    submission.run_state_observation == Some((0L, None)) &&
    (accepted_before_reservation || reserved) else {
    return Ok(None)
  }
  guard @publication.run_definition_namespace(run.definition)
    is Some(namespace_id) &&
    @publication.run_definition_run_id(run.definition) is Ok(run_id) &&
    @publication.run_definition_lifetime(run.definition)
    is Some((admitted_at, _)) else {
    return Err(CustodyLost)
  }
  if run.cancellation_requested() &&
    self.confirmed_save_cancellation(run, namespace_id, reads) is Err(issue) {
    return Err(issue)
  }
  observe_combined_original_commit(run, namespace_id, 65536, reads).bind(committed => {
    if committed {
      return Ok(None)
    }
    let cancelled_before_start = run.cancellation_requested() &&
      !run.physical_start_claimed
    let control = run
      .work_control(false)
      .map(facts => {
        ..facts,
        physically_unstarted: !run.physical_start_claimed,
      })
    guard @publication.issue_effect_free_unpublished_run_state_wire(
        run_id,
        admitted_at,
        [],
        run.dispatch_reserved,
        false,
        65536,
        8192,
        64,
        cancelled_before_start~,
        // An explicit recovery Read can observe the original claim without
        // holding live Work. Neither that claim nor the missing outcome
        // confirms physical stop or permits another dispatch.
        execution_unknown=reconcile_unobserved_start &&
          run.physical_start_claimed,
      )
      is Ok(wire) &&
      @publication.prepare_run_state_observation(
        wire,
        run_id,
        0L,
        65536,
        8192,
        64,
        control~,
      )
      is Ok(projection) &&
      projection.wire(0L) is Ok(state_wire) else {
      return Err(CustodyLost)
    }
    Ok(
      Some({
        original: None,
        checkpoint_terminal: false,
        state_wire,
        owner_observation: Some(projection.owner_observation(0L)),
        control_revision: run.revision,
        cancellation_requested: run.cancellation_requested(),
      }),
    )
  })
}

///|
/// The initial approval commit leaves a generation-zero resume intent and
/// the base ledger. A resumed, settled, or partially dispatched Effect uses
/// its existing recovery owner.
fn cancelled_effect_before_original_resume_claim(
  run : NativeClientRunRecord,
) -> Bool {
  run.cancellation_requested() &&
  run.checkpoint is Some(checkpoint) &&
  checkpoint.artifact.checkpoint.kind == @checkpoint.EffectSet &&
  checkpoint.state.status == @publication.Resuming &&
  checkpoint.resolution_cid is Some(_) &&
  checkpoint.verified_wire is Some(_) &&
  checkpoint.resume_intent_id is Some(_) &&
  checkpoint.resume_intent ==
  Some({
    state: @checkpoint.ResumePending,
    generation: 0L,
    claimant: "",
    lease_expires_ms: 0L,
  }) &&
  !checkpoint.settlement_only &&
  checkpoint.unknown_effects.is_empty() &&
  checkpoint.effect_ledger.is_empty()
}

///|
/// Prove the exact stopped producer, approval, and accepted cancellation
/// before any resume claim. There is no Save owner to clean up at this point.
fn NativeClientRunJournal::confirm_cancelled_effect_before_save(
  self : Self,
  run : NativeClientRunRecord,
  stopped_revision : Int64?,
  namespace_id : String,
  max_record_bytes : Int32,
  reads : NativeClientJournalReadAccess,
) -> Result[Unit, NativeClientRunJournalIssue] {
  guard self.transaction_active &&
    cancelled_effect_before_original_resume_claim(run) &&
    run.checkpoint is Some(checkpoint) &&
    run.cancellation_head is Some(head) &&
    head.observed_revision == run.revision &&
    stopped_revision is Some(waiting_revision) &&
    waiting_revision == run.revision - 2L else {
    return Err(Checkpoint(NeedsOriginalContinuation))
  }
  let artifact = checkpoint.artifact
  let scope = @host.client_request_authority_scope_cid(run.request)
  let index = @host.client_checkpoint_locator_key(
    scope,
    artifact.checkpoint.checkpoint_id,
  )
  let locator = match
    (reads.read_bounded)(
      "client_checkpoint_id_index",
      index,
      @host.CLIENT_CHECKPOINT_LOCATOR_BYTES.to_int64(),
    ) {
    Ok(value) => value
    Err(issue) => return Err(Physical(issue))
  }
  guard locator.revision == 0L &&
    @host.client_checkpoint_locator_body(
      run.request,
      artifact,
      waiting_revision,
    ) ==
    Ok(locator.body) else {
    return Err(CustodyLost)
  }
  confirm_unsent_effect_without_save(
    self.database,
    run,
    checkpoint,
    namespace_id,
    max_record_bytes,
    reads,
  )
}

///|
/// The independent Effect Ledger and the combined publication rows must
/// still be at the unsent boundary in the same cancellation Write.
fn confirm_unsent_effect_without_save(
  database : @sqlite.Database,
  run : NativeClientRunRecord,
  checkpoint : NativeClientCheckpointRecord,
  namespace_id : String,
  max_record_bytes : Int32,
  reads : NativeClientJournalReadAccess,
) -> Result[Unit, NativeClientRunJournalIssue] {
  @host.confirm_client_unsent_effect_ledger_witness(
    run.request,
    run.definition,
    checkpoint,
    (table, key) => client_journal_read(database, table, key, reads=Some(reads)),
    NativeClientRunJournalIssue::CustodyLost,
  ).bind(_ => {
    let key = @publication.publication_contract_identity(run.definition)
    match
      (reads.read_bounded)(
        @publication_store.CANCELLABLE_SAVE_NAMESPACE,
        key,
        @publication_store.CANCELLABLE_SAVE_MAX_BYTES,
      ) {
      Err(@sqlite.NotFound) => ()
      Ok(_) => return Err(CustodyLost)
      Err(issue) => return Err(Physical(issue))
    }
    observe_combined_original_commit(run, namespace_id, max_record_bytes, reads).bind(committed => {
        if committed {
          Err(CustodyLost)
        } else {
          Ok(())
        }
      },
    )
  })
}

///|
/// Only the original cancellation or an expired entered read can be
/// settled here. Neither observation permits a new physical execution.
priv enum NativeUnpublishedEffectStop {
  CancelledEffectSave
  ExpiredReadStop(NativeResumedTargetReadStart)
}

///|
/// Select the original stop before borrowing its publisher.
pub fn[Failure] NativeLocalJournalCapture::recover_unpublished_effect_stop_in_original_read(
  self : Self,
  principal : String,
  connection : String,
  scope : String,
  definition_cid : String,
  namespace_id : String,
  recovery : NativeLocalCancelledSaveRecovery[Failure],
  pending_only~ : Bool = false,
) -> Result[NativeClientSavedRunState?, Failure] {
  guard self.admit_run_read_in_original_read(principal, connection)
    is Ok(authority) &&
    authority.run_read_scope() == scope else {
    return Ok(None)
  }
  let at = (recovery.clock)()
  self
  .select_unpublished_effect_stop_in_original_read(
    authority,
    definition_cid,
    namespace_id,
    at,
    pending_only~,
  )
  .map_err(recovery.read_error)
  .bind(selected => {
    guard selected is Some((original, names, stop)) else { return Ok(None) }
    (recovery.bind_publisher)(original.request, original.definition).bind(publisher => {
      let retained = match stop {
        CancelledEffectSave =>
          self.retain_recovered_cancelled_effect_save_in_original_read(
            publisher,
            original,
            names,
            (recovery.clock)(),
            pending_only~,
          )
        ExpiredReadStop(start) =>
          self
          .retain_original_work_failure_in_original_read(
            ResumedTargetReadValuesStart(start),
            publisher,
            original.reference,
            names,
            at,
            outcome=ExternalOutcomeUnconfirmed,
            returned_models=None,
            returned_source_credentials=[],
          )
          .bind(require_retained_work_failure)
      }
      retained.map(saved => Some(saved)).map_err(recovery.save_error)
    })
  })
}

///|
/// Physical continuations and reply projection for the already selected Run.
pub(all) struct NativeLocalRunReconciliationPorts[Reply] {
  stopped : (NativeClientSavedRunState) -> Reply
  model : (NativeLocalCheckpointSelection) -> Reply
  read_access : (NativeLocalCheckpointSelection) -> Reply
  effect : (NativeLocalCheckpointSelection) -> Reply
  observe : () -> Reply
}

///|
priv enum NativeLocalRunReconciliationFailure[Failure] {
  ReconciliationRead(NativeLocalAdoptionIssue)
  ReconciliationPhysical(Failure)
}

///|
/// Settle a retained stop before choosing any continuation. A missing or
/// foreign Checkpoint can only reach the independently authorized Run Read.
pub fn[Failure, Reply] NativeLocalJournalCapture::reconcile_original_run_in_original_read(
  self : Self,
  subjects : (String, String),
  namespace_id : String,
  scope : String,
  definition_cid : String,
  now : Double,
  recovery : NativeLocalCancelledSaveRecovery[Failure],
  ports : NativeLocalRunReconciliationPorts[Reply],
) -> Result[Reply, Failure] {
  let (principal, connection) = subjects
  let stopped = self.recover_unpublished_effect_stop_in_original_read(
    principal,
    connection,
    scope,
    definition_cid,
    namespace_id,
    {
      clock: recovery.clock,
      bind_publisher: (request, definition) => {
        (recovery.bind_publisher)(request, definition).map_err(issue => {
          ReconciliationPhysical(issue)
        })
      },
      read_error: issue => ReconciliationRead(issue),
      save_error: issue => ReconciliationPhysical((recovery.save_error)(issue)),
    },
  )
  if stopped is Ok(Some(state)) {
    return Ok((ports.stopped)(state))
  }
  let selected = stopped.bind(_ => {
    self
    .lookup_resuming_checkpoint_for_run_in_original_read(
      principal, connection, scope, definition_cid, now,
    )
    .map_err(issue => ReconciliationRead(issue))
  })
  match selected {
    Ok(Some(checkpoint)) =>
      match checkpoint.kind {
        @checkpoint.ModelInvocation => Ok((ports.model)(checkpoint))
        @checkpoint.ReadAccess => Ok((ports.read_access)(checkpoint))
        @checkpoint.EffectSet => Ok((ports.effect)(checkpoint))
        _ => Err((recovery.read_error)(Journal(ForeignRun)))
      }
    Ok(None) | Err(ReconciliationRead(Journal(ForeignRun))) =>
      Ok((ports.observe)())
    Err(ReconciliationRead(issue)) => Err((recovery.read_error)(issue))
    Err(ReconciliationPhysical(issue)) => Err(issue)
  }
}

///|
/// A configured HTTPS reader can have RunRead without resolution authority.
/// It still has to admit the exact Run in the separate observation Read.
pub fn[Reply] NativeLocalCheckpointAnswerOrigin::observe_reconciliation_after_policy_refusal(
  self : Self,
  issue : NativeLocalAdoptionIssue,
  ports : NativeLocalRunReconciliationPorts[Reply],
) -> Result[Reply, NativeLocalAdoptionIssue] {
  match (self, issue) {
    (ConfiguredHttpsCheckpointAnswer(_, _, _), Journal(AuthorizationDenied)) =>
      Ok((ports.observe)())
    _ => Err(issue)
  }
}

///|
/// Read the Effect's Run and original Submission before opening the Store.
/// This recovery entrance never constructs approval or dispatch custody.
fn NativeLocalJournalCapture::select_unpublished_effect_stop_in_original_read(
  self : Self,
  authority : NativeLocalPolicyAuthority,
  definition_cid : String,
  namespace_id : String,
  at : String,
  pending_only~ : Bool = false,
) -> Result[
  (NativeClientOriginalRunSelection, Array[String], NativeUnpublishedEffectStop)?,
  NativeLocalAdoptionIssue,
] {
  guard authority.belongs_to_original_run_read(self) else {
    return Err(CustodyLost)
  }
  self.with_original_journal_queries((host, queries) => {
    let reads = queries.access()
    let journal = host.journal
    journal
    .transaction_with_reads(
      () => {
        let key = match
          client_journal_run_definition_key(
            host.database,
            definition_cid,
            Some(reads),
          ) {
          Ok(Some(value)) => value
          Ok(None) => return Ok(None)
          Err(issue) => return Err(Physical(issue))
        }
        let body = match
          read_client_journal_value(
            host.database,
            "client_runs",
            key,
            Some(reads),
          ) {
          Ok(value) => value
          Err(issue) => return Err(Physical(issue))
        }
        let run = match
          journal.admit_retained_record(key, body, reads=Some(reads)) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        guard @host.client_request_scope_cid(run.request) == key &&
          @host.client_request_authority_scope_cid(run.request) ==
          authority.scope &&
          @publication.publication_contract_identity(run.definition) ==
          definition_cid &&
          @publication.run_definition_namespace(run.definition) ==
          Some(namespace_id) &&
          @publication.run_definition_run_id(run.definition) is Ok(run_id) else {
          return Err(ForeignRun)
        }
        guard run.checkpoint is Some(checkpoint) &&
          @host.client_effect_run_checkpoint(checkpoint.artifact) &&
          checkpoint.state.status == @publication.Resuming else {
          return Ok(None)
        }
        let stop : NativeUnpublishedEffectStop = if run.cancellation_requested() {
          if pending_only && !cancelled_effect_before_original_resume_claim(run) {
            return Ok(None)
          }
          match journal.confirmed_save_cancellation(run, namespace_id, reads) {
            Ok(_) => CancelledEffectSave
            Err(issue) => return Err(issue)
          }
        } else {
          let cid = checkpoint.artifact.checkpoint_cid
          guard run.expired_entered_target(cid, at) is Some(intent) else {
            return Ok(None)
          }
          ExpiredReadStop({
            journal,
            request: run.request,
            definition_cid,
            revision: run.revision,
            owner: ExpiredTargetRead(cid, intent),
          })
        }
        match
          journal.select_saved_state_run_id_locked(
            host.epoch,
            authority.scope,
            run_id,
            reads=Some(reads),
          ) {
          Ok(Some((reference, request, definition))) if @host.client_request_identity_relation(
              request,
              run.request,
            ) ==
            @host.SameRequest &&
            @publication.publication_contract_identity(definition) ==
            definition_cid =>
            Ok(
              Some(
                (
                  {
                    reference,
                    request,
                    definition,
                    scope: authority.scope,
                    selected_rows: None,
                  },
                  checkpoint.declared_results,
                  stop,
                ),
              ),
            )
          Ok(_) => Err(CustodyLost)
          Err(issue) => Err(issue)
        }
      },
      reads=Some(reads),
    )
    .map_err(issue => Journal(issue))
  })
}

///|
/// Reuse the accepted fence and retained Effect custody from the original
/// Journal. Resuming the output cannot acquire a signed or dispatch claim.
fn NativeLocalJournalCapture::retain_recovered_cancelled_effect_save_in_original_read(
  self : Self,
  publisher : NativeLocalPublisherBinding,
  original : NativeClientOriginalRunSelection,
  declared_results : Array[String],
  updated_at : String,
  pending_only~ : Bool = false,
) -> Result[NativeClientSavedRunState, NativeLocalAdoptionIssue] {
  guard @host.client_request_identity_relation(
      original.request,
      publisher.request,
    ) ==
    @host.SameRequest &&
    @publication.publication_contract_identity(original.definition) ==
    @publication.publication_contract_identity(publisher.definition) else {
    return Err(CustodyLost)
  }
  self
  .retain_cancelled_save_in_original_read(
    publisher,
    original.reference,
    updated_at,
    declared_results,
    (journal, run, reads) => {
      guard run.checkpoint is Some(checkpoint) &&
        checkpoint.declared_results == declared_results else {
        return Err(CustodyLost)
      }
      confirm_effect_ledger_custody(journal.database, run, reads=Some(reads)).map(_ => {
          save_cancellation_has_unresolved_effects(checkpoint)
        },
      )
    },
    require_allocated=true,
    effect_recovery=Some(
      if pending_only {
        PendingEffectOnly
      } else {
        PendingOrEnteredEffect
      },
    ),
    returned_source_credentials=[],
  )
  .map(result => result.state())
}

///|
fn save_cancellation_has_unresolved_effects(
  checkpoint : NativeClientCheckpointRecord,
) -> Bool {
  !checkpoint.unknown_effects.is_empty() ||
  checkpoint.effect_ledger
  .iter()
  .any(entry => {
    let state = @effect.effect_ledger_entry_state_code(entry)
    (state == 1 || state == 5) &&
    effect_ledger_head(checkpoint.effect_ledger, entry.logical_item_locator_cid).map(current => {
        current.cid
      },
    ) ==
    Some(entry.cid)
  })
}
