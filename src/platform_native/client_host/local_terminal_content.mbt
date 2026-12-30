///|
/// Borrow of the original bounded Native generation, before any Store write.
priv struct NativeTerminalContent {
  work : NativeTerminalSerializationWork
  encoder : @publication.ContentByteEncoder
  input : @host.ClientSerializationInput
  evidence : @host.ClientSerializationInputEvidence
  mut output : @publication_store.NativeGeneratedContentOutput?
  demand : @local.ClientSerializationOutputDemand
  work_remaining : Int32
}

///|
priv struct NativeTerminalSerializationWork {
  publisher : NativeLocalPublisherBinding
  access : NativeLocalValuesOriginalAccess
  start : NativeClientWorkFirstStart
  owner : @local.ClientInstalledManagedRun
  prepared : @host.PreparedClientProgram
  compiled : @host.ClientCompiledRun
  sources : NativeRelationFileWholeEvidence?
}

///|
priv struct NativeCompletedTerminalContent {
  work : NativeTerminalSerializationWork
  generation : @host.ClientSerializationGeneration
  demand : @local.ClientSerializationOutputDemand
  work_remaining : Int32
}

///|
pub(all) enum NativeTerminalContentIssue {
  TerminalContentCurrent
  TerminalContentOriginal
  TerminalContentWorkLimit
  TerminalContentCapacity
  TerminalContentPlan(@local.ClientInstalledManagedRunIssue)
  TerminalContentCompute(@connector.FixedComputeIssue)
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
/// Claim the original submit capability and Journal transition. A prior
/// first-start cannot reopen the terminal Content continuation.
fn NativeLocalPublisherBinding::open_terminal_content_work(
  self : Self,
  owner : @local.ClientInstalledManagedRun,
  prepared : @host.PreparedClientProgram,
  compiled : @host.ClientCompiledRun,
) -> Result[NativeTerminalSerializationWork, NativeTerminalContentIssue] {
  guard @local.terminal_serialization_run_matches(
      owner,
      self.request,
      prepared,
      compiled,
      self.definition,
    ) &&
    self.operation is Some(operation) &&
    operation.receiver.borrowed_read &&
    !operation.receiver.business_pending &&
    self.current() else {
    return Err(TerminalContentCurrent)
  }
  let access : NativeLocalValuesOriginalAccess = {
    operation,
    host: self.authority.host,
    principal: self.authority.principal,
    connection: self.authority.connection,
    request: self.request,
    configured_https: if self.authority.purpose is WriteConfiguredHttps(_, _, _) {
      Some(self.authority)
    } else {
      None
    },
    source_delegation: None,
    primary: None,
  }
  let start = match access.claim() {
    Ok(value) => value
    Err(issue) => return Err(TerminalContentFirstStart(issue))
  }
  guard start.definition_cid ==
    @publication.publication_contract_identity(self.definition) else {
    return Err(TerminalContentOriginal)
  }
  Ok({
    publisher: self,
    access,
    start,
    owner,
    prepared,
    compiled,
    sources: None,
  })
}

///|
fn NativeTerminalSerializationWork::current(self : Self) -> Bool {
  self.access.require_start_current(self.start) is Ok(_) &&
  self.publisher.current()
}

///|
/// The command owns cleanup of this Run's retained prefix, even when this call
/// returns an error. No I/O is done by the pure row and byte progress loops.
fn NativeTerminalSerializationWork::generate_terminal_content(
  self : Self,
) -> Result[NativeTerminalContent, NativeTerminalContentIssue] {
  if !self.current() {
    return Err(TerminalContentCurrent)
  }
  let publisher = self.publisher
  let compiled = self.compiled
  guard @host.client_compiled_run_serialization(compiled) is Some(graph) else {
    return Err(TerminalContentOriginal)
  }
  let (selected, prefix, demand) = match
    @local.start_installed_managed_terminal_serialization(
      self.owner,
      publisher.request,
      compiled,
      publisher.definition,
      captures=self.sources.map(value => value.captures),
    ) {
    Ok(value) => value
    Err(issue) => return Err(TerminalContentPlan(issue))
  }
  let mut remaining = @local.terminal_serialization_execution_work(selected)
  let mut completed : @execution.CompletedOutput? = None
  while completed is None {
    if remaining == 0 {
      return Err(TerminalContentWorkLimit)
    }
    let granted = Int32::min(32, remaining)
    let poll = match
      @local.advance_client_serialization_prefix(prefix, granted) {
      Ok(value) => value
      Err(issue) => return Err(TerminalContentCompute(issue))
    }
    let work = match poll {
      @compute_local.Complete(output, work~, ..) => {
        completed = Some(output)
        work
      }
      @compute_local.Continue(work~, ..)
      | @compute_local.Settling(_, work~, ..) => {
        if work == 0L {
          return Err(TerminalContentOriginal)
        }
        work
      }
      @compute_local.Failed(issue, ..) =>
        return Err(TerminalContentCompute(issue))
      _ => return Err(TerminalContentOriginal)
    }
    if work < 0L || work > granted.to_int64() {
      return Err(TerminalContentWorkLimit)
    }
    remaining -= work.to_int()
  }
  if !self.current() {
    return Err(TerminalContentCurrent)
  }
  let limits = demand.limits
  let encoder = match
    @host.start_client_serialization_encoder(
      graph.barrier,
      max_rows=demand.generation_rows,
      max_bytes=limits.generation_bytes,
      max_value_nodes=limits.generation_nodes,
      max_value_depth=limits.generation_depth,
      max_frames=limits.generation_frames,
    ) {
    Ok(value) => value
    Err(issue) => return Err(TerminalContentEncoding(issue))
  }
  let generated = self.encode_terminal_content(
    completed.unwrap(),
    graph,
    encoder,
    demand,
    selected,
    remaining,
  )
  if generated is Err(_) {
    @publication.cancel_content_byte_encoder(encoder)
  }
  generated
}

///|
fn NativeTerminalSerializationWork::encode_terminal_content(
  self : Self,
  completed : @execution.CompletedOutput,
  graph : @host.ClientSerializationPlanGraph,
  encoder : @publication.ContentByteEncoder,
  demand : @local.ClientSerializationOutputDemand,
  plan : @local.ClientInstalledManagedSerializationPreparation,
  allowance : Int32,
) -> Result[NativeTerminalContent, NativeTerminalContentIssue] {
  let input = match
    @host.bind_client_serialization_completed_input(
      graph.barrier,
      completed,
      encoder,
    ) {
    Ok(value) => value
    Err(issue) => return Err(TerminalContentInput(issue))
  }
  let mut remaining = allowance
  let limits = demand.limits
  let selected = limits.export_limits
  let evidence = {
    let scan = match
      @host.start_client_serialization_input_identity(
        input,
        selected.values,
        selected.payload_wire,
        selected.logical_wire,
        selected.schema,
        remaining,
        limits.identity_slots,
      ) {
      Ok(value) => value
      Err(issue) => return Err(TerminalContentIdentity(issue))
    }
    defer @execution.cancel_completed_relation_identity_scan(scan) |> ignore
    let mut identified = false
    while !identified {
      if remaining == 0 {
        return Err(TerminalContentWorkLimit)
      }
      let granted = Int32::min(32, remaining)
      match @execution.advance_completed_relation_identity_scan(scan, granted) {
        Ok((ready, work)) if work >= 0 && work <= granted && (ready || work > 0) => {
          remaining -= work
          identified = ready
        }
        Ok(_) => return Err(TerminalContentWorkLimit)
        Err(issue) => return Err(TerminalContentIdentity(issue))
      }
    }
    let receipt = match
      @execution.finish_completed_relation_identity_scan(scan) {
      Ok(value) => value
      Err(issue) => return Err(TerminalContentIdentity(issue))
    }
    let evidence = match self.sources {
      None =>
        @host.bind_client_serialization_input_identity(
          self.compiled,
          input,
          receipt,
          limits.contract_bytes,
          limits.contract_nodes,
          limits.contract_depth,
        )
      Some(original) =>
        bind_original_terminal_source_input(
          self, graph, input, receipt, original, plan, demand,
        )
    }
    @execution.cancel_completed_relation_export_receipt(receipt)
    match evidence {
      Ok(value) => value
      Err(issue) => return Err(TerminalContentEvidence(issue))
    }
  }
  if !self.current() {
    return Err(TerminalContentCurrent)
  }
  let output = match
    @publication_store.start_native_generated_content_output(encoder) {
    Ok(value) => value
    Err(issue) => return Err(TerminalContentStore(issue))
  }
  let rows = @host.client_serialization_input_rows(input)
  for row in -1..<rows {
    if row >= 0 {
      match @host.start_client_serialization_input_row(input, row) {
        Ok(_) => ()
        Err(issue) => return Err(TerminalContentInput(issue))
      }
    }
    let mut complete = false
    while !complete {
      if remaining == 0 {
        return Err(TerminalContentWorkLimit)
      }
      let granted = Int32::min(32, remaining)
      let (status, work) = output.advance(granted)
      if work < 0 || work > granted {
        return Err(TerminalContentWorkLimit)
      }
      remaining -= work
      match status {
        Ok(ready) if ready || work > 0 => complete = ready
        Ok(_) => return Err(TerminalContentWorkLimit)
        Err(issue) => return Err(TerminalContentEncoding(issue))
      }
    }
  }
  match @publication.finish_content_bytes(encoder) {
    Err(issue) => return Err(TerminalContentEncoding(issue))
    Ok(_) => ()
  }
  if !self.current() {
    return Err(TerminalContentCurrent)
  }
  Ok({
    work: self,
    encoder,
    input,
    evidence,
    output: Some(output),
    demand,
    work_remaining: remaining,
  })
}

///|
let terminal_content_read_bytes : Int32 = 4096

///|
/// Select the reference and the exact Store construction inventory before its
/// caller enters the existing resource-owner funding transition.
fn NativeLocalPublisherBinding::generated_content_reference_selection(
  publisher : Self,
  compiled : @host.ClientCompiledRun,
  encoder : @publication.ContentByteEncoder,
  limits : @values.ReferenceLimits,
) -> Result[
  (
    @publication.GeneratedContentReference,
    String,
    @execution.PreparationRepresentationUnits,
  ),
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
  Ok((candidate, holding, inventory))
}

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
  let (candidate, holding, inventory) = match
    publisher.generated_content_reference_selection(compiled, encoder, limits) {
    Ok(value) => value
    Err(issue) => return Err(issue)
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
/// Seal the generated value under the same completed Content step.
fn finish_native_generated_content_step(
  step : @local.ClientLocalContentStep,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  evidence : @host.ClientSerializationInputEvidence,
  candidate : @publication.GeneratedContentReference,
  reference : @values.CheckedValue,
  current : () -> Bool,
  limits : @execution.ValueLimits,
) -> Result[@host.ClientSerializationGeneration, NativeTerminalContentIssue] {
  @local.complete_client_local_content_step(
    step, compiled, definition, evidence, candidate, reference, current, limits,
    256,
  ).map_err(issue => TerminalContentGeneration(issue))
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
fn native_generated_content_reference_limits(
  demand : @local.ClientSerializationOutputDemand,
) -> @values.ReferenceLimits {
  native_content_workspace_reference_limits(demand.limits)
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
/// The caller retains the exact funded Store child before entering. Require
/// current publisher, exact encoder and actual Store confirmation before the
/// existing Core issuer can produce a typed Result row.
fn NativeTerminalContent::persist_generation(
  self : Self,
  candidate : @publication.GeneratedContentReference,
  custody : @publication_store.CapturedContentCustody,
) -> Result[NativeCompletedTerminalContent, NativeTerminalContentIssue] {
  let publisher = self.work.publisher
  if !self.work.current() {
    return Err(TerminalContentCurrent)
  }
  guard self.demand.result_limits is Some(result_limits) else {
    return Err(TerminalContentOriginal)
  }
  guard @host.client_serialization_byte_holding_cid(
      self.work.compiled,
      publisher.definition,
      publisher.target_cid,
    )
    is Some(holding) &&
    custody.matches_generated_selection(publisher.store, candidate, holding) &&
    @publication.generated_content_reference_completion_for(
      candidate,
      self.encoder,
    )
    is Some(_) else {
    return Err(TerminalContentOriginal)
  }
  let persisted = {
    guard self.output is Some(output) else {
      return Err(TerminalContentOriginal)
    }
    custody.persist_generated_output(output)
  }
  match persisted {
    Ok(_) => self.output = None
    Err(issue) => return Err(TerminalContentStore(issue))
  }
  let (content, current) = match
    confirm_native_generated_content_reference(
      candidate,
      custody,
      native_generated_content_reference_limits(self.demand),
      () => self.work.current(),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match
    @host.complete_client_serialization_generation(
      self.work.compiled,
      publisher.definition,
      self.input,
      self.evidence,
      candidate,
      content,
      current,
      result_limits.values,
      256,
    ) {
    Ok(generation) =>
      Ok({
        work: self.work,
        generation,
        demand: self.demand,
        work_remaining: self.work_remaining,
      })
    Err(issue) => Err(TerminalContentGeneration(issue))
  }
}

///|
/// Pay the exact construction before returning the child. The caller keeps
/// it on the command before any of its fallible writes and verification.
fn NativeTerminalContent::prepare_custody(
  self : Self,
) -> Result[
  (
    @publication.GeneratedContentReference,
    @publication_store.CapturedContentCustody,
  ),
  NativeTerminalContentIssue,
] {
  let work = self.work
  let publisher = work.publisher
  if !work.current() {
    return Err(TerminalContentCurrent)
  }
  guard self.output is Some(_) else { return Err(TerminalContentOriginal) }
  let (candidate, holding, units) = match
    publisher.generated_content_reference_selection(
      work.compiled,
      self.encoder,
      native_generated_content_reference_limits(self.demand),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match
    @local.fund_terminal_serialization_store(
      work.owner,
      publisher.request,
      work.compiled,
      publisher.definition,
      units,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(TerminalContentPlan(issue))
  }
  if !work.current() {
    return Err(TerminalContentCurrent)
  }
  publisher.store
  .prepare_generated_content_custody(candidate, holding)
  .map(custody => (candidate, custody))
  .map_err(issue => TerminalContentStore(issue))
}

///|
fn NativeCompletedTerminalContent::publication_results(
  self : Self,
  retention : @publication.PublicationContract,
  max_payload_bytes : Int64,
) -> Result[
  Array[@native_publication.NativeCapturedResultPublicationContext],
  NativeTerminalContentIssue,
] {
  let work = self.work
  let publisher = work.publisher
  guard work.current() &&
    @host.client_serialization_generation_capture_for(
      self.generation,
      work.compiled,
      publisher.definition,
    )
    is Some(content) &&
    @publication.bound_content_generation_input_relation_cid(content)
    is Some(input) &&
    @host.client_compiled_run_serialization_policy_body(work.compiled)
    is Some(policy) else {
    return Err(TerminalContentCurrent)
  }
  let policy_cid = @publication.captured_effect_dependency_body_cid(policy)
  guard @publication.issue_result_retention_for_data_policy(
      retention, policy_cid, 8192, 64, 8,
    )
    is Ok(retention) else {
    return Err(TerminalContentOriginal)
  }
  let definition_cid = @publication.publication_contract_identity(
    publisher.definition,
  )
  let plan = @publication.publication_contract_identity(
    @host.client_compiled_run_plan(work.compiled),
  )
  let results : Array[
    @native_publication.NativeCapturedResultPublicationContext,
  ] = []
  for _ in 0..<@host.prepared_client_result_count(work.prepared) {
    let material = match publisher.sample_original_generation_cid() {
      Ok(value) => value
      Err(issue) => return Err(TerminalContentPublisher(issue))
    }
    results.push({
      retention,
      computation_contract_cid: plan,
      input_relation_cids: [input],
      scope_cid: definition_cid,
      effective_data_policy_cid: policy_cid,
      store_authority_cid: publisher.target_cid,
      material_generation_cid: material,
      max_payload_bytes,
    })
  }
  Ok(results)
}

///|
fn NativeTerminalSerializationWork::publication_service(
  self : Self,
  terminal : NativeAtomicValuesTerminal?,
) -> Result[
  @native_publication.NativeRunPublicationService,
  NativeTerminalContentIssue,
] {
  let publisher = self.publisher
  let access = self.access
  install_native_client_work_publication_service(
    self.start.journal,
    self.start.request,
    publisher.definition,
    () => access.current(),
    () => access.require_start_current(self.start),
    publisher.store,
    publisher.namespace_id,
    _ => publisher.current(),
    65536,
    8192,
    64,
    original_host=Some(access.host),
    original_operation=Some(access.operation),
    request_authorize=Some((context, facts) => {
      publisher.authorize_request(context, facts)
    }),
    bind_original=Some(binding => access.bind_publication(binding)),
    fence_original=Some((binding, independent, borrowed) => {
      access.fence_publication(
        publisher.definition,
        binding,
        independent,
        borrowed,
        atomic_publication=publisher.store.uses_combined_publication(),
        terminal~,
      )
    }),
  ).map_err(issue => {
    match issue {
      Work(cause) => TerminalContentFirstStart(cause)
      Journal(cause) => TerminalContentFirstStart(Journal(cause))
      Service(cause) => TerminalContentService(cause)
    }
  })
}

///|
fn NativeCompletedTerminalContent::prepare_publication(
  self : Self,
  service : @native_publication.NativeRunPublicationService,
  results : Array[@native_publication.NativeCapturedResultPublicationContext],
  normalization : @host.ClientLocalNormalization,
  authoring : @publication.RunEvidenceValue,
  intent : @native_publication.NativeRunPublicationIntent,
  occurrence : @native_publication.NativeRunPublicationOccurrence,
) -> Result[
  @native_publication.NativePreparedCapturedRunPublication,
  NativeTerminalContentIssue,
] {
  let work = self.work
  if !work.current() {
    return Err(TerminalContentCurrent)
  }
  let audit = match
    @host.prepared_client_local_normalization_evidence(
      work.prepared,
      normalization,
    ) {
    Ok(value) => value
    Err(issue) => return Err(TerminalContentFirstStart(Normalization(issue)))
  }
  @native_publication.prepare_native_terminal_serialization_publication(
    service,
    work.owner,
    work.start.request,
    work.prepared,
    work.compiled,
    self.generation,
    {
      definition: work.publisher.definition,
      normalization_journal: audit,
      binding_names: [],
      binding_digests: [],
      authoring,
    },
    results,
    intent,
    occurrence,
    self.demand,
    self.work_remaining,
    source_evidence=work.sources.map(value => value.evidences).unwrap_or([]),
  ).map_err(issue => TerminalContentPublication(issue))
}

///|
/// Execute the selected terminal serialization and publish its Content
/// through the same original Run, Store and publication fence.
pub fn NativeLocalJournalCapture::publish_original_terminal_content(
  self : Self,
  execution : NativeLocalAcceptedExecution,
  prepared : @host.PreparedClientProgram,
  owner : @local.ClientInstalledManagedRun,
  reference : NativeClientSubmissionReference,
  attempt : String,
  result_payload_bytes : Int64,
  normalization : @host.ClientLocalNormalization,
  authoring : @publication.RunEvidenceValue,
  now : () -> String,
  clock : () -> Double,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
) -> Result[
  NativeClientSavedRunState,
  NativeLocalValuesExecutionPublicationIssue,
] {
  let { run, operation, publisher, .. } = execution
  guard @local.terminal_serialization_evidence_entries(owner) is Some(entries) else {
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
  let work = match
    publisher.open_terminal_content_work(owner, prepared, run.compiled) {
    Ok(value) => value
    Err(issue) => return finish_failure(TerminalContent(issue))
  }
  let terminal = if publisher.store.uses_combined_publication() {
    Some(publisher.atomic_values_terminal(reference))
  } else {
    None
  }
  let custody = Ref(None)
  let save = work.prepare_terminal_save(
    run.retention,
    result_payload_bytes,
    normalization,
    authoring,
    intent,
    occurrence,
    terminal,
    retain,
    custody,
  )
  let custody = custody.val
  match save {
    Ok(pending) => {
      retain(PreparedSave(pending))
      self.finish_original_local_publication(
        publisher,
        reference,
        run.compiled,
        pending,
        match terminal {
          Some(original) => Atomic(original)
          None => SavedRead(now, clock)
        },
        entries,
        retain,
        operation=Some(operation),
        terminal_content=custody,
      )
    }
    Err(TerminalContentPublication(Prepare(Output(_, SaveCancelled)))) =>
      self.finish_original_pure_cancelled(
        publisher,
        reference,
        run.compiled,
        operation=Some(operation),
        terminal_content=custody,
        retain~,
        returned_source_credentials=[],
      )
    Err(TerminalContentPublication(issue)) =>
      finish_failure(Preparation(Prepare(Publication(issue))))
    Err(issue) => finish_failure(TerminalContent(issue))
  }
}

///|
fn NativeTerminalSerializationWork::prepare_terminal_save(
  self : Self,
  retention : @publication.PublicationContract,
  result_payload_bytes : Int64,
  normalization : @host.ClientLocalNormalization,
  authoring : @publication.RunEvidenceValue,
  intent : @native_publication.NativeRunPublicationIntent,
  occurrence : @native_publication.NativeRunPublicationOccurrence,
  terminal : NativeAtomicValuesTerminal?,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
  custody : Ref[@publication_store.CapturedContentCustody?],
) -> Result[
  @native_publication.NativePreparedCapturedRunPublication,
  NativeTerminalContentIssue,
] {
  self
  .generate_terminal_content()
  .bind(generated => {
    generated
    .prepare_custody()
    .bind(pair => {
      let (candidate, original) = pair
      custody.val = Some(original)
      retain(GeneratedTerminalContent(original))
      generated
      .persist_generation(candidate, original)
      .bind(completed => {
        completed
        .publication_results(retention, result_payload_bytes)
        .bind(results => {
          retain(ResultContexts(results))
          self
          .publication_service(terminal)
          .bind(service => {
            retain(RetainedService(service))
            completed.prepare_publication(
              service, results, normalization, authoring, intent, occurrence,
            )
          })
        })
      })
    })
  })
}

///|
fn bind_original_terminal_source_input(
  work : NativeTerminalSerializationWork,
  graph : @host.ClientSerializationPlanGraph,
  input : @host.ClientSerializationInput,
  receipt : @execution.CompletedRelationExportReceipt,
  original : NativeRelationFileWholeEvidence,
  selected : @local.ClientInstalledManagedSerializationPreparation,
  demand : @local.ClientSerializationOutputDemand,
) -> Result[
  @host.ClientSerializationInputEvidence,
  @publication.RunEvidenceValueIssue,
] {
  guard @local.installed_managed_whole_serialization_capture_ledger(
      work.owner,
      work.prepared,
      selected,
      original.captures,
    )
    is Ok(ledger) else {
    return Err(
      @publication.RunEvidenceReferenceMismatch("content_source_owner"),
    )
  }
  let limits = demand.limits
  let captured = @host.admit_client_serialization_whole_captured_inputs(
    work.prepared,
    graph,
    ledger,
    original.captures.mapi((index, capture) => @host.ClientSerializationWholeCapture::{
      capture,
      identity: original.identities[index],
      logical: original.logicals[index],
      source_evidence: original.evidences[index],
      started_at: original.started,
      completed_at: original.completed,
    }),
    original.scope,
    limits.export_limits.values.max_work,
  )
  captured.bind(value => {
    @host.bind_client_acquired_serialization_input_identity(
      work.compiled,
      input,
      receipt,
      value,
      limits.contract_bytes,
      limits.contract_nodes,
      limits.contract_depth,
    )
  })
}

///|
fn NativeClientRelationFileWork::prepare_terminal_source_publication(
  self : Self,
  publisher : NativeLocalPublisherBinding,
  run : NativeLocalValuesRunDefinition,
  result_payload_bytes : Int64,
  normalization : @host.ClientLocalNormalization,
  authoring : @publication.RunEvidenceValue,
  intent : @native_publication.NativeRunPublicationIntent,
  occurrence : @native_publication.NativeRunPublicationOccurrence,
  terminal : NativeAtomicValuesTerminal,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
  custody : Ref[@publication_store.CapturedContentCustody?],
) -> Result[
  (@native_publication.NativePreparedCapturedRunPublication, Int32),
  NativeLocalValuesExecutionPublicationIssue,
] {
  guard self.access.source is ManagedWholeRelationFiles(owner, sources) &&
    self.start is FirstValuesStart(start) &&
    @local.terminal_serialization_evidence_entries(owner) is Some(entries) &&
    relation_file_result_publication_control_bytes(
      @host.prepared_client_result_count(self.prepared),
    )
    is Some(controls) else {
    return Err(SourceGeometry)
  }
  let evidence = match
    self.prepare_managed_whole_source_evidence(
      owner,
      sources.length(),
      65536,
      8192,
      controls,
      model_source_bindings=0,
    ) {
    Ok(value) => value
    Err(issue) => return Err(SourceWork(issue))
  }
  let work : NativeTerminalSerializationWork = {
    publisher,
    access: self.access.base,
    start,
    owner,
    prepared: self.prepared,
    compiled: run.compiled,
    sources: Some(evidence),
  }
  work
  .prepare_terminal_save(
    run.retention,
    result_payload_bytes,
    normalization,
    authoring,
    intent,
    occurrence,
    Some(terminal),
    retain,
    custody,
  )
  .map_err(issue => {
    match issue {
      TerminalContentPublication(original) =>
        NativeLocalValuesExecutionPublicationIssue::Preparation(
          Prepare(Publication(original)),
        )
      _ => TerminalContent(issue)
    }
  })
  .map(pending => {
    retain(PreparedSave(pending))
    terminal.observe_source_return(self, self.close_physical_children())
    (pending, entries)
  })
}
