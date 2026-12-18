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
  SourceGeometry
  SourceWork(NativeClientSourceWorkIssue)
  SourceSave(NativeLocalSourceSavePreparationIssue)
  TerminalObservation(NativeLocalObservedRunStateIssue)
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
) -> Result[NativeClientSavedRunState, E] noraise {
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
    publisher.original_pure_publication_intent(attempt, now()) {
    Ok(value) => value
    Err(issue) => return Err(refuse(Generation(issue)))
  }
  let return_original_read = () => {
    operation
    .return_business_to_original_read()
    .map(_ => retain(BusinessEntered(false)))
    .map_err(issue => refuse(BusinessReturn(issue)))
  }
  retain(BusinessEntered(true))
  if operation.enter_business_from_original_read() is Err(issue) {
    return Err(refuse(BusinessEntry(issue)))
  }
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
    decision_store=Some(store),
  )
  guard opened is Some(opened) else { return Err(refuse(ValuesWork(None))) }
  (input.retain_work)(opened)
  let work = match opened {
    Ok(value) => value
    Err(issue) =>
      return Err(
        refuse(ValuesWork(Some(native_client_values_work_failure_issue(issue)))),
      )
  }
  let (pending, terminal, evidence_entries) = match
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
    Ok(value) => value
    Err(issue) if issue.save_was_cancelled() =>
      return return_original_read().bind(_ => {
        self
        .finish_original_pure_cancelled(publisher, reference, compiled)
        .map_err(refuse)
      })
    Err(issue) => return Err(refuse(Preparation(issue)))
  }
  retain(PreparedSave(pending))
  if return_original_read() is Err(issue) {
    return Err(issue)
  }
  self
  .finish_original_pure_publication(
    publisher, reference, compiled, pending, terminal, evidence_entries, retain,
  )
  .map_err(refuse)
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
fn NativeLocalJournalCapture::finish_original_pure_cancelled(
  self : Self,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  compiled : @host.ClientCompiledRun,
) -> Result[
  NativeClientSavedRunState,
  NativeLocalValuesExecutionPublicationIssue,
] {
  self
  .finish_cancelled_local_values_in_original_read(
    publisher, reference, compiled,
  )
  .map_err(issue => CancelledTerminal(issue))
}

///|
fn NativeLocalJournalCapture::finish_original_pure_publication(
  self : Self,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  compiled : @host.ClientCompiledRun,
  pending : @native_publication.NativePreparedCapturedRunPublication,
  terminal : NativeAtomicValuesTerminal,
  evidence_entries : Int32,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
) -> Result[
  NativeClientSavedRunState,
  NativeLocalValuesExecutionPublicationIssue,
] {
  retain(CommitEntered)
  let acknowledgement = pending.commit_original_local_save()
  retain(CommitObserved(acknowledgement))
  match acknowledgement {
    Published(_) =>
      match terminal.observe_publication(pending, evidence_entries) {
        Some(Ok((saved, receipt))) => {
          retain(ObservedReceipt(receipt))
          Ok(saved)
        }
        Some(Err(issue)) => Err(TerminalObservation(issue))
        None => Err(TerminalMissing)
      }
    RecordedIndexOnly(_) => Err(ConfirmedIndexOnly)
    SaveCancellationConfirmed =>
      self.finish_original_pure_cancelled(publisher, reference, compiled)
    SaveCancellationCleanupPending => Err(CancelUnconfirmed)
    SaveOutcomeUnconfirmed(issue) => Err(Commit(issue))
  }
}

///|
priv struct NativeLocalSourcePublicationAttempt {
  intent : @native_publication.NativeRunPublicationIntent
  occurrence : @native_publication.NativeRunPublicationOccurrence
  terminal : NativeAtomicValuesTerminal
  generations : Array[String]
  limits : @host.PublicationOutputExportLimits
  evidence_entries : Int32
}

///|
fn begin_original_local_source_publication(
  entry : NativeLocalResidentSourceEntry,
  operation : NativeLocalStoreOperation,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  result_payload_bytes : Int64,
  attempt : String,
  now : () -> String,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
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
    publisher.original_pure_publication_intent(attempt, now()) {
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
  let terminal = publisher.atomic_values_terminal(reference)
  retain(BusinessEntered(true))
  if operation.enter_business_from_original_read() is Err(issue) {
    return Err(BusinessEntry(issue))
  }
  Ok({ intent, occurrence, terminal, generations, limits, evidence_entries, })
}

///|
fn NativeLocalSourcePublicationAttempt::prepare(
  self : Self,
  work : NativeClientSourceWork,
  publisher : NativeLocalPublisherBinding,
  run : NativeLocalValuesRunDefinition,
  result_payload_bytes : Int64,
  authoring : @publication.RunEvidenceValue,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
) -> Result[
  @native_publication.NativePreparedCapturedRunPublication,
  NativeLocalValuesExecutionPublicationIssue,
] {
  work
  .prepare_local_publication(
    publisher,
    self.terminal,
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
  .map_err(issue => SourceSave(issue))
}

///|
fn NativeLocalJournalCapture::finish_original_local_source(
  self : Self,
  saved : Result[
    (@native_publication.NativePreparedCapturedRunPublication, Int32),
    NativeLocalValuesExecutionPublicationIssue,
  ],
  run : NativeLocalValuesRunDefinition,
  operation : NativeLocalStoreOperation,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  terminal : NativeAtomicValuesTerminal,
  now : () -> String,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
  stopped_source : (
    NativeClientWorkFirstStart,
    @local.ClientInstalledManagedRun,
  )?,
) -> Result[
  NativeClientSavedRunState,
  NativeLocalValuesExecutionPublicationIssue,
] {
  let managed_return = stopped_source.map(source => {
    @local.retire_installed_managed_run(source.1)
  })
  if operation.return_business_to_original_read() is Err(issue) {
    return match saved {
      Err(primary) => Err(primary)
      Ok(_) => Err(BusinessReturn(issue))
    }
  }
  retain(BusinessEntered(false))
  if stopped_source is Some((start, managed)) {
    let returned = match managed_return {
      Some(Ok(_)) => true
      Some(Err(Resource(Unavailable))) =>
        operation.retire_source_execution_in_original_read() is Ok(_) &&
        @local.retire_installed_managed_run(managed) is Ok(_)
      _ => false
    }
    if returned {
      // Keep the original acquisition refusal as the caller's outcome. A
      // failed or unknown Journal acknowledgement never invents a terminal.
      self.retain_original_source_failure_in_original_read(
        start,
        publisher,
        reference,
        run.compiled,
        now(),
      )
      |> ignore
    }
  }
  self.finish_original_local_source_save(
    saved,
    publisher,
    reference,
    run.compiled,
    terminal,
    retain,
  )
}

///|
fn NativeLocalJournalCapture::finish_original_local_source_save(
  self : Self,
  saved : Result[
    (@native_publication.NativePreparedCapturedRunPublication, Int32),
    NativeLocalValuesExecutionPublicationIssue,
  ],
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  compiled : @host.ClientCompiledRun,
  terminal : NativeAtomicValuesTerminal,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
) -> Result[
  NativeClientSavedRunState,
  NativeLocalValuesExecutionPublicationIssue,
] {
  match saved {
    Ok((pending, evidence_entries)) =>
      self.finish_original_pure_publication(
        publisher, reference, compiled, pending, terminal, evidence_entries, retain,
      )
    Err(
      SourceSave(
        Prepare(CapturedPublication(Prepare(Output(_, SaveCancelled)))),
      ),
    ) => self.finish_original_pure_cancelled(publisher, reference, compiled)
    Err(issue) => Err(issue)
  }
}

///|
/// The Store releases its original Read before any DuckDB callback waits.
/// Preparation, close duties and terminal publication retain that same Run.
pub async fn NativeLocalJournalCapture::publish_original_local_source(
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
  retain_work : (Result[NativeClientSourceWork, NativeClientSourceWorkIssue]) -> Unit,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
) -> Result[
  NativeClientSavedRunState,
  NativeLocalValuesExecutionPublicationIssue,
] noraise {
  let staged = match
    begin_original_local_source_publication(
      entry, operation, publisher, reference, result_payload_bytes, attempt, now,
      retain,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let opened = entry.open(attempt, now, store)
  retain_work(opened)
  let mut stopped_source = None
  let saved = match opened {
    Err(issue) => Err(SourceWork(issue))
    Ok(work) =>
      match work.execute_compute_cooperative(compute) {
        Ok(_) =>
          staged.prepare(
            work, publisher, run, result_payload_bytes, authoring, retain,
          )
        Err(Acquisition(issue)) => {
          if work.original_start is Some(start) && work.close() {
            stopped_source = Some((start, entry.managed))
          }
          Err(SourceWork(issue))
        }
        Err(Progress(issue)) => Err(SourceWork(issue))
      }
  }
  self.finish_original_local_source(
    saved.map(pending => (pending, staged.evidence_entries)),
    run,
    operation,
    publisher,
    reference,
    staged.terminal,
    now,
    retain,
    stopped_source,
  )
}

///|
fn NativeLocalJournalCapture::publish_original_local_file(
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
  retain_work : (
    Result[NativeClientRelationFileWork, NativeClientRelationFileWorkFailure],
  ) -> Unit,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
) -> Result[
  NativeClientSavedRunState,
  NativeLocalValuesExecutionPublicationIssue,
] {
  let (intent, occurrence) = match
    publisher.original_pure_publication_intent(selection.attempt, now()) {
    Ok(value) => value
    Err(issue) => return Err(Generation(issue))
  }
  let terminal = publisher.atomic_values_terminal(selection.original.reference)
  retain(BusinessEntered(true))
  if operation.enter_business_from_original_read() is Err(issue) {
    return Err(BusinessEntry(issue))
  }
  let opened = host.open_original_managed_relation_files_source_work(
    operation,
    entry,
    selection.attempt,
    16,
    100000,
    now,
    decision_store=Some(store),
  )
  let stopped_source = match opened {
    Ok(_) => None
    Err(failure) => failure.take_closed_acquisition()
  }
  if stopped_source is None {
    retain_work(opened)
  }
  let saved = opened
    .map_err(failure => SourceWork(failure.issue()))
    .bind(work => {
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
        terminal,
        normalization,
        run,
        generations,
        selection.result_payload_bytes,
        authoring,
        intent,
        occurrence,
        limits,
        retain,
      )
      .map(value => (value, evidence_entries))
    })
  self.finish_original_local_source(
    saved,
    run,
    operation,
    publisher,
    selection.original.reference,
    terminal,
    now,
    retain,
    stopped_source,
  )
}

///|
fn NativeClientRelationFileWork::prepare_original_local_file_publication(
  self : Self,
  publisher : NativeLocalPublisherBinding,
  terminal : NativeAtomicValuesTerminal,
  normalization : @host.ClientLocalNormalization,
  run : NativeLocalValuesRunDefinition,
  generations : Array[String],
  maximum_payload : Int64,
  authoring : @publication.RunEvidenceValue,
  intent : @native_publication.NativeRunPublicationIntent,
  occurrence : @native_publication.NativeRunPublicationOccurrence,
  limits : @host.PublicationOutputExportLimits,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
) -> Result[
  @native_publication.NativePreparedCapturedRunPublication,
  NativeLocalValuesExecutionPublicationIssue,
] {
  let (_, _, _, _, input, policy) = match
    self.publication_invocation(65536, 8192, 64) {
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
      65536,
      8192,
      64,
      request_authorize=Some((context, facts) => {
        publisher.authorize_request(context, facts)
      }),
      terminal=Some(terminal),
    ) {
    Ok(value) => value
    Err(issue) => return Err(SourceSave(PublicationService(issue)))
  }
  retain(RetainedService(service))
  match
    self.prepare_local_publication(
      service, results, normalization, authoring, intent, occurrence, limits, 65536,
      8192, 64,
    ) {
    Ok(value) => {
      retain(PreparedSave(value))
      Ok(value)
    }
    Err(issue) => Err(SourceSave(Prepare(issue)))
  }
}
