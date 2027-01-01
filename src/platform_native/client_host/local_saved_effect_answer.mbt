///|
/// Own the original request, File Work and publication until their
/// respective Read and Store lenders acknowledge return.
struct NativeLocalSavedEffectAnswer {
  scope : @arena.InstalledLocalRequestScope[Unit]
  file : NativeLocalFileRun
  mut review : NativeLocalSavedEffectReview?
  mut application : NativeLocalSavedEffectFileWork?
  mut registered_store_cleanup : NativeLocalHttpSourceCleanup?
  mut recovered_publication : NativeFileEffectPublication?
  mut continuation : NativeLocalEffectResumeOriginal?
  mut _retained_publisher : NativeLocalPublisherBinding?
  mut _retained_publication_service : @native_publication.NativeRunPublicationService?
  mut registered_terminal : RegisteredEffectTerminalObservation?
  mut registered_unsent_stop : NativeRegisteredUnsentEffectStop?
  mut terminal_source : (
    NativeTerminalSourceOwner,
    NativeLocalCheckpointSelection,
    NativeLocalCheckpointAnswerOrigin,
    String,
  )?
  mut returned_effect_stop : NativeClientSavedRunState?
  mut terminal_review : (NativeLocalCheckpointSelection, String)?
  mut cleanup_observation : (() -> Unit)?
  mut failed : Bool
}

///|
priv enum NativeRegisteredUnsentEffectStopReason {
  CancelledRegisteredEffect
  EffectApplicationCapacityRefused
}

///|
priv struct NativeRegisteredUnsentEffectStop {
  claim : NativeClientEffectResumeClaim
  binding : String
  reason : NativeRegisteredUnsentEffectStopReason
}

///|
pub(all) struct NativeLocalSavedEffectOriginal {
  subjects : (String, String)
  run_file : String
  installation : @local.ClientLocalRunInstallationData
  policy : NativeLocalRunPolicyBinding?
  physical_domain_bytes : Int64?
  file_writes : (
    Array[LocalProjectMockWriteInstallation],
    ((String) -> String?)?,
  )?
  observe_publication : (NativeLocalObservedRunState) -> Unit
}

///|
fn adopted_saved_effect_original(
  policy : NativeLocalRunPolicyBinding,
  installation : @local.ClientLocalRunInstallationData,
) -> NativeLocalSavedEffectOriginal {
  {
    subjects: policy.subjects(),
    run_file: policy.run_installation_name(),
    installation,
    policy: Some(policy),
    physical_domain_bytes: None,
    file_writes: None,
    observe_publication: _ => (),
  }
}

///|
pub(all) enum NativeLocalSavedEffectAnswerIssue {
  SavedEffectAnswerAdoption(NativeLocalAdoptionIssue)
  SavedEffectAnswerRequestScope(@arena.InstalledLocalRequestScopeIssue)
  SavedEffectAnswerStoreOperation(NativeLocalStoreOperationIssue)
  SavedEffectAnswerSigning(NativeLocalSavedEffectResolutionIssue)
  SavedEffectAnswerEntry(NativeLocalSavedEffectEntryIssue)
  SavedEffectAnswerResume(NativeLocalInitialHostAttestationIssue)
  SavedEffectAnswerApplication(NativeLocalSavedEffectApplicationIssue)
  SavedEffectAnswerPublication(NativeLocalSavedEffectPublicationIssue)
  SavedEffectAnswerOutput(@native_publication.NativePublicationOutputIssue)
  SavedEffectAnswerCompletion(NativeFileEffectEvidenceIssue)
}

///|
pub fn NativeLocalSavedEffectAnswer::new(
  scope : @arena.InstalledLocalRequestScope[Unit],
) -> Self {
  {
    scope,
    file: NativeLocalFileRun::new(),
    review: None,
    application: None,
    registered_store_cleanup: None,
    recovered_publication: None,
    continuation: None,
    _retained_publisher: None,
    _retained_publication_service: None,
    registered_terminal: None,
    registered_unsent_stop: None,
    terminal_source: None,
    returned_effect_stop: None,
    terminal_review: None,
    cleanup_observation: None,
    failed: false,
  }
}

///|
priv suberror NativeLocalSavedEffectAnswerStop {
  NativeLocalSavedEffectAnswerStop(NativeLocalSavedEffectAnswerIssue)
}

///|
fn[T] require_saved_effect_answer(
  result : Result[T, NativeLocalSavedEffectAnswerIssue],
) -> T raise NativeLocalSavedEffectAnswerStop {
  match result {
    Ok(value) => value
    Err(issue) => raise NativeLocalSavedEffectAnswerStop(issue)
  }
}

///|
fn[T] NativeLocalSavedEffectAnswer::in_business(
  self : Self,
  journal : NativeLocalJournalCapture,
  perform : () -> T raise,
) -> T raise {
  let scope_issue = issue => {
    match issue {
      SuspendPreparation(cause) | ResumePreparation(cause) =>
        SavedEffectAnswerAdoption(cause)
      EnterPreparation(cause) | LeavePreparation(cause) =>
        SavedEffectAnswerRequestScope(cause)
    }
  }
  let (result, returned) = require_saved_effect_answer(
    with_original_request_execution(
      suspend=() => journal.suspend_original_read_for_preparation(),
      resume_read=() => journal.resume_original_read_after_preparation(),
      () => self.scope.enter(),
      () => Ok(perform()) catch { issue => Err(issue) },
      () => self.scope.leave(),
    ).map_err(scope_issue),
  )
  match result {
    Ok(value) => {
      require_saved_effect_answer(returned.map_err(scope_issue))
      value
    }
    Err(issue) => raise issue
  }
}

///|
fn NativeLocalSavedEffectAnswer::restore(
  self : Self,
  limits : @resources.LedgerLimits,
  journal : NativeLocalJournalCapture,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  original : NativeLocalSavedEffectOriginal,
  runtime : NativeLocalPackagedRuntime,
  selected : NativeLocalCheckpointSelection,
  action : NativeLocalEffectCheckpointAction,
  now : Double,
  answer_origin : NativeLocalCheckpointAnswerOrigin,
) -> Unit raise {
  let (principal, connection) = original.subjects
  let installation = original.installation
  let record_bytes = installation.store_record_bytes
  guard record_bytes > 0L && record_bytes <= 2147483647L else {
    raise NativeLocalSavedEffectAnswerStop(
      SavedEffectAnswerAdoption(ConfigurationLimit),
    )
  }
  require_saved_effect_answer(
    journal
    .restore_saved_effect_review_in_original_read(
      store,
      selected,
      principal,
      connection,
      installation.namespace_id,
      () => now,
      answer_origin,
      review => self.review = Some(review),
    )
    .map_err(issue => SavedEffectAnswerAdoption(issue)),
  )
  let review = self.review.unwrap()
  review.target_inputs = Some((original, self.file))
  let capacity = require_saved_effect_answer(
    review
    .prepare_saved_approval_capture_in_original_read(
      operation,
      () => now,
      record_bytes.to_int(),
      _ => self.failed = true,
    )
    .map_err(issue => {
      match issue {
        CheckpointObservation(cause) | Restore(cause) =>
          SavedEffectAnswerAdoption(cause)
        BeginRead(cause) | ReturnRead(cause) =>
          SavedEffectAnswerStoreOperation(cause)
      }
    }),
  )
  guard @local.client_local_request_window(
      limits,
      physical_domain_bytes=original.physical_domain_bytes,
    )
    is Some((initial_bytes, grow_window)) else {
    raise NativeLocalSavedEffectAnswerStop(
      SavedEffectAnswerAdoption(ConfigurationLimit),
    )
  }
  let execution = require_saved_effect_answer(
    journal
    .outside_original_read(() => {
      self.scope.acquire_nonmodel(
        initial_bytes,
        limits,
        grow_in_process_window=grow_window,
        execution_ceiling?=original.physical_domain_bytes,
      )
    })
    .map_err(issue => SavedEffectAnswerAdoption(issue))
    .bind(value => value.map_err(issue => SavedEffectAnswerRequestScope(issue))),
  )
  require_saved_effect_answer(
    review
    .prepare_saved_effect_file_entry_in_original_read()
    .map_err(issue => SavedEffectAnswerResume(issue)),
  )
  let ready = require_saved_effect_answer(
    journal
    .prepare_saved_effect_file_work_in_original_read(execution, capacity, work => {
      self.application = Some(work)
    })
    .map_err(issue => SavedEffectAnswerEntry(issue)),
  )
  guard ready && self.application is Some(work) else {
    raise NativeLocalSavedEffectAnswerStop(
      SavedEffectAnswerAdoption(OriginalResourceScopePending),
    )
  }
  let verify = match original.file_writes {
    Some((_, verify)) => verify
    None => {
      let source = require_saved_effect_answer(
        journal
        .adopted_sdk_source_in_original_read()
        .map_err(issue => SavedEffectAnswerAdoption(issue)),
      )
      if source.bind(value => value.source) is Some(declared) {
        require_saved_effect_answer(
          self.file
          .prepare_installed_declarations(
            journal,
            declared,
            principal,
            (retained, executing) => {
              journal.fund_saved_result_read_metadata(retained, executing)
            },
            effect_runtime=Some(runtime),
          )
          .map_err(_ => SavedEffectAnswerAdoption(ConfigurationLimit)),
        )
        |> ignore
      }
      self.file
      .declared_sources()
      .map(source => subject => source.verify_request_value_policy(subject))
    }
  }
  self.in_business(journal, () => {
    require_saved_effect_answer(
      work
      .construct_saved_approval(
        review,
        record_bytes.to_int(),
        action,
        () => !self.failed,
        _ => self.failed = true,
        verify_request_value_policy=verify,
      )
      .map_err(issue => SavedEffectAnswerAdoption(issue)),
    )
  })
}

///|
fn NativeLocalSavedEffectAnswer::finish(
  self : Self,
  journal : NativeLocalJournalCapture,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  original : NativeLocalSavedEffectOriginal,
  now : Double,
) -> NativeClientSavedRunState raise {
  guard self.continuation is Some(continuation) &&
    self.application is Some(work) &&
    self.scope.retained_execution() is Some(execution) &&
    store.retained_data_current() is Ok(_) &&
    journal.check_current_in_original_read() is Ok(_) &&
    @values.epoch_milliseconds_timestamp(now.to_int64()) is Some(at) else {
    raise NativeLocalSavedEffectAnswerStop(
      SavedEffectAnswerAdoption(CustodyLost),
    )
  }
  let rows = []
  let physical = if continuation.mode is ApplyRegisteredEffect {
    None
  } else {
    match original.file_writes {
      Some((writes, _)) =>
        continuation.prepare_saved_effect_file_rows_in_original_read(
          writes, rows,
        )
      None =>
        continuation.prepare_adopted_file_effect_rows_in_original_read(
          self.file,
          rows,
        )
    }
  }
  if physical is Some((physical, raw)) {
    native_timing_begin(36)
    defer native_timing_end(36)
    let capacity = saved_file_target_capacity(
      rows.length(),
      physical,
      0L,
      rows.any(row => row.requires_file_guard()),
    ).unwrap_or_else(() => {
      raise NativeLocalSavedEffectAnswerStop(
        SavedEffectAnswerAdoption(ConfigurationLimit),
      )
    })
    continuation
    .prepare_saved_publication_construction_in_original_read()
    .map_err(issue => SavedEffectAnswerApplication(Publication(issue)))
    |> require_saved_effect_answer
    continuation
    .prepare_file_application_controls_in_original_read()
    .map_err(issue => SavedEffectAnswerApplication(Resume(issue)))
    |> require_saved_effect_answer
    if self.enter_application_or_retain_capacity_refusal(
        work, journal, operation, continuation, capacity, raw, execution,
      )
      is Some(refused) {
      return refused
    }
    let unresolved = work.apply_entered_file_rows_in_original_read(
      journal,
      continuation,
      operation,
      rows,
      action => self.in_business(journal, action),
      () => !self.failed,
      _ => self.failed = true,
    ) catch {
      SavedEffectApplicationAdmission(issue) => {
        guard issue is Preflight(cause) &&
          @strategy.captured_effect_apply_preflight_target_version_changed(
            cause,
          ) else {
          raise NativeLocalSavedEffectAnswerStop(
            SavedEffectAnswerApplication(issue),
          )
        }
        let refused = require_saved_effect_answer(
          self.finish_claimed_unsent_refusal(operation, continuation),
        )
        // Confirm the stop only after the original application and Store
        // acknowledge return. The same refusal then owns review retirement.
        self.registered_terminal = Some(RegisteredUnsentRefusal(refused))
        let definition = continuation.record.definition
        if journal.installed_run_observation() is Some(observer) &&
          @publication.run_definition_namespace(definition)
          is Some(namespace_id) {
          (observer.emit)(
            {
              namespace_id,
              authority_scope_cid: @host.client_request_authority_scope_cid(
                continuation.request,
              ),
              definition_cid: @publication.publication_contract_identity(
                definition,
              ),
            },
            ObservedEffectTargetVersionMismatch,
          )
        }
        return refused
      }
      issue => raise issue
    }
    if !unresolved.is_empty() {
      let original = continuation
        .application_original_in_original_read()
        .map_err(issue => SavedEffectAnswerResume(issue))
        |> require_saved_effect_answer
      let preview = original.effect_preview()
      let state = continuation
        .retain_registered_effect_terminal(operation, (checkpoint, _, now) => {
          let members = []
          for (index, observation) in unresolved {
            let row = rows[index]
            guard @publication.effect_preview_member_effect_id(
                preview,
                row._retained_member_index,
              )
              is Some(effect_id) &&
              checkpoint.effect_ledger
              .rev_iter()
              .find_first(entry => {
                entry.logical_item_locator_cid ==
                observation.logical_item_locator_cid
              })
              is Some(head) &&
              head.state is @effect.Unknown &&
              head.cid == observation.cid &&
              head.wire == observation.wire else {
              return Err(CustodyLost)
            }
            if !members.contains(effect_id) {
              members.push(effect_id)
            }
          }
          complete_registered_effect_unknown(checkpoint, now, members)
        })
        .map_err(issue => SavedEffectAnswerResume(issue))
        |> require_saved_effect_answer
      self.registered_terminal = Some(RegisteredTerminalState(state))
      return state
    }
  }
  let state = continuation.publish_completed_file_effect_in_original_read(
    operation,
    store,
    work,
    original.run_file,
    original.installation.result_payload_bytes,
    () => at,
    publisher => self._retained_publisher = Some(publisher),
    service => self._retained_publication_service = Some(service),
    _ => self.failed = true,
    original.observe_publication,
    sdk_policy?=original.policy,
  ) catch {
    FileEffectSaveCancelled(publisher) =>
      continuation
      .retain_cancelled_file_save_in_original_read(publisher, at)
      .map_err(_ => {
        NativeLocalSavedEffectAnswerIssue::SavedEffectAnswerAdoption(
          TransactionUnknown,
        )
      })
      |> require_saved_effect_answer
    FileEffectCommitFailed(issue) =>
      raise NativeLocalSavedEffectAnswerStop(
        SavedEffectAnswerPublication(Service(issue)),
      )
    FileEffectServiceFailed(issue) | FileEffectSettlementFailed(issue) =>
      raise NativeLocalSavedEffectAnswerStop(
        SavedEffectAnswerPublication(issue),
      )
    FileEffectPublisherUnavailable(issue) =>
      raise NativeLocalSavedEffectAnswerStop(
        SavedEffectAnswerPublication(Publisher(issue)),
      )
    FileEffectOutputFailed(issue) =>
      raise NativeLocalSavedEffectAnswerStop(SavedEffectAnswerOutput(issue))
    FileEffectReceiptUnavailable(issue) =>
      raise NativeLocalSavedEffectAnswerStop(SavedEffectAnswerCompletion(issue))
    issue => raise issue
  }
  self.retain_published_review_for_return(state)
}

///|
fn saved_effect_has_only_registered_store_members(
  recovery : Array[@host.EffectConnectorRecovery],
  members : Int32,
) -> Bool {
  !recovery.is_empty() &&
  recovery.length() == members &&
  recovery.all(saved => select_registered_store_operation(saved) is Some(_))
}

///|
fn NativeLocalSavedEffectApprovalOriginal::is_registered_store_set(
  self : Self,
) -> Bool {
  saved_effect_has_only_registered_store_members(
    self.connector_recovery,
    @publication.effect_preview_member_count(self.preview),
  )
}

///|
fn NativeLocalSavedEffectReview::registered_store_exceeds_public_result_capacity(
  self : Self,
  approval : NativeLocalSavedEffectApprovalOriginal,
) -> Bool {
  guard self.target_inputs is Some((original, _)) &&
    approval.is_registered_store_set() else {
    return false
  }
  let max_payload_bytes = original.installation.result_payload_bytes
  let computation = approval.computation
  for
    index in 0..<@publication.retained_effectful_computation_result_count(
      computation,
    ) {
    if @publication.retained_effectful_computation_result_at(computation, index)
      is Some(snapshot) {
      let (bytes, _, _) = @publication.captured_result_snapshot_payload_extent(
        snapshot,
      )
      if @native_publication.effectful_result_payload_exceeds_limit(
          bytes, max_payload_bytes,
        ) {
        return true
      }
    }
  }
  false
}

///|
pub async fn[Cause] NativeLocalSavedEffectAnswer::continue_application_in_original_read(
  self : Self,
  journal : NativeLocalJournalCapture,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  policy : NativeLocalRunPolicyBinding,
  installation : @local.ClientLocalRunInstallationData,
  now : () -> Double,
  transport : NativeRegisteredCreateTransport[Cause]?,
  target_answer~ : NativeLocalSourceHostAnswer? = None,
  stop~ : (() -> Unit)? = None,
) -> Result[NativeClientSavedRunState, NativeLocalSavedEffectAnswerIssue] noraise {
  guard self.continuation is Some(continuation) else {
    return Err(SavedEffectAnswerAdoption(CustodyLost))
  }
  let original = adopted_saved_effect_original(policy, installation)
  if continuation.refused_saved_result_payload() is Some(_) {
    return self.finish_unsent_result_payload_refusal(operation, continuation)
  }
  if continuation.settlement_only() {
    return self.finish_saved_effect_settlement(
      operation,
      store,
      original,
      continuation,
      now(),
    )
  }
  try {
    let approval = require_saved_effect_answer(
      continuation
      .application_original_in_original_read()
      .map_err(issue => SavedEffectAnswerResume(issue)),
    )
    if continuation.needs_unsent_store_publication_capacity_refusal() {
      return self.retain_pending_application_capacity_refusal(
        operation, continuation,
      )
    }
    // A saved STORE set has no target reads. Its Writer still checks the
    // original signed Approval, current files.write and the adopted Root.
    if target_answer is Some(answer) && !approval.is_registered_store_set() {
      guard self.scope.retained_execution() is Some(execution) else {
        return Err(SavedEffectAnswerAdoption(OriginalResourceScopePending))
      }
      let previous = operation.receiver.domain
      operation.receiver.domain = StoreBusinessDomain(execution)
      defer {
        operation.receiver.domain = previous
      }
      require_saved_effect_answer(
        continuation.decide_saved_target_reads(operation, answer),
      )
    }
    if continuation.mode is ApplyInlineEffect {
      return Ok(self.finish(journal, operation, store, original, now()))
    }
    require_saved_effect_answer(
      continuation
      .prepare_saved_publication_construction_in_original_read()
      .map_err(issue => SavedEffectAnswerPublication(issue)),
    )
    let file_store = if approval.connector_recovery.any(saved => {
        select_registered_store_operation(saved) is Some(_)
      }) {
      let owner = NativeLocalHttpSourceCleanup::new()
      self.registered_store_cleanup = Some(owner)
      Some(owner)
    } else {
      None
    }
    let registered = require_saved_effect_answer(
      continuation.borrow_saved_registered_effect(
        approval, journal, transport, file_store,
      ),
    )
    guard self.application is Some(work) &&
      self.scope.retained_execution() is Some(execution) &&
      registered.application_capacity() is Some(capacity) else {
      return Err(SavedEffectAnswerAdoption(ConfigurationLimit))
    }
    if self.enter_application_or_retain_capacity_refusal(
        work, journal, operation, continuation, capacity, 0L, execution,
      )
      is Some(refused) {
      return Ok(refused)
    }
    claim_saved_effect_application(
      operation,
      continuation,
      _ => self.failed = true,
      registered_grants=true,
    )
    // The saved review opened its Store in the observation domain, before
    // the original Request had an execution to lend during a physical wait.
    let review_domain = operation.receiver.domain
    operation.receiver.domain = StoreBusinessDomain(execution)
    let request = approval.materials.request.unwrap()
    let driven = operation.with_original_controlled_work(
      installation.namespace_id,
      @host.client_request_authority_scope_cid(request),
      @publication.publication_contract_identity(
        approval.materials.run_definition,
      ),
      async fn() noraise {
        work.drive_registered_rows(
          continuation, approval, policy, operation, registered, store, file_store,
        )
      },
      issue => SavedEffectAnswerStoreOperation(issue),
      stop~,
      finish_cancellation=Some(() => {
        // Retain the original claim across teardown. The stop signal alone
        // says nothing about dispatch or whether the transport has returned.
        if continuation.action is Some(Claimed(claim)) &&
          continuation.record.publication_binding is Some(binding) {
          self.registered_unsent_stop = Some({
            claim,
            binding,
            reason: CancelledRegisteredEffect,
          })
        }
        Ok(None)
      }),
    )
    // Publication uses the same acknowledged observation receiver. An
    // uncertain return keeps its business domain for original cleanup.
    if !operation.receiver.borrowed_read && operation.receiver.primary is None {
      operation.receiver.domain = review_domain
      if self.registered_unsent_stop is None &&
        driven is Err(issue) &&
        issue.application_capacity_refusal() &&
        self.prepare_claimed_application_capacity_refusal(
          operation, continuation,
        )
        is Ok(Some(state)) {
        return Ok(state)
      }
    }
    let terminal = match require_saved_effect_answer(driven) {
      Some(terminal) => terminal
      None =>
        RegisteredTerminalState(
          self.finish(journal, operation, store, original, now()),
        )
    }
    self.registered_terminal = Some(terminal)
    if terminal is RegisteredTerminalState(saved) &&
      journal.installed_run_observation() is Some(observer) &&
      saved.owner_observation() is Some(owner) {
      (observer.emit)(
        {
          namespace_id: installation.namespace_id,
          authority_scope_cid: @host.client_request_authority_scope_cid(request),
          definition_cid: @publication.publication_contract_identity(
            approval.materials.run_definition,
          ),
        },
        ObservedEffectApplication(owner.status),
      )
    }
    Ok(terminal.state())
  } catch {
    NativeLocalSavedEffectAnswerStop(issue) => Err(issue)
    SavedEffectApplicationAdmission(issue) =>
      Err(SavedEffectAnswerApplication(issue))
    _ => Err(SavedEffectAnswerAdoption(TransactionUnknown))
  }
}

///|
fn NativeLocalSavedEffectAnswer::enter_application_or_retain_capacity_refusal(
  self : Self,
  work : NativeLocalSavedEffectFileWork,
  journal : NativeLocalJournalCapture,
  operation : NativeLocalStoreOperation,
  continuation : NativeLocalEffectResumeOriginal,
  capacity : @execution.ExecutionCapacity,
  raw : Int64,
  execution : @arena.InstalledArenaRetainedExecution,
) -> NativeClientSavedRunState? raise {
  let mut capacity_refused = false
  work.enter_application(
    capacity,
    raw,
    execution,
    action => self.in_business(journal, action),
    issue => {
      if issue
        is Entry(
          Resource(RetentionLimit | ExecutionLimit)
          | Domain(Accounting(Resource(RetentionLimit | ExecutionLimit))),
        ) {
        capacity_refused = true
      } else {
        self.failed = true
      }
    },
  ) catch {
    SavedEffectApplicationInterrupted(_) if capacity_refused =>
      return Some(
        require_saved_effect_answer(
          self.retain_pending_application_capacity_refusal(
            operation, continuation,
          ),
        ),
      )
    issue => raise issue
  }
  None
}

///|
// Keep only the exact signed claim here. The returned Work observer
// checks the independent unsent ledger and persists the terminal state.
fn NativeLocalSavedEffectAnswer::retain_pending_application_capacity_refusal(
  self : Self,
  operation : NativeLocalStoreOperation,
  continuation : NativeLocalEffectResumeOriginal,
) -> Result[NativeClientSavedRunState, NativeLocalSavedEffectAnswerIssue] {
  try {
    claim_saved_effect_application(operation, continuation, _ => {
      self.failed = true
    })
    self
    .prepare_claimed_application_capacity_refusal(operation, continuation)
    .bind(state => {
      guard state is Some(state) else {
        return Err(SavedEffectAnswerAdoption(CustodyLost))
      }
      Ok(state)
    })
  } catch {
    SavedEffectApplicationAdmission(issue) =>
      Err(SavedEffectAnswerApplication(issue))
    _ => Err(SavedEffectAnswerAdoption(TransactionUnknown))
  }
}

///|
// Latch the same live claim only after its current journal record proves all
// rows unsent. The returned Work writer checks the independent witness and
// lack of publication in the same terminal transaction.
fn NativeLocalSavedEffectAnswer::prepare_claimed_application_capacity_refusal(
  self : Self,
  operation : NativeLocalStoreOperation,
  continuation : NativeLocalEffectResumeOriginal,
) -> Result[NativeClientSavedRunState?, NativeLocalSavedEffectAnswerIssue] {
  guard continuation.action is Some(Claimed(claim)) &&
    continuation.record.publication_binding is Some(binding) else {
    return Err(SavedEffectAnswerAdoption(CustodyLost))
  }
  operation.with_original_checkpoint_read(
    _ => {
      operation.receiver.capture
      .with_original_journal_queries((host, queries) => {
        let journal = claim.journal
        guard physical_equal(host.journal, journal) else {
          return Err(CustodyLost)
        }
        let operations = queries.operation_access()
        let reads = Some(operations.reads)
        journal
        .transaction_with_reads(
          () => {
            journal
            .saved_run_state_locked(
              continuation.reference,
              claim.request,
              reads~,
            )
            .bind(pair => {
              let (submitted, run) = pair
              guard @publication.publication_contract_identity(run.definition) ==
                @publication.publication_contract_identity(
                  continuation.record.definition,
                ) &&
                run.publication_binding == Some(binding) &&
                !run.cancellation_requested() &&
                run.checkpoint is Some(checkpoint) &&
                checkpoint.state.status == @publication.Resuming &&
                checkpoint.artifact.checkpoint_cid == claim.checkpoint_cid &&
                checkpoint.resolution_cid == Some(claim.resolution_cid) &&
                !checkpoint.settlement_only &&
                checkpoint.source_read_entered_generation is None &&
                checkpoint.has_only_unsent_effect_rows() &&
                checkpoint.resume_intent_id == Some(claim.intent_id) &&
                checkpoint.resume_intent is Some(intent) &&
                @checkpoint.decide_resume_fence(
                  intent,
                  claim.claim,
                  @env.now().reinterpret_as_int64(),
                ) ==
                @checkpoint.FenceCurrent else {
                return Ok(None)
              }
              restore_native_saved_run_state(submitted, run, operations.reads).bind(pair => {
                  guard pair.0 is Some(state) else { return Err(CustodyLost) }
                  Ok(Some(state))
                },
              )
            })
          },
          reads~,
        )
        .map_err(issue => Journal(issue))
      })
      .map_err(issue => SavedEffectAnswerAdoption(issue))
      .map(state => {
        if state is Some(_) {
          self.registered_unsent_stop = Some({
            claim,
            binding,
            reason: EffectApplicationCapacityRefused,
          })
        }
        state
      })
    },
    issue => SavedEffectAnswerStoreOperation(issue),
    issue => {
      self.failed = true
      SavedEffectAnswerStoreOperation(issue)
    },
  )
}

///|
/// Retain the refusal only while the same signed claim is current and the
/// Journal still proves that no row was dispatched. Never claim a second time.
fn NativeLocalSavedEffectAnswer::finish_claimed_unsent_refusal(
  self : Self,
  operation : NativeLocalStoreOperation,
  continuation : NativeLocalEffectResumeOriginal,
) -> Result[NativeClientSavedRunState, NativeLocalSavedEffectAnswerIssue] {
  operation.with_original_checkpoint_read(
    _ => {
      continuation
      .retain_saved_effect_terminal_in_original_read(
        saved_effect_unsent_refusal_successor,
      )
      .map_err(issue => SavedEffectAnswerResume(issue))
    },
    issue => SavedEffectAnswerStoreOperation(issue),
    issue => {
      self.failed = true
      SavedEffectAnswerStoreOperation(issue)
    },
  )
}

///|
fn NativeLocalSavedEffectAnswer::finish_unsent_result_payload_refusal(
  self : Self,
  operation : NativeLocalStoreOperation,
  continuation : NativeLocalEffectResumeOriginal,
) -> Result[NativeClientSavedRunState, NativeLocalSavedEffectAnswerIssue] {
  try {
    claim_saved_effect_application(operation, continuation, _ => {
      self.failed = true
    })
    self.finish_claimed_unsent_refusal(operation, continuation)
  } catch {
    SavedEffectApplicationAdmission(issue) =>
      Err(SavedEffectAnswerApplication(issue))
    _ => Err(SavedEffectAnswerAdoption(TransactionUnknown))
  }
}

///|
fn NativeLocalSavedEffectAnswer::finish_saved_effect_settlement(
  self : Self,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  original : NativeLocalSavedEffectOriginal,
  continuation : NativeLocalEffectResumeOriginal,
  now : Double,
) -> Result[NativeClientSavedRunState, NativeLocalSavedEffectAnswerIssue] {
  guard @values.epoch_milliseconds_timestamp(now.to_int64()) is Some(at) else {
    return Err(SavedEffectAnswerAdoption(CustodyLost))
  }
  continuation
  .settle_original_file_effect_in_original_read(
    operation, store, self, original, at,
  )
  .map_err(issue => SavedEffectAnswerPublication(issue))
  .map(state => {
    if state.has_published_manifest() {
      // The recovered publication has committed. A separate observation
      // confirms physical stop after the original answer has returned.
      self.registered_terminal = Some(RegisteredTerminalState(state))
    }
    self.retain_published_review_for_return(state)
  })
}

///|
fn NativeLocalSavedEffectAnswer::retain_published_review_for_return(
  self : Self,
  state : NativeClientSavedRunState,
) -> NativeClientSavedRunState {
  if state.has_published_manifest() && self.review is Some(review) {
    self.terminal_review = Some((review.selected, review.namespace_id))
  }
  state
}

///|
pub(all) enum NativeLocalSavedEffectAnswerResult {
  SavedEffectAnswered(String)
  SavedEffectApprovedForDispatch(String, NativeLocalCheckpointSelection)
  SavedEffectReviewerRejected
}

///|
pub(all) enum NativeLocalConfiguredEffectAction {
  Approve
  Reject
  Reconcile
}

///|
priv enum NativeLocalSavedEffectAction[Reply] {
  ConfiguredAnswer(
    NativeLocalConfiguredEffectAction,
    (NativeLocalSavedEffectAnswerResult) -> Reply,
  )
  SignedAnswer(
    String,
    String?,
    Ref[Bool],
    (NativeLocalSavedEffectAnswerResult) -> Reply,
  )
  Settlement(
    (NativeClientSavedRunState) -> Reply,
    (NativeLocalCheckpointSelection) -> Reply,
  )
  ResumeApplication((NativeLocalEffectResumeOriginal) -> Reply)
}

///|
fn[Reply] NativeLocalSavedEffectAnswer::perform_action(
  self : Self,
  limits : @resources.LedgerLimits,
  journal : NativeLocalJournalCapture,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  runtime : NativeLocalPackagedRuntime,
  original : NativeLocalSavedEffectOriginal,
  selected : NativeLocalCheckpointSelection,
  answer : NativeLocalSavedEffectAction[Reply],
  now : Double,
  signer~ : String? = None,
  project_file_store_only~ : Bool,
  answer_origin~ : NativeLocalCheckpointAnswerOrigin,
) -> Result[Reply, NativeLocalSavedEffectAnswerIssue] {
  let action : NativeLocalEffectCheckpointAction = match answer {
    ConfiguredAnswer(Approve, _) => Approve
    ConfiguredAnswer(Reject, _) => Reject
    ConfiguredAnswer(Reconcile, _) => Reconcile
    SignedAnswer(resolution, approval, _, _) =>
      SignedResolution(resolution, approval)
    Settlement(_, _) | ResumeApplication(_) => Reconcile
  }
  guard checkpoint_answer_action_allowed(answer_origin, action) else {
    return Err(SavedEffectAnswerAdoption(Journal(AuthorizationDenied)))
  }
  try {
    self.restore(
      limits, journal, operation, store, original, runtime, selected, action, now,
      answer_origin,
    )
    if answer_origin is ConfiguredHttpsCheckpointAnswer(principal, account, _) {
      let scope = @host.client_request_authority_scope_cid(selected.request())
      guard account(principal) is Some(wire) &&
        journal.configured_checkpoint_resolution_current(principal, scope, wire) else {
        return Err(SavedEffectAnswerAdoption(Journal(AuthorizationDenied)))
      }
    }
    self.review.unwrap().operator_signer = signer
    let signed = Ref(None)
    let read_resume = Ref(false)
    let signed_attempt = match answer {
      SignedAnswer(_, _, may_have_answered, _) => Some(may_have_answered)
      _ => None
    }
    let reply = match
      self.review
      .unwrap()
      .resolve_configured_effect_in_original_read(
        operation,
        action,
        "host.json",
        () => now,
        continuation => self.continuation = Some(continuation),
        _ => self.failed = true,
        retain_record=record => {
          read_resume.val = selected.kind == @checkpoint.ReadAccess &&
            record.checkpoint is Some(checkpoint) &&
            checkpoint.artifact.checkpoint_cid == selected.checkpoint_cid &&
            checkpoint.state.status == @publication.Resuming &&
            checkpoint.resume_intent_id is Some(_) &&
            !record.cancellation_requested()
          if action is SignedResolution(_, _) {
            signed.val = record.signed_effect_checkpoint_reply(
              selected.checkpoint_cid(),
            )
          }
          if record.checkpoint is Some(checkpoint) &&
            checkpoint.state.status == @publication.Cancelled &&
            checkpoint.resume_intent is None &&
            checkpoint.resolution_cid is Some(_) {
            self.terminal_review = Some(
              (selected, original.installation.namespace_id),
            )
          }
        },
        project_file_store_only~,
        resume_pending=true,
        signed_attempt~,
      ) {
      Ok(value) => value
      Err(
        Resolution(
          SavedResolutionEncoding
          | SavedResolutionReviewer(_)
          | SavedResolutionProof(ProofBody(CheckpointBindingMismatch(_))),
        ),
      ) if answer is SignedAnswer(_, _, _, emit) =>
        return Ok(emit(SavedEffectReviewerRejected))
      Err(Observation(issue) | Restoration(issue)) =>
        return Err(SavedEffectAnswerAdoption(issue))
      Err(JournalEntry(issue)) =>
        return Err(SavedEffectAnswerStoreOperation(issue))
      Err(Resolution(issue)) if !(action is SignedResolution(_, _)) =>
        return Err(SavedEffectAnswerSigning(issue))
      Err(JournalReturn | Resolution(_) | StateUnavailable) =>
        return Err(SavedEffectAnswerAdoption(TransactionUnknown))
    }
    match answer {
      ResumeApplication(emit) => {
        guard self.continuation is Some(continuation) else {
          return Err(SavedEffectAnswerAdoption(CustodyLost))
        }
        Ok(emit(continuation))
      }
      Settlement(emit, continue_registered) => {
        guard self.continuation is Some(continuation) else {
          return Err(SavedEffectAnswerAdoption(CustodyLost))
        }
        if continuation.refused_saved_result_payload() is Some(_) {
          return self
            .finish_unsent_result_payload_refusal(operation, continuation)
            .map(emit)
        }
        match continuation.mode {
          ApplyRegisteredEffect | SettleSavedEffect =>
            Ok(continue_registered(selected))
          ApplyInlineEffect =>
            Ok(emit(self.finish(journal, operation, store, original, now)))
        }
      }
      SignedAnswer(_, _, _, emit) => {
        guard signed.val is Some(wire) else {
          return Err(SavedEffectAnswerAdoption(CustodyLost))
        }
        // An SDK File application may need a fresh asynchronous target
        // decision too. Return this answer's Read before either application.
        if read_resume.val || self.continuation is Some(_) {
          return Ok(emit(SavedEffectApprovedForDispatch(wire, selected)))
        }
        Ok(emit(SavedEffectAnswered(wire)))
      }
      ConfiguredAnswer(_, emit) => {
        guard reply is Some(state) else {
          return Err(SavedEffectAnswerAdoption(CustodyLost))
        }
        if read_resume.val {
          return Ok(emit(SavedEffectApprovedForDispatch(state, selected)))
        }
        if self.continuation is Some(continuation) {
          return match continuation.mode {
            ApplyInlineEffect =>
              Ok(
                emit(
                  SavedEffectAnswered(
                    self.finish(journal, operation, store, original, now).wire(),
                  ),
                ),
              )
            ApplyRegisteredEffect | SettleSavedEffect =>
              Ok(emit(SavedEffectApprovedForDispatch(state, selected)))
          }
        }
        Ok(emit(SavedEffectAnswered(state)))
      }
    }
  } catch {
    NativeLocalSavedEffectAnswerStop(issue) => Err(issue)
    _ => Err(SavedEffectAnswerAdoption(TransactionUnknown))
  }
}

///|
/// Reopen the approved original through the same saved review and authority.
/// The returned continuation still needs the existing claim and dispatch Write.
pub fn NativeLocalSavedEffectAnswer::restore_application_in_original_read(
  self : Self,
  limits : @resources.LedgerLimits,
  journal : NativeLocalJournalCapture,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  runtime : NativeLocalPackagedRuntime,
  policy : NativeLocalRunPolicyBinding,
  installation : @local.ClientLocalRunInstallationData,
  selected : NativeLocalCheckpointSelection,
  now : Double,
  answer_origin~ : NativeLocalCheckpointAnswerOrigin,
) -> Result[Unit, NativeLocalSavedEffectAnswerIssue] {
  self.perform_action(
    limits,
    journal,
    operation,
    store,
    runtime,
    adopted_saved_effect_original(policy, installation),
    selected,
    ResumeApplication(_ => ()),
    now,
    project_file_store_only=false,
    answer_origin~,
  )
}

///|
fn saved_effect_unclaimed_failure_revision(
  record : NativeClientRunRecord,
  metadata : NativeClientOriginalCheckpointMetadata,
  now : Int64,
) -> Int64? {
  guard now >= 0L &&
    now <= 9007199254740991L &&
    record.revision == metadata.revision &&
    @publication.publication_contract_identity(record.definition) ==
    metadata.run_definition_cid &&
    !record.cancellation_requested() &&
    record.checkpoint is Some(checkpoint) &&
    checkpoint.artifact.checkpoint_cid == metadata.checkpoint_cid &&
    checkpoint.state.status == @publication.Resuming &&
    checkpoint.resolution_cid is Some(_) &&
    checkpoint.resume_intent is Some(intent) &&
    intent.state != @checkpoint.ResumeCompleted else {
    return None
  }
  // Test the existing lease carried by this exact record. Constructing the
  // fence coordinates here does not borrow the other Work's execution claim.
  if @checkpoint.decide_resume_fence(
      intent,
      { claimant: intent.claimant, generation: intent.generation, },
      now,
    ) ==
    @checkpoint.FenceCurrent {
    return None
  }
  Some(record.revision)
}

///|
/// Version of the original resuming checkpoint observed by this failed Work.
/// A restored claim must be current. Without a claim, the same Review
/// revision must still be current and free of any live resume holder.
pub fn NativeLocalSavedEffectAnswer::failed_application_observation_in_original_read(
  self : Self,
  capture : NativeLocalJournalCapture,
  now : Int64,
) -> (Int64, Int64)? {
  guard self.review is Some(review) &&
    review._retained_original is Some(metadata) &&
    metadata.state.status == @publication.Resuming &&
    !metadata.cancellation_requested else {
    return None
  }
  let record = match self.continuation {
    Some(original) if original.action is Some(Claimed(claim)) =>
      capture
      .with_current_adoption_material_in_original_read((host, _, operations) => {
        host.journal
        .require_current_effect_resume_record_locked(
          claim,
          now,
          reads=Some(operations.reads),
        )
        .map_err(issue => Journal(issue))
      })
      .to_option()
    _ =>
      capture
      .with_current_adoption_material_in_original_read((host, _, operations) => {
        host.journal
        .retained(review.selected.request, reads=Some(operations.reads))
        .map(record => {
          record.filter(record => {
            saved_effect_unclaimed_failure_revision(record, metadata, now)
            is Some(_)
          })
        })
        .map_err(issue => Journal(issue))
      })
      .to_option()
      .bind(value => value)
  }
  guard record is Some(record) &&
    @publication.run_definition_lifetime(record.definition)
    is Some((_, expires)) &&
    @values.timestamp_epoch_milliseconds(expires) is Some(deadline) &&
    now < deadline else {
    return None
  }
  Some((record.revision, deadline))
}

///|
/// Answer a selected Checkpoint using the existing Host-configured signer.
pub fn NativeLocalSavedEffectAnswer::configured_action(
  self : Self,
  limits : @resources.LedgerLimits,
  journal : NativeLocalJournalCapture,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  runtime : NativeLocalPackagedRuntime,
  original : NativeLocalSavedEffectOriginal,
  selected : NativeLocalCheckpointSelection,
  action : NativeLocalConfiguredEffectAction,
  now : Double,
  signer~ : String? = None,
  project_file_store_only~ : Bool,
) -> Result[
  NativeLocalSavedEffectAnswerResult,
  NativeLocalSavedEffectAnswerIssue,
] {
  let answer = match action {
    Reconcile if selected.kind != @checkpoint.ReadAccess =>
      Settlement(state => SavedEffectAnswered(state.wire()), selected => {
        SavedEffectApprovedForDispatch("", selected)
      })
    _ => ConfiguredAnswer(action, reply => reply)
  }
  self.perform_action(
    limits,
    journal,
    operation,
    store,
    runtime,
    original,
    selected,
    answer,
    now,
    signer~,
    project_file_store_only~,
    answer_origin=AdoptedLocalCheckpointAnswer,
  )
}

///|
pub fn NativeLocalSavedEffectAnswer::resolve(
  self : Self,
  limits : @resources.LedgerLimits,
  journal : NativeLocalJournalCapture,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  runtime : NativeLocalPackagedRuntime,
  policy : NativeLocalRunPolicyBinding,
  installation : @local.ClientLocalRunInstallationData,
  selected : NativeLocalCheckpointSelection,
  resolution_wire : String,
  approval_wire : String?,
  now : Double,
  may_have_answered : Ref[Bool],
  answer_origin~ : NativeLocalCheckpointAnswerOrigin,
) -> Result[
  NativeLocalSavedEffectAnswerResult,
  NativeLocalSavedEffectAnswerIssue,
] {
  self.perform_action(
    limits,
    journal,
    operation,
    store,
    runtime,
    adopted_saved_effect_original(policy, installation),
    selected,
    SignedAnswer(resolution_wire, approval_wire, may_have_answered, result =>
      result),
    now,
    project_file_store_only=false,
    answer_origin~,
  )
}

///|
/// Borrow the same saved approval and original signing use without committing an answer.
pub fn NativeLocalSavedEffectAnswer::sign(
  self : Self,
  limits : @resources.LedgerLimits,
  journal : NativeLocalJournalCapture,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  runtime : NativeLocalPackagedRuntime,
  policy : NativeLocalRunPolicyBinding,
  installation : @local.ClientLocalRunInstallationData,
  selected : NativeLocalCheckpointSelection,
  approve : Bool,
  now : Double,
) -> Result[(String, String), NativeLocalSavedEffectAnswerIssue] {
  try {
    let action : NativeLocalEffectCheckpointAction = if approve {
      Approve
    } else {
      Reject
    }
    self.restore(
      limits,
      journal,
      operation,
      store,
      adopted_saved_effect_original(policy, installation),
      runtime,
      selected,
      action,
      now,
      AdoptedLocalCheckpointAnswer,
    )
    self.review
    .unwrap()
    .local_effect_answer_candidate_in_original_read(
      operation,
      if approve {
        "approve"
      } else {
        "reject"
      },
      now,
      _ => self.failed = true,
    )
    .map_err(issue => {
      match issue {
        Observation(cause) | Restoration(cause) =>
          SavedEffectAnswerAdoption(cause)
        JournalEntry(cause) => SavedEffectAnswerStoreOperation(cause)
        Resolution(cause) => SavedEffectAnswerSigning(cause)
        JournalReturn | StateUnavailable =>
          SavedEffectAnswerAdoption(TransactionUnknown)
      }
    })
  } catch {
    NativeLocalSavedEffectAnswerStop(issue) => Err(issue)
    _ => Err(SavedEffectAnswerAdoption(TransactionUnknown))
  }
}

///|
fn NativeLocalSavedEffectAnswer::retire_effect_read_aliases(
  self : Self,
) -> Unit {
  self.file.retire_declarations()
  if self.continuation is Some(continuation) {
    continuation.retire_read_aliases()
    self.continuation = None
  }
  if self.review is Some(review) {
    review.retire_read_aliases()
    self.review = None
  }
  self._retained_publisher = None
  self._retained_publication_service = None
}

///|
pub fn NativeLocalSavedEffectAnswer::return_effect_children(
  self : Self,
  journal : NativeLocalJournalCapture,
  store : @publication_store.Store?,
  operation : NativeLocalStoreOperation?,
) -> Result[Unit, NativeLocalSavedEffectAnswerIssue] {
  if self.terminal_source is None &&
    (
      self.registered_unsent_stop is Some(_) ||
      self.registered_terminal is Some(_)
    ) {
    guard self.review is Some(review) &&
      physical_equal(review.capture, journal) &&
      store is Some(store) &&
      physical_equal(store, review.store) &&
      journal.opening is JournalAcquired(host) else {
      return Err(SavedEffectAnswerAdoption(CustodyLost))
    }
    let store_binding = match
      run_observation_store_binding(store, review.namespace_id) {
      Ok(value) => value
      Err(issue) => return Err(SavedEffectAnswerAdoption(Journal(issue)))
    }
    self.terminal_source = Some((
      {
        capture: journal,
        host,
        store,
        request: review.selected.request,
        definition_cid: review.selected.run_definition_cid,
        store_binding,
      },
      review.selected,
      review.answer_origin,
      review.namespace_id,
    ))
  }
  let application_children = self.application is Some(work) &&
    (
      work.response_pending is Some(_) ||
      work.publication is Some(_) ||
      work.ledger is Some(_)
    )
  if !application_children &&
    self.recovered_publication is None &&
    self.registered_store_cleanup is None &&
    self.terminal_review is None {
    // A failed restoration may leave only aliases and a Store-owned reader.
    // Retire the aliases before returning the Store through its cleanup route.
    self.retire_effect_read_aliases()
    return Ok(())
  }
  let returned = journal.with_original_read(_ => {
    try {
      if self.recovered_publication is Some(saved) {
        guard store is Some(store) && saved.close(store) is Ok(_) else {
          return Err(SavedEffectAnswerAdoption(OriginalResourceScopePending))
        }
        self.recovered_publication = None
      }
      if self.registered_store_cleanup is Some(owner) {
        guard owner.close() else {
          return Err(SavedEffectAnswerAdoption(OriginalResourceScopePending))
        }
        self.registered_store_cleanup = None
      }
      if self.application is Some(work) {
        if work.response_pending is Some(_) {
          guard operation is Some(owner) else {
            return Err(SavedEffectAnswerAdoption(OriginalResourceScopePending))
          }
          match work.return_pending_file_response(owner) {
            Ok(_) => ()
            Err(Journal(issue)) =>
              return Err(SavedEffectAnswerStoreOperation(issue))
            Err(_) => return Err(SavedEffectAnswerAdoption(TransactionUnknown))
          }
        }
        if work.publication is Some(saved) {
          guard store is Some(store) && saved.close(store) is Ok(_) else {
            return Err(SavedEffectAnswerAdoption(OriginalResourceScopePending))
          }
          work.publication = None
        }
        if work.ledger is Some(ledger) {
          self.in_business(journal, () => {
            guard work.finish_business_children() is Ok(_) else {
              raise NativeLocalSavedEffectAnswerStop(
                SavedEffectAnswerAdoption(OriginalResourceScopePending),
              )
            }
            if self.continuation is Some(original) &&
              original.host.journal.original_run_cleanup_observer(
                original.request,
                original.record.definition,
              )
              is Some(observe) {
              // Only accounting DATA crosses the remaining Store and Request
              // return, never a live Ledger or authority from the closed Read.
              let limits = @resources.ledger_limits(ledger)
              let usage = @resources.ledger_usage(ledger)
              self.cleanup_observation = Some(() => observe(limits, usage))
            }
          })
        }
      }
      self.retire_effect_read_aliases()
      if self.terminal_review is Some((selected, namespace_id)) {
        self.terminal_review = None
        // The original outcome is already committed. Maintenance can revisit
        // the exact review if retirement cannot finish on this Store.
        if store is Some(owner) {
          let _ = journal.retire_selected_terminal_effect_in_original_read(
            owner, namespace_id, selected,
          )
        }
      }
      Ok(())
    } catch {
      NativeLocalSavedEffectAnswerStop(issue) => Err(issue)
      _ => Err(SavedEffectAnswerAdoption(OriginalResourceScopePending))
    }
  })
  returned
  .map_err(issue => SavedEffectAnswerAdoption(issue))
  .bind(value => value)
}

///|
pub fn NativeLocalSavedEffectAnswer::close_after_store(
  self : Self,
) -> Result[Unit, NativeLocalSavedEffectAnswerIssue] {
  if self.application is Some(work) {
    if !work.retire_after_store_return() {
      return Err(SavedEffectAnswerAdoption(OriginalResourceScopePending))
    }
    self.application = None
  }
  self.scope
  .close()
  .map_err(issue => SavedEffectAnswerRequestScope(issue))
  .map(_ => {
    if self.cleanup_observation is Some(observe) {
      self.cleanup_observation = None
      observe()
    }
  })
}
