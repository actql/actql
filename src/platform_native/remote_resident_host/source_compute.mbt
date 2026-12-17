///|
/// Trusted Native configuration for the checked Run and its default Source.
/// Source paths come from installed bindings. The common standard Host
/// selects and executes the checked computation.
pub(all) struct ResidentSourceComputeConfiguration {
  source : ResidentSourceConfiguration
  installed_contracts : @local.ClientInstalledSequenceContracts
  values_body : String
  dispatch : @standard.TaskDispatchLimits
  estimates : Array[@standard.DispatchEstimateProfile]
  search : @strategy.SearchLimits
  imports : @duckdb_native.NativeComputeImportLimits
  transfer_bytes : Int64
  execution_bytes : Int64
  retained : @duckdb_native.NativeStrategyRetainedOutputProfile?
}

///|
pub(all) enum ResidentSourceComputeIssue {
  UnsupportedGraph
  Unavailable
  Source(ResidentSourceIssue)
  EffectRun(@host.ClientEffectCompiledRunIssue)
  ForeignEffectMaterials
  EffectInput(@host.ClientEffectRetainedInputIssue)
  Acquisition(@duckdb_native.NativeReadOnlySourceIssue)
  CooperativeAcquisition(@duckdb_native.CooperativeSourceFailure)
  BroadResidualPreparation(@local.ClientQueryResidualIssue)
  BroadResidualExecution(@local.ClientBroadResidualAdvanceIssue)
  BroadAcquisition(@duckdb_host.BroadHostIssue)
  Execution(@duckdb_native.NativeAcquisitionFailure)
  Capture
  RetainedInput(@output.NativeRemoteRetainedTaskSourceIssue)
  Run(@host.ClientRunOpenIssue)
  Dispatch(@standard.DispatchIssue)
  Compute(@duckdb_native.NativeStandardStrategyRunIssue)
  Export(@host.PublicationOutputExportIssue)
  Capacity(@resources.LedgerIssue)
  ObservationUnrecorded(ResidentSourceComputeEvent)
}

///|
/// Physical Owner boundaries, not remote authorization or journal transitions.
/// Entry events precede the actual acquisition/consumer Owner call; completion
/// events follow its confirmed result. A trusted caller may durably record or
/// pause these boundaries for evidence without replacing the execution Owner.
pub(all) enum ResidentSourceComputeEvent {
  AcquisitionEntered
  ProducerCaptured
  ConsumerEntered(Int32)
  ConsumerCompleted(Int32)
  CleanupPending
  CleanupCompleted
}

///|
/// The capture's physical acquisition outlives the exact checked consumer.
/// Native computation, reservations and cleanup stay with the existing Owners.
struct ResidentSourceCompute {
  close_source : () -> Bool
  capture : @query.CapturedInputSource?
  acquired_sources : Array[ResidentAcquiredSourceCapture]
  effect_source : ResidentEffectSourceCapture?
  effect_retained : ResidentEffectRetainedCapture?
  effect_materials : (
    @host.ClientEffectRunMaterials,
    @host.PreparedClientEffectRun,
  )?
  run : @strategy.CapturedDAG
  effect_run : @strategy.CapturedEffectRunDAG?
  compute : @duckdb_native.NativeStandardStrategyRun
  mut stopping : Bool
  source_closed : Ref[Bool]
  mut released : Bool
  effect_captures : Map[String, ResidentEffectCaptureCustody]
  effect_checkpoints : Map[String, ResidentEffectCheckpointCustody]
  effect_previews : Map[String, ResidentEffectPreviewCustody]
  effect_payloads : Map[String, ResidentEffectSourceCustody]
  observe : ((ResidentSourceComputeEvent) -> Bool)?
}

///|
priv enum ResidentDuckDBCapture {
  NativeReceipt(@duckdb_host.NativeHostSourceCapture)
  BroadReceipt(@duckdb_host.BroadHostSourceCapture)
}

///|
priv struct ResidentAcquiredSourceCapture {
  task : Int32
  requirement : @planning.QueryRequirement
  capture : ResidentDuckDBCapture
  source : @query.CapturedInputSource
}

///|
// Both paths retain their existing checked owner. The Effect owner is never
// turned into an Effect-free Program or admitted by a second planner.
priv enum ResidentSourceOwner {
  Pure(@host.PreparedClientProgram)
  Effect(@host.PreparedClientEffectRun)
}

///|
fn resident_source_owner_graph(
  owner : ResidentSourceOwner,
) -> @strategy.CheckedDAG {
  match owner {
    Pure(prepared) => @host.prepared_client_graph(prepared)
    Effect(run) =>
      @strategy.checked_effect_run_graph(
        @host.prepared_client_effect_run_graph(run),
      )
  }
}

///|
fn resident_source_owner_supported(owner : ResidentSourceOwner) -> Bool {
  let graph = resident_source_owner_graph(owner)
  match owner {
    Pure(prepared) =>
      !@strategy.graph_program_has_effects(graph) &&
      @host.prepared_client_acquisition_count(prepared) > 0
    Effect(run) =>
      resident_linear_computation_graph(graph) &&
      @strategy.graph_captured_prefix(graph) == 1 &&
      @strategy.graph_task_count(graph) == 2 &&
      @strategy.graph_result_count(graph) == 1 &&
      @strategy.checked_effect_run_source_count(
        @host.prepared_client_effect_run_graph(run),
      ) ==
      1
  }
}

///|
/// The same structural support check used by the installed physical owner,
/// exposed so Local admission can refuse an unsupported legal graph before
/// claiming a physical start. This is not Source authority, configuration
/// validation, execution admission or a permission to open a database.
pub fn resident_source_compute_shape_supported(
  prepared : @host.PreparedClientProgram,
) -> Bool {
  resident_source_owner_supported(Pure(prepared))
}

///|
/// The same Effect shape predicate as the existing physical Owner. The Local
/// connection uses it before claiming a start; it grants no acquisition,
/// current authority, capture persistence, Preview or write permission.
pub fn resident_effect_source_compute_shape_supported(
  run : @host.PreparedClientEffectRun,
) -> Bool {
  resident_source_owner_supported(Effect(run))
}

///|
fn resident_source_owner_requirement(
  owner : ResidentSourceOwner,
  configuration : ResidentSourceComputeConfiguration,
) -> Result[@planning.QueryRequirement, ResidentSourceIssue] {
  let source = configuration.source
  match owner {
    Pure(prepared) =>
      @local.prepare_local_query_requirement(
        prepared,
        0,
        0,
        configuration.installed_contracts,
        configuration.values_body,
        Some(source.fragment_contract_body),
        None,
      ).map_err(issue => Query(issue))
    Effect(run) =>
      prepare_resident_effect_source_requirement(
        @host.prepared_client_effect_run_computation(run),
        0,
        0,
        configuration.installed_contracts,
        configuration.values_body,
        Some(source.fragment_contract_body),
        source.source_ref,
        source.source_contract_cid,
      )
  }
}

///|
fn resident_source_owner_sequences(
  owner : ResidentSourceOwner,
  configuration : ResidentSourceComputeConfiguration,
) -> Array[@execution.GeneratedSequence]? {
  let fragment = Some(configuration.source.fragment_contract_body)
  match owner {
    Pure(prepared) =>
      @local.prepare_client_local_sequences(
        prepared,
        configuration.installed_contracts,
        configuration.values_body,
        fragment,
        None,
      )
    Effect(run) =>
      @local.prepare_client_effect_local_sequences(
        @host.prepared_client_effect_run_computation(run),
        configuration.installed_contracts,
        configuration.values_body,
        fragment,
        None,
      )
  }
}

///|
/// Native composition entry, called only after existing Host admission,
/// current Source authority/lifetime checks and the exclusive acquisition
/// start claim. Each checked Source occurrence is acquired once and belongs to
/// this owner. Retries use the same owner and this grants no dispatch authority.
pub fn open_resident_source_compute(
  prepared : @host.PreparedClientProgram,
  configuration : ResidentSourceComputeConfiguration,
  occurrence : String,
  observe? : (ResidentSourceComputeEvent) -> Bool,
  inputs? : ResidentPreparedSourceInputs,
  authorize_source? : (String) -> Bool,
) -> Result[
  ResidentSourceCompute,
  (ResidentSourceComputeIssue, @output.NativeRemoteStandardInputFailure),
] {
  open_resident_source_compute_owned(
    Pure(prepared),
    configuration,
    occurrence,
    observe,
    None,
    None,
    inputs~,
    authorize_source~,
  )
}

///|
/// Acquire and compute the original bound Effect Run using the same Native
/// owners. The caller still needs current Source authority and an exclusive
/// start claim. Optional review materials bind the Host's retained request to
/// this exact checked Run before acquisition. Original request acceptance and
/// current authorization remain the Host's responsibility. This creates no
/// approval and performs no Effect write.
pub fn open_resident_effect_source_compute(
  run : @host.PreparedClientEffectRun,
  configuration : ResidentSourceComputeConfiguration,
  occurrence : String,
  observe? : (ResidentSourceComputeEvent) -> Bool,
  acquisition_limits? : @duckdb_host.NativeHostLimits,
  materials? : @host.ClientEffectRunMaterials,
  selected_registration? : String,
) -> Result[
  ResidentSourceCompute,
  (ResidentSourceComputeIssue, @output.NativeRemoteStandardInputFailure),
] {
  open_resident_source_compute_owned(
    Effect(run),
    configuration,
    occurrence,
    observe,
    acquisition_limits,
    materials.map(value => (value, run)),
    selected_registration~,
  )
}

///|
priv struct ResidentSourceAcquisition {
  physical : Array[ResidentPhysicalSourceInput]
  ledger : @resources.Ledger
  dispatch_preparation : @standard.StrategyDispatchPreparation
  estimates : Array[@standard.DispatchEstimateProfile]
}

///|
fn[T] reject_resident_source_compute(
  issue : ResidentSourceComputeIssue,
  cleanup : () -> Bool,
) -> Result[
  T,
  (ResidentSourceComputeIssue, @output.NativeRemoteStandardInputFailure),
] {
  Err(
    (
      issue,
      @output.prepare_native_remote_standard_input_failure(
        "source-compute-preparation", cleanup,
      ).unwrap(),
    ),
  )
}

///|
fn prepare_resident_source_acquisition(
  prepared : ResidentSourceOwner,
  configuration : ResidentSourceComputeConfiguration,
  acquisition_limits : @duckdb_host.NativeHostLimits?,
  effect_materials : (
    @host.ClientEffectRunMaterials,
    @host.PreparedClientEffectRun,
  )?,
  inputs : ResidentPreparedSourceInputs?,
  authorize_multiple : Bool,
) -> Result[ResidentSourceAcquisition, ResidentSourceComputeIssue] {
  let graph = resident_source_owner_graph(prepared)
  if effect_materials is Some((materials, bound)) {
    if !resident_original_effect_materials_match(materials, bound) ||
      @host.bind_client_effect_compiled_run(
        materials.prepared,
        materials.allowed,
        materials.run_definition,
      )
      is Err(_) {
      return Err(ForeignEffectMaterials)
    }
  }
  if !resident_source_owner_supported(prepared) {
    return Err(UnsupportedGraph)
  }
  let physical = match (prepared, inputs) {
    (Pure(original), Some(bound)) => {
      if !physical_equal(original, bound.prepared) ||
        !physical_equal(configuration, bound.configuration) {
        return Err(Source(ForeignInput))
      }
      bound.inputs
    }
    (Pure(original), None) =>
      match
        prepare_resident_source_inputs(original, configuration, [
          configuration.source,
        ]) {
        Ok(value) => value.inputs
        Err(issue) => return Err(issue)
      }
    (Effect(_), None) => {
      let requirement = match
        resident_source_owner_requirement(prepared, configuration) {
        Ok(value) => value
        Err(issue) => return Err(Source(issue))
      }
      match
        prepare_resident_physical_source_input(
          { task: 0, requirement, source: configuration.source, },
          acquisition_limits,
        ) {
        Ok(value) => [value]
        Err(issue) => return Err(issue)
      }
    }
    (Effect(_), Some(_)) => return Err(Source(ForeignInput))
  }
  if physical.length() > 1 && !authorize_multiple {
    return Err(ObservationUnrecorded(AcquisitionEntered))
  }
  let generated = match inputs.bind(value => value.sequences) {
    Some(original) => Some(original)
    None => resident_source_owner_sequences(prepared, configuration)
  }
  guard generated is Some(generated) &&
    generated.length() == @strategy.graph_task_count(graph) else {
    return Err(UnsupportedGraph)
  }
  let found_ledger = match inputs.bind(value => value.ledger) {
    Some(ledger) => Ok(ledger)
    None => @resources.create_ledger(configuration.source.ledger)
  }
  let ledger = match found_ledger {
    Ok(value) => value
    Err(issue) => return Err(Capacity(issue))
  }
  let (dispatch_preparation, estimates) = match
    prepare_resident_compute_dispatch(
      prepared, graph, configuration, ledger, generated,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok({ physical, ledger, dispatch_preparation, estimates, })
}

///|
fn open_resident_source_compute_owned(
  prepared : ResidentSourceOwner,
  configuration : ResidentSourceComputeConfiguration,
  occurrence : String,
  observe : ((ResidentSourceComputeEvent) -> Bool)?,
  acquisition_limits : @duckdb_host.NativeHostLimits?,
  effect_materials : (
    @host.ClientEffectRunMaterials,
    @host.PreparedClientEffectRun,
  )?,
  selected_registration~ : String? = None,
  inputs~ : ResidentPreparedSourceInputs? = None,
  authorize_source~ : ((String) -> Bool)? = None,
) -> Result[
  ResidentSourceCompute,
  (ResidentSourceComputeIssue, @output.NativeRemoteStandardInputFailure),
] {
  let prepared_inputs = match
    prepare_resident_source_acquisition(
      prepared,
      configuration,
      acquisition_limits,
      effect_materials,
      inputs,
      authorize_source is Some(_),
    ) {
    Ok(value) => value
    Err(issue) => return reject_resident_source_compute(issue, () => true)
  }
  let opened : Array[ResidentOpenedSourceInput] = []
  for input in prepared_inputs.physical {
    let task = resident_source_acquisition_task(
      input,
      prepared_inputs.ledger,
      prepared_inputs.physical.length(),
      occurrence,
      observe,
      authorize_source,
    )
    let result = task.acquire()
    if prepared_inputs.retain_opened_source(opened, result) is Err(issue) {
      return Err(issue)
    }
  }
  finish_resident_source_acquisition(
    prepared_inputs, prepared, configuration, opened, observe, effect_materials,
    selected_registration,
  )
}

///|
fn resident_source_acquisition_task(
  input : ResidentPhysicalSourceInput,
  ledger : @resources.Ledger,
  source_count : Int32,
  occurrence : String,
  observe : ((ResidentSourceComputeEvent) -> Bool)?,
  authorize_source : ((String) -> Bool)?,
) -> ResidentSourceAcquisitionTask {
  let nonce = if source_count == 1 {
    occurrence
  } else {
    @sha.hex(@utf8.encode(occurrence + ":" + input.original.task.to_string()))
  }
  let current = () => {
    match authorize_source {
      Some(authorize) => authorize(input.original.source.source_ref)
      None => true
    }
  }
  let may_open = () => {
    if observe is Some(record) && !record(AcquisitionEntered) {
      return false
    }
    current()
  }
  { input, ledger, nonce, may_open, current, }
}

///|
/// Prepare the existing operation for the original task selected by the DAG.
/// The attempt belongs to the managed Run Ledger already bound to these inputs.
pub fn ResidentPreparedSourceInputs::acquisition_task(
  self : Self,
  checked_slot : Int32,
  original_task : Int32,
  occurrence : String,
  authorize_source : (String) -> Bool,
  observe? : (ResidentSourceComputeEvent) -> Bool,
) -> Result[ResidentSourceAcquisitionTask, ResidentSourceComputeIssue] {
  guard self.ledger is Some(ledger) else { return Err(Unavailable) }
  let graph = @host.prepared_client_graph(self.prepared)
  guard @strategy.graph_task_original_index(graph, checked_slot) ==
    Some(original_task) &&
    self.inputs.get(checked_slot) is Some(input) &&
    input.original.task == checked_slot else {
    return Err(UnsupportedGraph)
  }
  Ok(
    resident_source_acquisition_task(
      input,
      ledger,
      self.inputs.length(),
      occurrence,
      observe,
      Some(authorize_source),
    ),
  )
}

///|
fn ResidentSourceAcquisition::retain_opened_source(
  self : Self,
  opened : Array[ResidentOpenedSourceInput],
  result : Result[
    ResidentOpenedSourceInput,
    (ResidentSourceComputeIssue, () -> Bool),
  ],
) -> Result[
  Unit,
  (ResidentSourceComputeIssue, @output.NativeRemoteStandardInputFailure),
] {
  match result {
    Ok(value) => {
      opened.push(value)
      Ok(())
    }
    Err((issue, close_failed_source)) =>
      reject_resident_source_compute(issue, () => {
        let closed = close_failed_source()
        close_resident_source_inputs(opened, release_from=Some(self.ledger)) &&
        closed
      })
  }
}

///|
/// Use the same admitted occurrences, ledger and checked DAG when a physical
/// Source can finish only after an asynchronous driver operation.
pub type ResidentCooperativeSourceRead = @duckdb_native.CooperativeSourceRead

///|
pub async fn open_cooperative_resident_source_compute(
  prepared : @host.PreparedClientProgram,
  configuration : ResidentSourceComputeConfiguration,
  occurrence : String,
  inputs : ResidentPreparedSourceInputs,
  authorize_source : (String) -> Bool,
  observe? : (ResidentSourceComputeEvent) -> Bool,
) -> Result[
  ResidentSourceCompute,
  (ResidentSourceComputeIssue, @output.NativeRemoteStandardInputFailure),
] noraise {
  let original = Pure(prepared)
  let acquisition = match
    prepare_resident_source_acquisition(
      original,
      configuration,
      None,
      None,
      Some(inputs),
      true,
    ) {
    Ok(value) => value
    Err(issue) => return reject_resident_source_compute(issue, () => true)
  }
  let opened : Array[ResidentOpenedSourceInput] = []
  for input in acquisition.physical {
    let task = resident_source_acquisition_task(
      input,
      acquisition.ledger,
      acquisition.physical.length(),
      occurrence,
      observe,
      Some(authorize_source),
    )
    let result = task.acquire_cooperative()
    if acquisition.retain_opened_source(opened, result) is Err(issue) {
      return Err(issue)
    }
  }
  finish_resident_source_acquisition(
    acquisition,
    original,
    configuration,
    opened,
    observe,
    None,
    None,
  )
}

///|
fn close_resident_source_inputs(
  opened : Array[ResidentOpenedSourceInput],
  release_from~ : @resources.Ledger? = None,
) -> Bool {
  let mut closed = true
  for index = opened.length() - 1; index >= 0; index = index - 1 {
    let value = opened[index]
    if !value.close_acquisition() ||
      (
        release_from is Some(ledger) &&
        @resources.holding_available(ledger, value.holding) &&
        @resources.release_allocation(ledger, value.holding) is Err(_)
      ) {
      closed = false
    }
  }
  closed
}

///|
fn finish_resident_source_acquisition(
  acquisition : ResidentSourceAcquisition,
  prepared : ResidentSourceOwner,
  configuration : ResidentSourceComputeConfiguration,
  opened : Array[ResidentOpenedSourceInput],
  observe : ((ResidentSourceComputeEvent) -> Bool)?,
  effect_materials : (
    @host.ClientEffectRunMaterials,
    @host.PreparedClientEffectRun,
  )?,
  selected_registration : String?,
) -> Result[
  ResidentSourceCompute,
  (ResidentSourceComputeIssue, @output.NativeRemoteStandardInputFailure),
] {
  let { ledger, dispatch_preparation, estimates, .. } = acquisition
  let close_sources = () => close_resident_source_inputs(opened)
  let effect_source = match prepared {
    Pure(_) => None
    Effect(bound) => {
      let first = opened[0].evidence
      guard first.capture is NativeReceipt(capture) else {
        return reject_resident_source_compute(UnsupportedGraph, close_sources)
      }
      Some({
        bound,
        owner: @host.prepared_client_effect_run_computation(bound),
        requirement: first.requirement,
        capture,
      })
    }
  }
  let captures = []
  let holdings = []
  for value in opened {
    match value.original_capture(ledger) {
      Ok((task, capture, holding)) => {
        captures.push((task, capture))
        holdings.push((task, holding))
      }
      Err(issue) =>
        return reject_resident_source_compute(issue, () => {
          close_resident_source_inputs(opened, release_from=Some(ledger))
        })
    }
  }
  let owner = match
    open_resident_captured_compute(
      prepared,
      configuration,
      captures,
      ledger,
      holdings,
      dispatch_preparation,
      estimates,
      close_sources,
      observe,
      selected_registration~,
      acquired_sources=opened.map(value => value.evidence),
      effect_materials~,
      effect_source~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if observe is Some(record) && !record(ProducerCaptured) {
    return reject_resident_source_compute(
      ObservationUnrecorded(ProducerCaptured),
      () => owner.close(),
    )
  }
  Ok(owner)
}

///|
/// Let the Local Run owner attach its existing execution decision recorder
/// to the captured graph. This does not create or activate a task.
pub fn ResidentSourceCompute::install_execution_recorder(
  self : Self,
  install : (@strategy.CapturedDAG) -> Bool,
) -> Bool {
  !self.stopping && install(self.run)
}

///|
/// Return the original index of the next task the captured graph may run.
/// A blocked graph only reports completion after each Compute task has finished.
pub fn ResidentSourceCompute::next_compute_task(
  self : Self,
) -> Result[Int32?, ResidentSourceComputeIssue] {
  if self.stopping {
    return Err(Unavailable)
  }
  let graph = @strategy.captured_dag_graph(self.run)
  if @strategy.next_captured_task(self.run) is Some(task) {
    guard @strategy.graph_task_original_index(graph, task) is Some(original) else {
      return Err(Unavailable)
    }
    return Ok(Some(original))
  }
  for
    task in @strategy.captured_compute_first_task(self.run)..<@strategy.graph_task_count(
      graph,
    ) {
    if !@strategy.captured_task_completed(self.run, task) {
      return Err(Unavailable)
    }
  }
  Ok(None)
}

///|
/// Borrow the original graph; the Local task driver owns its scheduling and
/// uses the captured graph's positions, which may differ from Program indexes.
pub fn ResidentSourceCompute::execution_graph(
  self : Self,
) -> @strategy.CapturedDAG {
  self.run
}

///|
/// The existing graph chooses readiness and input correspondence. The remote
/// caller must separately admit the exact task's dispatch before this call.
pub fn ResidentSourceCompute::execute_task(
  self : ResidentSourceCompute,
  task : Int32,
) -> Result[
  @duckdb_native.NativeStandardStrategyTaskCompletion,
  ResidentSourceComputeIssue,
] {
  let local_task = match self.enter_compute_task(task) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  self.complete_compute_task(
    task,
    local_task,
    @duckdb_native.execute_next_native_standard_strategy_task(self.compute),
  )
}

///|
pub type ResidentCooperativeCompute = @duckdb_native.CooperativeCompute

///|
pub async fn ResidentSourceCompute::execute_task_cooperative(
  self : ResidentSourceCompute,
  task : Int32,
  physical : ResidentCooperativeCompute,
  current : () -> Bool,
) -> Result[
  @duckdb_native.NativeStandardStrategyTaskCompletion,
  ResidentSourceComputeIssue,
] noraise {
  let local_task = match self.enter_compute_task(task) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let outcome = @duckdb_native.execute_next_cooperative_standard_strategy_task(
    self.compute,
    physical,
    current,
  )
  self.complete_compute_task(task, local_task, outcome)
}

///|
fn ResidentSourceCompute::enter_compute_task(
  self : ResidentSourceCompute,
  task : Int32,
) -> Result[Int32, ResidentSourceComputeIssue] {
  guard !self.stopping &&
    @strategy.next_captured_task(self.run) is Some(local_task) &&
    @strategy.graph_task_original_index(
      @strategy.captured_dag_graph(self.run),
      local_task,
    ) ==
    Some(task) else {
    return Err(Unavailable)
  }
  if self.observe is Some(record) && !record(ConsumerEntered(task)) {
    self.stopping = true
    return Err(ObservationUnrecorded(ConsumerEntered(task)))
  }
  Ok(local_task)
}

///|
fn ResidentSourceCompute::complete_compute_task(
  self : ResidentSourceCompute,
  task : Int32,
  local_task : Int32,
  outcome : Result[
    @duckdb_native.NativeStandardStrategyTaskCompletion?,
    @duckdb_native.NativeStandardStrategyRunIssue,
  ],
) -> Result[
  @duckdb_native.NativeStandardStrategyTaskCompletion,
  ResidentSourceComputeIssue,
] {
  match outcome {
    Ok(Some(completion)) if completion.task == local_task => {
      if self.observe is Some(record) && !record(ConsumerCompleted(task)) {
        self.stopping = true
        return Err(ObservationUnrecorded(ConsumerCompleted(task)))
      }
      Ok({ ..completion, task, })
    }
    Ok(_) => {
      self.stopping = true
      Err(Unavailable)
    }
    Err(issue) => {
      self.stopping = true
      Err(Compute(issue))
    }
  }
}

///|
/// Re-admit the physical completed output for the same graph's Named Result.
/// This exports bytes; public publication and reader grants remain separate.
pub fn ResidentSourceCompute::prepare_result_export(
  self : ResidentSourceCompute,
  limits : @host.PublicationOutputExportLimits,
  result~ : Int32 = 0,
) -> Result[@host.PublicationOutputExport, ResidentSourceComputeIssue] {
  if self.stopping {
    return Err(Unavailable)
  }
  guard @strategy.graph_result_task(
      @strategy.captured_dag_graph(self.run),
      result,
    )
    is Some(task) else {
    return Err(Unavailable)
  }
  let output = match self.read_publication_task_output(task, limits) {
    Ok(value) => value
    Err(_) => return Err(Unavailable)
  }
  @host.prepare_captured_result_publication_export(
    self.run,
    result,
    limits,
    converted_output?=output,
  ).map_err(issue => Export(issue))
}

///|
fn ResidentSourceCompute::read_publication_task_output(
  self : ResidentSourceCompute,
  task : Int32,
  limits : @host.PublicationOutputExportLimits,
) -> Result[
  @execution.CompletedOutput?,
  @duckdb_native.NativeStandardRunPublicationIssue,
] {
  if task < @strategy.captured_compute_first_task(self.run) {
    // The common exporter borrows the original captured Source for this port.
    return Ok(None)
  }
  @duckdb_native.read_native_standard_task_output(
    self.compute,
    task,
    limits.max_rows,
    limits.values,
    limits.payload_wire,
    limits.max_batch_bytes,
  ).map(output => Some(output))
}

///|
/// The original checked Effect closure shares the same captured Compute DAG.
/// The existing Effect owner must pin/return its inputs; this grants no write.
pub fn ResidentSourceCompute::effect_run(
  self : ResidentSourceCompute,
) -> @strategy.CapturedEffectRunDAG? {
  if self.stopping {
    None
  } else {
    self.effect_run
  }
}

///|
/// The physical computation uses its own original admitted materials for capture.
/// This is preparation context, not completion, current approval or permission
/// to reopen a Source. Stopped or invalid destination custody is not returned.
pub fn ResidentSourceCompute::effect_materials_for_capture(
  self : ResidentSourceCompute,
) -> @host.ClientEffectRunMaterials? {
  guard !self.stopping &&
    self.effect_run is Some(run) &&
    self.effect_materials is Some((materials, bound)) &&
    physical_equal(
      @host.prepared_client_effect_run_computation(bound),
      materials.prepared,
    ) &&
    @strategy.captured_effect_run_matches_checked(
      run,
      @host.prepared_client_effect_run_graph(bound),
    ) else {
    return None
  }
  let original_current = match self.effect_retained {
    Some(retained) =>
      @output.validate_native_remote_retained_task_input_borrow(
        retained.input,
        retained.material,
        retained.current,
      )
      is Ok(_)
    None =>
      !self.source_closed.val &&
      self.effect_source is Some(original) &&
      physical_equal(original.bound, bound) &&
      resident_original_effect_materials_match(materials, bound)
  }
  if !original_current {
    return None
  }
  Some(materials)
}

///|
/// Validate optional Local review context before physical Source acquisition.
/// The bound Run is authoritative; rebinding equal Program bytes cannot replace
/// its checked owner or Run Definition. The Host retains original acceptance;
/// this check validates the supplied request's checked scope, not its journal.
fn resident_original_effect_materials_match(
  materials : @host.ClientEffectRunMaterials,
  bound : @host.PreparedClientEffectRun,
) -> Bool {
  guard materials.request is Some(request) &&
    physical_equal(
      materials.prepared,
      @host.prepared_client_effect_run_computation(bound),
    ) &&
    physical_equal(materials.compilation, materials.allowed.compilation) &&
    @host.prepared_client_effect_request_scope(materials.prepared, request)
    is Ok(_) &&
    @publication.publication_contract_identity(materials.run_definition) ==
    @publication.publication_contract_identity(
      @effect_binding.effect_program_run_definition(
        @strategy.checked_effect_run_owner(
          @host.prepared_client_effect_run_graph(bound),
        ),
      ),
    ) else {
    return false
  }
  true
}

///|
pub fn ResidentSourceCompute::usage(
  self : ResidentSourceCompute,
) -> @resources.LedgerUsage {
  @resources.ledger_usage(@strategy.captured_dag_ledger(self.run))
}

///|
fn resident_source_compute_capacity_released(
  ledger : @resources.Ledger,
) -> Bool {
  // This final accounting observation follows the original physical closes.
  // Zero-byte live tokens remain pending; cumulative spent history does not.
  !@resources.ledger_usage_has_pending_resources(
    @resources.ledger_usage(ledger),
  )
}

///|
fn resident_source_compute_cleanup_complete(
  run : @strategy.CapturedDAG,
  effect : @strategy.CapturedEffectRunDAG?,
) -> Bool {
  if effect is Some(_) {
    resident_source_compute_capacity_released(
      @strategy.captured_dag_ledger(run),
    )
  } else {
    @strategy.captured_dag_cleanup_complete(run)
  }
}

///|
/// Cancel/release stop new tasks but retain the same physical cleanup owner.
/// A pending close never returns capacity and never restarts acquisition or
/// Compute. The existing remote runtime decides the formal terminal state.
pub fn ResidentSourceCompute::close(self : ResidentSourceCompute) -> Bool {
  if self.released {
    return true
  }
  self.stopping = true
  @strategy.stop_captured_dag(self.run)
  match @duckdb_native.close_native_standard_strategy_run(self.compute) {
    Ok(true) => ()
    Ok(false) | Err(_) => {
      if self.observe is Some(record) {
        ignore(record(CleanupPending))
      }
      return false
    }
  }
  for
    task in 0..<@strategy.graph_task_count(
      @strategy.captured_dag_graph(self.run),
    ) {
    @strategy.close_captured_task_output(self.run, task)
  }
  if !self.source_closed.val {
    if !(self.close_source)() {
      if self.observe is Some(record) {
        ignore(record(CleanupPending))
      }
      return false
    }
    self.source_closed.val = true
  }
  @strategy.refresh_captured_retention(self.run)
  if !resident_source_compute_cleanup_complete(self.run, self.effect_run) {
    if self.observe is Some(record) {
      ignore(record(CleanupPending))
    }
    return false
  }
  // Missing completion evidence keeps this exact cleanup owner retryable even
  // when its physical resources are already gone. Never reopen acquisition or
  // return a successful close before the caller records that boundary.
  if self.observe is Some(record) && !record(CleanupCompleted) {
    return false
  }
  self.released = true
  self.released
}

///|
/// Both acquisition and independent Transfer captures enter the same checked
/// graph, selection, Native execution and cleanup Owners.
fn open_resident_captured_compute(
  prepared : ResidentSourceOwner,
  configuration : ResidentSourceComputeConfiguration,
  captured : Array[(Int32, @query.CapturedInputSource)],
  ledger : @resources.Ledger,
  holdings : Array[(Int32, @resources.Holding)],
  dispatch_preparation : @standard.StrategyDispatchPreparation,
  estimates : Array[@standard.DispatchEstimateProfile],
  close_source : () -> Bool,
  observe : ((ResidentSourceComputeEvent) -> Bool)?,
  retained_input~ : (
    @strategy.RetainedTaskProjection,
    @execution.CompletedOutput,
    Int32,
  )? = None,
  effect_source~ : ResidentEffectSourceCapture? = None,
  acquired_sources~ : Array[ResidentAcquiredSourceCapture] = [],
  effect_retained~ : ResidentEffectRetainedCapture? = None,
  effect_materials~ : (
    @host.ClientEffectRunMaterials,
    @host.PreparedClientEffectRun,
  )? = None,
  selected_registration~ : String? = None,
) -> Result[
  ResidentSourceCompute,
  (ResidentSourceComputeIssue, @output.NativeRemoteStandardInputFailure),
] {
  let graph = resident_source_owner_graph(prepared)
  let source = configuration.source
  let reject = fn(issue : ResidentSourceComputeIssue, cleanup : () -> Bool) {
    Err(
      (
        issue,
        @output.prepare_native_remote_standard_input_failure(
          "source-compute-preparation", cleanup,
        ).unwrap(),
      ),
    )
  }
  let source_closed = Ref(false)
  let close_unbound = () => {
    let closed = close_source()
    if closed {
      source_closed.val = true
    }
    let mut released = closed
    if closed {
      for (_, holding) in holdings {
        if @resources.holding_available(ledger, holding) &&
          @resources.release_allocation(ledger, holding) is Err(_) {
          released = false
        }
      }
    }
    released
  }
  let opened : Result[
    (@strategy.CapturedDAG, @strategy.CapturedEffectRunDAG?),
    @host.ClientRunOpenIssue,
  ] = match (prepared, captured, retained_input) {
    (Pure(_), _, None) =>
      @strategy.open_multi_captured_dag(graph, captured, ledger)
      .map(run => (run, None))
      .map_err(issue => Run(issue))
    (Pure(_), [], Some((projection, output, wire_bytes))) =>
      @strategy.open_retained_task_dag(
        projection,
        output,
        ledger,
        canonical_wire_bytes=wire_bytes,
      )
      .map(run => (run, None))
      .map_err(issue => Run(issue))
    (Effect(bound), [(_, source)], None) =>
      @strategy.open_captured_effect_run_dag(
        @host.prepared_client_effect_run_graph(bound),
        source,
        ledger,
      )
      .map(run => (@strategy.captured_effect_run_dag(run), Some(run)))
      .map_err(issue => Run(issue))
    (Effect(bound), [], Some((projection, output, wire_bytes))) =>
      @strategy.open_retained_effect_task_dag(
        @host.prepared_client_effect_run_graph(bound),
        projection,
        output,
        ledger,
        canonical_wire_bytes=wire_bytes,
      )
      .map(run => (@strategy.captured_effect_run_dag(run), Some(run)))
      .map_err(issue => Run(issue))
    _ => return reject(UnsupportedGraph, close_unbound)
  }
  let (run, effect_run) = match opened {
    Ok(value) => value
    Err(issue) => return reject(Run(issue), close_unbound)
  }
  for (task, holding) in holdings {
    match
      @strategy.retain_captured_task_allocation(run, task, holding, release_confirmed=() => {
        source_closed.val
      }) {
      Ok(_) => ()
      Err(issue) => {
        @strategy.stop_captured_dag(run)
        return reject(Capacity(issue), close_unbound)
      }
    }
  }
  let close_run = () => {
    @strategy.stop_captured_dag(run)
    for
      task in 0..<@strategy.graph_task_count(@strategy.captured_dag_graph(run)) {
      @strategy.close_captured_task_output(run, task)
    }
    if !close_source() {
      return false
    }
    source_closed.val = true
    @strategy.refresh_captured_retention(run)
    resident_source_compute_cleanup_complete(run, effect_run)
  }
  let dispatch = match
    @standard.bind_strategy_dispatch(run, dispatch_preparation) {
    Ok(value) => value
    Err(issue) => return reject(Dispatch(issue), close_run)
  }
  match
    @standard.configure_dispatch_estimates(
      dispatch,
      estimates,
      configuration.search,
      selected_registration~,
    ) {
    Ok(_) => ()
    Err(issue) => return reject(Dispatch(issue), close_run)
  }
  let strategy = match source.physical {
    Native(physical) =>
      physical.open_strategy_run(
        dispatch,
        configuration.imports,
        configuration.transfer_bytes,
        configuration.execution_bytes,
        configuration.retained,
      )
    Cooperative(_) =>
      @duckdb_native.open_native_standard_strategy_run(
        dispatch,
        configuration.imports,
        configuration.transfer_bytes,
        configuration.execution_bytes,
        retained_profile?=configuration.retained,
      )
  }
  let compute = match strategy {
    Ok(value) => value
    Err(issue) => return reject(Compute(issue), close_run)
  }
  let owner : ResidentSourceCompute = {
    effect_run,
    effect_source,
    effect_retained,
    effect_materials,
    close_source,
    capture: match captured {
      [(_, capture)] => Some(capture)
      _ => None
    },
    acquired_sources,
    run,
    compute,
    stopping: false,
    source_closed,
    released: false,
    effect_payloads: {},
    effect_captures: {},
    effect_previews: {},
    effect_checkpoints: {},
    observe,
  }
  Ok(owner)
}

///|
/// Export the already acquired producer through the existing query capture
/// Owner. This neither executes a consumer nor opens another Source query.
pub fn ResidentSourceCompute::prepare_source_export(
  self : ResidentSourceCompute,
  limits : @host.PublicationOutputExportLimits,
) -> Result[@execution.CompletedOutputExport, ResidentSourceComputeIssue] {
  guard !self.stopping &&
    !self.source_closed.val &&
    self.capture is Some(capture) else {
    return Err(Unavailable)
  }
  @query.prepare_captured_source_relation_export(
    capture,
    limits.max_rows,
    limits.values,
    limits.payload_wire,
    limits.logical_wire,
    limits.schema,
    limits.max_batch_bytes,
  ).map_err(_ => Capture)
}
