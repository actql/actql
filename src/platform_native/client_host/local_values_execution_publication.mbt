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
fn[E] NativeLocalJournalCapture::publish_original_local_values(
  self : Self,
  operation : NativeLocalStoreOperation,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  compiled : @host.ClientCompiledRun,
  retention : @publication.PublicationContract,
  policy_cid : String,
  result_payload_bytes : Int64,
  attempt : String,
  authoring : () -> Result[@publication.RunEvidenceValue, E],
  now : () -> String,
  open_work : () -> Result[NativeClientValuesWork, E],
  retain : (NativeLocalValuesPublicationStage) -> Unit,
  refuse : (NativeLocalValuesExecutionPublicationIssue) -> E,
) -> Result[NativeClientSavedRunState, E] {
  let contexts = match
    publisher.original_values_result_contexts(
      compiled,
      retention,
      policy_cid,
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
  let work = match open_work() {
    Ok(value) => value
    Err(issue) => return Err(issue)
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
  staged : NativeLocalSourcePublicationAttempt,
  saved : Result[
    @native_publication.NativePreparedCapturedRunPublication,
    NativeLocalValuesExecutionPublicationIssue,
  ],
  run : NativeLocalValuesRunDefinition,
  operation : NativeLocalStoreOperation,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
) -> Result[
  NativeClientSavedRunState,
  NativeLocalValuesExecutionPublicationIssue,
] {
  if operation.return_business_to_original_read() is Err(issue) {
    return match saved {
      Err(primary) => Err(primary)
      Ok(_) => Err(BusinessReturn(issue))
    }
  }
  retain(BusinessEntered(false))
  match saved {
    Ok(pending) =>
      self.finish_original_pure_publication(
        publisher,
        reference,
        run.compiled,
        pending,
        staged.terminal,
        staged.evidence_entries,
        retain,
      )
    Err(
      SourceSave(
        Prepare(CapturedPublication(Prepare(Output(_, SaveCancelled)))),
      ),
    ) => self.finish_original_pure_cancelled(publisher, reference, run.compiled)
    Err(issue) => Err(issue)
  }
}

///|
/// Synchronous physical execution for the same installed Local Source Run.
pub fn NativeLocalJournalCapture::publish_original_local_source_sync(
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
  retain_work : (Result[NativeClientSourceWork, NativeClientSourceWorkIssue]) -> Unit,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
) -> Result[
  NativeClientSavedRunState,
  NativeLocalValuesExecutionPublicationIssue,
] {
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
  let saved = opened
    .bind(work => work.execute_compute().map(_ => work))
    .map_err(issue => SourceWork(issue))
    .bind(work => {
      staged.prepare(
        work, publisher, run, result_payload_bytes, authoring, retain,
      )
    })
  self.finish_original_local_source(
    staged, saved, run, operation, publisher, reference, retain,
  )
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
  compute : @resident.ResidentCooperativeCompute,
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
  let opened = entry.open_cooperative(attempt, now, store)
  retain_work(opened)
  let saved = match opened {
    Err(issue) => Err(SourceWork(issue))
    Ok(work) =>
      work
      .execute_compute_cooperative(compute)
      .map_err(issue => SourceWork(issue))
      .bind(_ => {
        staged.prepare(
          work, publisher, run, result_payload_bytes, authoring, retain,
        )
      })
  }
  self.finish_original_local_source(
    staged, saved, run, operation, publisher, reference, retain,
  )
}
