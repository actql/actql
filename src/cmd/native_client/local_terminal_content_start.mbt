///|
fn[T] local_terminal_content_stop(
  issue : @local_host.NativeTerminalContentIssue,
) -> T raise ClientStop {
  match issue {
    TerminalContentInput(RowLimit)
    | TerminalContentEncoding(ContentRowLimit)
    | TerminalContentInput(Encoding(ContentRowLimit)) =>
      stop("LocalContentRowLimit")
    TerminalContentEncoding(ContentByteLimit)
    | TerminalContentInput(Encoding(ContentByteLimit)) =>
      stop("LocalContentByteLimit")
    TerminalContentCurrent => stop("LocalContentAuthorityUnavailable")
    TerminalContentWorkLimit => stop("LocalContentWorkLimit")
    TerminalContentFirstStart(Start(NeedsOriginalReconciliation)) =>
      stop("LocalRunNeedsOriginalReconciliation")
    TerminalContentFirstStart(_) => stop("LocalContentFirstStartUnavailable")
    TerminalContentPublisher(original) => {
      local_report_publisher_binding_issue(original)
      stop("LocalPublisherAuthorityUnavailable")
    }
    TerminalContentService(_) => stop("LocalPublicationAuthorityUnavailable")
    TerminalContentPlan(_) => stop("LocalSerializationPlanUnavailable")
    TerminalContentCompute(_) => stop("LocalContentPrefixUnavailable")
    TerminalContentInput(_) => stop("LocalContentInputUnavailable")
    TerminalContentEncoding(_) => stop("LocalContentEncodingFailed")
    TerminalContentIdentity(_) | TerminalContentEvidence(_) =>
      stop("LocalContentInputEvidenceUnavailable")
    TerminalContentStore(_) => stop("LocalContentStoreUnavailable")
    TerminalContentReference(_) | TerminalContentGeneration(_) =>
      stop("LocalContentReferenceUnavailable")
    TerminalContentPublication(original) => {
      local_captured_publication_command_diagnostic(original)
      stop(
        local_captured_publication_failure_message(
          "LocalResultPublicationNotReady", original,
        ),
      )
    }
    TerminalContentOriginal => stop("LocalBusinessOriginalUnavailable")
  }
}

///|
fn local_execute_original_publish_terminal_content(
  selection : LocalCommandBusinessPreparation,
  settings : LocalHostSettings,
  run : LocalRunInstallation,
  compiled : @run_host.ClientCompiledRun,
  prepared : @run_host.PreparedClientProgram,
  request : @run_host.ClientRequestIdentity,
  reference : @local_host.NativeClientSubmissionReference,
  attempt : String,
  business : LocalCommandBusinessOriginal,
  operation : @local_host.NativeLocalStoreOperation,
  publisher : @local_host.NativeLocalPublisherBinding,
  owner : @local_values.ClientInstalledManagedRun,
  normalization : @run_host.ClientLocalNormalization,
  evidence_entries : Int32,
) -> String raise ClientStop {
  let authoring = selection.publication_authoring(prepared)
  let now = local_utc_now()
  let intent : @local_publication.NativeRunPublicationIntent = {
    namespace_id: run.namespace_id,
    authority_scope_cid: @run_host.client_request_authority_scope_cid(request),
    publication_policy_cid: publisher.publication_policy_cid(),
    publication_target_cid: run.store_authority_cid,
    requested_at: now,
  }
  let occurrence : @local_publication.NativeRunPublicationOccurrence = {
    attempt_id: attempt,
    fence_cid: publisher
    .sample_original_generation_cid()
    .unwrap_or_else(() => stop("LocalGenerationUnavailable")),
    external_idempotency_key: None,
    started_at: now,
    committed_at: now,
  }
  // The one command owner retains the terminal prefix and physical child
  // before any fallible callback can return from the same business scope.
  business.terminal_content_selected = true
  business.active = true
  operation
  .enter_business_from_original_read()
  .unwrap_or_else(() => stop("LocalBusinessScopeUnavailable"))
  let work = match
    publisher.open_terminal_content_work(owner, prepared, compiled) {
    Ok(value) => value
    Err(issue) => local_terminal_content_stop(issue)
  }
  let completed = {
    let generated = match work.generate_terminal_content() {
      Ok(value) => value
      Err(issue) => local_terminal_content_stop(issue)
    }
    let (candidate, custody) = match generated.prepare_custody() {
      Ok(value) => value
      Err(issue) => local_terminal_content_stop(issue)
    }
    business.terminal_content_custody = Some(custody)
    match generated.persist_generation(candidate, custody) {
      Ok(value) => value
      Err(issue) => local_terminal_content_stop(issue)
    }
  }
  let results = match
    completed.publication_results(run.retention, run.result_payload_bytes) {
    Ok(value) => value
    Err(issue) => local_terminal_content_stop(issue)
  }
  business.publication_results = Some(results)
  let service = match work.publication_service() {
    Ok(value) => value
    Err(issue) => local_terminal_content_stop(issue)
  }
  business._retained_publication_service = Some(service)
  let pending = match
    completed.prepare_publication(
      service, results, normalization, authoring, intent, occurrence,
    ) {
    Ok(value) => value
    Err(TerminalContentPublication(Prepare(Output(_, SaveCancelled)))) =>
      return match
        selection.capture.finish_original_pure_cancelled(
          publisher,
          reference,
          compiled,
          operation=Some(operation),
          terminal_content=business.terminal_content_custody,
          retain=stage => {
            business.retain_original_values_publication_stage(stage, () => ())
          },
        ) {
        Ok(saved) => saved.wire()
        Err(issue) =>
          raise local_original_publication_issue(
            selection, settings, business, issue,
          )
      }
    Err(TerminalContentPublication(issue)) => {
      let original : @local_host.NativeClientValuesPublicationIssue = Publication(
        issue,
      )
      business.publication_failure = Some(original)
      local_publication_failure_tags(original, native_timing_amount)
      local_captured_publication_command_diagnostic(issue)
      stop(local_values_publication_failure_message(original))
    }
    Err(issue) => local_terminal_content_stop(issue)
  }
  business.publication_pending = Some(pending)
  let commit_timed = Ref(false)
  defer (if commit_timed.val { native_timing_end(4) })
  match
    selection.capture.finish_original_local_publication(
      publisher,
      reference,
      compiled,
      pending,
      SavedRead(local_utc_now, () => @env.now().to_double()),
      evidence_entries,
      stage => {
        business.retain_original_values_publication_stage(stage, () => {
          native_timing_begin(4)
          commit_timed.val = true
        })
      },
      operation=Some(operation),
      terminal_content=business.terminal_content_custody,
    ) {
    Ok(saved) => saved.wire()
    Err(issue) =>
      raise local_original_publication_issue(
        selection, settings, business, issue,
      )
  }
}
