///|
/// Keeps the checked Effect Plan and its children until the original Request returns.
pub(all) struct NativeLocalFileEffectWork {
  first : NativeLocalEffectCompilation
  _retained_prepared : @host.PreparedClientEffectComputation
  _retained_plan : @local.ClientInstalledEffectManagedPlan
  _retained_import_recipes : Array[Array[@execution.ExecutionCapacity]]
  mut source_start : NativeClientWorkFirstStart?
  mut scope : @host.ClientModelReadScope?
  mut source_started_at : String?
  mut source_completed_at : String?
  mut prefix : @local.ClientOriginalComposedKeyedPrefix?
  mut lookup : @host.ClientKeyedLookupInput?
  mut model_read : NativeLocalEffectModelRead?
  mut model_output : @execution.CompletedOutput?
  mut direct_sources : NativeLocalFileEffectEvidence?
  mut _retained_local_model_observation : @publication.CapturedEffectDependencyBody?
  mut _retained_local_model_dependencies : Array[(String, String, String)]?
  mut model_use : @infer.OutputUse?
  mut effect_host : @builtin.ConfiguredComputeHost[@strategy.RunIssue]?
  mut effect_capture : @strategy.CapturedEffectRunDAG?
  mut suffix : @local.LocalValuesExecution?
  mut suffix_failure : @local.LocalValuesExecutionFailure?
  mut proposals : NativeLocalEffectProposals?
  mut preview : NativeLocalEffectPreview?
  mut computation : NativeLocalEffectComputation?
  mut source_review : NativeMockEffectReview?
  read_lifetime : @checkpoint.EffectReadLifetime
  targets : Array[NativeLocalFileEffectTarget]
  keyed_reads : Array[
    @checkpoint.EffectReadGate[@local.ClientInstalledKeyedSourceRead],
  ]
  acquisition : NativeLocalFileEffectSources
}

///|
pub fn NativeLocalFileEffectWork::model_graph(
  self : Self,
) -> @host.ClientInferPlanGraph {
  self.first._retained_models[0].graph
}

///|
pub fn NativeLocalFileEffectWork::new(
  first : NativeLocalEffectCompilation,
  prepared : @host.PreparedClientEffectComputation,
  plan : @local.ClientInstalledEffectManagedPlan,
  capture_recipes : Array[Array[@execution.ExecutionCapacity]],
) -> NativeLocalFileEffectWork {
  {
    first,
    _retained_prepared: prepared,
    _retained_plan: plan,
    _retained_import_recipes: capture_recipes,
    source_start: None,
    scope: None,
    source_started_at: None,
    source_completed_at: None,
    prefix: None,
    lookup: None,
    model_read: None,
    model_output: None,
    direct_sources: None,
    _retained_local_model_observation: None,
    _retained_local_model_dependencies: None,
    model_use: None,
    effect_host: None,
    effect_capture: None,
    suffix: None,
    suffix_failure: None,
    proposals: None,
    preview: None,
    computation: None,
    source_review: None,
    read_lifetime: @checkpoint.EffectReadLifetime::open(),
    targets: [],
    keyed_reads: [],
    acquisition: NativeLocalFileEffectSources::new(),
  }
}

///|
// Caller state on the original Model Read, not another resource or cleanup
// owner. Retain the Read before claiming its consumer, and every identity scan
// before advancing. A failed constructor leaves these same originals intact.
pub(all) struct NativeLocalEffectModelRead {
  read : @host.ClientModelReadPreparation
  mut consumer : @host.ClientModelReadConsumer?
  mut scan : @execution_query.CapturedSourceCellIdentityScan?
  identities : Array[@execution_query.CapturedSourceRelationIdentity]
  logicals : Array[@publication.RunEvidenceValue]
  observations : Array[@publication.RunEvidenceValue]
  roots : Array[NativeLocalEffectModelRoot]
  mut root_work : Int64
  mut retained : Int64
  mut execution : Int64
}

///|
// A borrowed provider child on the SAME Model Read, never another resource
// owner or Run. Its real cleanup must precede Source/Read retirement.
pub(all) struct NativeLocalEffectModelRoot {
  task : Int32
  sequence : @execution.GeneratedSequence
  inputs : Array[@compute_local.ManagedProviderInput]
  bindings : Array[(Int32, Int32, @execution.ProducerRead)]
  mut child : @compute_local.ManagedProviderExecution?
  mut output : @execution.CompletedOutput?
  mut completed : @execution.CompletedSegmentInputs?
}

///|
pub fn NativeLocalFileEffectWork::issue_direct_file_source_evidence(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  bound : @host.PreparedClientEffectRun,
) -> Result[Unit, NativeLocalEffectSourceIdentityIssue] {
  guard self.direct_sources is None &&
    self.effect_capture is Some(captured) &&
    self.source_started_at is Some(started) &&
    self.source_completed_at is Some(completed) else {
    return Err(Coverage)
  }
  self.first.issue_file_effect_source_evidence(
    run,
    self._retained_plan,
    bound,
    captured,
    self.acquisition.captured_inputs,
    self.acquisition.sources,
    self.acquisition.input_originals,
    started,
    completed,
    held => self.direct_sources = Some(held),
  )
}

///|
pub fn NativeLocalFileEffectWork::issue_direct_values_evidence(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  bound : @host.PreparedClientEffectRun,
  installation : @local.ClientLocalRunInstallationData,
) -> Result[Unit, NativeLocalEffectSourceIdentityIssue] {
  guard self.direct_sources is None &&
    self.source_start is Some(_) &&
    self.acquisition.captured_inputs.is_empty() &&
    self.effect_capture is Some(captured) &&
    installation.source_free is Some(values) else {
    return Err(Coverage)
  }
  self.first.issue_file_effect_values_evidence(
    run,
    self._retained_plan,
    bound,
    captured,
    values.result_policy_cid,
    held => self.direct_sources = Some(held),
  )
}

///|
pub fn NativeLocalFileEffectWork::stop_direct_source_scan(self : Self) -> Bool {
  self.direct_sources.map(held => held.stop_scan()).unwrap_or(true)
}

///|
pub fn NativeLocalFileEffectWork::retire_direct_source_evidence(
  self : Self,
) -> Result[Unit, NativeLocalEffectSourceIdentityIssue] {
  guard self.direct_sources is Some(held) else { return Ok(()) }
  held.close().map(_ => self.direct_sources = None)
}

///|
pub fn NativeLocalFileEffectWork::prepare_direct_proposals(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  retention : @publication.PublicationContract,
  max_bytes : Int32,
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> Unit raise NativeLocalEffectProposalStop {
  guard self.proposals is None &&
    self.direct_sources is Some(direct) &&
    self.effect_capture is Some(captured) &&
    self.effect_host is Some(host) &&
    self.suffix is Some(execution) else {
    raise NativeLocalEffectProposalStop::Unavailable
  }
  prepare_native_local_direct_effect_proposals(
    run,
    {
      first: self.first,
      prepared: self._retained_prepared,
      plan: self._retained_plan,
      capture_recipes: self._retained_import_recipes,
      direct,
      captured,
      host,
      execution,
      acquisition: self.acquisition,
    },
    retention,
    max_bytes,
    held => self.proposals = Some(held),
    report,
  )
}

///|
pub fn NativeLocalFileEffectWork::build_preview(
  state : Self,
  installations : Array[LocalProjectMockWriteInstallation],
  store_authority_cid : String,
  max_bytes : Int32,
  max_fields : Int32,
  observe : () -> (
    @publication.RunEvidenceValue,
    @publication.PublicationContract,
    Array[@publication.RunEvidenceValue],
    Array[@publication.RunEvidenceValue],
    String?,
  ) raise Error,
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> (
  NativeLocalEffectProposals,
  @host.ClientEffectRunMaterials,
  NativeLocalEffectPreview,
) raise Error {
  guard state.effect_capture is Some(captured) &&
    state.proposals is Some(proposals) &&
    proposals.materials is Some(materials) &&
    state.preview is None else {
    raise NativeLocalEffectPreviewIssue::Stage(CaptureTuple, None)
  }
  let preview = build_native_local_effect_preview(
    {
      captured,
      request: state.first.request,
      capture_recipes: state._retained_import_recipes,
      lookup: state.lookup,
      targets: state.targets,
    },
    proposals,
    materials,
    installations,
    store_authority_cid,
    max_bytes,
    max_fields,
    () => observe(),
    held => state.preview = Some(held),
    report,
  )
  (proposals, materials, preview)
}

///|
pub fn NativeLocalFileEffectWork::bind_direct_dependencies(
  state : Self,
  run : @local.ClientInstalledManagedRun,
  retention : Array[@publication.CapturedEffectDependencyBody],
  store_authority : String,
  max_bytes : Int32,
  report : (NativeLocalEffectProposalIssue) -> Unit,
  values_installation~ : @local.ClientLocalValuesInstallationData? = None,
) -> Unit raise NativeLocalEffectPreviewIssue {
  guard state.direct_sources is Some(direct) &&
    state.proposals is Some(proposals) &&
    state.preview is Some(preview) else {
    raise NativeLocalEffectPreviewIssue::DependencyInventoryUnavailable
  }
  preview.prepare_direct_effect_dependencies(
    run,
    state.first,
    state._retained_plan,
    proposals,
    direct,
    retention,
    store_authority,
    max_bytes,
    report,
    values_installation~,
  )
}

///|
pub fn NativeLocalFileEffectWork::build_computation(
  state : Self,
  limits : @host.PublicationOutputExportLimits,
  max_bytes : Int32,
  report : (NativeLocalEffectProposalIssue) -> Unit,
  managed_run~ : @local.ClientInstalledManagedRun? = None,
) -> Unit raise NativeLocalEffectComputationIssue {
  guard state.effect_capture is Some(captured) &&
    state.proposals is Some(proposals) &&
    state.preview is Some(preview) &&
    state.suffix is Some(execution) &&
    state.computation is None else {
    raise NativeLocalEffectComputationIssue::Unavailable
  }
  build_native_local_effect_computation(
    {
      captured,
      proposals,
      preview,
      execution,
      prepared: state._retained_prepared,
      request: state.first.request,
      plan: state._retained_plan,
      direct_sources: state.direct_sources,
    },
    limits,
    max_bytes,
    held => state.computation = Some(held),
    report,
    managed_run~,
  )
}

///|
/// Save the waiting checkpoint of the retained File/Model Effect Work.
pub fn NativeLocalFileEffectWork::save_review_in_original_read(
  self : Self,
  journal : NativeLocalJournalCapture,
  store : @publication_store.Store,
  installation : @local.ClientLocalRunInstallationData,
  models : Array[NativeClientMockModelWork],
  principal : String,
  connection : String,
  current_time : () -> String,
  direct_current : (() -> Bool)?,
  max_bytes : Int32,
  https_write~ : NativeLocalConfiguredHttpsWrite? = None,
) -> Result[
  @host.ClientCheckpointWaitingProjection,
  NativeLocalEffectReviewSaveIssue,
] {
  guard self.proposals is Some(proposals) &&
    proposals.materials is Some(materials) &&
    self.preview is Some(preview) &&
    self.computation is Some(computation) &&
    computation._retained_manifest is Some(manifest) &&
    computation._retained_receipt is Some(receipt) &&
    computation._retained_captured is Some(captured) else {
    return Err(Unavailable)
  }
  let borrow_materials = fn() -> NativeLocalEffectReviewMaterials {
    {
      materials,
      invocation: preview._retained_invocation,
      definitions: computation.definitions,
      artifacts: computation.artifacts,
      derivations: computation.derivations,
      orderings: computation.orderings,
      retentions: computation.retentions,
      schema_wires: computation.schema_wires,
      codec_cids: computation.codec_cids,
      manifest,
      receipt,
      captured,
      preview_identity: @strategy.captured_effect_preview_ledger_identity(
        preview.inputs,
      ),
      review_wire: preview._retained_wire,
      authoring_cid: @publication.run_evidence_value_identity(
        preview._retained_authoring,
      ),
      store_authority: installation.store_authority_cid,
      snapshots: computation.snapshots,
    }
  }
  let direct = fn() -> NativeLocalDirectEffectReviewOwner? {
    guard self.source_start is Some(first) &&
      self.source_review is None &&
      (
        proposals._retained_combined_source_unit is Some(_) ||
        (
          self.first.is_mock_values_create() &&
          self.direct_sources is Some(direct) &&
          direct._retained_values_publication is Some(_)
        )
      ) &&
      direct_current is Some(owner_current) else {
      return None
    }
    Some({
      first,
      namespace_id: installation.namespace_id,
      principal,
      current_time,
      owner_current,
      retain: saved => self.source_review = Some(saved),
    })
  }
  journal.save_effect_review_in_original_read(
    store,
    borrow_materials,
    models,
    direct,
    connection,
    max_bytes,
    https_write~,
  )
}

///|
pub(all) enum NativeLocalFileEffectCloseIssue {
  Review(NativeClientMockModelIssue)
  Target(NativeLocalFileEffectTargetIssue)
  Source(@row_file.NativeRelationFileIssue)
  Read(@local.ClientInstalledSourceReadIssue)
  Evidence(NativeLocalEffectSourceIdentityIssue)
  Managed(@local.ClientInstalledManagedRunIssue)
}

///|
/// Release the retained publication children before the original Source Read.
pub fn NativeLocalFileEffectWork::close_publication_children(
  self : Self,
  run : @local.ClientInstalledManagedRun?,
) -> Result[Bool, NativeLocalFileEffectCloseIssue] {
  if self.source_review is Some(saved) {
    match saved.close() {
      Err(issue) => return Err(Review(issue))
      Ok(false) => return Ok(false)
      Ok(true) => self.source_review = None
    }
  }
  for target in self.targets {
    let closed = target.close() catch { issue => return Err(Target(issue)) }
    if !closed {
      return Ok(false)
    }
  }
  self.targets.clear()
  self.targets.shrink_to_fit()
  if self.computation is Some(computation) {
    computation.close()
    self.computation = None
  }
  if self.preview is Some(preview) {
    // Preview borrows the SAME captured pins; proposals below are their
    // original release owner. Only retire its own verifier continuations.
    for verifier in preview.verifiers {
      @strategy.cancel_captured_effect_plan_verifier(verifier)
    }
    self.preview = None
  }
  // Sever this caller's output alias before the original Model releases it.
  // This is no physical ACK and does not clear any child obligation.
  if self.proposals is Some(proposals) {
    if !proposals.close() {
      return Ok(false)
    }
    self.proposals = None
  }
  if self.suffix_failure is Some(failure) {
    if !@local.retry_local_values_execution_failure_cleanup(failure) {
      return Ok(false)
    }
    self.suffix_failure = None
  }
  if self.suffix is Some(suffix) {
    if !suffix.close() {
      return Ok(false)
    }
    self.suffix = None
  }
  if run is Some(run) {
    match @local.retire_installed_effect_captured_consumers(run) {
      Err(_) => return Ok(false)
      Ok(false) => return Ok(false)
      Ok(true) => ()
    }
  }
  self.effect_host = None
  self.effect_capture = None
  Ok(true)
}

///|
/// Return the direct Effect's original readers after all Result borrowers close.
pub fn NativeLocalFileEffectWork::close_direct_request(
  self : Self,
  run : @local.ClientInstalledManagedRun?,
) -> Result[Bool, NativeLocalFileEffectCloseIssue] {
  match self.close_publication_children(run) {
    Err(issue) => return Err(issue)
    Ok(false) => return Ok(false)
    Ok(true) => ()
  }
  if !self.stop_direct_source_scan() {
    return Ok(false)
  }
  match self.acquisition.retry_failed_sources() {
    Err(issue) => return Err(Source(issue))
    Ok(false) => return Ok(false)
    Ok(true) => ()
  }
  match self.acquisition.close_captures() {
    Err(issue) => return Err(Source(issue))
    Ok(false) => return Ok(false)
    Ok(true) => ()
  }
  if self.acquisition.return_reads() is Err(issue) {
    return Err(Read(issue))
  }
  self.acquisition.source_reads.clear()
  self.acquisition.source_reads.shrink_to_fit()
  if run is Some(managed) &&
    @local.quiesce_installed_managed_run(managed) is Err(issue) {
    return Err(Managed(issue))
  }
  match self.retire_direct_source_evidence() {
    Err(issue) => return Err(Evidence(issue))
    Ok(_) => ()
  }
  self.acquisition.release_capture_aliases()
  Ok(true)
}
