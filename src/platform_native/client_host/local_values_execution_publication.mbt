///|
/// Caller-owned handles remain available for the original cleanup operation.
pub(all) enum NativeLocalValuesPublicationStage {
  BoundPublisher(NativeLocalPublisherBinding)
  ResultContexts(
    Array[@native_publication.NativeCapturedResultPublicationContext],
  )
  BusinessEntered(Bool)
  RetainedService(@native_publication.NativeRunPublicationService)
  PreparedSave(@native_publication.NativePreparedCapturedRunPublication)
  CommitEntered
  CommitObserved(@native_publication.NativeLocalPublicationAcknowledgement)
  ObservedReceipt(NativeLocalObservedRunState)
  ObservedCapacityFailure(NativeClientSavedRunState)
  GeneratedTerminalContent(@publication_store.CapturedContentCustody)
  AbandonedTerminalContent
}

///|
pub(all) enum NativeLocalValuesExecutionPublicationIssue {
  Generation(NativeLocalPublisherBindingIssue)
  BusinessEntry(NativeLocalStoreOperationIssue)
  BusinessReturn(NativeLocalStoreOperationIssue)
  Preparation(NativeOriginalValuesPublicationPreparationIssue)
  ValuesWork(NativeClientValuesWorkIssue?)
  ConfirmedIndexOnly
  CancelUnconfirmed
  Commit(@native_publication.NativeRunPublicationIssue)
  CancelledTerminal(NativeLocalAdoptionIssue)
  TerminalMissing
  TerminalContent(NativeTerminalContentIssue)
  SourceGeometry
  SourceWork(NativeClientSourceWorkIssue)
  SourceSave(NativeLocalSourceSavePreparationIssue)
  TerminalObservation(NativeLocalObservedRunStateIssue)
  TerminalRetention(NativeLocalAdoptionIssue)
}

///|
priv enum NativeLocalValuesSave {
  ReadyValuesSave(
    @native_publication.NativePreparedCapturedRunPublication,
    NativeAtomicValuesTerminal,
    Int32,
  )
  CancelledBeforeValuesStart
  CancelledValuesSave
}

///|
priv struct NativeStoppedValuesWork {
  start : NativeClientWorkFirstStart
  failure : NativeLocalValuesTerminalFailure
  diagnostic : String?
}

///|
/// Compute, prepare and finish the ordinary Values publication under the
/// original Store, Work and Journal. The callers retain those same handles
/// for cleanup and project the single saved terminal into their public shapes.
async fn[E] NativeLocalJournalCapture::publish_original_local_values(
  self : Self,
  host : NativeLocalHostConnection,
  policy : NativeLocalRunPolicyBinding,
  prepared : @host.PreparedClientProgram,
  run : NativeLocalValuesRunDefinition,
  selection : NativeLocalValuesRunSelection,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  publisher : NativeLocalPublisherBinding,
  input : NativeLocalValuesWorkInputs[E],
  authoring : () -> Result[@publication.RunEvidenceValue, E],
  now : () -> String,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
  refuse : (NativeLocalValuesExecutionPublicationIssue) -> E,
  yield_turn~ : (async () -> Bool noraise)?,
  observe_values_failure~ : ((String) -> Unit)?,
) -> Result[(NativeClientSavedRunState, E?), E] noraise {
  let { compiled, definition, retention, } = run
  let { result_payload_bytes, attempt, request, .. } = selection
  let reference = selection.original.reference
  let contexts = match
    publisher.original_values_result_contexts(
      compiled,
      retention,
      input.result_policy_cid,
      [],
      result_payload_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(refuse(Generation(issue)))
  }
  retain(ResultContexts(contexts))
  let authoring = match authoring() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let (intent, occurrence) = match
    publisher.original_values_publication_intent(attempt, now()) {
    Ok(value) => value
    Err(issue) => return Err(refuse(Generation(issue)))
  }
  retain(BusinessEntered(true))
  if operation.enter_business_from_original_read() is Err(issue) {
    return Err(refuse(BusinessEntry(issue)))
  }
  let stopped : Ref[NativeStoppedValuesWork?] = Ref(None)
  let pending_carrier : Ref[NativeClientValuesWorkFailure?] = Ref(None)
  let cancelled_at_turn = Ref(false)
  let debug_stop = () => {
    policy.debug_resume.bind(debug => debug.session.stop_reason)
  }
  let stopped_debug : Ref[
    (NativeClientWorkFirstStart, @host.ClientDebugPark, Bool)?,
  ] = Ref(None)
  // The combined Store lends its original Read to control operations while
  // the Values scheduler is waiting. Fence the next advance on a committed stop.
  let cooperative_turn = if store.uses_combined_publication() {
    yield_turn
  } else {
    None
  }
  let run_observation = self.installed_run_observation()
  let observe_task = run_observation.map(observer => {
    let key = publisher.observation_key()
    (ordinal, duration) => {
      let fact = match duration {
        None => ObservedTaskStart(ordinal)
        Some(elapsed) => ObservedTaskCompletion(ordinal, elapsed)
      }
      (observer.emit)(key, fact)
    }
  })
  async fn prepare_save() -> Result[NativeLocalValuesSave, E] noraise {
    let managed = match (input.borrow_managed)() {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    guard input.requirements is Some(requirements) else {
      return Err(refuse(ValuesWork(None)))
    }
    let (principal, connection) = policy.subjects()
    let opened = host.open_original_values_work(
      operation,
      principal,
      connection,
      request,
      prepared,
      compiled,
      definition,
      input.installed_contracts,
      input.values_body,
      input.fragment_body,
      input.ordered_body,
      requirements,
      managed~,
      publisher=Some(publisher),
      debug_start=policy.debug_resume.map(requested => {
        live: None,
        policy,
        requested,
        result_policy_cid: input.result_policy_cid,
        retain: input.retain_work,
      }),
      decision_store=Some(store),
      observe_task~,
      schedule_clock=match run_observation {
        Some(observer) => observer.now
        None => () => 0.0
      },
      yield_turn=async fn() noraise {
        match cooperative_turn {
          None => true
          Some(turn) => {
            let (proceed, stop_requested) = operation.with_original_run_control(
              publisher.namespace_id,
              publisher.authority.scope,
              @publication.publication_contract_identity(definition),
              turn,
            )
            cancelled_at_turn.val = stop_requested
            proceed && !stop_requested
          }
        }
      },
    )
    guard opened is Some(opened) else { return Err(refuse(ValuesWork(None))) }
    let work = match opened {
      Ok(value) => {
        (input.retain_work)(opened)
        value
      }
      Err(issue) if issue.issue is Start(CancelledBeforeStart) && issue.close() =>
        return Ok(CancelledBeforeValuesStart)
      Err(issue) if cancelled_at_turn.val &&
        issue.issue is Execution(Fenced) &&
        issue.close() => return Ok(CancelledValuesSave)
      Err(issue) => {
        // A stop reason alone is not confirmation. Retain the exact
        // parked generation only after the original driver returns cleanup.
        if issue.issue is Execution(Fenced) &&
          debug_stop() is Some(reason) &&
          issue.close() {
          match reason {
            ClosedWhilePaused(start, park) =>
              stopped_debug.val = Some((start, park, true))
            ExpiredWhilePaused(start, park) =>
              stopped_debug.val = Some((start, park, false))
            CancelledByControl => return Ok(CancelledValuesSave)
          }
          return Err(refuse(ValuesWork(Some(issue.issue))))
        }
        let first = match issue.failed_start {
          Some(_) as original => original
          None => issue.carrier_start
        }
        if first is Some(start) && issue.close() {
          stopped.val = Some({
            start,
            failure: original_values_terminal_failure(issue.issue),
            diagnostic: observe_values_failure.bind(_ => {
              original_values_budget_event(issue, publisher, start)
            }),
          })
        } else {
          (input.retain_work)(opened)
          if issue.carrier_start is Some(_) {
            pending_carrier.val = Some(issue)
          }
        }
        return Err(
          refuse(
            ValuesWork(Some(native_client_values_work_failure_issue(issue))),
          ),
        )
      }
    }
    match
      work.prepare_original_values_publication(
        publisher,
        reference,
        contexts,
        authoring,
        intent,
        occurrence,
        result_payload_bytes.to_int(),
        retain_service=Some(service => retain(RetainedService(service))),
      ) {
      Ok((pending, terminal, evidence_entries)) => {
        retain(PreparedSave(pending))
        Ok(ReadyValuesSave(pending, terminal, evidence_entries))
      }
      Err(issue) if issue.save_was_cancelled() => Ok(CancelledValuesSave)
      Err(issue) => {
        if issue is Prepare(Publication(PrepareCleanup(_, failures))) &&
          failures.any(failure => failure.return_writer is Some(_)) &&
          work.start is FirstValuesStart(start) {
          // The original writer can still have a partial payload. Close
          // returns it and its Work before reopening this terminal Read.
          operation.receiver.run_stop_after_return = Some(() => {
            self
            .with_original_read(_ => {
              self.finish_returned_run_in_original_read(
                start,
                publisher,
                reference,
                compiled,
                now(),
                returned_source_credentials=[],
              )
            })
            .bind(result => result)
            .map(_ => None)
          })
        } else if original_values_publication_capacity_failure(issue)
          is Some(failure) &&
          work.start is FirstValuesStart(start) &&
          work.close() {
          stopped.val = Some({ start, failure, diagnostic: None, })
        }
        Err(refuse(Preparation(issue)))
      }
    }
  }
  let saved = prepare_save()
  let returned = operation
    .return_business_to_original_read()
    .map(_ => retain(BusinessEntered(false)))
    .map_err(issue => refuse(BusinessReturn(issue)))
  if returned is Ok(_) &&
    saved is Err(work_issue) &&
    stopped_debug.val is Some((start, park, interrupted)) &&
    self.retain_original_work_failure_in_original_read(
      FirstValuesStart(start),
      publisher,
      reference,
      @host.client_compiled_run_result_names(compiled),
      now(),
      execution_unknown=interrupted,
      stopped_debug_park=Some(park),
      returned_source_credentials=[],
    )
    is Ok(confirmed) {
    return Ok((confirmed, Some(work_issue)))
  }
  if returned is Ok(_) &&
    saved is Err(work_issue) &&
    pending_carrier.val is Some(failure) &&
    failure.carrier_start is Some(start) &&
    self.retain_original_work_failure_in_original_read(
      FirstValuesStart(start),
      publisher,
      reference,
      @host.client_compiled_run_result_names(compiled),
      now(),
      execution_unknown=true,
      returned_source_credentials=[],
    )
    is Ok(observed) {
    failure.carrier_reconciliation_retained = true
    return Ok((observed, Some(work_issue)))
  }
  if returned is Ok(_) &&
    saved is Err(work_issue) &&
    stopped.val is Some({ start, failure, diagnostic, }) &&
    self.retain_original_work_failure_in_original_read(
      FirstValuesStart(start),
      publisher,
      reference,
      @host.client_compiled_run_result_names(compiled),
      now(),
      values_failure=Some(failure),
      returned_source_credentials=[],
    )
    is Ok(confirmed) {
    if observe_values_failure is Some(observe) && diagnostic is Some(detail) {
      observe(detail)
    }
    return Ok((confirmed, Some(work_issue)))
  }
  match saved.bind(value => returned.map(_ => value)) {
    Ok(ReadyValuesSave(pending, terminal, evidence_entries)) =>
      self
      .finish_original_local_publication(
        publisher,
        reference,
        compiled,
        pending,
        Atomic(terminal),
        evidence_entries,
        retain,
      )
      .map(value => (value, None))
      .map_err(refuse)
    Ok(CancelledBeforeValuesStart) => {
      let (principal, connection) = policy.subjects()
      let authority = self
        .admit_run_read_in_original_read(principal, connection)
        .map_err(issue => {
          refuse(
            match issue {
              RunReadUnavailable => CancelUnconfirmed
              RunReadDenied => CancelledTerminal(Journal(AuthorizationDenied))
              RunReadScope(issue) => CancelledTerminal(issue)
            },
          )
        })
      authority.bind(read => {
        let original : NativeClientOriginalRunSelection = {
          selected_rows: None,
          reference,
          request,
          definition,
          scope: publisher.authority.scope,
        }
        match
          self.restore_status_original_in_original_read(
            read,
            original,
            @env.now().to_double(),
          ) {
          Ok(Ok(state)) => Ok((state, None))
          Ok(Err(Journal(issue))) =>
            Err(refuse(CancelledTerminal(Journal(issue))))
          Ok(Err(_)) => Err(refuse(CancelUnconfirmed))
          Err(issue) => Err(refuse(CancelledTerminal(issue)))
        }
      })
    }
    Ok(CancelledValuesSave) =>
      self
      .finish_original_pure_cancelled(publisher, reference, compiled, returned_source_credentials=[])
      .map(value => (value, None))
      .map_err(refuse)
    Err(issue) => Err(issue)
  }
}

///|
/// These refusals are decided by the Result writer before publication. The
/// preparation has returned its staged payloads before this failure is saved.
fn original_values_publication_capacity_failure(
  issue : NativeOriginalValuesPublicationPreparationIssue,
) -> NativeLocalValuesTerminalFailure? {
  match issue {
    Prepare(Work(Export(Export(Output(Admission(CaptureLimit)))))) =>
      Some(
        ValuesCapacityExceeded(
          "Result publication exceeded the captured output capacity.",
        ),
      )
    Prepare(
      Publication(
        Prepare(Output(_, Preparation(PublicationCapacityExceeded(refusal)))),
      ),
    ) =>
      @local.publication_capacity_failure(refusal).map(problem => {
        ValuesCapacityExceeded(problem.1)
      })
    Prepare(Publication(Prepare(Output(_, ResultByteLimit(refusal))))) =>
      Some(
        ValuesCapacityExceeded(
          "Result publication exceeded its byte limit of \{refusal.limit}; requested \{refusal.requested} with \{refusal.available} available.",
        ),
      )
    Prepare(Publication(Prepare(Output(_, Store(Database(CapacityExceeded)))))) =>
      Some(ResultStoreCapacityExceeded)
    _ => None
  }
}

///|
/// Publish the scheduled Model's original Values result using the same
/// prepared save and terminal acknowledgement as ordinary Local execution.
fn[E] NativeLocalJournalCapture::publish_completed_original_model_values(
  self : Self,
  operation : NativeLocalStoreOperation,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  run : NativeLocalValuesRunDefinition,
  work : NativeClientValuesWork,
  models : Array[NativeClientMockModelWork],
  graphs : Array[@host.ClientInferPlanGraph],
  result_policy_cid : String,
  result_payload_bytes : Int64,
  authoring : @publication.RunEvidenceValue,
  intent : @native_publication.NativeRunPublicationIntent,
  occurrence : @native_publication.NativeRunPublicationOccurrence,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
  refuse_model : (NativeClientMockModelIssue) -> E,
  refuse : (NativeLocalValuesExecutionPublicationIssue) -> E,
) -> Result[NativeClientSavedRunState, E] {
  guard models.get(0) is Some(model) else {
    return Err(refuse_model(ForeignOriginal))
  }
  guard result_payload_bytes > 0L && result_payload_bytes <= 2147483647L else {
    return Err(refuse(Preparation(Limits)))
  }
  if !operation.receiver.borrowed_read || operation.receiver.business_pending {
    if operation.enter_business_from_original_read() is Err(issue) {
      return Err(refuse(BusinessEntry(issue)))
    }
    retain(BusinessEntered(true))
  }
  let observed = model
    .finish_model_run_observation(models, graphs)
    .map_err(refuse_model)
    .bind(_ => {
      work
      .bind_model_publication(model)
      .map_err(issue => refuse(Preparation(Invocation(issue))))
    })
  let returned = operation
    .return_business_to_original_read()
    .map(_ => retain(BusinessEntered(false)))
    .map_err(issue => refuse(BusinessReturn(issue)))
  let inputs = match observed.bind(value => returned.map(_ => value)) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let contexts = match
    publisher.original_values_result_contexts(
      run.compiled,
      run.retention,
      result_policy_cid,
      inputs,
      result_payload_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(refuse(Generation(issue)))
  }
  retain(ResultContexts(contexts))
  if operation.enter_business_from_original_read() is Err(issue) {
    return Err(refuse(BusinessEntry(issue)))
  }
  retain(BusinessEntered(true))
  self.finish_original_local_values(
    { contexts, authoring, intent, occurrence, },
    work,
    operation,
    publisher,
    reference,
    run.compiled,
    result_payload_bytes,
    retain,
    refuse,
    model=Some(model),
  )
}

///|
/// Publish completed Model Work through its original terminal.
pub fn[E] NativeLocalJournalCapture::publish_completed_original_model(
  self : Self,
  operation : NativeLocalStoreOperation,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  run : NativeLocalValuesRunDefinition,
  work : NativeCompletedOriginalModelWork,
  models : Array[NativeClientMockModelWork],
  graphs : Array[@host.ClientInferPlanGraph],
  result_payload_bytes : Int64,
  authoring : @publication.RunEvidenceValue,
  intent : @native_publication.NativeRunPublicationIntent,
  occurrence : @native_publication.NativeRunPublicationOccurrence,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
  refuse_model : (NativeClientMockModelIssue) -> E,
  refuse : (NativeLocalValuesExecutionPublicationIssue) -> E,
  refuse_file_binding~ : ((NativeClientSourcePublicationIssue) -> E)? = None,
  prepared_normalization~ : @host.ClientLocalNormalization? = None,
  saved_read~ : (() -> String, () -> Double)? = None,
) -> Result[NativeClientSavedRunState, E] {
  match work {
    ObservedOriginalModelRefusal(state) => Ok(state)
    UnresolvedOriginalModel => {
      guard restored_unknown_work(models) is Some(model) &&
        physical_equal(self, model.capture) else {
        return Err(refuse(TerminalMissing))
      }
      model
      .retain_restored_model_unknown(publisher, reference)
      .map_err(issue => refuse(TerminalRetention(issue)))
    }
    WaitingOriginalModel(_)
    | WaitingOriginalEffectReview
    | DeferredOriginalFileModelRefusal => Err(refuse(TerminalMissing))
    CompletedOriginalModelValues(values, policy) =>
      self.publish_completed_original_model_values(
        operation, publisher, reference, run, values, models, graphs, policy, result_payload_bytes,
        authoring, intent, occurrence, retain, refuse_model, refuse,
      )
    CompletedOriginalWholeModelFiles(work, generations) => {
      guard models.get(0) is Some(leader) else {
        return Err(refuse_model(ForeignOriginal))
      }
      self.publish_completed_original_model_file(
        operation,
        publisher,
        reference,
        run,
        work,
        leader,
        models,
        graphs,
        generations,
        result_payload_bytes,
        authoring,
        intent,
        occurrence,
        retain,
        refuse_model,
        refuse_file_binding.unwrap_or(issue => {
          match issue {
            Work(cause) => refuse(SourceWork(cause))
            _ => refuse(SourceGeometry)
          }
        }),
        refuse,
        prepared_normalization~,
        saved_read~,
      )
    }
  }
}

///|
pub fn NativeLocalPublisherBinding::original_values_publication_intent(
  self : Self,
  attempt : String,
  now : String,
) -> Result[
  (
    @native_publication.NativeRunPublicationIntent,
    @native_publication.NativeRunPublicationOccurrence,
  ),
  NativeLocalPublisherBindingIssue,
] {
  let fence = match self.sample_original_generation_cid() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let intent : @native_publication.NativeRunPublicationIntent = {
    namespace_id: self.namespace_id,
    authority_scope_cid: @host.client_request_authority_scope_cid(self.request),
    publication_policy_cid: self.publication_policy_cid(),
    publication_target_cid: self.target_cid,
    requested_at: now,
  }
  let occurrence : @native_publication.NativeRunPublicationOccurrence = {
    attempt_id: attempt,
    fence_cid: fence,
    external_idempotency_key: None,
    started_at: now,
    committed_at: now,
  }
  Ok((intent, occurrence))
}

///|
fn return_original_publication_to_read(
  operation : NativeLocalStoreOperation?,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
) -> Result[Unit, NativeLocalValuesExecutionPublicationIssue] {
  match operation {
    None => Ok(())
    Some(operation) =>
      operation
      .return_business_to_original_read()
      .map(_ => retain(BusinessEntered(false)))
      .map_err(issue => BusinessReturn(issue))
  }
}

///|
pub fn NativeLocalJournalCapture::finish_original_pure_cancelled(
  self : Self,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  compiled : @host.ClientCompiledRun,
  model~ : NativeClientMockModelWork? = None,
  operation~ : NativeLocalStoreOperation? = None,
  terminal_content~ : @publication_store.CapturedContentCustody? = None,
  retain~ : (NativeLocalValuesPublicationStage) -> Unit = _ => (),
  returned_source_credentials~ : Array[
    @credential_resource.NativeReturnedSourceReadGrant,
  ],
) -> Result[
  NativeClientSavedRunState,
  NativeLocalValuesExecutionPublicationIssue,
] {
  if return_original_publication_to_read(operation, retain) is Err(issue) {
    return Err(issue)
  }
  if terminal_content is Some(custody) {
    guard custody.abandon_unpublished_generated() is Ok(true) else {
      return Err(CancelUnconfirmed)
    }
    retain(AbandonedTerminalContent)
  }
  self
  .finish_cancelled_local_values_in_original_read(
    publisher,
    reference,
    compiled,
    model~,
    returned_source_credentials~,
  )
  .map_err(issue => CancelledTerminal(issue))
}

///|
pub(all) enum NativeLocalPublicationObservation {
  Atomic(NativeAtomicValuesTerminal)
  SavedRead(() -> String, () -> Double)
}

///|
fn NativeLocalPublisherBinding::observation_key(
  self : Self,
) -> @sqlite.NativeJournalObservationKey {
  {
    namespace_id: self.namespace_id,
    authority_scope_cid: self.authority.scope,
    definition_cid: @publication.publication_contract_identity(self.definition),
  }
}

///|
/// Finish the original pending Save once. Atomic Values and captured output
/// use the same acknowledgement. Separately retained output still requires
/// its original independent RunRead and receipt before recording saved state.
pub fn NativeLocalJournalCapture::finish_original_local_publication(
  self : Self,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  compiled : @host.ClientCompiledRun,
  pending : @native_publication.NativePreparedCapturedRunPublication,
  observation : NativeLocalPublicationObservation,
  evidence_entries : Int32,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
  model~ : NativeClientMockModelWork? = None,
  operation~ : NativeLocalStoreOperation? = None,
  terminal_content~ : @publication_store.CapturedContentCustody? = None,
) -> Result[
  NativeClientSavedRunState,
  NativeLocalValuesExecutionPublicationIssue,
] {
  if return_original_publication_to_read(operation, retain) is Err(issue) {
    return Err(issue)
  }
  if observation is Atomic(terminal) &&
    model is Some(work) &&
    work.resumption is Some(resumption) {
    terminal.model_claim = resumption.owner.checkpoint_claim()
  }
  retain(CommitEntered)
  let acknowledgement = pending.commit_original_local_save()
  retain(CommitObserved(acknowledgement))
  match acknowledgement {
    Published(_) => {
      if self.installed_run_observation() is Some(observer) {
        (observer.emit)(publisher.observation_key(), ObservedResultCommit)
      }
      let confirmed = match observation {
        Atomic(terminal) =>
          match terminal.observe_publication(pending, evidence_entries) {
            Some(Ok((saved, receipt))) => {
              retain(ObservedReceipt(receipt))
              Ok((saved, receipt))
            }
            Some(Err(issue)) => Err(TerminalObservation(issue))
            None => Err(TerminalMissing)
          }
        SavedRead(now, retained_at) => {
          let authority = publisher.authority
          authority.host
          .observe_publication_run_state(
            publisher,
            pending,
            now(),
            evidence_entries,
            16,
            1000,
          )
          .map_err(issue => TerminalObservation(issue))
          .bind(receipt => {
            retain(ObservedReceipt(receipt))
            self
            .retain_observed_run_state_in_original_read(
              authority.principal,
              authority.connection,
              reference,
              publisher.request,
              receipt,
              retained_at(),
            )
            .map_err(issue => TerminalRetention(issue))
            .map(saved => (saved, receipt))
          })
        }
      }
      confirmed.map(pair => {
        let (saved, receipt) = pair
        if model is Some(_) && publisher.operation is Some(owner) {
          owner.receiver.model_values_stop = Some({
            reference,
            observed: receipt,
            after_store_return: terminal_content is Some(_),
          })
        }
        saved
      })
    }
    RecordedIndexOnly(_) => Err(ConfirmedIndexOnly)
    SaveCancellationConfirmed =>
      self.finish_original_pure_cancelled(
        publisher,
        reference,
        compiled,
        model~,
        terminal_content~,
        retain~,
        returned_source_credentials=match observation {
          Atomic(terminal) => terminal.returned_source_credentials
          SavedRead(_, _) => []
        },
      )
    SaveCancellationCleanupPending => Err(CancelUnconfirmed)
    SaveOutcomeUnconfirmed(issue) => Err(Commit(issue))
  }
}

///|
priv struct NativeLocalSourcePublicationAttempt {
  intent : @native_publication.NativeRunPublicationIntent
  occurrence : @native_publication.NativeRunPublicationOccurrence
  generations : Array[String]
  limits : @host.PublicationOutputExportLimits
  evidence_entries : Int32
}

///|
fn prepare_original_resident_source_publication(
  entry : NativeLocalResidentSourceEntry,
  publisher : NativeLocalPublisherBinding,
  result_payload_bytes : Int64,
  attempt : String,
  now : () -> String,
) -> Result[
  NativeLocalSourcePublicationAttempt,
  NativeLocalValuesExecutionPublicationIssue,
] {
  guard @local.installed_managed_capture_publication_geometry_original(
      entry.managed,
      entry.prepared,
      entry.original.request,
    )
    is Some((graph, _, _, evidence_entries)) &&
    result_payload_bytes > 0L &&
    result_payload_bytes <= 2147483647L &&
    @local.installed_managed_publication_limits(
      entry.managed,
      entry.prepared,
      result_payload_bytes.to_int(),
    )
    is Some(limits) else {
    return Err(SourceGeometry)
  }
  let (intent, occurrence) = match
    publisher.original_values_publication_intent(attempt, now()) {
    Ok(value) => value
    Err(issue) => return Err(Generation(issue))
  }
  let generations = []
  for _ in 0..<@strategy.graph_result_count(graph) {
    match publisher.sample_original_generation_cid() {
      Ok(value) => generations.push(value)
      Err(issue) => return Err(Generation(issue))
    }
  }
  Ok({ intent, occurrence, generations, limits, evidence_entries, })
}

///|
fn NativeLocalSourcePublicationAttempt::prepare(
  self : Self,
  work : NativeClientSourceWork,
  publisher : NativeLocalPublisherBinding,
  terminal : NativeAtomicValuesTerminal,
  run : NativeLocalValuesRunDefinition,
  result_payload_bytes : Int64,
  authoring : @publication.RunEvidenceValue,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
) -> Result[
  @native_publication.NativePreparedCapturedRunPublication,
  NativeLocalSourceSavePreparationIssue,
] {
  work.prepare_local_publication(
    publisher,
    terminal,
    run.retention,
    self.generations[:],
    result_payload_bytes,
    authoring,
    self.intent,
    self.occurrence,
    self.limits,
    65536,
    8192,
    64,
    retain,
  )
}

///|
priv struct NativeLocalSourcePublicationWork {
  saved : Result[
    (@native_publication.NativePreparedCapturedRunPublication, Int32),
    NativeLocalValuesExecutionPublicationIssue,
  ]
  stopped_source : NativeLocalFailedSourceWork?
  content : @publication_store.CapturedContentCustody?
}

///|
async fn NativeLocalJournalCapture::drive_original_local_source_publication(
  self : Self,
  run : NativeLocalValuesRunDefinition,
  operation : NativeLocalStoreOperation,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  now : () -> String,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
  drive : async (NativeAtomicValuesTerminal) -> NativeLocalSourcePublicationWork noraise,
  stop~ : (() -> Unit)? = None,
) -> Result[
  (NativeClientSavedRunState, NativeLocalValuesExecutionPublicationIssue?),
  NativeLocalValuesExecutionPublicationIssue,
] noraise {
  let terminal = publisher.atomic_values_terminal(reference)
  retain(BusinessEntered(true))
  if operation.enter_business_from_original_read() is Err(issue) {
    return Err(BusinessEntry(issue))
  }
  let ({ saved, stopped_source, content, }, stop_requested) = operation.with_original_run_control(
    publisher.namespace_id,
    publisher.authority.scope,
    @publication.publication_contract_identity(run.definition),
    () => drive(terminal),
    stop~,
  )
  let managed_return = stopped_source.map(source => {
    @local.retire_installed_managed_run(source.managed)
  })
  if operation.return_business_to_original_read() is Err(issue) {
    return match saved {
      Err(primary) => Err(primary)
      Ok(_) => Err(BusinessReturn(issue))
    }
  }
  retain(BusinessEntered(false))
  if saved is Err(issue) &&
    stopped_source is Some(source) &&
    managed_return is Some(returned) &&
    finish_stopped_source_execution(operation, source.managed, returned) {
    return self.finish_closed_original_source_in_original_read(
      source,
      publisher,
      reference,
      run.compiled,
      now,
      stop_requested,
      Some(issue),
      values_failure=original_file_result_store_capacity_failure(issue),
    )
  }
  match saved {
    Ok((pending, evidence_entries)) =>
      self
      .finish_original_local_publication(
        publisher,
        reference,
        run.compiled,
        pending,
        Atomic(terminal),
        evidence_entries,
        retain,
        terminal_content=content,
      )
      .map(value => (value, None))
    Err(
      SourceSave(
        Prepare(CapturedPublication(Prepare(Output(_, SaveCancelled)))),
      )
      | Preparation(Prepare(Publication(Prepare(Output(_, SaveCancelled))))),
    ) =>
      self
      .finish_original_pure_cancelled(
        publisher,
        reference,
        run.compiled,
        terminal_content=content,
        retain~,
        returned_source_credentials=terminal.returned_source_credentials,
      )
      .map(value => (value, None))
    Err(issue) => Err(issue)
  }
}

///|
fn finish_stopped_source_execution(
  operation : NativeLocalStoreOperation,
  managed : @local.ClientInstalledManagedRun,
  returned : Result[Unit, @local.ClientInstalledManagedRunIssue],
) -> Bool {
  match returned {
    Ok(_) => true
    Err(Resource(Unavailable)) =>
      (
        operation.source_execution_retired() ||
        operation.retire_source_execution_in_original_read() is Ok(_)
      ) &&
      @local.retire_installed_managed_run(managed) is Ok(_)
    Err(_) => false
  }
}

///|
/// The Store releases its original Read before any DuckDB callback waits.
/// Preparation, close duties and terminal publication retain that same Run.
async fn NativeLocalJournalCapture::publish_original_resident_source(
  self : Self,
  entry : NativeLocalResidentSourceEntry,
  run : NativeLocalValuesRunDefinition,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  result_payload_bytes : Int64,
  attempt : String,
  authoring : @publication.RunEvidenceValue,
  now : () -> String,
  compute : @resident.ResidentCooperativeCompute?,
  original : NativeLocalResidentSourceRun,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
  yield_turn : async () -> Bool noraise,
) -> Result[
  (NativeClientSavedRunState, NativeLocalValuesExecutionPublicationIssue?),
  NativeLocalValuesExecutionPublicationIssue,
] noraise {
  let staged = match
    prepare_original_resident_source_publication(
      entry, publisher, result_payload_bytes, attempt, now,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  self.drive_original_local_source_publication(
    run,
    operation,
    publisher,
    reference,
    now,
    retain,
    terminal => {
      let opened = entry.open(attempt, now, store)
      original.retain_work(opened)
      let mut stopped_source = None
      let saved = match opened {
        Err(issue) => Err(SourceWork(issue))
        Ok(work) =>
          match work.execute_compute_cooperative(compute, yield_turn) {
            Ok(_) => {
              let prepared = staged.prepare(
                work, publisher, terminal, run, result_payload_bytes, authoring,
                retain,
              )
              // Publication children return before the failed Source work.
              if prepared
                is Err(
                  Prepare(CapturedPublication(PrepareCleanup(_, failures))),
                ) &&
                failures.any(failure => failure.return_writer is Some(_)) &&
                work.original_start is Some(start) {
                original.acquisition_failure = Some(
                  self.defer_late_source_failure(
                    operation,
                    {
                      start,
                      managed: entry.managed,
                      failure: None,
                      placed: false,
                      cancel_only: false,
                      // Resident DuckDB does not borrow HTTP Source credentials.
                      returned_source_credentials: [],
                    },
                    publisher,
                    reference,
                    run.compiled,
                    now,
                  ),
                )
              }
              prepared.map_err(issue => SourceSave(issue))
            }
            Err(failure) => {
              let (issue, finish_stopped, diagnostic) = match failure {
                Acquisition(issue) => (issue, true, None)
                // The original start fence can observe a cancellation from
                // another process. Re-read the saved control after return.
                Progress(
                  OriginalOperation(Start(NeedsOriginalReconciliation)) as issue,
                ) => (issue, true, None)
                Progress(issue) => {
                  let diagnostic = match source_compute_import_limit(issue) {
                    Some(refusal) => Some(refusal)
                    None => resident_source_search_limit(issue)
                  }
                  (
                    issue,
                    diagnostic is Some(_) ||
                    resident_source_compute_data_rejected(issue) ||
                    original_source_compute_failed(
                      issue,
                      @strategy.captured_dag_failure(
                        work.owner.execution_graph(),
                      ),
                    ),
                    diagnostic,
                  )
                }
              }
              if finish_stopped && work.original_start is Some(start) {
                let source : NativeLocalFailedSourceWork = {
                  start,
                  managed: entry.managed,
                  failure: diagnostic,
                  placed: false,
                  cancel_only: false,
                  // Resident DuckDB does not borrow HTTP Source credentials.
                  returned_source_credentials: [],
                }
                if work.close() {
                  original.work = None
                  stopped_source = Some(source)
                } else {
                  original.acquisition_failure = Some(
                    self.defer_late_source_failure(
                      operation,
                      source,
                      publisher,
                      reference,
                      run.compiled,
                      now,
                    ),
                  )
                }
              }
              Err(SourceWork(issue))
            }
          }
      }
      {
        saved: saved.map(pending => (pending, staged.evidence_entries)),
        stopped_source,
        content: None,
      }
    },
  )
}

///|
/// Both File writers use the Result Store. A preparation refusal has
/// returned staged payloads. A cleanup or commit issue must keep its fence.
fn original_file_result_store_capacity_failure(
  issue : NativeLocalValuesExecutionPublicationIssue,
) -> NativeLocalValuesTerminalFailure? {
  match issue {
    SourceSave(
      Prepare(
        CapturedPublication(
          Prepare(Output(_, Store(Database(CapacityExceeded)))),
        ),
      ),
    )
    | Preparation(
      Prepare(
        Publication(Prepare(Output(_, Store(Database(CapacityExceeded))))),
      ),
    ) => Some(ResultStoreCapacityExceeded)
    _ => None
  }
}

///|
async fn NativeLocalJournalCapture::publish_original_local_file(
  self : Self,
  host : NativeLocalHostConnection,
  entry : NativeClientRelationFileWorkEntry,
  run : NativeLocalValuesRunDefinition,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  publisher : NativeLocalPublisherBinding,
  selection : NativeLocalValuesRunSelection,
  normalization : @host.ClientLocalNormalization,
  generations : Array[String],
  authoring : @publication.RunEvidenceValue,
  now : () -> String,
  original : NativeLocalFileRun,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
  stop : (() -> Unit)?,
  yield_turn : async () -> Bool noraise,
) -> Result[
  (NativeClientSavedRunState, NativeLocalValuesExecutionPublicationIssue?),
  NativeLocalValuesExecutionPublicationIssue,
] noraise {
  let (intent, occurrence) = match
    publisher.original_pure_publication_intent(selection.attempt, now()) {
    Ok(value) => value
    Err(issue) => return Err(Generation(issue))
  }
  self.drive_original_local_source_publication(
    run,
    operation,
    publisher,
    selection.original.reference,
    now,
    retain,
    terminal => {
      let opened = host.open_original_managed_relation_files_source_work(
        operation,
        entry,
        selection.attempt,
        16,
        100000,
        now,
        decision_store=Some(store),
        keyed_publisher=Some(publisher),
        project_file_site=original.project_site,
        yield_turn~,
        select_placed=original.select_placed_task(publisher, intent, occurrence),
        compute_engine=original.compute,
      )
      let mut stopped_source = match opened {
        Ok(_) => None
        Err(failure) => {
          let stopped = failure.take_closed_acquisition()
          if failure.failed_acquisition is Some(source) {
            original.acquisition_failure = Some(
              self.defer_late_source_failure(
                operation,
                source,
                publisher,
                selection.original.reference,
                run.compiled,
                now,
              ),
            )
            failure.failed_acquisition = None
          }
          stopped
        }
      }
      if stopped_source is None {
        original.retain_work(opened)
      }
      let custody = Ref(None)
      let saved = opened
        .map_err(failure => SourceWork(failure.issue()))
        .bind(work => {
          if work.plan is TerminalFileExecution(_) {
            return work.prepare_terminal_source_publication(
              publisher,
              run,
              selection.result_payload_bytes,
              normalization,
              authoring,
              intent,
              occurrence,
              terminal,
              retain,
              custody,
            )
          }
          guard selection.result_payload_bytes > 0L &&
            selection.result_payload_bytes <= 2147483647L &&
            work.publication_limits(selection.result_payload_bytes.to_int())
            is Some((_, limits)) &&
            work.publication_entry_limits() is Some((_, evidence_entries)) else {
            return Err(SourceGeometry)
          }
          work
          .prepare_original_local_file_publication(
            publisher,
            normalization,
            run,
            generations,
            selection.result_payload_bytes,
            authoring,
            intent,
            occurrence,
            limits,
            retain,
            terminal=Some(terminal),
          )
          .map(value => {
            terminal.observe_source_return(
              work,
              work.retire_sealed_file_execution(),
            )
            (value, evidence_entries)
          })
        })
      if saved is Err(issue) &&
        opened is Ok(work) &&
        work.start is FirstValuesStart(start) {
        let start_fenced = work.access.base.primary
          is Some(Start(NeedsOriginalReconciliation))
        let capacity_failure = original_file_result_store_capacity_failure(
          issue,
        )
        let managed = match (work.access.source, issue) {
          (
            ManagedRelationFiles(owner, _)
            | ManagedWholeRelationFiles(owner, _),
            _,
          ) if capacity_failure is Some(_) => Some(owner)
          (ManagedRelationFiles(owner, _), _) if work.placed_execution =>
            Some(owner)
          (
            ManagedRelationFiles(owner, _)
            | ManagedWholeRelationFiles(owner, _),
            _,
          ) if start_fenced => Some(owner)
          (
            ManagedRelationFiles(owner, _),
            SourceSave(
              Prepare(CapturedPublication(PrepareCleanup(_, failures))),
            ),
          )
          | (
            ManagedWholeRelationFiles(owner, _),
            Preparation(Prepare(Publication(PrepareCleanup(_, failures)))),
          ) if failures.any(failure => failure.return_writer is Some(_)) =>
            Some(owner)
          _ => None
        }
        if managed is Some(managed) {
          let source : NativeLocalFailedSourceWork = {
            start,
            managed,
            failure: None,
            placed: work.placed_execution,
            cancel_only: false,
            returned_source_credentials: work.returned_source_credentials,
          }
          if (start_fenced || capacity_failure is Some(_)) &&
            !work.placed_execution &&
            custody.val is None &&
            work.close() {
            original.work = None
            stopped_source = Some(source)
          } else {
            original.acquisition_failure = Some(
              self.defer_late_source_failure(
                operation,
                source,
                publisher,
                selection.original.reference,
                run.compiled,
                now,
                values_failure=capacity_failure,
                observe_capacity_failure=capacity_failure.map(_ => {
                  state => retain(ObservedCapacityFailure(state))
                }),
              ),
            )
          }
        }
      }
      { saved, stopped_source, content: custody.val, }
    },
    stop~,
  )
}

///|
let file_publication_contract_limits : (Int32, Int32, Int32) = (65536, 8192, 64)

///|
pub fn NativeClientRelationFileWork::prepare_original_local_file_publication(
  self : Self,
  publisher : NativeLocalPublisherBinding,
  normalization : @host.ClientLocalNormalization,
  run : NativeLocalValuesRunDefinition,
  generations : Array[String],
  maximum_payload : Int64,
  authoring : @publication.RunEvidenceValue,
  intent : @native_publication.NativeRunPublicationIntent,
  occurrence : @native_publication.NativeRunPublicationOccurrence,
  limits : @host.PublicationOutputExportLimits,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
  model~ : NativeClientMockModelWork? = None,
  terminal~ : NativeAtomicValuesTerminal? = None,
) -> Result[
  @native_publication.NativePreparedCapturedRunPublication,
  NativeLocalValuesExecutionPublicationIssue,
] {
  let (max_wire_bytes, max_nodes, max_depth) = file_publication_contract_limits
  let (_, _, _, _, input, policy) = match
    self.publication_invocation(max_wire_bytes, max_nodes, max_depth) {
    Ok(value) => value
    Err(issue) => return Err(SourceWork(issue))
  }
  let content = match self.model_content_result_binding() {
    Ok(value) => value
    Err(issue) => return Err(SourceWork(issue))
  }
  let results = match
    original_source_result_contexts(
      run.compiled,
      run.definition,
      run.retention,
      policy,
      input,
      intent,
      generations[:],
      maximum_payload,
      content~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(SourceSave(ResultContexts(issue)))
  }
  retain(ResultContexts(results))
  let service = match
    self.install_publication_service(
      publisher.store,
      publisher.namespace_id,
      _ => publisher.current(),
      max_wire_bytes,
      max_nodes,
      max_depth,
      request_authorize=Some((context, facts) => {
        publisher.authorize_request(context, facts)
      }),
      terminal~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(SourceSave(PublicationService(issue)))
  }
  retain(RetainedService(service))
  match
    self.prepare_local_publication(
      service,
      results,
      normalization,
      authoring,
      intent,
      occurrence,
      limits,
      max_wire_bytes,
      max_nodes,
      max_depth,
      model_leader=model,
    ) {
    Ok(value) => {
      retain(PreparedSave(value))
      Ok(value)
    }
    Err(issue) => Err(SourceSave(Prepare(issue)))
  }
}

///|
priv struct NativeLocalValuesPublicationAttempt {
  contexts : Array[@native_publication.NativeCapturedResultPublicationContext]
  authoring : @publication.RunEvidenceValue
  intent : @native_publication.NativeRunPublicationIntent
  occurrence : @native_publication.NativeRunPublicationOccurrence
}

///|
fn[E] NativeLocalJournalCapture::finish_original_local_values(
  self : Self,
  staged : NativeLocalValuesPublicationAttempt,
  work : NativeClientValuesWork,
  operation : NativeLocalStoreOperation,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  compiled : @host.ClientCompiledRun,
  result_payload_bytes : Int64,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
  refuse : (NativeLocalValuesExecutionPublicationIssue) -> E,
  model~ : NativeClientMockModelWork? = None,
) -> Result[NativeClientSavedRunState, E] {
  let return_original_read = () => {
    operation
    .return_business_to_original_read()
    .map(_ => retain(BusinessEntered(false)))
    .map_err(issue => refuse(BusinessReturn(issue)))
  }
  let (pending, terminal, evidence_entries) = match
    work.prepare_original_values_publication(
      publisher,
      reference,
      staged.contexts,
      staged.authoring,
      staged.intent,
      staged.occurrence,
      result_payload_bytes.to_int(),
      model_leader=model,
      retain_service=Some(service => retain(RetainedService(service))),
    ) {
    Ok(value) => value
    Err(issue) if issue.save_was_cancelled() =>
      return return_original_read().bind(_ => {
        self
        .finish_original_pure_cancelled(
          publisher,
          reference,
          compiled,
          model~,
          returned_source_credentials=[],
        )
        .map_err(refuse)
      })
    Err(issue) => {
      let returned = return_original_read()
      if returned is Ok(_) &&
        original_values_publication_capacity_failure(issue) is Some(failure) {
        self.defer_model_result_capacity_failure(
          operation,
          work.start,
          publisher,
          reference,
          compiled,
          failure,
          retain,
          returned_source_credentials=[],
        )
      }
      return Err(refuse(Preparation(issue)))
    }
  }
  retain(PreparedSave(pending))
  if return_original_read() is Err(issue) {
    return Err(issue)
  }
  self
  .finish_original_local_publication(
    publisher,
    reference,
    compiled,
    pending,
    Atomic(terminal),
    evidence_entries,
    retain,
    model~,
  )
  .map_err(refuse)
}

///|
/// A settled Model can still fail to prepare its Result. Record that refusal
/// only after the original Model and its Values or File Work have returned.
fn NativeLocalJournalCapture::defer_model_result_capacity_failure(
  self : Self,
  operation : NativeLocalStoreOperation,
  start : NativeValuesWorkStart,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  compiled : @host.ClientCompiledRun,
  failure : NativeLocalValuesTerminalFailure,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
  returned_source_credentials~ : Array[
    @credential_resource.NativeReturnedSourceReadGrant,
  ],
) -> Unit {
  guard operation.receiver.run_stop_after_return is None else { return }
  operation.receiver.run_stop_after_return = Some(() => {
    let observed_at = match start {
      FirstValuesStart(_) | ResumedTargetReadValuesStart(_) =>
        @values.epoch_milliseconds_timestamp(@env.now().reinterpret_as_int64()).unwrap_or(
          "",
        )
      ResumedModelValuesStart(original) => (original.clock)()
    }
    self
    .with_original_read(_ => {
      self
      .retain_original_work_failure_in_original_read(
        start,
        publisher,
        reference,
        @host.client_compiled_run_result_names(compiled),
        observed_at,
        values_failure=Some(failure),
        returned_source_credentials~,
      )
      .map(saved => retain(ObservedCapacityFailure(saved)))
    })
    .bind(value => value)
    .map(_ => None)
  })
}

///|
fn NativeLocalPublisherBinding::original_pure_publication_intent(
  self : Self,
  attempt : String,
  now : String,
) -> Result[
  (
    @native_publication.NativeRunPublicationIntent,
    @native_publication.NativeRunPublicationOccurrence,
  ),
  NativeLocalPublisherBindingIssue,
] {
  self.original_values_publication_intent(attempt, now)
}
