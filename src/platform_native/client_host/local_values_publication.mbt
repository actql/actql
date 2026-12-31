///|
// Both fixed Work families read the exact retained policy once. This pure
// interpretation creates no current observation, authority or new policy.
fn original_work_publication_policy(
  prepared : @host.PreparedClientProgram,
  compiled : @host.ClientCompiledRun,
  record : NativeClientRunRecord,
  journal : NativeClientRunJournal,
) -> Result[String, NativeClientRunJournalIssue] {
  let expected = match run_policy_originals_wire(prepared, compiled~) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  guard record.publication_policy_originals is Some(original) else {
    return Err(PublicationPolicy(@checked.MissingDependency))
  }
  if original != expected {
    return Err(CustodyLost)
  }
  let bodies = match journal.publication_originals(original) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  Ok(@publication.captured_effect_dependency_body_cid(bodies[0]))
}

///|
pub(all) enum NativeClientValuesPublicationIssue {
  Work(NativeClientValuesWorkIssue)
  Policy(NativeClientRunJournalIssue)
  BindingMismatch
  Invocation(@publication.RunEvidenceValueIssue)
  Preparation(@local.ClientClosedValuesPreparationIssue)
  Service(@native_publication.NativeRunPublicationIssue)
  Publication(@native_publication.NativeCapturedRunPublicationPreparationIssue)
}

///|
// Publication can only use policy originals already retained before the start
// claim. Missing custody is not repaired from a new configuration or preparation.
fn local_values_publication_policy(
  work : NativeClientValuesWork,
) -> Result[String, NativeClientValuesPublicationIssue] {
  match work.require_current() {
    Ok(_) => ()
    Err(issue) => return Err(Work(issue))
  }
  let lookup = match work.original_access {
    None =>
      work.start
      .journal()
      .lookup(work.start.request(), (work.current)())
      .map_err(issue => NativeClientValuesPublicationIssue::Policy(issue))
    Some(access) =>
      access
      .lookup()
      .map_err(issue => NativeClientValuesPublicationIssue::Work(issue))
  }
  let record = match lookup {
    Ok(Retained(value)) => value
    Ok(UnresolvedHistory) => return Err(Policy(CustodyLost))
    Err(issue) => return Err(issue)
  }
  let policy = match
    original_work_publication_policy(
      work.prepared,
      work.compiled,
      record,
      work.start.journal(),
    ) {
    Err(issue) => return Err(Policy(issue))
    Ok(value) => value
  }
  work
  .require_current()
  .map_err(issue => NativeClientValuesPublicationIssue::Work(issue))
  .map(_ => policy)
}

///|
/// Both compilation representations use the exact original checked policy.
/// An empty external-input list is a formal observation, never a fake Source.
pub fn NativeClientValuesWork::publication_invocation(
  self : NativeClientValuesWork,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  (@publication.RunEvidenceValue, @publication.PublicationContract),
  NativeClientValuesPublicationIssue,
] {
  let policy = match local_values_publication_policy(self) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if self.managed is Some(owner) {
    if self.publication_invocation is Some(original) {
      return Ok(original)
    }
    let issued = match self.terminal_content {
      None =>
        @local.issue_program_publication_invocation(
          owner,
          self.prepared,
          self.compiled,
          self.definition,
          policy,
          max_wire_bytes,
          max_nodes,
          max_depth,
        )
      Some(content) => {
        guard content.generation is Some(generation) else {
          return Err(BindingMismatch)
        }
        @local.issue_scheduled_source_free_content_invocation(
          owner,
          self.prepared,
          self.compiled,
          self.definition,
          self.run,
          generation,
          max_wire_bytes,
          max_nodes,
          max_depth,
        )
      }
    }
    let invocation = match issued {
      Ok(value) => value
      Err(issue) => return Err(Preparation(issue))
    }
    // Retain the original issued pair before another fallible current check.
    self.publication_invocation = Some(invocation)
    return self
      .require_current()
      .map_err(issue => NativeClientValuesPublicationIssue::Work(issue))
      .map(_ => invocation)
  }
  let invocation = match
    @host.issue_client_compiled_local_values_invocation(
      self.compiled,
      self.definition,
      max_wire_bytes,
      max_nodes,
      max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Invocation(issue))
  }
  self
  .require_current()
  .map_err(issue => NativeClientValuesPublicationIssue::Work(issue))
  .map(_ => invocation)
}

///|
pub fn NativeClientValuesWork::install_publication_service(
  self : NativeClientValuesWork,
  store : @publication_store.Store,
  namespace_id : String,
  authorize : (@native_publication.NativeRunPublicationAuthorization) -> Bool,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  request_authorize~ : ((
    @publication.PublicationRequestContext,
    @native_publication.NativeRunPublicationAuthorization,
  ) -> Bool)? = None,
  terminal~ : NativeAtomicValuesTerminal? = None,
) -> Result[
  @native_publication.NativeRunPublicationService,
  NativeClientValuesPublicationIssue,
] {
  let bind_original : ((String) -> Result[Unit, NativeClientValuesWorkIssue])? = match
    self.original_access {
    None => None
    Some(access) => Some(binding => access.bind_publication(binding))
  }
  let fence_original : NativeClientPublicationFence? = match
    self.original_access {
    None => None
    Some(access) =>
      Some((binding, independent, borrowed) => {
        access.fence_publication(
          self.definition,
          binding,
          independent,
          borrowed,
          atomic_publication=store.uses_combined_publication(),
          terminal~,
        )
      })
  }
  install_native_client_work_publication_service(
    self.start.journal(),
    self.start.request(),
    self.definition,
    self.current,
    () => self.require_current(),
    store,
    namespace_id,
    authorize,
    max_wire_bytes,
    max_nodes,
    max_depth,
    original_host=self.original_access.map(access => access.host),
    original_operation=self.original_access.map(access => access.operation),
    request_authorize~,
    bind_original~,
    fence_original~,
    terminal~,
  ).map_err(issue => {
    match issue {
      Work(issue) => NativeClientValuesPublicationIssue::Work(issue)
      Journal(issue) => NativeClientValuesPublicationIssue::Policy(issue)
      Service(issue) => NativeClientValuesPublicationIssue::Service(issue)
    }
  })
}

///|
fn NativeClientMockModelWork::matches_publication_original(
  self : Self,
  request : @host.ClientRequestIdentity,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
) -> Bool {
  physical_equal(self.request, request) &&
  physical_equal(self.compiled, compiled) &&
  physical_equal(self.definition, definition)
}

///|
fn NativeClientMockModelWork::unbound_publication_issuer(
  self : Self,
  request : @host.ClientRequestIdentity,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
) -> @infer.ObservationIssuance? {
  guard self.publication_inputs is None &&
    self.original_model_store() is Some(_) &&
    self.matches_publication_original(request, compiled, definition) else {
    return None
  }
  self.observation
}

///|
fn NativeClientMockModelWork::bindable_publication_inputs(
  self : Self,
  issued : @infer.ObservationIssuance,
) -> (Array[String], Array[@publication.RunEvidenceValue])? {
  @infer.original_model_publication_inputs(
    issued,
    self.compiled,
    self.definition,
  )
}

///|
/// Adopt only the actual capture issuer for this Native Values Work. The
/// first Model remains responsible for the paired evidence and its funding.
pub fn NativeClientValuesWork::bind_model_publication(
  self : Self,
  leader : NativeClientMockModelWork,
) -> Result[Array[String], NativeClientValuesPublicationIssue] {
  guard self.managed is Some(owner) &&
    self.publication_invocation is None &&
    leader.unbound_publication_issuer(
      self.start.request(),
      self.compiled,
      self.definition,
    )
    is Some(issued) else {
    return Err(BindingMismatch)
  }
  let policy = match local_values_publication_policy(self) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard leader.observation_original() is Some((observation, invocation) as pair) &&
    leader.bindable_publication_inputs(issued) is Some((inputs, _) as material) else {
    return Err(BindingMismatch)
  }
  match
    @local.bind_program_model_publication_invocation(
      owner,
      self.prepared,
      self.compiled,
      self.definition,
      self.run,
      observation,
      invocation,
      inputs,
      policy,
      source_inputs=None,
      terminal_content=self.terminal_content.bind(value => value.generation),
    ) {
    Err(issue) => return Err(Preparation(issue))
    Ok(_) => ()
  }
  leader.publication_inputs = Some(material)
  self.publication_invocation = Some(pair)
  self
  .require_current()
  .map_err(issue => NativeClientValuesPublicationIssue::Work(issue))
  .map(_ => inputs)
}

///|
/// End semantic borrows after publication cleanup and before returning the
/// leader's Model reservation. Missing commit confirmation stays pending.
pub fn NativeClientValuesWork::retire_model_publication(self : Self) -> Bool {
  guard @host.client_compiled_run_has_infers(self.compiled) &&
    self.publication_invocation is Some((_, invocation)) else {
    return true
  }
  guard self.managed is Some(owner) &&
    @local.retire_program_model_publication_invocation(owner, invocation) else {
    return false
  }
  self.publication = None
  self.publication_invocation = None
  true
}

///|
fn local_values_publication_context_matches(
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  request : @host.ClientRequestIdentity,
  policy_cid : String,
  inputs : Array[String]?,
  results : Array[@native_publication.NativeCapturedResultPublicationContext],
  intent : @native_publication.NativeRunPublicationIntent,
  content~ : NativeFileModelContentResult? = None,
) -> Bool {
  if results.length() !=
    @host.client_compiled_run_result_names(compiled).length() ||
    results.is_empty() ||
    intent.authority_scope_cid !=
    @host.client_request_authority_scope_cid(request) {
    return false
  }
  let graph = @host.prepared_client_graph(compiled.owner)
  let scope = @publication.publication_contract_identity(definition)
  let plan = @publication.publication_contract_identity(
    @host.client_compiled_run_plan(compiled),
  )
  for index, result in results {
    if result.scope_cid != scope || result.computation_contract_cid != plan {
      return false
    }
    let matches = match content {
      Some(binding) if native_content_result_port_matches(
          graph,
          index,
          binding.task,
          binding.target,
        ) =>
        result.input_relation_cids is [input] &&
        input == binding.input &&
        result.effective_data_policy_cid == binding.policy
      _ =>
        result.effective_data_policy_cid == policy_cid &&
        (match inputs {
          None => result.input_relation_cids.is_empty()
          Some(original) => result.input_relation_cids == original
        })
    }
    if !matches {
      return false
    }
  }
  true
}

///|
/// Bind the exact compiled outputs to this publisher's retained generation.
/// All Native Local Values callers prepare the same result contexts.
pub fn NativeLocalPublisherBinding::original_values_result_contexts(
  self : Self,
  compiled : @host.ClientCompiledRun,
  retention : @publication.PublicationContract,
  policy_cid : String,
  inputs : Array[String],
  max_payload_bytes : Int64,
) -> Result[
  Array[@native_publication.NativeCapturedResultPublicationContext],
  NativeLocalPublisherBindingIssue,
] {
  // The reader re-derives this envelope from the admitted Run retention and
  // the retained Model data policy. Save that same envelope at publication.
  let retention = if @host.client_compiled_run_has_infers(compiled) {
    match
      @publication.issue_result_retention_for_data_policy(
        retention, policy_cid, 8192, 64, 8,
      ) {
      Ok(value) => value
      Err(_) => return Err(InvalidOriginal)
    }
  } else {
    retention
  }
  let contexts : Array[
    @native_publication.NativeCapturedResultPublicationContext,
  ] = []
  for _ in @host.client_compiled_run_result_names(compiled) {
    let generation = match self.sample_original_generation_cid() {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    contexts.push({
      retention,
      computation_contract_cid: @publication.publication_contract_identity(
        @host.client_compiled_run_plan(compiled),
      ),
      input_relation_cids: inputs,
      scope_cid: @publication.publication_contract_identity(self.definition),
      effective_data_policy_cid: policy_cid,
      store_authority_cid: self.target_cid,
      material_generation_cid: generation,
      max_payload_bytes,
    })
  }
  Ok(contexts)
}

///|
/// These stages preserve the CLI and SDK's existing failure projections.
pub(all) enum NativeOriginalValuesPublicationPreparationIssue {
  Limits
  Invocation(NativeClientValuesPublicationIssue)
  Service(NativeClientValuesPublicationIssue)
  Prepare(NativeClientValuesPublicationIssue)
}

///|
/// This preparation outcome already reclaimed its private payloads. A
/// preparation with pending cleanup must keep the original owner.
pub fn NativeOriginalValuesPublicationPreparationIssue::save_was_cancelled(
  self : Self,
) -> Bool {
  NativeLocalValuesExecutionPublicationIssue::Preparation(self).cancelled_save()
}

///|
/// Prepare ordinary Local publication through the existing captured-Run owner.
/// Keep budget selection, the original invocation, and acquisition of the
/// atomic terminal together for both entry points.
pub fn NativeClientValuesWork::prepare_original_values_publication(
  self : Self,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  contexts : Array[@native_publication.NativeCapturedResultPublicationContext],
  authoring : @publication.RunEvidenceValue,
  intent : @native_publication.NativeRunPublicationIntent,
  occurrence : @native_publication.NativeRunPublicationOccurrence,
  payload_limit : Int32,
  model_leader~ : NativeClientMockModelWork? = None,
  retain_service~ : ((@native_publication.NativeRunPublicationService) -> Unit)? = None,
) -> Result[
  (
    @native_publication.NativePreparedCapturedRunPublication,
    NativeAtomicValuesTerminal,
    Int32,
  ),
  NativeOriginalValuesPublicationPreparationIssue,
] {
  guard self.publication_limits(payload_limit) is Some((row_limits, limits)) &&
    self.publication_entry_limits() is Some((entries, evidence_entries)) else {
    return Err(Limits)
  }
  if self.publication_invocation(65536, 8192, 64) is Err(issue) {
    return Err(Invocation(issue))
  }
  let terminal = publisher.atomic_values_terminal(reference)
  let had_execution = self.execution is Some(_)
  let service = match
    self.install_publication_service(
      publisher.store,
      intent.namespace_id,
      _ => publisher.current(),
      65536,
      8192,
      64,
      request_authorize=Some((context, facts) => {
        publisher.authorize_request(context, facts)
      }),
      terminal=Some(terminal),
    ) {
    Ok(service) => service
    Err(issue) => return Err(Service(issue))
  }
  if retain_service is Some(retain) {
    retain(service)
  }
  self
  .prepare_local_publication(
    service,
    contexts,
    authoring,
    intent,
    occurrence,
    row_limits,
    entries,
    65536,
    limits,
    65536,
    8192,
    64,
    model_leader~,
    retire_terminal_execution=model_leader is None,
  )
  .map(pending => {
    // Sealing may already have returned the execution. Retry after the
    // Result bridges have closed if they still held the same Work.
    if model_leader is None && had_execution {
      self.retire_sealed_terminal_execution()
      terminal.physical_stop_confirmed = self.execution is None
    }
    (pending, terminal, evidence_entries)
  })
  .map_err(issue => Prepare(issue))
}

///|
/// Persist every declared Named Result from the original managed Values
/// occurrence. The checked bridge owns row/type/order validation; the existing
/// Native publication Owner owns payload custody, commit and cleanup retries.
/// No Run success, delivery grant or read permission is issued by preparation.
/// A terminal caller can relinquish its ability to resume from the Compute
/// outputs once every exact Result is sealed. Other callers keep their Work.
pub fn NativeClientValuesWork::prepare_local_publication(
  self : NativeClientValuesWork,
  service : @native_publication.NativeRunPublicationService,
  results : Array[@native_publication.NativeCapturedResultPublicationContext],
  authoring : @publication.RunEvidenceValue,
  intent : @native_publication.NativeRunPublicationIntent,
  occurrence : @native_publication.NativeRunPublicationOccurrence,
  row_limits : @execution.RetainedRowDecodeLimits,
  max_entries : Int32,
  max_name_bytes : Int32,
  limits : @host.PublicationOutputExportLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  model_leader~ : NativeClientMockModelWork? = None,
  retire_terminal_execution~ : Bool = false,
) -> Result[
  @native_publication.NativePreparedCapturedRunPublication,
  NativeClientValuesPublicationIssue,
] {
  let policy_cid = match local_values_publication_policy(self) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let (input_cids, model_evidence, content) = match model_leader {
    None => {
      guard !@host.client_compiled_run_has_infers(self.compiled) else {
        return Err(BindingMismatch)
      }
      let generated = match self.terminal_content {
        None => []
        Some(content) => {
          guard content.generation is Some(generation) &&
            @host.client_serialization_generation_capture_for(
              generation,
              self.compiled,
              self.definition,
            )
            is Some(original) else {
            return Err(BindingMismatch)
          }
          [original]
        }
      }
      (None, [], generated)
    }
    Some(leader) => {
      guard self.publication_invocation is Some((observation, invocation)) &&
        leader.matches_publication_original(
          self.start.request(),
          self.compiled,
          self.definition,
        ) &&
        leader
        .retained_observation_issuer()
        .bind(@infer.observation_issuance_value_with_content)
        is Some((expected_observation, expected_invocation, content)) &&
        physical_equal(observation, expected_observation) &&
        physical_equal(invocation, expected_invocation) &&
        leader.publication_inputs is Some((inputs, evidence)) else {
        return Err(BindingMismatch)
      }
      (Some(inputs), evidence, content)
    }
  }
  let generated_result = match
    native_model_content_result_binding(
      self.compiled,
      self.definition,
      self.terminal_content.bind(value => value.generation),
    ) {
    Ok(value) => value
    Err(issue) => return Err(Work(Start(issue)))
  }
  if !local_values_publication_context_matches(
      self.compiled,
      self.definition,
      self.start.request(),
      policy_cid,
      input_cids,
      results,
      intent,
      content=generated_result,
    ) {
    return Err(BindingMismatch)
  }
  let (observation, invocation) = match
    self.publication_invocation(max_wire_bytes, max_nodes, max_depth) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if self.managed is Some(owner) && self.publication is None {
    match
      @local.reserve_program_publication(
        owner,
        self.prepared,
        sealed_replay=service.uses_sealed_result_replay(),
      ) {
      Ok(value) => self.publication = Some(value)
      Err(issue) => return Err(Preparation(issue))
    }
  }
  let normalization_journal = match self.normalization_evidence() {
    Ok(value) => value
    Err(issue) => return Err(Work(issue))
  }
  let bridges : Array[@local.LocalValuesResultExport] = []
  for index in 0..<results.length() {
    let borrow_original = model_leader is None ||
      generated_result
      .map(binding => {
        @strategy.graph_result_task(
          @strategy.captured_dag_graph(self.run),
          index,
        ) ==
        Some(binding.task)
      })
      .unwrap_or(false)
    match
      self.prepare_result_export(
        index,
        row_limits,
        max_entries,
        max_name_bytes,
        limits,
        borrow_original~,
      ) {
      Ok(value) => bridges.push(value)
      Err(issue) => {
        for bridge in bridges {
          bridge.close()
        }
        return Err(Work(issue))
      }
    }
  }
  match self.require_current() {
    Ok(_) => ()
    Err(issue) => {
      for bridge in bridges {
        bridge.close()
      }
      return Err(Work(issue))
    }
  }
  let records = native_local_original_publication_records(
    self.publication,
    service,
  )
  let prepared = @native_publication.prepare_exported_effect_free_run_publication_native(
    service,
    self.run,
    native_local_captured_publication_context(
      self.compiled,
      self.definition,
      invocation,
      observation,
      normalization_journal,
      [],
      model_evidence,
      authoring,
    ),
    bridges.map(bridge => bridge.output_export()),
    results,
    intent,
    occurrence,
    publication=self.publication,
    content~,
    records~,
    after_all_results_sealed=if retire_terminal_execution &&
      model_leader is None {
      Some(() => self.retire_sealed_terminal_execution())
    } else {
      None
    },
  ).map_err(issue => NativeClientValuesPublicationIssue::Publication(issue))
  // The synchronous persistence traversal and its receipt replay have ended.
  // Pending Store cleanup remains inside the original preparation result.
  for bridge in bridges {
    bridge.close()
  }
  prepared
}

///|
fn native_local_captured_publication_context(
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  observation : @publication.RunEvidenceValue,
  normalization_journal : @publication.RunEvidenceValue,
  source_evidence : Array[@publication.RunEvidenceValue],
  model_evidence : Array[@publication.RunEvidenceValue],
  authoring : @publication.RunEvidenceValue,
) -> @native_publication.NativeEffectFreeRunContext {
  {
    admission: @host.client_compiled_run_admission(compiled),
    run_definition: definition,
    invocation,
    observation,
    normalization_journal,
    binding_names: [],
    binding_digests: [],
    source_evidence,
    model_evidence,
    barrier_attempt_receipt_cids: [],
    source_advances: [],
    authoring,
  }
}
