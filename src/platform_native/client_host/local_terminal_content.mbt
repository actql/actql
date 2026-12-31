///|
pub(all) enum NativeTerminalContentIssue {
  TerminalContentCurrent
  TerminalContentOriginal
  TerminalContentWorkLimit
  TerminalContentCapacity
  TerminalContentPlan(@local.ClientInstalledManagedRunIssue)
  TerminalContentCompute(@connector.FixedComputeIssue)
  TerminalContentWorkspaceRefusal(@local_driver.LocalDispatchIssue)
  TerminalContentInput(@host.ClientSerializationInputIssue)
  TerminalContentEncoding(@publication.ContentSerializationIssue)
  TerminalContentIdentity(@execution.CompletedExportIssue)
  TerminalContentEvidence(@publication.RunEvidenceValueIssue)
  TerminalContentStore(@publication_store.NativePublicationStoreIssue)
  TerminalContentReference(@publication.GeneratedContentReferenceIssue)
  TerminalContentGeneration(@host.ClientSerializationGenerationIssue)
  TerminalContentFirstStart(NativeClientValuesWorkIssue)
  TerminalContentPublisher(NativeLocalPublisherBindingIssue)
  TerminalContentService(@native_publication.NativeRunPublicationIssue)
  TerminalContentPublication(
    @native_publication.NativeCapturedRunPublicationPreparationIssue,
  )
}

///|
let terminal_content_read_bytes : Int32 = 4096

///|
/// Quote the original backing and the completion kept alongside its Store
/// custody. The caller retains the reservation on its existing Work.
fn NativeLocalPublisherBinding::quote_generated_content_backing(
  publisher : Self,
  compiled : @host.ClientCompiledRun,
  encoder : @publication.ContentByteEncoder,
  limits : @values.ReferenceLimits,
) -> Result[
  (@publication.GeneratedContentReference, String, @execution.ExecutionCapacity),
  NativeTerminalContentIssue,
] {
  let authority = publisher.target_cid
  let binding = match
    native_generated_content_binding(
      compiled,
      publisher.definition,
      publisher.request,
      publisher.namespace_id,
      authority,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard @host.client_serialization_byte_holding_cid(
      compiled,
      publisher.definition,
      authority,
    )
    is Some(holding) else {
    return Err(TerminalContentOriginal)
  }
  let candidate = match
    @publication.prepare_generated_content_reference(encoder, binding, limits) {
    Ok(value) => value
    Err(issue) => return Err(TerminalContentReference(issue))
  }
  guard publisher.store.generated_content_custody_construction_inventory(
      terminal_content_read_bytes, candidate,
    )
    is Some(inventory) else {
    return Err(TerminalContentOriginal)
  }
  let completion : @execution.PreparationRepresentationUnits = {
    record_headers: 2L,
    reference_slots: 3L,
    scalar_words: 1L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
  guard @execution.compose_preparation_representation([inventory, completion])
    is Some(total) &&
    @execution.preparation_representation_cost(total) is Some(bytes) &&
    @execution.execution_capacity(bytes, bytes) is Some(capacity) else {
    return Err(TerminalContentCapacity)
  }
  Ok((candidate, holding, capacity))
}

///|
/// The funded caller owns the opened Store child even if the write or
/// confirmation fails. It decides when that child's physical return is due.
fn persist_native_generated_content_backing_in_read(
  store : @publication_store.Store,
  candidate : @publication.GeneratedContentReference,
  holding : String,
  backing : @publication.GeneratedContentBacking,
  limits : @values.ReferenceLimits,
  read_current~ : () -> Bool,
  reference_current~ : () -> Bool,
  retain~ : (@publication_store.CapturedContentCustody) -> Unit,
) -> Result[
  (@publication_store.CapturedContentCustody, @values.CheckedValue, () -> Bool),
  NativeTerminalContentIssue,
] {
  if !read_current() {
    return Err(TerminalContentCurrent)
  }
  let custody = match
    store.prepare_generated_content_custody(candidate, holding) {
    Ok(value) => value
    Err(issue) => return Err(TerminalContentStore(issue))
  }
  retain(custody)
  if !read_current() {
    return Err(TerminalContentCurrent)
  }
  match custody.persist_generated_backing(backing) {
    Ok(_) => ()
    Err(issue) => return Err(TerminalContentStore(issue))
  }
  if !read_current() {
    return Err(TerminalContentCurrent)
  }
  confirm_native_generated_content_reference(
    candidate, custody, limits, reference_current,
  ).map(pair => (custody, pair.0, pair.1))
}

///|
/// Build the same installed binding for generation and cold re-admission.
fn native_generated_content_binding(
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  request : @host.ClientRequestIdentity,
  namespace_id : String,
  authority : String,
) -> Result[@publication.GeneratedContentBinding, NativeTerminalContentIssue] {
  guard @publication.run_definition_lifetime(definition) is Some((_, expires)) &&
    @host.client_compiled_run_serialization_policy_body(compiled)
    is Some(policy) &&
    @publication.captured_effective_data_policy_classification(policy)
    is Some(classification) else {
    return Err(TerminalContentOriginal)
  }
  let scope = @host.client_request_authority_scope_cid(request)
  let (availability, issuer) = @host.local_captured_content_storage_policy(
    authority,
    scope,
    @publication.publication_contract_identity(definition),
    expires,
  ) catch {
    _ => return Err(TerminalContentOriginal)
  }
  Ok({
    content_store_id: namespace_id,
    content_store_cid: authority,
    workspace_scope_cid: scope,
    storage_scope: "workspace",
    retention_class: "local-content",
    expires_at: Some(expires),
    availability_evidence_cid: availability,
    effective_data_policy_cid: @publication.captured_effect_dependency_body_cid(
      policy,
    ),
    data_classification: classification,
    issuer_contract_cid: issuer,
    capture_authority_cid: scope,
  })
}

///|
fn native_content_workspace_reference_limits(
  limits : @local.ClientSerializationWorkspaceLimits,
) -> @values.ReferenceLimits {
  {
    max_bytes: limits.reference_bytes,
    max_nodes: limits.reference_nodes,
    max_depth: limits.reference_depth,
    max_text_units: limits.reference_bytes,
  }
}

///|
/// Confirm this exact original holding before issuing a reference. The same
/// current check protects the reference proof after this call returns.
fn confirm_native_generated_content_reference(
  candidate : @publication.GeneratedContentReference,
  custody : @publication_store.CapturedContentCustody,
  limits : @values.ReferenceLimits,
  current : () -> Bool,
) -> Result[(@values.CheckedValue, () -> Bool), NativeTerminalContentIssue] {
  if !current() {
    return Err(TerminalContentCurrent)
  }
  match custody.confirm(terminal_content_read_bytes) {
    Ok(_) => ()
    Err(issue) => return Err(TerminalContentStore(issue))
  }
  let available = () => {
    current() && custody.matches_generated_confirmed(candidate)
  }
  let wire = @publication.generated_content_reference_wire(candidate)
  let issuer = @values.bind_reference_issuer(
    (_, original) => original == wire && available(),
    _ => available(),
  )
  @publication.issue_generated_content_reference(candidate, issuer, limits)
  .map(content => (content, available))
  .map_err(issue => TerminalContentReference(issue))
}

///|
/// A source-free terminal uses the original Values Work and the same scheduled
/// Content task, Result bridge, and Store acknowledgement as captured work.
pub async fn NativeLocalJournalCapture::publish_original_terminal_content(
  self : Self,
  execution : NativeLocalAcceptedExecution,
  prepared : @host.PreparedClientProgram,
  owner : @local.ClientInstalledManagedRun,
  content : NativeLocalScheduledContent,
  reference : NativeClientSubmissionReference,
  attempt : String,
  result_payload_bytes : Int64,
  authoring : @publication.RunEvidenceValue,
  now : () -> String,
  clock : () -> Double,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
  retain_work : (Result[NativeClientValuesWork, NativeClientValuesWorkFailure]) -> Unit,
) -> Result[
  NativeClientSavedRunState,
  NativeLocalValuesExecutionPublicationIssue,
] noraise {
  let { run, operation, store, publisher, .. } = execution
  guard @local.installed_source_free_requirements_original(
      owner,
      publisher.request,
      prepared,
    )
    is Some((requirements, contracts, values, fragment, ordered)) &&
    result_payload_bytes > 0L &&
    result_payload_bytes <= 2147483647L else {
    return Err(Preparation(Limits))
  }
  let (intent, occurrence) = match
    publisher.original_values_publication_intent(attempt, now()) {
    Ok(value) => value
    Err(issue) => return Err(Generation(issue))
  }
  retain(BusinessEntered(true))
  if operation.enter_business_from_original_read() is Err(issue) {
    return Err(BusinessEntry(issue))
  }
  let finish_failure = (issue : NativeLocalValuesExecutionPublicationIssue) => {
    operation.finish_original_business(
      Err(issue),
      cause => BusinessReturn(cause),
      on_return=() => retain(BusinessEntered(false)),
    )
  }
  let authority = publisher.authority
  let opened = authority.host.open_original_values_work(
    operation,
    authority.principal,
    authority.connection,
    publisher.request,
    prepared,
    run.compiled,
    run.definition,
    contracts,
    values,
    fragment,
    ordered,
    requirements,
    content=Some(SourceFreeContent(content, publisher, retain)),
    managed=Some(owner),
    publisher=Some(publisher),
    decision_store=Some(store),
    schedule_clock=clock,
    retain_opened=Some(retain_work),
  )
  let work = match opened {
    Some(Ok(value)) => value
    Some(Err(failure)) => {
      let issue = match content.model_issue {
        Some(ModelContent(original)) =>
          NativeLocalValuesExecutionPublicationIssue::TerminalContent(original)
        Some(original) => SourceWork(original)
        None => ValuesWork(Some(failure.issue))
      }
      return finish_failure(issue)
    }
    None => return finish_failure(Preparation(Limits))
  }
  let generation = match
    native_model_content_result_binding(
      run.compiled,
      run.definition,
      content.generation,
    ) {
    Ok(Some(value)) => value
    Ok(None) => return finish_failure(TerminalContent(TerminalContentOriginal))
    Err(issue) => return finish_failure(SourceWork(issue))
  }
  let generations = []
  for _ in @host.client_compiled_run_result_names(run.compiled) {
    match publisher.sample_original_generation_cid() {
      Ok(value) => generations.push(value)
      Err(issue) => return finish_failure(Generation(issue))
    }
  }
  let contexts = match
    original_source_result_contexts(
      run.compiled,
      run.definition,
      run.retention,
      generation.policy,
      [],
      intent,
      generations[:],
      result_payload_bytes,
      content=Some(generation),
    ) {
    Ok(value) => value
    Err(issue) => return finish_failure(SourceSave(ResultContexts(issue)))
  }
  retain(ResultContexts(contexts))
  let custody = content.custody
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
    Ok((pending, terminal, entries)) => {
      retain(PreparedSave(pending))
      self.finish_original_local_publication(
        publisher,
        reference,
        run.compiled,
        pending,
        Atomic(terminal),
        entries,
        retain,
        operation=Some(operation),
        terminal_content=custody,
      )
    }
    Err(issue) if issue.save_was_cancelled() =>
      self.finish_original_pure_cancelled(
        publisher,
        reference,
        run.compiled,
        operation=Some(operation),
        terminal_content=custody,
        retain~,
        returned_source_credentials=[],
      )
    Err(issue) => {
      let failure = NativeLocalValuesExecutionPublicationIssue::Preparation(
        issue,
      )
      let returned_work = work.close()
      operation.finish_original_business(
        Err(failure),
        issue => BusinessReturn(issue),
        on_return=() => {
          retain(BusinessEntered(false))
          if returned_work &&
            original_publication_capacity_failure(failure) is Some(confirmed) &&
            return_unpublished_model_content(operation, custody, retain) {
            self.defer_returned_model_result_failure(
              operation,
              work.start,
              publisher,
              reference,
              run.compiled,
              [],
              confirmed,
              Some(retain),
              returned_source_credentials=[],
            )
            |> ignore
          }
        },
      )
    }
  }
}
