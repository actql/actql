///|
/// Immutable bounds from this SAME checked physical Plan. Current/Source and
/// publication authority remain at the actual Work/service boundaries.
pub fn NativeClientRelationFileWork::publication_limits(
  self : NativeClientRelationFileWork,
  max_payload_bytes : Int32,
) -> (@execution.RetainedRowDecodeLimits, @host.PublicationOutputExportLimits)? {
  match (self.plan, self.access.source) {
    (ManagedSourceFileExecution(rows, _, _), ManagedRelationFiles(owner, _, _))
    | (
      ManagedSourceFileExecution(rows, _, _),
      ManagedWholeRelationFiles(owner, _, _),
    ) =>
      @local.installed_managed_publication_limits(
        owner,
        self.prepared,
        max_payload_bytes,
      ).map(limits => (rows, limits))
    _ => None
  }
}

///|
pub fn NativeClientRelationFileWork::publication_entry_limits(
  self : NativeClientRelationFileWork,
) -> (Int32, Int32)? {
  match self.plan {
    ManagedSourceFileExecution(_, bridge, evidence) => Some((bridge, evidence))
  }
}

///|
// Exact existing body extents plus this phase's quoted identity/metadata peak.
// A failed grow is sticky on this Work; neither retry nor retirement refunds it.
fn NativeClientRelationFileWork::grow_publication_identity(
  self : Self,
  metadata : Int64,
  capacity : @execution.ExecutionCapacity,
  basis~ : (Int64, Int64)? = None,
  coheld~ : Bool = false,
) -> Result[Unit, NativeClientSourceWorkIssue] {
  if self.publication_growing ||
    self.stopping ||
    !self.entry.arena.matches_business_scope(false) {
    return Err(OriginalRunNotCurrent)
  }
  guard (match self.access.source {
      ManagedRelationFiles(owner, _, _)
      | ManagedWholeRelationFiles(owner, _, _) => Some(owner)
      _ => None
    })
    is Some(owner) &&
    @local.installed_managed_preparation_admission_original(
      owner,
      self.prepared,
      self.start.request(),
    )
    is Some(admission) else {
    return Err(OriginalRunNotCurrent)
  }
  let ledger = @strategy.captured_dag_ledger(self.run.unwrap())
  let current = match
    @resources.prepared_run_native_capacity(admission, self.prepared, ledger) {
    Err(issue) => return Err(InstalledRun(@local.Resource(issue)))
    Ok(value) => value
  }
  let original = self.publication_basis.unwrap_or(current)
  let replace_basis = self.publication_basis is None &&
    (basis is None || coheld)
  let basis = if coheld { current } else { basis.unwrap_or(original) }
  if replace_basis {
    self.publication_basis = Some(original)
  }
  let (r, e) = basis
  guard @execution.checked_preparation_add_product(r, metadata, 1L) is Some(r) &&
    @execution.checked_preparation_add_product(e, metadata, 1L) is Some(e) &&
    @execution.checked_preparation_add_product(
      r,
      @execution.execution_capacity_retained_bytes(capacity),
      1L,
    )
    is Some(r) &&
    @execution.checked_preparation_add_product(
      e,
      @execution.execution_capacity_execution_bytes(capacity),
      1L,
    )
    is Some(e) else {
    return Err(Configuration)
  }
  // Preserve the live increase in subsequent, absolute publication quotes.
  // Earlier temporary Source/Model quotes can still be reused as before.
  let next_basis = if coheld {
    guard @execution.checked_preparation_add_product(
        original.0,
        r - current.0,
        1L,
      )
      is Some(retained) &&
      @execution.checked_preparation_add_product(original.1, e - current.1, 1L)
      is Some(execution) else {
      return Err(Configuration)
    }
    Some((retained, execution))
  } else {
    self.publication_basis
  }
  self.publication_growing = true
  let result = @resources.grow_prepared_run_native_work_capacity(
    admission,
    self.prepared,
    ledger,
    Int64::max(r, current.0),
    Int64::max(e, current.1),
  )
  self.publication_growing = false
  match result {
    Err(issue) => Err(InstalledRun(@local.Resource(issue)))
    Ok(_) => {
      self.publication_basis = next_basis
      self.require_current()
    }
  }
}

///|
/// Borrow only the SAME retained publication refusal. This does not retry an
/// invocation, observe currentness, grow capacity or consume the primary.
pub fn NativeClientRelationFileWork::publication_invocation_failure(
  self : NativeClientRelationFileWork,
) -> NativeClientSourceWorkIssue? {
  self.publication_identity_issue
}

///|
/// Evidence from the actual retained whole input and original source policy.
/// This issues once on the same Run and cannot substitute an empty audit.
pub fn NativeClientRelationFileWork::publication_invocation(
  self : NativeClientRelationFileWork,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  (
    Array[@publication.RunEvidenceValue],
    Array[@publication.RunEvidenceValue],
    @publication.RunEvidenceValue,
    @publication.PublicationContract,
    Array[String],
    String,
  ),
  NativeClientSourceWorkIssue,
] {
  if self.publication_identity_issue is Some(issue) {
    return Err(issue)
  }
  if self.publication_growing {
    return Err(OriginalRunNotCurrent)
  }
  let result = self.publication_invocation_original(
    max_wire_bytes, max_nodes, max_depth,
  )
  if result is Err(issue) {
    self.publication_identity_issue = Some(issue)
  }
  result
}

///|
fn NativeClientRelationFileWork::publication_invocation_original(
  self : NativeClientRelationFileWork,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  (
    Array[@publication.RunEvidenceValue],
    Array[@publication.RunEvidenceValue],
    @publication.RunEvidenceValue,
    @publication.PublicationContract,
    Array[String],
    String,
  ),
  NativeClientSourceWorkIssue,
] {
  match self.require_current() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if self.publication_original is Some(original) {
    return Ok(original)
  }
  if @host.client_compiled_run_has_infers(self.compiled) {
    return Err(FileWorkSourceBinding)
  }
  self
  .capture_source_publication_originals(max_wire_bytes, max_nodes)
  .bind(pair => {
    let (owner, sources) = pair
    @local.issue_program_captured_publication_invocation(
      owner,
      self.prepared,
      self.compiled,
      self.definition,
      sources.captures,
      sources.identities,
      sources.requirements,
      sources.evidences,
      sources.logicals,
      sources.keyed,
      sources.scope,
      sources.policy,
      sources.started,
      sources.completed,
      max_wire_bytes,
      max_nodes,
      max_depth,
      retained_source_metadata=sources.retained_source_metadata,
    )
    .map_err(issue => NativeClientSourceWorkIssue::Preparation(issue))
    .bind(value => {
      self.retain_source_publication_invocation(sources, value.0, value.1)
    })
  })
}

///|
fn NativeClientRelationFileWork::capture_source_publication_originals(
  self : Self,
  max_wire_bytes : Int32,
  max_nodes : Int32,
) -> Result[
  (@local.ClientInstalledManagedRun, NativeFilePublicationSources),
  NativeClientSourceWorkIssue,
] {
  let count = @strategy.graph_result_count(
    @strategy.captured_dag_graph(self.run.unwrap()),
  )
  guard relation_file_result_publication_control_bytes(count)
    is Some(result_controls) else {
    return Err(Configuration)
  }
  let (owner, count) = match self.access.source {
    ManagedRelationFiles(owner, sources, _) => (owner, sources.length())
    ManagedWholeRelationFiles(owner, sources, _) => (owner, sources.length())
    _ => return Err(Configuration)
  }
  guard self.source is Managed(captured_count, capture_at, _) &&
    captured_count() == count else {
    return Err(Configuration)
  }
  self
  .capture_managed_publication_sources(
    owner, count, capture_at, max_wire_bytes, max_nodes, result_controls,
  )
  .map(sources => (owner, sources))
}

///|
pub fn NativeClientRelationFileWork::install_publication_service(
  self : NativeClientRelationFileWork,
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
  NativeClientSourcePublicationIssue,
] {
  install_native_client_work_publication_service(
    self.start.journal(),
    self.start.request(),
    self.definition,
    () => self.access.current(),
    () => self.require_publication_current(),
    store,
    namespace_id,
    authorize,
    max_wire_bytes,
    max_nodes,
    max_depth,
    original_host=Some(self.access.base.host),
    original_operation=Some(self.access.base.operation),
    request_authorize~,
    bind_original=Some(binding => {
      self.access.base
      .bind_publication(binding)
      .map_err(issue => NativeClientSourceWorkIssue::OriginalOperation(issue))
    }),
    fence_original=Some((binding, independent, borrowed) => {
      self.access.base.fence_publication(
        self.definition,
        binding,
        independent,
        borrowed,
        atomic_publication=store.uses_combined_publication(),
        terminal~,
      )
    }),
    terminal~,
  ).map_err(issue => {
    match issue {
      Work(issue) => NativeClientSourcePublicationIssue::Work(issue)
      Journal(issue) => NativeClientSourcePublicationIssue::Policy(issue)
      Service(issue) => NativeClientSourcePublicationIssue::Service(issue)
    }
  })
}

///|
pub fn NativeClientRelationFileWork::prepare_local_publication(
  self : NativeClientRelationFileWork,
  service : @native_publication.NativeRunPublicationService,
  results : Array[@native_publication.NativeCapturedResultPublicationContext],
  original_normalization : @host.ClientLocalNormalization,
  authoring : @publication.RunEvidenceValue,
  intent : @native_publication.NativeRunPublicationIntent,
  occurrence : @native_publication.NativeRunPublicationOccurrence,
  limits : @host.PublicationOutputExportLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  model_leader~ : NativeClientMockModelWork? = None,
) -> Result[
  @native_publication.NativePreparedCapturedRunPublication,
  NativeClientSourcePublicationIssue,
] {
  let (source, _logical, observation, invocation, input_cid, policy) = match
    self.publication_invocation(max_wire_bytes, max_nodes, max_depth) {
    Err(issue) => return Err(Work(issue))
    Ok(value) => value
  }
  let (model, content) = match
    (@host.client_compiled_run_has_infers(self.compiled), model_leader) {
    (false, None) => {
      let content = if self.model_content is Some(work) {
        guard work.generation is Some(generation) &&
          @host.client_serialization_generation_capture_for(
            generation,
            self.compiled,
            self.definition,
          )
          is Some(completed) else {
          return Err(SourceBindingMismatch)
        }
        [completed]
      } else {
        []
      }
      ([], content)
    }
    (true, Some(leader)) => {
      guard leader.matches_publication_original(
          self.start.request(),
          self.compiled,
          self.definition,
        ) &&
        leader
        .retained_observation_issuer()
        .bind(@infer.observation_issuance_value_with_content)
        is Some((issued_observation, issued_invocation, generations)) &&
        physical_equal(issued_observation, observation) &&
        physical_equal(issued_invocation, invocation) &&
        leader.publication_inputs is Some((original_inputs, evidence)) &&
        physical_equal(original_inputs, input_cid) else {
        return Err(SourceBindingMismatch)
      }
      (evidence, generations)
    }
    _ => return Err(SourceBindingMismatch)
  }
  let generated_result = match self.model_content_result_binding() {
    Ok(value) => value
    Err(issue) => return Err(Work(issue))
  }
  guard (match self.access.source {
      ManagedRelationFiles(owner, _, _)
      | ManagedWholeRelationFiles(owner, _, _) => Some(owner)
      _ => None
    })
    is Some(owner) &&
    local_values_publication_context_matches(
      self.compiled,
      self.definition,
      self.start.request(),
      policy,
      Some(input_cid),
      results,
      intent,
      content=generated_result,
    ) else {
    return Err(SourceBindingMismatch)
  }
  if self.publication is None {
    match
      @local.reserve_program_publication(
        owner,
        self.prepared,
        sealed_replay=service.uses_sealed_result_replay(),
      ) {
      Err(issue) => return Err(Work(Preparation(issue)))
      Ok(value) => self.publication = Some(value)
    }
  }
  let normalization = match
    @host.prepared_client_local_normalization_evidence(
      self.prepared,
      original_normalization,
    ) {
    Err(issue) => return Err(Normalization(issue))
    Ok(value) => value
  }
  let outputs = match self.prepare_result_exports(limits) {
    Err(issue) => return Err(Work(issue))
    Ok(value) => value
  }
  match self.require_current() {
    Err(issue) => return Err(Work(issue))
    Ok(_) => ()
  }
  let records = native_local_original_publication_records(
    self.publication,
    service,
  )
  let prepared = @native_publication.prepare_exported_effect_free_run_publication_native(
    service,
    self.run.unwrap(),
    native_local_captured_publication_context(
      self.compiled,
      self.definition,
      invocation,
      observation,
      normalization,
      source,
      model,
      authoring,
    ),
    outputs,
    results,
    intent,
    occurrence,
    publication=self.publication,
    content~,
    records~,
  ).map_err(issue => CapturedPublication(issue))
  self.close_export()
  prepared
}

///|
// Keep the excess above the usual Invocation quote in the same publication
// Work. Later identity and export quotes must continue to coexist with it.
fn NativeClientRelationFileWork::retain_invocation_source_metadata(
  self : Self,
  sources : Array[@publication.RunEvidenceValue],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  retained~ : Int64,
) -> Result[Int64, NativeClientSourceWorkIssue] {
  guard @host.client_invocation_source_metadata_growth(
      sources, max_wire_bytes, max_nodes,
    )
    is Some(additional) else {
    return Err(Preparation(PublicationInvocation(RunEvidenceInvalidWire)))
  }
  if additional <= retained {
    return Ok(retained)
  }
  self.reserve_source_growth(additional - retained).map(_ => additional)
}

///|
fn NativeClientRelationFileWork::reserve_source_growth(
  self : Self,
  extra : Int64,
) -> Result[Unit, NativeClientSourceWorkIssue] {
  if extra == 0L {
    return Ok(())
  }
  self.grow_publication_identity(
    extra,
    @execution.execution_capacity(0L, 0L).unwrap(),
    coheld=true,
  )
}
