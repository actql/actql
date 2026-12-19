///|
// The selected caller retains every original child before a fallible call.
// The outer command closes them after its borrowed callback returns; an
// application exception must not run Store/Compute cleanup in the wrong scope.
async fn local_execute_original_publish_model_file(
  selection : LocalCommandBusinessPreparation,
  settings : LocalHostSettings,
  run : LocalRunInstallation,
  compiled : @run_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  prepared : @run_host.PreparedClientProgram,
  request : @run_host.ClientRequestIdentity,
  reference : @local_host.NativeClientSubmissionReference,
  attempt : String,
  business : LocalCommandBusinessOriginal,
  operation : @local_host.NativeLocalStoreOperation,
  publisher : @local_host.NativeLocalPublisherBinding,
  model : LocalCommandModelRun,
  accepted : @local_host.NativeClientSubmittedIntentRecord,
) -> String raise ClientStop {
  let authoring = selection.publication_authoring(prepared)
  let (intent, occurrence) = publisher
    .original_values_publication_intent(attempt, local_utc_now())
    .unwrap_or_else(() => stop("LocalGenerationUnavailable"))
  let (entry, generations) = selection.prepare_file_work_entry(
    prepared, compiled, definition, request, publisher,
  )
  errdefer business.file.cancel_unclaimed_entry()
  let model_wait_driver = selection.original.configured_model_wait_driver(
    selection, business, operation, accepted,
  )
  // The original execution was admitted before epoch/Run admission. Record
  // this attempt before suspending the parent; Err never proves non-entry.
  business.active = true
  operation
  .enter_business_from_original_read()
  .unwrap_or_else(() => stop("LocalBusinessScopeUnavailable"))
  let work = match
    selection.open_file_work(entry, attempt, run, reference, model_wait_driver~) {
    Ok(work) => work
    Err(waiting) => {
      command_preparation_result(
        operation
        .return_business_to_original_read()
        .map_err(issue => CommandStoreOperation(issue)),
      )
      business.active = false
      return waiting
    }
  }
  guard business.model_work.get(0) is Some(leader) else {
    stop("LocalOriginalModelUnavailable")
  }
  selection.original.require_model_step(
    leader.finish_model_run_observation(
      business.model_work,
      model.owner.graphs(),
    ),
  )
  match work.bind_model_publication(leader) {
    Ok(_) => ()
    Err(issue) => {
      business.file_publication_failure = Some(issue)
      stop("LocalSourcePublicationEvidenceUnavailable")
    }
  }
  let model_leader = Some(leader)
  let (_, limits) = work
    .publication_limits(local_values_publication_payload_limit(run))
    .unwrap_or_else(() => stop("LocalSourcePublicationLimit"))
  let (_, evidence_entries) = work
    .publication_entry_limits()
    .unwrap_or_else(() => stop("LocalSourcePublicationLimit"))
  let normalization = selection.normalization.unwrap_or_else(() => {
    stop("LocalOriginalNormalizationNotInstalled")
  })
  let pending = match
    work.prepare_original_local_file_publication(
      publisher,
      normalization,
      { compiled, definition, retention: run.retention, },
      generations,
      run.result_payload_bytes,
      authoring,
      intent,
      occurrence,
      limits,
      stage => {
        business.retain_original_values_publication_stage(stage, () => ())
      },
      model=model_leader,
    ) {
    Ok(value) => value
    Err(
      SourceSave(
        Prepare(CapturedPublication(Prepare(Output(_, SaveCancelled)))),
      ),
    ) =>
      return local_finish_original_cancelled_save(
        selection,
        settings,
        reference,
        business,
        operation,
        publisher,
        compiled,
        model=model_leader,
      )
    Err(SourceSave(PublicationService(issue))) => {
      business.file_publication_failure = Some(issue)
      stop("LocalPublicationAuthorityUnavailable")
    }
    Err(SourceWork(_)) =>
      stop(
        local_file_publication_failure_message(
          work.publication_invocation_failure(),
        ),
      )
    Err(issue) =>
      raise local_original_publication_issue(
        selection, settings, business, issue,
      )
  }
  local_commit_original_publication(
    selection,
    settings,
    reference,
    business,
    operation,
    publisher,
    pending,
    evidence_entries,
    compiled,
    model=model_leader,
  )
}
