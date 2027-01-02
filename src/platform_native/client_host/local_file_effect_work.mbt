///|
/// Keeps the checked Effect Plan and its children until the original Request returns.
pub(all) struct NativeLocalFileEffectWork {
  first : NativeLocalEffectCompilation
  _retained_prepared : @host.PreparedClientEffectComputation
  _retained_plan : @local.ClientInstalledEffectManagedPlan
  priv listings : NativeLocalListingOrigins
  _retained_import_recipes : Array[Array[@execution.ExecutionCapacity]]
  mut source_start : NativeClientWorkFirstStart?
  mut resumed_model : (
    @host.ClientModelResumePreparationOriginal,
    NativeEffectModelResume,
  )?
  priv mut store_content : NativeLocalScheduledContent?
  priv mut keyed_file : NativeLocalEffectKeyedFileOriginal?
  mut scopes : Array[@host.ClientModelReadScope]?
  priv mut model_lookups : Array[NativeModelLookupOccurrence]
  lookup_holdings : Array[Ref[@host.ClientKeyedLookupInput?]]
  model_reads : Array[NativeLocalEffectModelRead]
  model_source_units : Array[NativeLocalEffectModelSourceUnit]
  model_source_positions : Map[Int32, Int32]
  mut direct_sources : NativeLocalFileEffectEvidence?
  _retained_local_model_observations : Array[
    (@publication.CapturedEffectDependencyBody, Array[(String, String, String)]),
  ]
  mut model_use : @infer.OutputUse?
  mut effect_host : @builtin.ConfiguredComputeHost[@strategy.RunIssue]?
  mut effect_capture : @strategy.CapturedEffectRunDAG?
  mut suffix : @local.LocalValuesExecution?
  mut suffix_failure : @local.LocalValuesExecutionFailure?
  priv mut result_inputs : NativeTaskResultInputs?
  priv mut model_producers : FixedArray[NativeWholeModelProducer?]?
  mut proposals : NativeLocalEffectProposals?
  mut preview : NativeLocalEffectPreview?
  mut computation : NativeLocalEffectComputation?
  mut source_review : NativeLocalEffectReview?
  mut target_reads : NativeLocalEffectReadPermits?
  mut _retained_direct_holdings : NativeEffectCaptureHoldings?
  mut _retained_direct_publication : (
    @publication_store.Store,
    NativeFileEffectPublication,
  )?
  read_lifetime : @checkpoint.EffectReadLifetime
  targets : Array[NativeLocalFileEffectTarget]
  direct_writes : Array[NativeDirectFileWrite]
  keyed_reads : Array[
    @checkpoint.EffectReadGate[@local.ClientInstalledKeyedSourceRead],
  ]
  acquisition : NativeLocalFileEffectSources
}

///|
// Ordinary tasks already hold the Request at their boundaries. Physical
// tasks own their turns and only borrow this Request at start and completion.
fn file_effect_task_request_turns(
  physical_task : (Int32) -> Bool,
  borrow_request : (() -> Unit) -> Bool,
) -> ((Int32, () -> Unit) -> Bool, (Int32, () -> Unit) -> Bool) {
  let run = (task : Int32, at_boundary : Bool, action : () -> Unit) => {
    if physical_task(task) == at_boundary {
      borrow_request(action)
    } else {
      action()
      true
    }
  }
  (
    (task, action) => run(task, false, action),
    (task, action) => run(task, true, action),
  )
}

///|
/// Open the admitted Effect once and equip its checked DAG before any Task
/// starts. Cleanup owns the same Host even if journal setup is refused.
fn NativeLocalFileEffectWork::open_file_effect_task_driver(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  policy : NativeLocalRunPolicyBinding,
  start : NativeValuesWorkStart,
  owner_current : () -> Bool,
) -> (
  @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  @strategy.CapturedEffectRunDAG,
)? raise NativeLocalDirectFileEffectIssue {
  guard self.effect_host is None && self.effect_capture is None else {
    raise Unavailable
  }
  let (host, captured, _) = match
    @local.open_installed_effect_managed_host(run, self.first.bound, []) {
    Ok(Some(value)) => value
    Ok(None) => return None
    Err(issue) => raise Host(issue)
  }
  self.effect_host = Some(host)
  self.effect_capture = Some(captured)
  if store.uses_combined_publication() {
    guard operation.effect_original_access(start, policy, self.first.definition)
      is Some(access) else {
      raise Execution(Fenced)
    }
    let (first_start, resumption) = match start {
      FirstValuesStart(original) => (Some((original, owner_current)), None)
      ResumedModelValuesStart(original) => (None, Some(original))
      ResumedTargetReadValuesStart(_) => raise Execution(Fenced)
    }
    guard access.install_execution_decision_recorder(
      @strategy.captured_effect_run_dag(captured),
      self.first.definition,
      first_start~,
      resumption~,
    ) else {
      raise Execution(Fenced)
    }
  }
  Some((host, captured))
}

///|
pub fn NativeLocalFileEffectWork::new(
  first : NativeLocalEffectCompilation,
  prepared : @host.PreparedClientEffectComputation,
  plan : @local.ClientInstalledEffectManagedPlan,
  capture_recipes : Array[Array[@execution.ExecutionCapacity]],
  listings : NativeLocalListingOrigins,
) -> NativeLocalFileEffectWork {
  {
    first,
    _retained_prepared: prepared,
    _retained_plan: plan,
    listings,
    _retained_import_recipes: capture_recipes,
    source_start: None,
    resumed_model: None,
    store_content: None,
    keyed_file: None,
    scopes: None,
    model_lookups: [],
    lookup_holdings: [],
    model_reads: [],
    model_source_units: [],
    model_source_positions: Map([]),
    direct_sources: None,
    _retained_local_model_observations: [],
    model_use: None,
    effect_host: None,
    effect_capture: None,
    suffix: None,
    suffix_failure: None,
    result_inputs: None,
    model_producers: None,
    proposals: None,
    preview: None,
    computation: None,
    source_review: None,
    target_reads: None,
    _retained_direct_holdings: None,
    _retained_direct_publication: None,
    read_lifetime: @checkpoint.EffectReadLifetime::open(),
    targets: [],
    direct_writes: [],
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
  scope : @host.ClientModelReadScope
  work : NativeClientMockModelWork
  mut sources : @host.ClientInferComposedSources?
  mut consumer : @host.ClientModelReadConsumer?
  mut scan : @execution_query.CapturedSourceCellIdentityScan?
  receipts : Map[Int32, @host.ClientInferSourceReceipt]
  mut retained : Int64
  mut execution : Int64
  mut retained_source_metadata : Int64
}

///|
/// Keep the producer's original Result, export and Manifest together while a
/// Model uses their import. All children return before its Source root closes.
pub(all) struct NativeLocalEffectModelSourceUnit {
  unit : Int32
  inputs : @strategy.CapturedEffectLocalUnitInputs
  results : Array[NativeLocalEffectUnitResult]
  mut manifest : @host.ClientEffectLocalManifest?
  mut original : NativeEffectModelUnitOriginal?
}

///|
pub fn NativeLocalFileEffectWork::issue_direct_file_source_evidence(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  bound : @host.PreparedClientEffectRun,
  captured : @strategy.CapturedEffectRunDAG,
  started : String,
  completed : String,
) -> Result[NativeLocalFileEffectEvidence, NativeLocalEffectSourceIdentityIssue] {
  if self.direct_sources is Some(_) {
    return Err(Coverage)
  }
  self.first.issue_file_effect_source_evidence(
    run,
    self._retained_plan,
    bound,
    captured,
    self.acquisition,
    started,
    completed,
    held => self.direct_sources = Some(held),
    self.restored_effect_source_limits(),
  )
}

///|
fn NativeLocalFileEffectWork::restored_effect_source_limits(
  self : Self,
) -> (Int32) -> @resident.ResidentSourceIdentityLimits? {
  slot => self.source_at(slot).bind(source => source.identity_limits())
}

///|
fn NativeLocalFileEffectWork::owned_source_evidence(
  self : Self,
) -> NativeLocalFileEffectEvidence? {
  match self.direct_sources {
    Some(_) => self.direct_sources
    None => self.acquisition.source_evidence_prefix
  }
}

///|
pub fn NativeLocalFileEffectWork::stop_direct_source_scan(self : Self) -> Bool {
  self.owned_source_evidence().map(held => held.stop_scan()).unwrap_or(true)
}

///|
pub fn NativeLocalFileEffectWork::retire_direct_source_evidence(
  self : Self,
) -> Result[Unit, NativeLocalEffectSourceIdentityIssue] {
  guard self.owned_source_evidence() is Some(held) else { return Ok(()) }
  held
  .close()
  .map(_ => {
    self.direct_sources = None
    self.acquisition.source_evidence_prefix = None
  })
}

///|
pub fn NativeLocalFileEffectWork::build_preview(
  state : Self,
  captured : @strategy.CapturedEffectRunDAG,
  proposals : NativeLocalEffectProposals,
  materials : @host.ClientEffectRunMaterials,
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
  registered_targets~ : Array[NativeLocalRegisteredEffectPreviewTarget]? = None,
) -> NativeLocalEffectPreview raise Error {
  build_native_local_effect_preview(
    {
      captured,
      request: state.first.request,
      capture_recipes: state._retained_import_recipes,
      lookup: state.direct_sources.bind(evidence => {
        evidence.keyed_publication.map(held => held.0)
      }),
      targets: state.targets,
      registered_targets,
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
}

///|
pub fn NativeLocalFileEffectWork::bind_direct_dependencies(
  state : Self,
  run : @local.ClientInstalledManagedRun,
  direct : NativeLocalFileEffectEvidence,
  proposals : NativeLocalEffectProposals,
  preview : NativeLocalEffectPreview,
  retention : Array[@publication.CapturedEffectDependencyBody],
  store_authority : String,
  max_bytes : Int32,
  report : (NativeLocalEffectProposalIssue) -> Unit,
  values_installation~ : @local.ClientLocalValuesInstallationData? = None,
) -> Unit raise NativeLocalEffectPreviewIssue {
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
  captured : @strategy.CapturedEffectRunDAG,
  proposals : NativeLocalEffectProposals,
  preview : NativeLocalEffectPreview,
  execution : @local.LocalValuesExecution?,
  limits : @host.PublicationOutputExportLimits,
  max_bytes : Int32,
  report : (NativeLocalEffectProposalIssue) -> Unit,
  managed_run~ : @local.ClientInstalledManagedRun? = None,
) -> Unit raise NativeLocalEffectComputationIssue {
  let model_content = match (state.first.model_compiled, state.store_content) {
    (Some(compiled), Some(content)) => {
      guard physical_equal(compiled, content.compiled) &&
        content.generation is Some(value) &&
        @host.client_serialization_generation_capture_for(
          value,
          compiled,
          state.first.definition,
        )
        is Some(owned) else {
        raise NativeLocalEffectComputationIssue::Unavailable
      }
      Some(owned)
    }
    _ => None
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
      model_source_units: state.model_source_units,
      model_content,
    },
    limits,
    max_bytes,
    held => state.computation = Some(held),
    report,
    managed_run~,
  )
}

///|
/// Borrow the computation and original Preview before either Effect outcome
/// is persisted. These are data only and confer no approval or dispatch.
fn NativeLocalFileEffectWork::original_effect_materials(
  self : Self,
  store_authority : String,
  connector_recovery : Array[@host.EffectConnectorRecovery],
) -> (() -> NativeLocalEffectReviewMaterials)? {
  guard self.proposals is Some(proposals) &&
    proposals.materials is Some(materials) &&
    self.preview is Some(preview) &&
    self.computation is Some(computation) &&
    computation._retained_manifest is Some(manifest) &&
    computation._retained_receipt is Some(receipt) &&
    computation._retained_prepared_capture is Some(captured) else {
    return None
  }
  Some(() => {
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
    store_authority,
    snapshots: computation.snapshots,
    connector_recovery,
  })
}

///|
/// Save the waiting checkpoint of the retained File/Model Effect Work.
fn NativeLocalFileEffectWork::save_review_in_original_read(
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
  connector_recovery~ : Array[@host.EffectConnectorRecovery] = [],
) -> Result[
  @host.ClientCheckpointWaitingProjection,
  NativeLocalEffectReviewSaveIssue,
] {
  guard self.source_review is None &&
    self.proposals is Some(proposals) &&
    self.original_effect_materials(
      installation.store_authority_cid,
      connector_recovery,
    )
    is Some(borrow_materials) else {
    return Err(Unavailable)
  }
  let direct = fn() -> NativeLocalDirectEffectReviewOwner? {
    let direct_origin = match proposals.origin {
      Some(CapturedSources(_)) => true
      Some(SourceFree(publication)) =>
        self.direct_sources is Some(direct) &&
        direct._retained_values_publication is Some(original) &&
        physical_equal(original, publication)
      Some(ModelAcquired(_, _, _)) | None => false
    }
    guard self.source_start is Some(first) &&
      self.source_review is None &&
      direct_origin &&
      direct_current is Some(owner_current) else {
      return None
    }
    Some({
      origin: StartedEffectReview(first),
      namespace_id: installation.namespace_id,
      principal,
      current_time,
      owner_current,
      retain: saved => self.source_review = Some(saved),
    })
  }
  let saved = self.save_effect_review_in_original_read(
    journal,
    store,
    borrow_materials,
    models,
    direct,
    connection,
    max_bytes,
    https_write~,
  )
  if saved is Ok(_) && models.last() is Some(model) {
    guard self.source_review is None && model.effect_review is Some(original) else {
      return Err(Unavailable)
    }
    // An incomplete save remains with the Model cleanup owner. After
    // confirmation the File Work owns the same Review and its return.
    model.effect_review = None
    self.source_review = Some(original)
  }
  saved
}

///|
pub(all) enum NativeLocalFileEffectCloseIssue {
  Review(NativeClientMockModelIssue)
  Model(NativeClientMockModelIssue)
  Target(NativeLocalFileEffectTargetIssue)
  Source(@row_file.NativeRelationFileIssue)
  Read(@local.ClientInstalledSourceReadIssue)
  Evidence(NativeLocalEffectSourceIdentityIssue)
  Managed(@local.ClientInstalledManagedRunIssue)
}

///|
/// Release the retained publication children before the original Source Read.
fn NativeLocalFileEffectWork::close_publication_children(
  self : Self,
  run : @local.ClientInstalledManagedRun?,
) -> Result[Bool, NativeLocalFileEffectCloseIssue] {
  if self._retained_direct_publication is Some((store, saved)) {
    match saved.close(store) {
      Ok(_) => self._retained_direct_publication = None
      Err(Pending) => return Ok(false)
      Err(Store(issue)) => return Err(Review(Store(issue)))
    }
  }
  if self._retained_direct_holdings is Some(holdings) {
    // The original Run owns confirmed holdings even if its Read's return
    // was lost. Partial acquisitions have no send right and use Store cleanup.
    if !holdings.capture_confirmed || !holdings.preview_confirmed {
      if holdings.retire_uncommitted() is Err(issue) {
        return Err(Review(issue))
      }
    }
    self._retained_direct_holdings = None
  }
  if self.source_review is Some(saved) {
    match saved.close() {
      Err(issue) => return Err(Review(issue))
      Ok(false) => return Ok(false)
      Ok(true) => self.source_review = None
    }
  }
  for write in self.direct_writes {
    let closed = write.close() catch { issue => return Err(Target(issue)) }
    if !closed {
      return Ok(false)
    }
  }
  self.direct_writes.clear()
  self.direct_writes.shrink_to_fit()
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
  if !self.first._retained_models.is_empty() {
    // The managed Model can still hold its task output and input Results.
    // Its Work and Unit pins must return before we reclaim the captured DAG.
    return Ok(true)
  }
  if !self.close_effect_task_suffix() {
    return Ok(false)
  }
  self.close_effect_captured_consumers(run)
}

///|
fn NativeLocalFileEffectWork::close_effect_task_suffix(self : Self) -> Bool {
  if !self.model_source_units.is_empty() {
    // Model cleanup returns the consumers of these original Result pins.
    // Preserve each earlier producer until the later borrower has returned.
    for index = self.model_source_units.length() - 1
        index >= 0
        index = index - 1 {
      let unit = self.model_source_units[index]
      unit.manifest = None
      for result in unit.results {
        result.close()
      }
      if !@strategy.release_captured_effect_local_unit_inputs(unit.inputs) {
        return false
      }
      self.model_source_positions.remove(unit.unit)
      self.model_source_units.truncate(index)
    }
  }
  if !self.retire_effect_unit_producers() {
    return false
  }
  if self.suffix_failure is Some(failure) {
    if !@local.retry_local_values_execution_failure_cleanup(failure) {
      return false
    }
    self.suffix_failure = None
  }
  if self.suffix is Some(suffix) {
    if !suffix.close() {
      return false
    }
    self.suffix = None
  }
  true
}

///|
// The slot table can be allocated before a pin is admitted. Early cleanup
// must defer to the Request owner only while a Result loan is still owned.
fn NativeLocalFileEffectWork::effect_unit_loans_returned(self : Self) -> Bool {
  self.model_source_units.is_empty() &&
  self.model_producers
  .map(producers => producers.iter().all(producer => producer is None))
  .unwrap_or(true)
}

///|
fn NativeLocalFileEffectWork::retire_effect_unit_producers(self : Self) -> Bool {
  if self.model_producers is Some(producers) {
    if !retire_native_whole_model_producers(producers) {
      return false
    }
    self.model_producers = None
    if self.result_inputs is Some(inputs) {
      inputs.model_producers = None
    }
  }
  true
}

///|
fn NativeLocalFileEffectWork::close_effect_captured_consumers(
  self : Self,
  run : @local.ClientInstalledManagedRun?,
) -> Result[Bool, NativeLocalFileEffectCloseIssue] {
  if !self.return_task_result_inputs() {
    return Ok(false)
  }
  if run is Some(run) {
    match @local.retire_installed_effect_captured_consumers(run) {
      Err(_) => return Ok(false)
      Ok(false) => return Ok(false)
      Ok(true) => ()
    }
  }
  if self.store_content is Some(content) {
    content.active = None
    content.generation = None
  }
  self.effect_host = None
  self.effect_capture = None
  Ok(true)
}

///|
/// The remaining Store child belongs to the returned computation.
pub fn NativeLocalFileEffectWork::generated_content_pending_return(
  self : Self,
) -> Bool {
  self.store_content is Some(content) &&
  content.custody is Some(_) &&
  content.active is None &&
  content.generation is None &&
  self.effect_host is None &&
  self.effect_capture is None &&
  self.owned_source_evidence() is None
}

///|
/// Return a generated Content child that failed before its verified reference
/// could be lent to the Request. Retire it from the Store's final cleanup phase.
pub fn NativeLocalFileEffectWork::close_generated_content(
  self : Self,
) -> Result[Bool, NativeLocalFileEffectCloseIssue] {
  guard self.store_content is Some(content) && content.custody is Some(custody) else {
    return Ok(true)
  }
  guard self.generated_content_pending_return() else { return Ok(false) }
  match custody.abandon_unpublished_generated() {
    Err(issue) => return Err(Review(Store(issue)))
    Ok(false) => return Ok(false)
    Ok(true) => content.custody = None
  }
  self.store_content = None
  Ok(true)
}

///|
/// Return the direct Effect's original readers after all Result borrowers close.
fn NativeLocalFileEffectWork::close_direct_request_children(
  self : Self,
  run : @local.ClientInstalledManagedRun?,
  arena : @arena.InstalledArenaHost,
  execution : @arena.InstalledArenaRetainedExecution,
) -> Result[Bool, NativeLocalFileEffectCloseIssue] {
  match self.prepare_effect_source_cleanup(arena, execution) {
    Err(issue) => return Err(issue)
    Ok(false) => return Ok(false)
    Ok(true) => ()
  }
  match self.close_effect_source_captures() {
    Err(issue) => return Err(issue)
    Ok(false) => return Ok(false)
    Ok(true) => ()
  }
  if run is Some(managed) &&
    @local.quiesce_installed_managed_run(managed) is Err(issue) {
    return Err(Managed(issue))
  }
  Ok(true)
}

///|
fn NativeLocalFileEffectWork::close_model_request_children(
  self : Self,
  run : @local.ClientInstalledManagedRun?,
  models : Array[NativeClientMockModelWork],
  arena : @arena.InstalledArenaHost,
  execution : @arena.InstalledArenaRetainedExecution,
) -> Result[Bool, NativeLocalFileEffectCloseIssue] {
  // The observation issuer owns its original publication backing. Cut
  // this caller alias before Work retires that issuer and its reservation.
  self._retained_local_model_observations.clear()
  if self.model_use is Some(held) {
    @infer.release_output(held) |> ignore
    self.model_use = None
  }
  // The final issuer still holds the preceding Models' OutputUses.
  // Return the dependent Work before its producers or their captured pins.
  match close_original_model_works(models, dependents_first=true) {
    Err(issue) => return Err(Model(issue))
    Ok(false) => return Ok(false)
    Ok(true) => ()
  }
  if !self.close_effect_task_suffix() {
    return Ok(false)
  }
  match self.close_effect_captured_consumers(run) {
    Err(issue) => return Err(issue)
    Ok(false) => return Ok(false)
    Ok(true) => ()
  }
  match self.prepare_effect_source_cleanup(arena, execution) {
    Err(issue) => return Err(issue)
    Ok(false) => return Ok(false)
    Ok(true) => ()
  }
  for held in self.model_reads {
    if held.scan is Some(scan) {
      if !@execution_query.cancel_captured_source_cell_identity(scan) {
        return Ok(false)
      }
      held.scan = None
    }
  }
  match self.close_effect_source_captures() {
    Err(issue) => return Err(issue)
    Ok(false) => return Ok(false)
    Ok(true) => ()
  }
  for read in self.keyed_reads {
    match
      read.release((original, _) => {
        @local.retire_installed_keyed_source_read(original).map(_ => true)
      }) {
      Err(_) => return Ok(false)
      Ok(_) => ()
    }
  }
  self.keyed_reads.clear()
  self.keyed_reads.shrink_to_fit()
  while self.model_reads.last() is Some(held) {
    let work = held.work
    held.sources = None
    held.receipts.clear()
    if @host.stop_client_model_read_checked(
        held.scope,
        held.read,
        work.compiled,
        work.definition,
        work.graph,
      )
      is Err(_) ||
      @host.settle_client_model_read_checked(
        held.read,
        work.compiled,
        work.definition,
        work.graph,
        true,
      )
      is Err(_) {
      return Ok(false)
    }
    self.model_reads.pop() |> ignore
  }
  if run is Some(run) {
    match @local.quiesce_installed_managed_run(run) {
      Err(_) => return Ok(false)
      Ok(_) => ()
    }
  }
  Ok(true)
}

///|
/// Return the same Effect's output borrows, Model, Source and Request children.
pub fn NativeLocalFileEffectWork::close_request(
  self : Self,
  run : @local.ClientInstalledManagedRun?,
  models : Array[NativeClientMockModelWork],
  arena~ : @arena.InstalledArenaHost,
  execution~ : @arena.InstalledArenaRetainedExecution,
) -> Result[Bool, NativeLocalFileEffectCloseIssue] {
  match self.close_publication_children(run) {
    Err(issue) => return Err(issue)
    Ok(false) => return Ok(false)
    Ok(true) => ()
  }
  let children = if self.first._retained_models.is_empty() {
    self.close_direct_request_children(run, arena, execution)
  } else {
    self.close_model_request_children(run, models, arena, execution)
  }
  match children {
    Err(issue) => return Err(issue)
    Ok(false) => return Ok(false)
    Ok(true) => ()
  }
  match self.retire_direct_source_evidence() {
    Err(issue) => return Err(Evidence(issue))
    Ok(_) => ()
  }
  self.acquisition.release_capture_aliases()
  if self.scopes is Some(scopes) {
    let compiled = self.first.model_compiled.unwrap()
    // The group returns false until each original component has acknowledged
    // cleanup. Visit the whole inventory before deciding whether it can retire.
    let mut returned = false
    for index, scope in scopes {
      match
        @host.finish_client_model_read_scope(
          scope,
          compiled,
          self.first.definition,
          self.first._retained_models[index].graph,
          true,
        ) {
        Err(_) => return Ok(false)
        Ok(acknowledged) => returned = acknowledged
      }
    }
    if !returned {
      return Ok(false)
    }
    self.scopes = None
  }
  Ok(true)
}

///|
// The File Work closes after the physical children return. Each retained
// row and cell took a paid advancement of this lookup; each planned request
// and known key also took work before insertion. The original work therefore
// bounds these finite reclamation loops, which stop when their arrays empty.
// Active borrows and settlement refusal still return from the original owner.
pub fn finish_file_effect_keyed_lookup_cleanup(
  lookup : @host.ClientKeyedLookupInput,
) -> Result[Bool, @host.ClientKeyedRequestIssue] {
  let work = @host.client_keyed_lookup_input_work(lookup)
  let quantum = Int64::max(1L, Int64::min(work, 2147483647L)).to_int()
  @host.cleanup_client_keyed_lookup_input(lookup, quantum)
}

///|
fn NativeLocalFileEffectWork::close_effect_source_captures(
  self : Self,
) -> Result[Bool, NativeLocalFileEffectCloseIssue] {
  for holding in self.lookup_holdings {
    if holding.val is Some(lookup) {
      @host.stop_client_keyed_lookup_input(lookup)
    }
  }
  match self.acquisition.close_captures() {
    Err(issue) => return Err(Source(issue))
    Ok(false) => return Ok(false)
    Ok(true) => ()
  }
  for holding in self.lookup_holdings {
    if holding.val is Some(lookup) {
      match finish_file_effect_keyed_lookup_cleanup(lookup) {
        Err(_) | Ok(false) => return Ok(false)
        Ok(true) => holding.val = None
      }
    }
  }
  Ok(true)
}

///|
fn NativeLocalFileEffectWork::prepare_effect_source_cleanup(
  self : Self,
  arena : @arena.InstalledArenaHost,
  execution : @arena.InstalledArenaRetainedExecution,
) -> Result[Bool, NativeLocalFileEffectCloseIssue] {
  if !self.stop_direct_source_scan() {
    return Ok(false)
  }
  self.acquisition
  .prepare_source_cleanup(arena, execution)
  .map_err(issue => Source(issue))
}
