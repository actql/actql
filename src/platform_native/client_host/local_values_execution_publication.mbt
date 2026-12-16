///|
/// Caller-owned handles remain available for the original cleanup operation.
pub(all) enum NativeLocalValuesPublicationStage {
  BoundPublisher(NativeLocalPublisherBinding)
  ResultContexts(Array[@native_publication.NativeCapturedResultPublicationContext])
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
      compiled, retention, policy_cid, [], result_payload_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(refuse(Generation(issue)))
  }
  retain(ResultContexts(contexts))
  let authoring = match authoring() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let now = now()
  let fence = match publisher.sample_original_generation_cid() {
    Ok(value) => value
    Err(issue) => return Err(refuse(Generation(issue)))
  }
  let intent : @native_publication.NativeRunPublicationIntent = {
    namespace_id: publisher.namespace_id,
    authority_scope_cid: @host.client_request_authority_scope_cid(publisher.request),
    publication_policy_cid: publisher.publication_policy_cid(),
    publication_target_cid: publisher.target_cid,
    requested_at: now,
  }
  let occurrence : @native_publication.NativeRunPublicationOccurrence = {
    attempt_id: attempt,
    fence_cid: fence,
    external_idempotency_key: None,
    started_at: now,
    committed_at: now,
  }
  let return_original_read = () => {
    operation
    .return_business_to_original_read()
    .map(_ => retain(BusinessEntered(false)))
    .map_err(issue => refuse(BusinessReturn(issue)))
  }
  let finish_cancelled = () => {
    self
    .finish_cancelled_local_values_in_original_read(
      publisher, reference, compiled,
    )
    .map_err(issue => refuse(CancelledTerminal(issue)))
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
      return return_original_read().bind(_ => finish_cancelled())
    Err(issue) => return Err(refuse(Preparation(issue)))
  }
  retain(PreparedSave(pending))
  if return_original_read() is Err(issue) {
    return Err(issue)
  }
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
        Some(Err(issue)) => Err(refuse(TerminalObservation(issue)))
        None => Err(refuse(TerminalMissing))
      }
    RecordedIndexOnly(_) => Err(refuse(ConfirmedIndexOnly))
    SaveCancellationConfirmed => finish_cancelled()
    SaveCancellationCleanupPending => Err(refuse(CancelUnconfirmed))
    SaveOutcomeUnconfirmed(issue) => Err(refuse(Commit(issue)))
  }
}
