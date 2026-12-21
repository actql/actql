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
    selection,
    business,
    operation,
    publisher,
    accepted,
    run.store_record_bytes,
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
  local_values_publication_payload_limit(run) |> ignore
  let normalization = selection.normalization.unwrap_or_else(() => {
    stop("LocalOriginalNormalizationNotInstalled")
  })
  let commit_timed = Ref(false)
  defer (if commit_timed.val { native_timing_end(4) })
  let published = selection.capture.publish_completed_original_model_file(
    operation,
    publisher,
    reference,
    { compiled, definition, retention: run.retention, },
    work,
    leader,
    business.model_work,
    model.owner.graphs(),
    generations,
    run.result_payload_bytes,
    authoring,
    intent,
    occurrence,
    stage => {
      business.retain_original_values_publication_stage(stage, () => {
        native_timing_begin(4)
        commit_timed.val = true
      })
    },
    issue => {
      selection.original.retain_primary(CommandBusinessModel(issue))
      ClientStop("LocalOriginalModelExecutionUnavailable")
    },
    issue => {
      business.file_publication_failure = Some(issue)
      ClientStop("LocalSourcePublicationEvidenceUnavailable")
    },
    issue => {
      match issue {
        SourceSave(PublicationService(cause)) => {
          business.file_publication_failure = Some(cause)
          ClientStop("LocalPublicationAuthorityUnavailable")
        }
        SourceWork(_) =>
          ClientStop(
            local_file_publication_failure_message(
              work.publication_invocation_failure(),
            ),
          )
        _ =>
          local_original_publication_issue(selection, settings, business, issue)
      }
    },
    prepared_normalization=Some(normalization),
    saved_read=Some((local_utc_now, () => @env.now().to_double())),
  )
  match published {
    Ok(saved) => saved.wire()
    Err(issue) => raise issue
  }
}
