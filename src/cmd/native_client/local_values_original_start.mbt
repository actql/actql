///|
// The selected caller retains every original child before a fallible call.
// The outer command closes them after its borrowed callback returns; an
// application exception must not run Store/Compute cleanup in the wrong scope.
fn local_execute_original_publish_values(
  selection : LocalCommandBusinessPreparation,
  settings : LocalHostSettings,
  run : LocalRunInstallation,
  compiled : @run_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  prepared : @run_host.PreparedClientProgram,
  request : @run_host.ClientRequestIdentity,
  reference : @local_host.NativeClientSubmissionReference,
  attempt : String,
  store : @local_store.Store,
) -> String raise ClientStop {
  native_timing_begin(3)
  defer native_timing_end(3)
  guard selection.original.business is Some(business) &&
    business.operation is Some(operation) &&
    business.store is Some(original_store) &&
    physical_equal(original_store, store) &&
    business.publication_publisher is None &&
    !business.publication_retired &&
    selection.current(selection.host, settings, selection.environment) else {
    stop("LocalBusinessOriginalUnavailable")
  }
  if business.model_run is Some(_) {
    selection.prepare_configured_model_works(business, request, run, store)
  }
  let installed = run.source_free.unwrap_or_else(() => {
    stop("LocalValuesInstallationRequired")
  })
  let payload_limit = local_values_publication_payload_limit(run)
  let publisher = match
    selection.bind_original_publisher(
      operation, settings, request, definition, store,
    ) {
    Ok(value) => value
    Err(issue) => {
      local_report_publisher_binding_issue(issue)
      stop("LocalPublisherAuthorityUnavailable")
    }
  }
  business.publication_publisher = Some(publisher)
  if business.model_run is None {
    business.publication_results = Some(
      publisher
      .original_values_result_contexts(
        compiled,
        run.retention,
        installed.result_policy_cid,
        [],
        run.result_payload_bytes,
      )
      .unwrap_or_else(() => stop("LocalGenerationUnavailable")),
    )
  }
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
  // The original execution was admitted before epoch/Run admission. Record
  // this attempt before suspending the parent; Err never proves non-entry.
  business.active = true
  operation
  .enter_business_from_original_read()
  .unwrap_or_else(() => stop("LocalBusinessScopeUnavailable"))
  let work = selection.open_values_work(
    run, compiled, definition, request, reference,
  )
  let model_leader = if business.model_run is Some(model) {
    guard business.model_work.get(0) is Some(leader) else {
      stop("LocalOriginalModelUnavailable")
    }
    selection.original.require_model_step(
      leader.prepare_model_run_observation(business.model_work, model.graphs),
    )
    while !selection.original.require_model_step(leader.advance_observation()) {

    }
    let inputs = match work.bind_model_publication(leader) {
      Ok(value) => value
      Err(issue) => {
        business.publication_failure = Some(issue)
        stop("LocalValuesPublicationEvidenceUnavailable")
      }
    }
    business.publication_results = Some(
      selection.with_model_driver_read(business, () => {
        publisher
        .original_values_result_contexts(
          compiled,
          run.retention,
          installed.result_policy_cid,
          inputs,
          run.result_payload_bytes,
        )
        .unwrap_or_else(() => stop("LocalGenerationUnavailable"))
      }),
    )
    Some(leader)
  } else {
    None
  }
  let results = business.publication_results.unwrap_or_else(() => {
    stop("LocalResultPublicationNotReady")
  })

  let (pending, terminal, evidence_entries) = match
    work.prepare_original_values_publication(
      publisher,
      reference,
      results,
      authoring,
      intent,
      occurrence,
      payload_limit,
      model_leader~,
      retain_service=Some(service => {
        business._retained_publication_service = Some(service)
      }),
    ) {
    Ok(value) => value
    Err(Limits) => stop("LocalValuesPublicationLimit")
    Err(Invocation(_)) => stop("LocalValuesPublicationEvidenceUnavailable")
    Err(Service(issue)) => {
      business.publication_failure = Some(issue)
      stop("LocalPublicationAuthorityUnavailable")
    }
    Err(Prepare(Publication(Prepare(Output(_, SaveCancelled))))) =>
      return local_finish_original_cancelled_save(
        selection,
        reference,
        business,
        operation,
        publisher,
        compiled,
        model=model_leader,
      )
    Err(Prepare(issue)) => {
      business.publication_failure = Some(issue)
      local_publication_failure_tags(issue, native_timing_amount)
      if issue is Publication(original) {
        local_captured_publication_command_diagnostic(original)
      }
      stop(local_values_publication_failure_message(issue))
    }
  }
  business.publication_pending = Some(pending)
  local_commit_original_publication(
    selection,
    settings,
    request,
    reference,
    business,
    operation,
    publisher,
    pending,
    evidence_entries,
    compiled,
    terminal=Some(terminal),
    model=model_leader,
  )
}

///|
extern "C" fn native_publication_commit_race_barrier() = "actql_native_publication_commit_race_barrier"

///|
// The same original Journal/Store/Saved continuation for each selected Work.
fn local_commit_original_publication(
  selection : LocalCommandBusinessPreparation,
  settings : LocalHostSettings,
  request : @run_host.ClientRequestIdentity,
  reference : @local_host.NativeClientSubmissionReference,
  business : LocalCommandBusinessOriginal,
  operation : @local_host.NativeLocalStoreOperation,
  publisher : @local_host.NativeLocalPublisherBinding,
  pending : @local_publication.NativePreparedCapturedRunPublication,
  evidence_entries : Int32,
  compiled : @run_host.ClientCompiledRun,
  terminal~ : @local_host.NativeAtomicValuesTerminal? = None,
  model~ : @local_host.NativeClientMockModelWork? = None,
) -> String raise ClientStop {
  // The existing Journal fence owns the parent Read, while each Store method
  // owns its individual SQL exchange. No whole-publication Store flight.
  operation
  .return_business_to_original_read()
  .unwrap_or_else(() => stop("LocalBusinessScopeReturnPending"))
  business.active = false
  let saved = {
    native_timing_begin(4)
    defer native_timing_end(4)
    business.publication_attempted = true
    let published = match pending.commit() {
      Ok(value) => {
        business.publication_result = Some(value)
        value
      }
      Err(SaveCancelled) => {
        // An acknowledged rollback precedes this typed cancellation. A lost
        // commit still uses the existing publication reconciliation path.
        business.publication_attempted = false
        if !(pending.cancel() is Ok(true)) {
          stop("LocalPublicationCleanupPending")
        }
        business.publication_pending = None
        return local_finish_original_cancelled_save(
          selection,
          reference,
          business,
          operation,
          publisher,
          compiled,
          model~,
        )
      }
      Err(issue) => {
        business._retained_publication_commit_failure = Some(issue)
        local_publication_commit_failure_tags(issue, native_timing_amount)
        stop("LocalPublicationNeedsReconciliation")
      }
    }
    if !published.committed {
      stop("LocalPublicationNeedsReconciliation")
    }
    native_publication_commit_race_barrier()
    let observed = match terminal {
      Some(original) => {
        guard original.observe_publication(pending, evidence_entries)
          is Some(observed) else {
          stop("LocalRunStateNeedsReconciliation")
        }
        observed.map(pair => (Some(pair.0), pair.1))
      }
      None =>
        selection.host
        .observe_publication_run_state(
          publisher,
          pending,
          local_utc_now(),
          evidence_entries,
          16,
          1000,
        )
        .map(receipt => (None, receipt))
    }
    let saved = match observed {
      Ok((atomic_saved, receipt)) => {
        // Retain the same accepted receipt before the following Journal action.
        business.run_receipt_original = Some(FreshRunReceipt(receipt))
        match atomic_saved {
          Some(saved) => saved
          None =>
            selection.capture
            .retain_observed_run_state_in_original_read(
              settings.principal,
              settings.connection,
              reference,
              request,
              receipt,
              @env.now().to_double(),
            )
            .unwrap_or_else(() => stop("LocalRunStateNeedsReconciliation"))
        }
      }
      Err(Journal(@local_host.AuthorizationDenied)) => {
        if !publisher.current() ||
          !selection.current(selection.host, settings, selection.environment) {
          stop("LocalRunStateNeedsReconciliation")
        }
        stop("LocalRunStateUnavailable")
      }
      Err(_) => stop("LocalRunStateNeedsReconciliation")
    }
    saved
  }
  // The existing saved-State Owner finished its original reference/request,
  // revision and independent RunRead/current fences. Do not select by an
  // inferred ID or enter the legacy unscoped reader after this boundary.
  saved.wire()
}

///|
fn local_finish_original_cancelled_save(
  selection : LocalCommandBusinessPreparation,
  reference : @local_host.NativeClientSubmissionReference,
  business : LocalCommandBusinessOriginal,
  operation : @local_host.NativeLocalStoreOperation,
  publisher : @local_host.NativeLocalPublisherBinding,
  compiled : @run_host.ClientCompiledRun,
  model~ : @local_host.NativeClientMockModelWork? = None,
) -> String raise ClientStop {
  if business.active {
    operation
    .return_business_to_original_read()
    .unwrap_or_else(() => stop("LocalBusinessScopeReturnPending"))
    business.active = false
  }
  if business.terminal_content_custody is Some(custody) {
    if !(custody.abandon_unpublished_generated() is Ok(true)) {
      stop("LocalPublicationCleanupPending")
    }
    business.terminal_content_custody = None
  }
  selection.capture
  .retain_cancelled_effect_free_save_in_original_read(
    publisher,
    reference,
    compiled,
    local_utc_now(),
    model~,
  )
  .unwrap_or_else(() => stop("LocalCancellationNeedsReconciliation"))
  .wire()
}
