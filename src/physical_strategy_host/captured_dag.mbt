///|
/// Host-private serial execution state. Task success is not Program publication.
/// A captured acquisition is borrowed; a source-free root is an ordinary task.
struct CapturedDAG {
  mut graph : CheckedDAG
  offer_owner : StrategyOfferOwner
  original_sources : Array[@query.CapturedInputSource?]
  sources : Array[@query.CapturedInputSource?]
  imported_input_statistics : Array[CapturedExecutionRootStatistics?]
  ledger : @resources.Ledger
  outputs : Array[CommittedTaskOutput?]
  done : Array[Bool]
  lifetimes : Array[TaskLifetime]
  mut effect_input_current : (() -> Bool)?
  mut effect_pin_admission : CapturedEffectPinAdmission?
  effect_dependency_outputs : Array[Bool]
  resources : Array[TaskRetention?]
  join_limits : Array[Array[(Int32, Int64)]]
  interval_search_limits : Array[Array[(Int32, Int64)]]
  asof_search_limits : Array[Array[(Int32, Int64)]]
  aggregate_limits : Array[Array[@connector.AggregateOutputCeiling]]
  analytic_envelopes : Array[Array[@connector.AnalyticEnvelope]]
  inputs : Array[Array[@execution.ProducerRead?]]
  supplied : Array[Array[@execution.CapturedRows?]]
  supplied_reads : Array[Array[@execution.SuppliedRelationRead?]]
  mut running : (Int32, TaskExecution)?
  executions : Array[TaskExecution?]
  mut resident_environments : Array[ResidentEnvironment]
  mut stopped : Bool
  mut failure : (Int32, RunIssue)?
  mut generation : Int32
  mut search : SearchLimits?
  mut revisions : Int32
  mut searched_generation : Int32?
  mut searched_resources : SearchResources?
  mut strategy : StrategyRevision?
  mut search_report : Array[StrategyAssessment]
  mut search_report_complete : Bool
  revision_history : Array[StrategyRevision]
  mut retained_task_projection : RetainedTaskProjection?
  mut managed_publication_identity : Bool
  mut managed_consumer_identity : Bool
  mut managed_host_identity : Bool
  mut managed_identity_policy_sealed : Bool
  managed_selections : Array[@connector.CapabilityRegistration?]
  managed_strategy_revisions : Array[StrategyRevision?]
  mut ordered_source_attempt : (Int32, @query.CapturedInputSource)?
  mut source_order_residual : (
    Int32,
    ArrayView[@environment.SourcePushdownStepDecision],
  )?
  mut record_managed_strategy : ((CapturedDAG, Int32, CapturedExecutionDecision) -> Result[
    Unit,
    RunIssue,
  ])?
  mut activation_required : Bool
  mut activation : CapturedTaskActivation
}

///|
/// An exact admitted Effect Run retained through physical capture. Compute
/// access does not authorize Preview admission or mutation dispatch.
struct CapturedEffectRunDAG {
  checked : CheckedEffectRunDAG
  captured : CapturedDAG
}

///|
/// One authoritative committed output slot per checked task. The variants
/// preserve representation-specific typed access; they are not independent
/// completion ledgers. A task can occupy this slot only once.
priv enum CommittedTaskOutput {
  Materialized(@execution.CompletedOutput)
  Managed(@execution.ManagedCompletionReference)
  CarrierManaged(@execution.CarrierManagedCompletionReference)
}

///|
fn materialized_task_output(
  run : CapturedDAG,
  task : Int32,
) -> @execution.CompletedOutput? {
  match run.outputs.get(task).bind(value => value) {
    Some(Materialized(output)) => Some(output)
    _ => None
  }
}

///|
fn managed_task_output_reference(
  run : CapturedDAG,
  task : Int32,
) -> @execution.ManagedCompletionReference? {
  match run.outputs.get(task).bind(value => value) {
    Some(Managed(reference)) => Some(reference)
    _ => None
  }
}

///|
fn carrier_managed_task_output_reference(
  run : CapturedDAG,
  task : Int32,
) -> @execution.CarrierManagedCompletionReference? {
  match run.outputs.get(task).bind(value => value) {
    Some(CarrierManaged(reference)) => Some(reference)
    _ => None
  }
}

///|
pub(all) enum RunIssue {
  UnsupportedGraph
  ForeignCapture
  NotReady
  Stopped
  ForeignCandidate
  PreviewWorkLimit
  MissingOutput
  Capture(@query.CapturedSourceIssue)
  Binding(@execution.ProducerBindingIssue)
  Read(@execution.ProducerReadIssue)
  Compute(@connector.FixedComputeIssue)
  Implementation(Error)
  Physical(@resources.LedgerIssue)
  ActivationNotAuthorized
}

///|
pub fn RunIssue::is_data_rejection(self : Self) -> Bool {
  self is Compute(issue) && issue.is_data_rejection()
}

///|
/// Compare every owned requirement with an exact Connector declaration. A
/// stricter declaration is safe; a missing, mismatched, or looser one is not.
fn aggregate_output_limits_satisfied(
  required : Array[@connector.AggregateOutputCeiling],
  declared : (Int32, String, @connector.AggregateOutputUnit) -> Int64?,
) -> Bool {
  for value in required {
    let step = @connector.aggregate_output_ceiling_step(value)
    let name = @connector.aggregate_output_ceiling_name(value)
    let unit = @connector.aggregate_output_ceiling_unit(value)
    let maximum = @connector.aggregate_output_ceiling_maximum(value)
    match declared(step, name, unit) {
      Some(actual) if actual <= maximum => ()
      _ => return false
    }
  }
  true
}

///|
fn analytic_envelopes_satisfied(
  required : Array[@connector.AnalyticEnvelope],
  declared : (Int32) -> @connector.AnalyticEnvelope?,
) -> Bool {
  for selected in required {
    let step = @connector.analytic_envelope_step(selected)
    guard declared(step) is Some(actual) else { return false }
    if @connector.analytic_envelope_input_wire_bytes(actual) >
      @connector.analytic_envelope_input_wire_bytes(selected) ||
      @connector.analytic_envelope_output_wire_bytes(actual) >
      @connector.analytic_envelope_output_wire_bytes(selected) ||
      @connector.analytic_envelope_partition_wire_bytes(actual) >
      @connector.analytic_envelope_partition_wire_bytes(selected) ||
      @connector.analytic_envelope_frame_memberships(actual) >
      @connector.analytic_envelope_frame_memberships(selected) {
      return false
    }
    if @connector.analytic_envelope_output_rows(selected) is Some(maximum) &&
      !(@connector.analytic_envelope_output_rows(actual) is Some(rows) &&
      rows <= maximum) {
      return false
    }
  }
  true
}

///|
/// Initial profile: one captured acquisition at unit zero, ordered checked
/// data inputs per task and one final output. No fresh reads are synthesized.
/// Bindings are indexed by checked receiving port.
pub fn open_captured_dag(
  graph : CheckedDAG,
  source : @query.CapturedInputSource,
  ledger : @resources.Ledger,
  supplied~ : Array[@execution.CapturedRows] = [],
  supplied_reads~ : Array[(Int32, Int32, @execution.SuppliedRelationRead)] = [],
) -> Result[CapturedDAG, RunIssue] {
  if graph.captured_prefix_value() != 1 || graph_program_has_effects(graph) {
    return Err(UnsupportedGraph)
  }
  open_checked_dag(graph, [(0, source)], ledger, supplied, supplied_reads~)
}

///|
/// Bind occurrence/task-indexed captures. The cooperative Host can leave
/// acquisition slots pending before it starts their original Source operations.
pub fn open_multi_captured_dag(
  graph : CheckedDAG,
  sources : Array[(Int32, @query.CapturedInputSource)],
  ledger : @resources.Ledger,
  supplied~ : Array[@execution.CapturedRows] = [],
  pending_acquisitions~ : Bool = false,
  pending_source_inputs~ : Bool = false,
) -> Result[CapturedDAG, RunIssue] {
  if graph.captured_prefix_value() < 1 || graph_program_has_effects(graph) {
    return Err(UnsupportedGraph)
  }
  open_checked_dag(
    graph,
    sources,
    ledger,
    supplied,
    pending_acquisitions~,
    pending_source_inputs~,
  )
}

///|
/// Admit a checked source-free root to the same serial task lifecycle used by
/// captured acquisitions. The root must have no external input or predecessor.
pub fn open_source_free_dag(
  graph : CheckedDAG,
  ledger : @resources.Ledger,
) -> Result[CapturedDAG, RunIssue] {
  if !valid_source_free_root(graph) || graph_program_has_effects(graph) {
    return Err(UnsupportedGraph)
  }
  open_checked_dag(graph, [], ledger, [])
}

///|
/// Whole Source input is supplied to the original root computation, not
/// installed as its completed output. Existing task/current/cleanup machinery
/// owns the resulting execution and retains the exact live Source borrow.
pub fn open_source_input_dag(
  graph : CheckedDAG,
  source : @query.CapturedInputSource,
  ledger : @resources.Ledger,
) -> Result[CapturedDAG, RunIssue] {
  open_source_inputs_dag(graph, [source], ledger)
}

///|
/// Complete input captures retain their checked task/input slots. The same
/// runner owns their retirement and accepts a verified Take from that input.
pub fn open_source_inputs_dag(
  graph : CheckedDAG,
  sources : Array[@query.CapturedInputSource],
  ledger : @resources.Ledger,
) -> Result[CapturedDAG, RunIssue] {
  if sources is [source] &&
    @query.captured_ordered_query_input(source) is Some(_) {
    return open_pending_source_inputs_dag(graph, ledger).bind(run => {
      guard next_captured_task(run) is Some(task) else {
        return Err(ForeignCapture)
      }
      complete_captured_source_input(run, task, source).map(_ => run)
    })
  }
  let (reads, _, captures) = match
    source_inputs_original_reads(graph, sources) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if reads.length() != graph.supplied_slots_count() {
    return Err(ForeignCapture)
  }
  let completed_sources = []
  let mut ordered_source = None
  for source in sources {
    if @query.captured_source_ordered_result(source) is Some(result) {
      guard reads is [(task, _, read)] &&
        ordered_source_task_output(graph, task, read, result) is Some(output) else {
        return Err(ForeignCapture)
      }
      completed_sources.push((task, output))
      ordered_source = Some((task, result))
    }
  }
  open_checked_dag(
    graph,
    captures,
    ledger,
    [],
    supplied_reads=reads,
    retained_source_tasks=completed_sources,
  ).map(run => {
    run.ordered_source_attempt = ordered_source
    run
  })
}

///|
/// Whole Source read ports are bound by the selected task before Compute.
pub fn open_pending_source_inputs_dag(
  graph : CheckedDAG,
  ledger : @resources.Ledger,
) -> Result[CapturedDAG, RunIssue] {
  let deferred = @graph.graph_keyed_source_plan_input(graph)
  if !graph_has_checked_sources(graph) ||
    (graph.supplied_slots_count() == 0 && deferred is None) ||
    graph_program_has_effects(graph) {
    return Err(UnsupportedGraph)
  }
  open_checked_dag(
    graph,
    [],
    ledger,
    [],
    pending_source_inputs=true,
    pending_acquisitions=graph.capture_count() > 0,
    deferred_source_keyed=deferred is Some(_),
  )
}

///|
/// Bind a whole Source while its receiving task owns the acquisition phase.
pub fn complete_captured_source_input(
  run : CapturedDAG,
  task : Int32,
  source : @query.CapturedInputSource,
  order_residual~ : ArrayView[@environment.SourcePushdownStepDecision]? = None,
) -> Result[Unit, RunIssue] {
  guard next_captured_task(run) == Some(task) &&
    run.managed_selections[task] is None else {
    return Err(ForeignCapture)
  }
  if @query.captured_ordered_query_input(source) is Some(index) {
    let graph = run.graph
    guard graph.supplied_slots_count() == 1 &&
      graph.captured_prefix_value() == 0 &&
      !graph_program_has_effects(graph) &&
      @query.captured_source_matches(
        source,
        @checked.source_identity(graph.program_value()),
        graph.owners_at(task).unwrap(),
      ) else {
      return Err(ForeignCapture)
    }
    for slot in graph.supplied_slots_iter() {
      guard slot.consumer == task &&
        slot.source_input == index &&
        graph.targets_at(task).unwrap() is Some(target) &&
        @query.bind_captured_ordered_query_task(source, index) is Some(output) &&
        @execution.completed_output_matches_port(
          output,
          graph.owners_at(task).unwrap(),
          target,
        ) else {
        return Err(ForeignCapture)
      }
      return publish_ordered_task(run, slot, None, source, output)
    }
    return Err(ForeignCapture)
  }
  guard source_input_original_read(run.graph, source) is Some((slot, read)) &&
    slot.consumer == task else {
    return Err(ForeignCapture)
  }
  if @query.captured_source_ordered_result(source) is Some(result) {
    return complete_pending_ordered_source_input(run, slot, read, result)
  }
  attach_pending_captured_input(run, slot, read).map(_ => {
    if order_residual is Some(decisions) &&
      run.graph.supplied_slots_count() == 1 {
      run.source_order_residual = Some((task, decisions))
    }
  })
}

///|
fn ordered_source_task_output(
  graph : CheckedDAG,
  task : Int32,
  read : @execution.SuppliedRelationRead,
  result : @query.CapturedInputSource,
) -> @execution.CompletedOutput? {
  guard graph.captured_prefix_value() == 0 &&
    !graph_program_has_effects(graph) &&
    graph.supplied_slots_count() == 1 &&
    graph.targets_at(task).unwrap() is Some(target) &&
    @query.bind_captured_ordered_source_task(result, read) is Some(output) &&
    @execution.completed_output_matches_port(
      output,
      graph.owners_at(task).unwrap(),
      target,
    ) else {
    return None
  }
  Some(output)
}

///|
fn complete_pending_ordered_source_input(
  run : CapturedDAG,
  slot : LocalInputSlot,
  read : @execution.SuppliedRelationRead,
  result : @query.CapturedInputSource,
) -> Result[Unit, RunIssue] {
  let task = slot.consumer
  guard run.ordered_source_attempt is None &&
    run.outputs[task] is None &&
    run.resources[task] is None &&
    ordered_source_task_output(run.graph, task, read, result) is Some(output) else {
    return Err(ForeignCapture)
  }
  publish_ordered_task(run, slot, Some(read), result, output)
}

///|
fn publish_ordered_task(
  run : CapturedDAG,
  slot : LocalInputSlot,
  read : @execution.SuppliedRelationRead?,
  result : @query.CapturedInputSource,
  output : @execution.CompletedOutput,
) -> Result[Unit, RunIssue] {
  let task = slot.consumer
  guard run.ordered_source_attempt is None &&
    run.outputs[task] is None &&
    run.resources[task] is None else {
    return Err(ForeignCapture)
  }
  if run.record_managed_strategy is Some(record) &&
    @query.captured_ordered_source_pushdown(result) is Some(decision) {
    match record(run, task, OrderedSource(decision)) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  // Recording may take the original Read outside the scheduler. Confirm the
  // same input and receiving slot before publishing its borrowed completion.
  guard @execution.completed_output_available(output) &&
    run.outputs[task] is None &&
    run.resources[task] is None &&
    run.ordered_source_attempt is None else {
    return Err(ForeignCapture)
  }
  guard next_captured_task(run) == Some(task) &&
    run.managed_selections[task] is None &&
    run.supplied_reads[task][slot.input] is None &&
    run.supplied[task][slot.input] is None else {
    return Err(ForeignCapture)
  }
  if read is Some(original) {
    retain_captured_original_supplied_read(run, task, slot.input, original)
  }
  run.generation += 1
  run.outputs[task] = Some(Materialized(output))
  run.resources[task] = Some({
    ..empty_captured_source_retention(),
    parents: task_parents(run, task),
  })
  run.ordered_source_attempt = Some((task, result))
  run.done[task] = true
  Ok(())
}

///|
pub fn ordered_query_dag_matches(
  run : CapturedDAG,
  task : Int32,
  source : @query.CapturedInputSource,
) -> Bool {
  ordered_query_dag_input(run, task, source) is Some(_)
}

///|
fn ordered_query_dag_input(
  run : CapturedDAG,
  task : Int32,
  source : @query.CapturedInputSource,
) -> Int32? {
  guard run.ordered_source_attempt is Some((selected, original)) &&
    selected == task &&
    physical_equal(original, source) else {
    return None
  }
  @query.captured_ordered_query_input(source)
}

///|
/// Complete an original supplied input assembled from a checked keyed read.
pub fn complete_captured_supplied_input(
  run : CapturedDAG,
  task : Int32,
  port : Int32,
  read : @execution.SuppliedRelationRead,
) -> Result[Unit, RunIssue] {
  guard checked_supplied_slot(run.graph, task, port) is Some(slot) &&
    supplied_read_matches_checked_slot(run.graph, slot, read) else {
    return Err(ForeignCapture)
  }
  attach_pending_captured_input(run, slot, read)
}

///|
fn attach_pending_captured_input(
  run : CapturedDAG,
  slot : LocalInputSlot,
  read : @execution.SuppliedRelationRead,
) -> Result[Unit, RunIssue] {
  let task = slot.consumer
  let port = slot.input
  // A current/read callback can stop the task before custody is transferred.
  guard next_captured_task(run) == Some(task) &&
    run.managed_selections[task] is None &&
    run.supplied_reads[task][port] is None &&
    run.supplied[task][port] is None else {
    return Err(ForeignCapture)
  }
  retain_captured_original_supplied_read(run, task, port, read)
  run.generation += 1
  Ok(())
}

///|
/// The live root has the same original supplied input, not an equal row wire.
pub fn source_input_dag_matches_read(
  run : CapturedDAG,
  read : @execution.SuppliedRelationRead,
) -> Bool {
  source_input_dag_matches_read_at(run, read, 0)
}

///|
/// The selected task borrows this exact live original input binding.
pub fn source_input_dag_matches_read_at(
  run : CapturedDAG,
  read : @execution.SuppliedRelationRead,
  task : Int32,
) -> Bool {
  !run.stopped &&
  !run.graph.is_capture_task(task) &&
  run.supplied_reads
  .get(task)
  .map(ports => {
    ports.any(value => {
      value
      .map(actual => {
        @execution.supplied_relation_read_same_binding(actual, read) &&
        @execution.supplied_relation_read_available(actual)
      })
      .unwrap_or(false)
    })
  })
  .unwrap_or(false)
}

///|
/// Retain cleanup custody for a Source whose exact producer completion was
/// imported. Its execution read remains unavailable after completion; the
/// original input and complete output provenance must still be live here.
pub fn source_input_dag_retains_completed_read_at(
  run : CapturedDAG,
  read : @execution.SuppliedRelationRead,
  task : Int32,
) -> Bool {
  guard !run.stopped &&
    !run.graph.is_capture_task(task) &&
    task >= 0 &&
    task < run.done.length() &&
    run.done[task] &&
    run.lifetimes[task].live &&
    run.outputs.get(task).bind(value => value) is Some(output) &&
    @execution.supplied_relation_read_available(read) &&
    run.supplied_reads[task].any(port => {
      port
      .map(actual => {
        @execution.supplied_relation_read_same_binding(actual, read)
      })
      .unwrap_or(false)
    }) else {
    return false
  }
  // The SAME committed task slot already proved its exact admitted inputs.
  // Its retained representation may be Cells, managed Relation or Carrier;
  // none becomes another execution read merely to keep Source custody.
  let available = match output {
    Materialized(value) => @execution.completed_output_available(value)
    Managed(value) => @execution.managed_completed_reference_available(value)
    CarrierManaged(value) =>
      @execution.carrier_managed_completed_reference_available(value)
  }
  // Imported Source roots retain ProducerRead provenance from their original
  // prefix; it must not be recast as a fresh SuppliedRelation execution.
  // Availability can synchronously retire this exact slot/Run. Keep the same
  // committed reference after that callback; this grants no execution access.
  available &&
  !run.stopped &&
  run.lifetimes[task].live &&
  run.outputs
  .get(task)
  .bind(value => value)
  .map(actual => physical_equal(actual, output))
  .unwrap_or(false)
}

///|
fn valid_source_free_root(graph : CheckedDAG) -> Bool {
  !(graph.owners_count() == 0) &&
  graph.input_counts_at(0).unwrap() == 0 &&
  graph.source_free_root_value() &&
  !graph_has_checked_sources(graph) &&
  !graph.data_iter().any(edge => edge.consumer == 0) &&
  !graph.control_iter().any(edge => edge.consumer == 0) &&
  graph.supplied_slots_count() == 0
}

///|
/// The checked Source inventory is independent of the physical task order.
pub fn graph_has_checked_sources(graph : CheckedDAG) -> Bool {
  @checked.source_execution_count(graph.program_value()) > 0
}

///|
/// A no-external-sources observation requires the checked Program and every
/// physical task input to be source-free, not just an omitted source argument.
pub fn graph_source_free_inputs_complete(graph : CheckedDAG) -> Bool {
  valid_source_free_root(graph)
}

///|
/// An Effect Run may use a Values root only through its checked Run owner.
/// Both captured and source-free roots enter the same private task lifecycle.
pub fn open_source_free_effect_run_dag(
  checked : CheckedEffectRunDAG,
  ledger : @resources.Ledger,
) -> Result[CapturedEffectRunDAG, RunIssue] {
  let graph = checked.computation.graph_value()
  if !valid_source_free_root(graph) || !graph_program_has_effects(graph) {
    return Err(UnsupportedGraph)
  }
  let dependencies = match
    effect_dependency_ports(checked.computation, 4096, 65536, 64) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let captured = match open_checked_dag(graph, [], ledger, []) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  for dependency in dependencies {
    captured.effect_dependency_outputs[dependency.task] = true
  }
  Ok({ checked, captured, })
}

///|
/// Open physical compute only from the bound Effect Run graph. The returned
/// owner keeps the static closure and admitted Run beside the captured DAG.
pub fn open_captured_effect_run_dag(
  checked : CheckedEffectRunDAG,
  source : @query.CapturedInputSource,
  ledger : @resources.Ledger,
  supplied~ : Array[@execution.CapturedRows] = [],
) -> Result[CapturedEffectRunDAG, RunIssue] {
  if checked.computation.graph_value().captured_prefix_value() != 1 {
    return Err(UnsupportedGraph)
  }
  open_effect_run_captures(checked, [(0, source)], ledger, supplied)
}

///|
/// Keep all original acquisition holdings on their existing ledger while
/// opening the same admitted Effect Run. The common DAG owner checks each
/// source's task coordinate, identity and retained holdings before Compute.
pub fn open_multi_captured_effect_run_dag(
  checked : CheckedEffectRunDAG,
  sources : Array[(Int32, @query.CapturedInputSource)],
  ledger : @resources.Ledger,
  supplied~ : Array[@execution.CapturedRows] = [],
  pending_acquisitions~ : Bool = false,
) -> Result[CapturedEffectRunDAG, RunIssue] {
  let first = checked.computation.graph_value().captured_prefix_value()
  if first < 1 ||
    (!pending_acquisitions && (first < 2 || sources.length() != first)) {
    return Err(UnsupportedGraph)
  }
  open_effect_run_captures(
    checked,
    sources,
    ledger,
    supplied,
    pending_acquisitions~,
  )
}

///|
fn open_effect_run_captures(
  checked : CheckedEffectRunDAG,
  sources : Array[(Int32, @query.CapturedInputSource)],
  ledger : @resources.Ledger,
  supplied : Array[@execution.CapturedRows],
  pending_acquisitions~ : Bool = false,
  deferred_source_keyed~ : Bool = false,
) -> Result[CapturedEffectRunDAG, RunIssue] {
  if checked.computation.graph_value().source_free_root_value() {
    return Err(UnsupportedGraph)
  }
  let dependencies = match
    effect_dependency_ports(checked.computation, 4096, 65536, 64) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let captured = match
    open_checked_dag(
      checked.computation.graph_value(),
      sources,
      ledger,
      supplied,
      pending_acquisitions~,
      deferred_source_keyed~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  for dependency in dependencies {
    captured.effect_dependency_outputs[dependency.task] = true
  }
  Ok({ checked, captured, })
}

///|
// The selected caller supplies an actual completed keyed read. The checked
// Source port and original live input, never planned metadata, discharge the
// one deferred slot. No original graph or Source holding is mutated.
pub fn open_multi_captured_effect_run_keyed_dag(
  checked : CheckedEffectRunDAG,
  sources : Array[(Int32, @query.CapturedInputSource)],
  ledger : @resources.Ledger,
  task : Int32,
  model_step : Int32,
  read : @execution.SuppliedRelationRead,
) -> Result[CapturedEffectRunDAG, RunIssue] {
  let original = checked.computation.graph_value()
  guard @graph.graph_with_completed_keyed_model_input(
      original, task, model_step, read,
    )
    is Some(graph) else {
    return Err(ForeignCapture)
  }
  open_original_effect_keyed_read(checked, graph, sources, ledger, task, read)
}

///|
/// Bind a completed Source read into its already-declared checked input slot.
/// Unlike a deferred Model input, this original graph needs no added slot or
/// graph rewrite. The same DAG opener checks all other ordered inputs and
/// owns execution; this entry creates no Source observation or permission.
pub fn open_captured_effect_keyed_source_run_dag(
  checked : CheckedEffectRunDAG,
  sources : Array[(Int32, @query.CapturedInputSource)],
  ledger : @resources.Ledger,
  task : Int32,
  read : @execution.SuppliedRelationRead,
) -> Result[CapturedEffectRunDAG, RunIssue] {
  open_original_effect_keyed_read(
    checked,
    checked.computation.graph_value(),
    sources,
    ledger,
    task,
    read,
  )
}

///|
pub fn open_captured_effect_deferred_keyed_source_run_dag(
  checked : CheckedEffectRunDAG,
  sources : Array[(Int32, @query.CapturedInputSource)],
  ledger : @resources.Ledger,
  task : Int32,
) -> Result[CapturedEffectRunDAG, RunIssue] {
  let graph = checked.computation.graph_value()
  guard @graph.graph_keyed_source_plan_input(graph) is Some(slot) &&
    slot.consumer == task else {
    return Err(ForeignCapture)
  }
  open_effect_run_captures(
    checked,
    sources,
    ledger,
    [],
    deferred_source_keyed=true,
  )
}

///|
// Both callers supply an actual live original read. Only the Model caller may
// add its checked deferred slot; Source-only consumes the declared graph.
fn open_original_effect_keyed_read(
  checked : CheckedEffectRunDAG,
  graph : CheckedDAG,
  sources : Array[(Int32, @query.CapturedInputSource)],
  ledger : @resources.Ledger,
  task : Int32,
  read : @execution.SuppliedRelationRead,
) -> Result[CapturedEffectRunDAG, RunIssue] {
  let mut slot = None
  for value in graph.supplied_slots_iter() {
    if value.consumer == task &&
      @execution.supplied_relation_read_matches_input(
        read,
        graph.owners_at(task).unwrap(),
        value.source_input,
      ) {
      if slot is Some(_) {
        return Err(ForeignCapture)
      }
      slot = Some(value.input)
    }
  }
  guard slot is Some(input) else { return Err(ForeignCapture) }
  let dependencies = match
    effect_dependency_ports(checked.computation, 4096, 65536, 64) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let captured = match
    open_checked_dag(graph, sources, ledger, [], supplied_reads=[
      (task, input, read),
    ]) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  for dependency in dependencies {
    captured.effect_dependency_outputs[dependency.task] = true
  }
  Ok({ checked, captured, })
}

///|
pub fn captured_effect_run_dag(value : CapturedEffectRunDAG) -> CapturedDAG {
  value.captured
}

///|
/// Exact retained keyed-input binding, including after its task completed.
/// This observes no Source callback and grants no input read or execution.
/// The caller separately binds this DAG's original checked graph and Ledger.
pub fn captured_effect_keyed_supplied_input_matches(
  run : CapturedDAG,
  task : Int32,
  input : Int32,
  read : @execution.SuppliedRelationRead,
) -> Bool {
  guard !run.stopped &&
    run.failure is None &&
    task >= run.graph.captured_prefix_value() &&
    task < run.supplied_reads.length() &&
    task < run.lifetimes.length() &&
    run.lifetimes[task].live &&
    input >= 0 &&
    input < run.supplied_reads[task].length() &&
    run.supplied_reads[task][input] is Some(original) &&
    @execution.supplied_relation_read_same_binding(original, read) &&
    run.graph.owners_at(task) is Some(owner) else {
    return false
  }
  for slot in run.graph.supplied_slots_iter() {
    if slot.consumer == task && slot.input == input {
      return @execution.supplied_relation_read_matches_input(
        read,
        owner,
        slot.source_input,
      )
    }
  }
  false
}

///|
/// Match a committed task to its original supplied input. Its execution
/// read can already be closed. The owner must confirm it still holds the
/// Source or the completed observation. This grants no read or output pin.
pub fn captured_effect_completed_input_matches(
  value : CapturedEffectRunDAG,
  task : Int32,
  input : Int32,
  read : @execution.SuppliedRelationRead,
  custody_current~ : () -> Bool,
) -> Bool {
  let run = value.captured
  let graph = run.graph
  guard !run.stopped &&
    run.failure is None &&
    task >= graph.captured_prefix_value() &&
    task < run.done.length() &&
    task < run.supplied_reads.length() &&
    task < run.lifetimes.length() &&
    run.done[task] &&
    input >= 0 &&
    input < run.supplied_reads[task].length() &&
    run.supplied_reads[task][input] is Some(original) &&
    @execution.supplied_relation_read_same_binding(original, read) &&
    graph.owners_at(task) is Some(owner) else {
    return false
  }
  let completion = run.lifetimes[task].completion
  let output = run.outputs[task]
  if completion is None && !(run.lifetimes[task].live && output is Some(_)) {
    return false
  }
  for slot in graph.supplied_slots_iter() {
    if slot.consumer == task && slot.input == input {
      let output_available = match completion {
        Some(_) => true
        None =>
          match output {
            Some(Materialized(value)) =>
              @execution.completed_output_available(value)
            Some(Managed(value)) =>
              @execution.managed_completed_reference_available(value)
            Some(CarrierManaged(value)) =>
              @execution.carrier_managed_completed_reference_available(value)
            None => false
          }
      }
      if !output_available ||
        run.stopped ||
        run.failure is Some(_) ||
        !physical_equal(@execution.supplied_relation_read_receiver(read), owner) ||
        @execution.supplied_relation_read_input_index(read) != slot.source_input {
        return false
      }
      // Both output availability and custody checks can stop this Run.
      // Recheck the same committed record and binding after the callbacks.
      return custody_current() &&
        !run.stopped &&
        run.failure is None &&
        physical_equal(run.graph, graph) &&
        run.done[task] &&
        (match completion {
          Some(expected) =>
            run.lifetimes[task].completion is Some(same) &&
            physical_equal(same, expected)
          None =>
            run.lifetimes[task].live &&
            run.lifetimes[task].completion is None &&
            (match (output, run.outputs[task]) {
              (Some(expected), Some(same)) => physical_equal(same, expected)
              _ => false
            })
        }) &&
        run.supplied_reads[task][input] is Some(same) &&
        physical_equal(same, original)
    }
  }
  false
}

///|
// The runtime keyed-input view is constructed from this exact checked Effect
// graph. Its added live input slot does not replace the preparation original.
// This nominal association conveys no input liveness, capacity or permission.
pub fn captured_effect_run_matches_preparation(
  value : CapturedEffectRunDAG,
  run : CapturedDAG,
  graph : CheckedDAG,
) -> Bool {
  physical_equal(value.captured, run) &&
  (
    physical_equal(checked_effect_run_graph(value.checked), graph) ||
    @graph.source_inputs_dag_matches_original(
      graph,
      checked_effect_run_graph(value.checked),
    )
  )
}

///|
pub fn captured_effect_run_owner(
  value : CapturedEffectRunDAG,
) -> @effect_binding.EffectProgramRunCandidate {
  value.checked.run
}

///|
/// Retain the checked source occurrence through capture without implying a
/// live read pin. Physical output availability is checked at each use-site.
pub fn captured_effect_run_source_count(value : CapturedEffectRunDAG) -> Int32 {
  value.checked.computation.sources_count()
}

///|
pub fn captured_effect_run_source_at(
  value : CapturedEffectRunDAG,
  index : Int32,
) -> CheckedEffectSourcePort? {
  value.checked.computation.sources_at(index).bind(source => source)
}

///|
fn open_checked_dag(
  graph : CheckedDAG,
  captures : Array[(Int32, @query.CapturedInputSource)],
  ledger : @resources.Ledger,
  supplied : Array[@execution.CapturedRows],
  completed~ : Array[(Int32, @execution.CompletedOutput, Int32?)] = [],
  supplied_reads~ : Array[(Int32, Int32, @execution.SuppliedRelationRead)] = [],
  retained_source_tasks~ : Array[(Int32, @execution.CompletedOutput)] = [],
  deferred_keyed~ : (Int32, Int32)? = None,
  deferred_source_keyed~ : Bool = false,
  pending_acquisitions~ : Bool = false,
  pending_source_inputs~ : Bool = false,
) -> Result[CapturedDAG, RunIssue] {
  let count = graph.owners_count()
  if count == 0 {
    return Err(UnsupportedGraph)
  }
  let first_task = graph.captured_prefix_value()
  let initial_sources = captures.length() + completed.length()
  let required = graph.capture_count()
  if initial_sources > required ||
    (!pending_acquisitions && initial_sources != required) {
    return Err(ForeignCapture)
  }
  let sources : Array[@query.CapturedInputSource?] = Array::make(count, None)
  for (task, captured) in captures {
    if !captured_source_matches_checked_slot(graph, task, captured) ||
      sources[task] is Some(_) {
      return Err(ForeignCapture)
    }
    sources[task] = Some(captured)
  }
  let outputs : Array[CommittedTaskOutput?] = Array::make(count, None)
  let imported_input_statistics : Array[CapturedExecutionRootStatistics?] = if completed.is_empty() {
    []
  } else {
    Array::make(first_task, None)
  }
  for (task, output, measured_bytes) in completed {
    if task < 0 ||
      task >= graph.captured_prefix_value() ||
      sources[task] is Some(_) ||
      outputs[task] is Some(_) ||
      !@execution.completed_output_available(output) {
      return Err(ForeignCapture)
    }
    guard graph.targets_at(task).unwrap() is Some(target) &&
      @execution.completed_output_matches_port(
        output,
        graph.owners_at(task).unwrap(),
        target,
      ) else {
      return Err(ForeignCapture)
    }
    if measured_bytes is Some(bytes) {
      if bytes < 0 {
        return Err(ForeignCapture)
      }
      imported_input_statistics[task] = Some({
        rows: @execution.completed_row_count(output),
        canonical_wire_bytes: bytes,
      })
    }
    outputs[task] = Some(Materialized(output))
  }
  let input_counts = Array::makei(count, task => {
    graph.input_counts_at(task).unwrap()
  })
  let join_limits : Array[Array[(Int32, Int64)]] = Array::makei(count, _ => [])
  let interval_search_limits : Array[Array[(Int32, Int64)]] = Array::makei(
    count,
    _ => [],
  )
  let asof_search_limits : Array[Array[(Int32, Int64)]] = Array::makei(count, _ => {
    []
  })
  let aggregate_limits : Array[Array[@connector.AggregateOutputCeiling]] = Array::makei(
    count,
    _ => [],
  )
  let analytic_envelopes : Array[Array[@connector.AnalyticEnvelope]] = Array::makei(
    count,
    _ => [],
  )
  let retained_tasks : Array[Int32] = []
  for (task, output) in retained_source_tasks {
    guard task >= first_task &&
      task < count &&
      !graph.is_capture_task(task) &&
      outputs[task] is None &&
      graph.targets_at(task).unwrap() is Some(target) &&
      @execution.completed_output_matches_port(
        output,
        graph.owners_at(task).unwrap(),
        target,
      ) &&
      @execution.completed_output_available(output) else {
      return Err(ForeignCapture)
    }
    outputs[task] = Some(Materialized(output))
    retained_tasks.push(task)
  }
  if !graph_ordered_inputs_complete(graph) &&
    !(deferred_source_keyed &&
    @graph.graph_keyed_source_plan_input(graph) is Some(_)) &&
    !deferred_keyed
    .map(original => {
      graph_keyed_model_plan_inputs_complete(graph, original.0, original.1)
    })
    .unwrap_or(false) {
    return Err(UnsupportedGraph)
  }
  if !pending_source_inputs &&
    supplied.length() + supplied_reads.length() != graph.supplied_slots_count() {
    return Err(UnsupportedGraph)
  }
  let supplied_inputs : Array[Array[@execution.CapturedRows?]] = Array::makei(
    count,
    task => Array::make(input_counts[task], None),
  )
  for rows in supplied {
    let mut matched = false
    for input in graph.supplied_slots_iter() {
      guard graph.owners_at(input.consumer) is Some(owner) else {
        return Err(UnsupportedGraph)
      }
      if physical_equal(@execution.captured_owner(rows), owner) &&
        @execution.captured_origin(rows) is @execution.SuppliedInput(index) &&
        index == input.source_input {
        if matched || supplied_inputs[input.consumer][input.input] is Some(_) {
          return Err(ForeignCapture)
        }
        supplied_inputs[input.consumer][input.input] = Some(rows)
        matched = true
      }
    }
    if !matched {
      return Err(ForeignCapture)
    }
  }
  let read_inputs : Array[Array[@execution.SuppliedRelationRead?]] = Array::makei(
    count,
    task => Array::make(input_counts[task], None),
  )
  for (task, port, read) in supplied_reads {
    if task < first_task ||
      task >= count ||
      port < 0 ||
      port >= input_counts[task] ||
      supplied_inputs[task][port] is Some(_) ||
      read_inputs[task][port] is Some(_) {
      return Err(ForeignCapture)
    }
    guard checked_supplied_slot(graph, task, port) is Some(slot) &&
      supplied_read_matches_checked_slot(graph, slot, read) else {
      return Err(ForeignCapture)
    }
    read_inputs[task][port] = Some(read)
  }
  for index in first_task..<count {
    if graph.is_capture_task(index) {
      continue
    }
    let prepared = @lower.bound_preparation(graph.owners_at(index).unwrap())
    let pipeline = @lower.pipeline(prepared)
    if @pipeline.step_count(pipeline) == 0 {
      // An input-only Relation task uses the existing bounded copy provider.
      // Keep its exact checked port; other empty-task Carrier shapes are not
      // admitted by this execution profile.
      let target = @pipeline.Input(0)
      guard @pipeline.input_count(pipeline) == 1 &&
        graph.targets_at(index).unwrap() == Some(target) &&
        @lower.preparation_output_target(prepared) == Some(target) &&
        @lower.preparation_schema_at(prepared, target) is Some(_) else {
        return Err(UnsupportedGraph)
      }
    }
    // Accept owned tasks, not operation-name templates. Implementations reject
    // unsupported execution obligations before offering work.
    for requirement in graph.operations_iter_at(index).unwrap() {
      if requirement.disposition is ExecutionCheck(JoinOutputLimit(check)) &&
        check.limit is Some(limit) {
        join_limits[index].push(
          (check.site.step, @step_bounds.join_limit_effective_maximum(limit)),
        )
      }
      if requirement.disposition is ExecutionCheck(IntervalSearch(check)) {
        let step = check.site.step
        let upper = @step_bounds.interval_search_upper(check.product)
        let mut duplicate = false
        for (previous_step, previous_upper) in interval_search_limits[index] {
          if previous_step == step {
            if previous_upper != upper {
              return Err(UnsupportedGraph)
            }
            duplicate = true
          }
        }
        if !duplicate {
          interval_search_limits[index].push((step, upper))
        }
      }
      if requirement.disposition is ExecutionCheck(AsOfSearch(check)) {
        let step = check.site.step
        let upper = @step_bounds.asof_search_upper(check.product)
        let mut duplicate = false
        for (previous_step, previous_upper) in asof_search_limits[index] {
          if previous_step == step {
            if previous_upper != upper {
              return Err(UnsupportedGraph)
            }
            duplicate = true
          }
        }
        if !duplicate {
          asof_search_limits[index].push((step, upper))
        }
      }
      if requirement.disposition is ExecutionCheck(GroupExecution(check)) {
        let ceiling = match check.rule {
          EnforceArrayItems(limit) =>
            @connector.aggregate_output_ceiling(
              check.site.step,
              @context.group_array_limit_name(limit),
              @connector.array_items_output_unit(),
              @context.group_array_limit_maximum(limit),
            )
          EnforceStringBytes(limit) =>
            @connector.aggregate_output_ceiling(
              check.site.step,
              @context.group_string_limit_name(limit),
              @connector.string_bytes_output_unit(),
              @context.group_string_limit_maximum(limit),
            )
          _ => continue
        }
        guard ceiling is Ok(ceiling) else { return Err(UnsupportedGraph) }
        for previous in aggregate_limits[index] {
          if @connector.aggregate_output_ceiling_step(previous) ==
            @connector.aggregate_output_ceiling_step(ceiling) &&
            @connector.aggregate_output_ceiling_name(previous) ==
            @connector.aggregate_output_ceiling_name(ceiling) &&
            @connector.aggregate_output_ceiling_unit(previous) ==
            @connector.aggregate_output_ceiling_unit(ceiling) {
            return Err(UnsupportedGraph)
          }
        }
        aggregate_limits[index].push(ceiling)
      }
      if requirement.disposition is ExecutionCheck(NestItems(limit)) {
        let ceiling = @connector.aggregate_output_ceiling(
          requirement.site.step,
          @context.nest_item_limit_output_name(limit),
          @connector.array_items_output_unit(),
          @context.nest_item_limit_maximum(limit),
        )
        guard ceiling is Ok(ceiling) else { return Err(UnsupportedGraph) }
        for previous in aggregate_limits[index] {
          if @connector.aggregate_output_ceiling_step(previous) ==
            @connector.aggregate_output_ceiling_step(ceiling) &&
            @connector.aggregate_output_ceiling_name(previous) ==
            @connector.aggregate_output_ceiling_name(ceiling) &&
            @connector.aggregate_output_ceiling_unit(previous) ==
            @connector.aggregate_output_ceiling_unit(ceiling) {
            return Err(UnsupportedGraph)
          }
        }
        aggregate_limits[index].push(ceiling)
      }
      if requirement.disposition is ExecutionCheck(NestValues(check)) {
        let step = @context.nest_values_step(check)
        let name = @context.nest_values_output_name(check)
        let maximum = @context.nest_values_byte_ceiling(check)
        for
          unit in [
            @connector.nest_grouped_bytes_output_unit(),
            @connector.nest_attached_bytes_output_unit(),
          ] {
          let ceiling = @connector.aggregate_output_ceiling(
            step, name, unit, maximum,
          )
          guard ceiling is Ok(ceiling) else { return Err(UnsupportedGraph) }
          for previous in aggregate_limits[index] {
            if @connector.aggregate_output_ceiling_step(previous) == step &&
              @connector.aggregate_output_ceiling_name(previous) == name &&
              @connector.aggregate_output_ceiling_unit(previous) == unit {
              return Err(UnsupportedGraph)
            }
          }
          aggregate_limits[index].push(ceiling)
        }
      }
      if requirement.disposition is ExecutionCheck(AnalyticExecution(check)) {
        let ceiling = match check.rule {
          EnforceArrayItems(_, limit) =>
            @connector.aggregate_output_ceiling(
              check.site.step,
              @context.group_array_limit_name(limit),
              @connector.array_items_output_unit(),
              @context.group_array_limit_maximum(limit),
            )
          EnforceStringBytes(_, limit) =>
            @connector.aggregate_output_ceiling(
              check.site.step,
              @context.group_string_limit_name(limit),
              @connector.string_bytes_output_unit(),
              @context.group_string_limit_maximum(limit),
            )
          _ => continue
        }
        guard ceiling is Ok(ceiling) else { return Err(UnsupportedGraph) }
        for previous in aggregate_limits[index] {
          if @connector.aggregate_output_ceiling_step(previous) ==
            @connector.aggregate_output_ceiling_step(ceiling) &&
            @connector.aggregate_output_ceiling_name(previous) ==
            @connector.aggregate_output_ceiling_name(ceiling) &&
            @connector.aggregate_output_ceiling_unit(previous) ==
            @connector.aggregate_output_ceiling_unit(ceiling) {
            return Err(UnsupportedGraph)
          }
        }
        aggregate_limits[index].push(ceiling)
      }
      if requirement.disposition is ExecutionCheck(AnalyticEnvelope(check)) {
        let envelope = @connector.analytic_envelope(
          @context.analytic_envelope_step(check),
          @context.analytic_envelope_input_wire_bytes(check),
          @context.analytic_envelope_output_wire_bytes(check),
          @context.analytic_envelope_partition_wire_bytes(check),
          @context.analytic_envelope_frame_memberships(check),
          @context.analytic_envelope_output_rows(check),
        )
        guard envelope is Ok(envelope) else { return Err(UnsupportedGraph) }
        let mut duplicate = false
        for previous in analytic_envelopes[index] {
          if @connector.analytic_envelope_step(previous) ==
            @connector.analytic_envelope_step(envelope) {
            if @connector.analytic_envelope_input_wire_bytes(previous) !=
              @connector.analytic_envelope_input_wire_bytes(envelope) ||
              @connector.analytic_envelope_output_wire_bytes(previous) !=
              @connector.analytic_envelope_output_wire_bytes(envelope) ||
              @connector.analytic_envelope_partition_wire_bytes(previous) !=
              @connector.analytic_envelope_partition_wire_bytes(envelope) ||
              @connector.analytic_envelope_frame_memberships(previous) !=
              @connector.analytic_envelope_frame_memberships(envelope) ||
              @connector.analytic_envelope_output_rows(previous) !=
              @connector.analytic_envelope_output_rows(envelope) {
              return Err(UnsupportedGraph)
            }
            duplicate = true
          }
        }
        if !duplicate {
          analytic_envelopes[index].push(envelope)
        }
      }
    }
  }
  // Every physical producer exposes exactly its selected target. An ordinary
  // task still selects the final step; a segmented Carrier task retains its
  // original intermediate coordinate instead of relabeling it as final.
  for edge in graph.data_iter() {
    if !graph.is_capture_task(edge.producer) &&
      graph.targets_at(edge.producer).bind(value => value) != Some(edge.target) {
      return Err(UnsupportedGraph)
    }
  }
  let completion = if captured_task_completion_history_count(graph) > 0 {
    Some(pending_captured_task_completion)
  } else {
    None
  }
  let lifetimes = Array::makei(count, _ => TaskLifetime::{
    live: true,
    pins: 0,
    completion,
    result_reads: None,
  })
  // These exact completions passed the existing retained-input admission.
  // An initial producer has no executed predecessor edge in this Run.
  for task, output in outputs {
    if completion is Some(_) && output is Some(Materialized(original)) {
      lifetimes[task].completion = Some({
        committed_inputs: None,
        original: Some(
          @execution.completed_output_original_occurrence(original),
        ),
      })
    }
  }
  let resources : Array[TaskRetention?] = Array::make(count, None)
  for task in 0..<count {
    if graph.is_capture_task(task) &&
      (sources[task] is Some(_) || outputs[task] is Some(_)) {
      resources[task] = Some(empty_captured_source_retention())
    }
  }
  let run : CapturedDAG = {
    graph,
    offer_owner: { graph, },
    original_sources: sources.copy(),
    imported_input_statistics,
    sources: Array::makei(count, task => {
      sources[task].map(captured => {
        restrict_capture_to_task(captured, lifetimes[task])
      })
    }),
    ledger,
    outputs,
    done: Array::makei(count, task => {
      (graph.is_capture_task(task) && resources[task] is Some(_)) ||
      retained_tasks.contains(task)
    }),
    lifetimes,
    effect_input_current: None,
    effect_pin_admission: None,
    effect_dependency_outputs: Array::make(count, false),
    resources,
    join_limits,
    interval_search_limits,
    asof_search_limits,
    aggregate_limits,
    analytic_envelopes,
    inputs: Array::makei(count, task => {
      Array::make(
        if graph.is_capture_task(task) {
          0
        } else {
          graph.input_counts_at(task).unwrap()
        },
        None,
      )
    }),
    supplied: supplied_inputs,
    supplied_reads: read_inputs,
    stopped: false,
    failure: None,
    running: None,
    executions: Array::make(count, None),
    resident_environments: [],
    generation: 0,
    search: None,
    revisions: 0,
    searched_generation: None,
    searched_resources: None,
    strategy: None,
    search_report: [],
    search_report_complete: false,
    revision_history: [],
    retained_task_projection: None,
    managed_publication_identity: false,
    managed_consumer_identity: false,
    managed_host_identity: false,
    managed_identity_policy_sealed: false,
    managed_selections: Array::make(count, None),
    managed_strategy_revisions: Array::make(count, None),
    ordered_source_attempt: None,
    source_order_residual: None,
    record_managed_strategy: None,
    activation_required: false,
    activation: Unarmed,
  }
  for task in retained_tasks {
    resources[task] = Some({
      holding: None,
      release_confirmed: fn() { true },
      cleanup_observation: CleanupReady,
      parents: task_parents(run, task),
    })
  }
  for (task, port, read) in supplied_reads {
    retain_captured_original_supplied_read(run, task, port, read)
  }
  Ok(run)
}

///|
fn captured_source_matches_checked_slot(
  graph : CheckedDAG,
  task : Int32,
  source : @query.CapturedInputSource,
) -> Bool {
  task >= 0 &&
  graph.is_capture_task(task) &&
  @query.captured_source_matches(
    source,
    @checked.source_identity(graph.program_value()),
    graph.owners_at(task).unwrap(),
  )
}

///|
fn restrict_capture_to_task(
  source : @query.CapturedInputSource,
  lifetime : TaskLifetime,
) -> @query.CapturedInputSource {
  @query.restrict_captured_source(source, fn() {
    lifetime.live || lifetime.pins > 0
  })
}

///|
fn empty_captured_source_retention() -> TaskRetention {
  {
    holding: None,
    release_confirmed: () => true,
    cleanup_observation: CleanupReady,
    parents: [],
  }
}

///|
/// Settle the selected acquisition slot with its exact checked capture and
/// existing allocation. The physical operation keeps custody on refusal.
pub fn complete_captured_acquisition(
  run : CapturedDAG,
  task : Int32,
  source : @query.CapturedInputSource,
  holding : @resources.Holding,
  release_confirmed~ : () -> Bool,
) -> Result[Unit, RunIssue] {
  complete_selected_captured_acquisition(
    run,
    task,
    source,
    Some((holding, release_confirmed)),
  )
}

///|
/// Complete a capture whose live input and reservation belong to the enclosing
/// operation. The operation keeps them until all readers of this DAG return.
pub fn complete_borrowed_captured_acquisition(
  run : CapturedDAG,
  task : Int32,
  source : @query.CapturedInputSource,
) -> Result[Unit, RunIssue] {
  complete_selected_captured_acquisition(run, task, source, None)
}

///|
fn complete_selected_captured_acquisition(
  run : CapturedDAG,
  task : Int32,
  source : @query.CapturedInputSource,
  allocation : (@resources.Holding, () -> Bool)?,
) -> Result[Unit, RunIssue] {
  if run.stopped {
    return Err(Stopped)
  }
  if next_captured_task(run) != Some(task) {
    return Err(NotReady)
  }
  if !captured_source_matches_checked_slot(run.graph, task, source) {
    return Err(ForeignCapture)
  }
  // Source liveness can call back into the Host. Check the original slot again
  // before transferring its allocation or recording successful completion.
  if run.stopped {
    return Err(Stopped)
  }
  if next_captured_task(run) != Some(task) || run.resources[task] is Some(_) {
    return Err(NotReady)
  }
  run.resources[task] = Some(empty_captured_source_retention())
  if allocation is Some((holding, release_confirmed)) {
    if retain_captured_task_allocation(run, task, holding, release_confirmed~)
      is Err(issue) {
      run.resources[task] = None
      return Err(Physical(issue))
    }
  }
  run.original_sources[task] = Some(source)
  run.sources[task] = Some(
    restrict_capture_to_task(source, run.lifetimes[task]),
  )
  run.done[task] = true
  run.generation += 1
  Ok(())
}

///|
/// Commit the common Host's managed-candidate decision for the next task.
/// Candidate support/preparation stays side-effect free; only this boundary
/// fixes which registered realization may enter the existing task lifecycle.
pub fn select_captured_managed_registration(
  run : CapturedDAG,
  task : Int32,
  registration : @connector.CapabilityRegistration,
) -> Result[Unit, RunIssue] {
  if run.stopped ||
    next_captured_task(run) != Some(task) ||
    run.running is Some(_) ||
    !@connector.capability_registration_available(registration) {
    return Err(NotReady)
  }
  match run.managed_selections.get(task) {
    None => Err(ForeignCandidate)
    Some(Some(selected)) =>
      if physical_equal(selected, registration) {
        Ok(())
      } else {
        Err(ForeignCandidate)
      }
    Some(None) => {
      run.managed_selections[task] = Some(registration)
      Ok(())
    }
  }
}

///|
/// Whether checked root Results require acquisition publication identity.
/// Managed Compute publication does not own that capability.
pub fn graph_requires_acquisition_result_publication(
  graph : CheckedDAG,
) -> Bool {
  graph.results_iter().any(result => graph.is_capture_task(result.task))
}

///|
/// Install the Host-owned logical-identity policy before any managed request is
/// prepared. Program text and connector code cannot weaken this policy later.
pub fn configure_captured_managed_identity_policy(
  run : CapturedDAG,
  publish_checked_results : Bool,
  publication : Bool,
  consumer : Bool,
  host_policy : Bool,
) -> Bool {
  let mut started = false
  // open_checked_dag admits original retained completions at generation zero.
  // They did not execute on this DAG. Every actual committed task output
  // advances this same generation; its completed slots still forbid policy
  // installation even after the execution handle has retired.
  if run.generation != 0 {
    for index in captured_compute_first_task(run)..<run.done.length() {
      if run.done[index] {
        started = true
      }
    }
  }
  if run.managed_identity_policy_sealed || run.running is Some(_) || started {
    return false
  }
  // This policy is for the Effect-free Result publication path. An Effectful
  // Run must close its Preview, apply and final Receipt separately.
  if publish_checked_results && graph_program_has_effects(run.graph) {
    return false
  }
  // Acquisition publication needs its own observation/receipt identity
  // capability. This managed Compute increment must reject that requirement
  // before comparing or starting any Compute candidate.
  let publication_required = publish_checked_results || publication
  if publication_required &&
    graph_requires_acquisition_result_publication(run.graph) {
    return false
  }
  run.managed_publication_identity = publication_required
  run.managed_consumer_identity = consumer
  run.managed_host_identity = host_policy
  run.managed_identity_policy_sealed = true
  true
}

///|
/// Derive the next task's obligations from checked graph destinations, known
/// consumers and the installed Host policy. Connectors receive this opaque
/// value and may reject it, but cannot replace it with process-local defaults.
pub fn captured_next_managed_obligations(
  run : CapturedDAG,
  max_entries : Int32,
) -> Result[@execution.ManagedObligations, @execution.ManagedObligationIssue] {
  guard next_captured_task(run) is Some(task) else {
    return Err(@execution.InvalidLimits)
  }
  run.managed_identity_policy_sealed = true
  let (graph, original_task) = match run.retained_task_projection {
    Some(projection) => (projection.original, projection.consumer)
    None => (run.graph, task)
  }
  checked_task_managed_obligations(
    graph,
    original_task,
    max_entries,
    run.managed_publication_identity,
    run.managed_consumer_identity,
    run.managed_host_identity,
  )
}

///|
/// Reconstitute the installed process policy from the original full graph.
/// A retained-input receiver's runnable view omits downstream consumers.
pub fn checked_process_task_managed_obligations(
  graph : CheckedDAG,
  task : Int32,
  max_entries : Int32,
) -> Result[@execution.ManagedObligations, @execution.ManagedObligationIssue] {
  checked_task_managed_obligations(
    graph, task, max_entries, false, false, false,
  )
}

///|
fn checked_task_managed_obligations(
  graph : CheckedDAG,
  task : Int32,
  max_entries : Int32,
  managed_publication_identity : Bool,
  managed_consumer_identity : Bool,
  managed_host_identity : Bool,
) -> Result[@execution.ManagedObligations, @execution.ManagedObligationIssue] {
  guard graph.owners_at(task) is Some(owner) else {
    return Err(@execution.InvalidLimits)
  }
  let mut has_consumer = false
  for edge in graph.data_iter() {
    if edge.producer == task {
      has_consumer = true
      break
    }
  }
  // Check the exact retained identity inventory before allocating its arrays.
  if max_entries < 0 {
    return Err(@execution.InvalidLimits)
  }
  let mut result_count = 0
  for result in graph.results_iter() {
    if result.task == task {
      result_count += 1
    }
  }
  let task_identity = has_consumer || result_count == 0 || managed_host_identity
  let required = result_count.to_int64() *
    (if managed_publication_identity { 1L } else { 0L }) +
    (if task_identity { 1L } else { 0L })
  if required > max_entries.to_int64() {
    return Err(@execution.InvalidLimits)
  }
  let result_occurrences = graph
    .results_iter()
    .filter_map(result => {
      if result.task == task {
        Some(result.occurrence)
      } else {
        None
      }
    })
    .to_array()
  // A requested publication is resolved only through checked root Results,
  // even when the same producer also has graph consumers. Merely having no
  // consumer is never publication evidence.
  let publication_required = managed_publication_identity &&
    !result_occurrences.is_empty()
  let consumer_required = managed_consumer_identity && has_consumer
  let identities : Array[@execution.ManagedIdentityRequirement] = []
  if has_consumer || result_occurrences.is_empty() || managed_host_identity {
    identities.push({
      domain: @execution.OrderedRows,
      subject: @execution.TaskOutput,
      occurrence: None,
      need: if consumer_required {
        @execution.EstablishedBy(@execution.BeforeCidOperation)
      } else if managed_host_identity {
        @execution.EstablishedBy(@execution.BeforeDiscard)
      } else {
        @execution.UnestablishedRetained
      },
    })
  }
  if publication_required {
    for occurrence in result_occurrences {
      identities.push({
        domain: @execution.LogicalRelation,
        subject: @execution.NamedResult,
        occurrence: Some(occurrence),
        need: @execution.EstablishedBy(@execution.BeforePublication),
      })
    }
  }
  @execution.prepare_managed_obligations(
    owner,
    identities,
    if publication_required || managed_host_identity {
      @execution.LogicalContentAddressed
    } else {
      @execution.ManagedUse
    },
    if consumer_required || managed_host_identity {
      @execution.LogicalContentIdentity
    } else {
      @execution.MaterialBinding
    },
    max_entries,
  )
}

///|
pub fn captured_root_statistics(
  run : CapturedDAG,
) -> @query.CapturedSourceStatistics? {
  run.sources
  .get(0)
  .bind(source => source)
  .bind(source => @query.captured_source_statistics(source))
}

///|
/// Statistics of the independently admitted execution root. An imported
/// completed output is not a Source capture or acquisition observation.
pub struct CapturedExecutionRootStatistics {
  rows : Int32
  canonical_wire_bytes : Int32
}

///|
pub fn captured_execution_root_statistics(
  run : CapturedDAG,
) -> CapturedExecutionRootStatistics? {
  captured_execution_input_statistics(run, 0)
}

///|
/// Measured statistics for one admitted input task. A deferred or retired
/// input has no observed quantity. Imported roots retain their own evidence.
pub fn captured_execution_input_statistics(
  run : CapturedDAG,
  task : Int32,
) -> CapturedExecutionRootStatistics? {
  if run.stopped || task < 0 || !run.graph.is_capture_task(task) {
    return None
  }
  if run.imported_input_statistics.get(task).bind(value => value)
    is Some(statistics) {
    guard materialized_task_output(run, task) is Some(output) &&
      @execution.completed_output_available(output) else {
      return None
    }
    return Some(statistics)
  }
  run.sources[task]
  .bind(@query.captured_source_statistics)
  .map(statistics => {
    rows: statistics.rows,
    canonical_wire_bytes: statistics.canonical_wire_bytes,
  })
}

///|
pub fn captured_dag_graph(run : CapturedDAG) -> CheckedDAG {
  run.graph
}

///|
/// Exact final port of an admitted Compute task, including before execution.
/// Captured acquisition is accessed through its source, not this port accessor.
pub fn captured_task_target(
  run : CapturedDAG,
  task : Int32,
) -> @pipeline.Target? {
  if task < 0 || task >= run.graph.owners_count() {
    return None
  }
  run.graph.targets_at(task).unwrap()
}

///|
pub fn captured_dag_strategy(run : CapturedDAG) -> StrategyRevision? {
  run.strategy
}

///|
fn task_done(run : CapturedDAG, index : Int32) -> Bool {
  run.done[index]
}

///|
/// Index of the first task requiring Compute. Acquisition slots are selected
/// from the same DAG but never submitted to the Compute implementation.
pub fn captured_compute_first_task(run : CapturedDAG) -> Int32 {
  run.graph.captured_prefix_value()
}

///|
/// Checked task completion survives release of its retained output port.
pub fn captured_task_completed(run : CapturedDAG, task : Int32) -> Bool {
  task >= 0 && task < run.done.length() && task_done(run, task)
}

///|
pub fn captured_task_completed_by_ordered_source(
  run : CapturedDAG,
  task : Int32,
) -> Bool {
  run.ordered_source_attempt is Some((selected, _)) &&
  selected == task &&
  captured_task_completed(run, task)
}

///|
pub fn next_captured_task(run : CapturedDAG) -> Int32? {
  if !captured_task_control_allows_activation(run) {
    return None
  }
  next_captured_task_ungated(run)
}

///|
// Observation of the original readiness remains possible while the control
// gate is paused. Only execution/preparation entrances use the gated selector.
fn next_captured_task_ungated(run : CapturedDAG) -> Int32? {
  if run.stopped || run.running is Some(_) || resident_provision_pending(run) {
    return None
  }
  next_dependency_ready_task(run.graph, task => task_done(run, task))
}

///|
/// The installed producer lends its managed completion and the same physical
/// Relation. The DAG still owns the checked edge and the consumer lifetime.
pub type CapturedManagedRelationRead = (Int32) -> (
  @execution.ManagedCompletedOutput[Int32],
  @execution.CompletedOutput,
)?

///|
/// Bind only a completed, exact predecessor output. The source's live condition
/// remains attached to pending reads; successful downstream output is independent.
pub fn captured_task_input(
  run : CapturedDAG,
  task : Int32,
  max_entries : Int32,
  max_name_bytes : Int32,
  input_index~ : Int32 = 0,
  data_index~ : Int32 = -1,
  borrow_managed~ : CapturedManagedRelationRead? = None,
) -> Result[@execution.ProducerRead, RunIssue] {
  if run.stopped {
    return Err(Stopped)
  }
  if next_captured_task(run) != Some(task) {
    return Err(NotReady)
  }
  borrow_completed_task_input(
    run, task, max_entries, max_name_bytes, input_index, data_index, borrow_managed,
  )
}

///|
/// Only the original ready consumer may prepare its lookup keys. This does
/// not grant task activation or advance the scheduler to a later task.
pub fn captured_effect_keyed_inputs_ready(
  host : CapturedEffectRunDAG,
  task : Int32,
  model_step : Int32,
) -> Bool {
  let run = host.captured
  next_captured_task(run) is Some(next) &&
  (
    next == task ||
    graph_keyed_model_plan_inputs_complete(run.graph, task, model_step)
  ) &&
  task >= 0 &&
  task < run.graph.owners_count() &&
  !task_done(run, task) &&
  run.managed_selections[task] is None &&
  dependency_task_ready(run.graph, index => task_done(run, index), task)
}

///|
pub fn captured_effect_keyed_edge_input(
  host : CapturedEffectRunDAG,
  task : Int32,
  max_entries : Int32,
  max_name_bytes : Int32,
  input_index~ : Int32,
  model_step~ : Int32,
  data_index~ : Int32 = -1,
  borrow_managed~ : CapturedManagedRelationRead? = None,
) -> Result[@execution.ProducerRead, RunIssue] {
  guard captured_effect_keyed_inputs_ready(host, task, model_step) else {
    return Err(NotReady)
  }
  borrow_completed_task_input(
    host.captured,
    task,
    max_entries,
    max_name_bytes,
    input_index,
    data_index,
    borrow_managed,
  )
}

///|
fn borrow_completed_task_input(
  run : CapturedDAG,
  task : Int32,
  max_entries : Int32,
  max_name_bytes : Int32,
  input_index : Int32,
  data_index : Int32,
  borrow_managed : CapturedManagedRelationRead?,
) -> Result[@execution.ProducerRead, RunIssue] {
  if input_index < 0 || input_index >= run.inputs[task].length() {
    return Err(NotReady)
  }
  if data_index >= 0 {
    guard run.graph.data_at(data_index) is Some(edge) &&
      edge.consumer == task &&
      edge.input == input_index else {
      return Err(NotReady)
    }
  } else if data_index != -1 {
    return Err(NotReady)
  }
  if run.inputs[task][input_index] is Some(read) {
    if !@execution.producer_read_available(read) {
      let issue = RunIssue::Read(@execution.ProducerUnavailable)
      fail_captured_task(run, task, issue)
      return Err(issue)
    }
    return Ok(read)
  }
  // An installed caller already walking this exact immutable graph can
  // supply its original edge position. The position grants no binding:
  // retain exact receiving task/port checks and all original read guards.
  let selected = if data_index >= 0 {
    run.graph.data_at(data_index)
  } else {
    let mut selected : DataEdge? = None
    for edge in run.graph.data_iter() {
      if edge.consumer == task && edge.input == input_index {
        selected = Some(edge)
        break
      }
    }
    selected
  }
  guard selected is Some(edge) else { return Err(NotReady) }
  let receiver = run.graph.owners_at(task).unwrap()
  let receiver_input = edge.source_input.unwrap_or(edge.input)
  let bound = if run.graph.is_capture_task(edge.producer) &&
    run.sources[edge.producer] is Some(source) {
    let binding = match (edge.operation_input, edge.source_input) {
      (Some((step, operation_input)), None) =>
        @query.bind_captured_source_operation(
          source, receiver, step, operation_input,
        )
      _ => @query.bind_captured_source(source, receiver, receiver_input)
    }
    match binding {
      Ok(bound) => bound
      Err(issue) => {
        fail_captured_task(run, task, Capture(issue))
        return Err(Capture(issue))
      }
    }
  } else {
    let ordinary = captured_task_output(run, edge.producer, edge.target)
    let checked_output = match ordinary {
      Some(output) => Ok(output)
      None =>
        match borrow_managed.bind(borrow => borrow(edge.producer)) {
          None => Err(RunIssue::MissingOutput)
          Some((managed, original)) =>
            borrow_captured_managed_relation_for_input(
              run,
              edge.producer,
              edge.target,
              managed,
              original,
            )
        }
    }
    let output = match checked_output {
      Ok(value) => value
      Err(issue) => {
        fail_captured_task(run, task, issue)
        return Err(issue)
      }
    }
    let binding = match (edge.operation_input, edge.source_input) {
      (Some((step, operation_input)), None) =>
        @execution.bind_completed_operation_input(
          receiver,
          step,
          operation_input,
          run.graph.owners_at(edge.producer).unwrap(),
          output,
        )
      _ =>
        @execution.bind_completed_input(
          receiver,
          receiver_input,
          run.graph.owners_at(edge.producer).unwrap(),
          output,
        )
    }
    match binding {
      Ok(bound) => bound
      Err(issue) => {
        fail_captured_task(run, task, Binding(issue))
        return Err(Binding(issue))
      }
    }
  }
  match
    @execution.prepare_producer_read(
      receiver, bound, max_entries, max_name_bytes,
    ) {
    Ok(read) => {
      run.inputs[task][input_index] = Some(read)
      Ok(read)
    }
    Err(issue) => {
      fail_captured_task(run, task, Read(issue))
      Err(Read(issue))
    }
  }
}

///|
/// Bind one Host-supplied Local input without manufacturing a producer task.
/// The read remains live only while its receiving task is pending in this Run.
pub fn captured_supplied_task_input(
  run : CapturedDAG,
  task : Int32,
  input_index~ : Int32 = 0,
) -> Result[@execution.SuppliedRelationRead, RunIssue] {
  if run.stopped {
    return Err(Stopped)
  }
  if next_captured_task(run) != Some(task) ||
    input_index < 0 ||
    input_index >= run.supplied[task].length() {
    return Err(NotReady)
  }
  if run.supplied_reads[task][input_index] is Some(read) {
    if !@execution.supplied_relation_read_available(read) {
      let issue = RunIssue::Read(@execution.ProducerUnavailable)
      fail_captured_task(run, task, issue)
      return Err(issue)
    }
    return Ok(read)
  }
  guard run.supplied[task][input_index] is Some(rows) else {
    return Err(NotReady)
  }
  let lifetime = run.lifetimes[task]
  let mut source_input = None
  for input in run.graph.supplied_slots_iter() {
    if input.consumer == task && input.input == input_index {
      source_input = Some(input.source_input)
      break
    }
  }
  guard source_input is Some(source_input) else {
    let failure = RunIssue::ForeignCandidate
    fail_captured_task(run, task, failure)
    return Err(failure)
  }
  match
    @execution.prepare_supplied_relation_read(
      run.graph.owners_at(task).unwrap(),
      source_input,
      rows,
      fn() { lifetime.live && !run.done[task] && !run.stopped },
    ) {
    Ok(read) => {
      run.supplied_reads[task][input_index] = Some(read)
      Ok(read)
    }
    Err(issue) => {
      let failure = RunIssue::Read(issue)
      fail_captured_task(run, task, failure)
      Err(failure)
    }
  }
}

///|
/// Prepare one typed managed input at the exact ready graph edge. The caller
/// must supply the concrete Host-owned output that matches the graph's opaque
/// completed occurrence. This creates a use-site binding only; dispatch still
/// requires Store pin, current authority and resource admission.
/// The admitted edge bounds schema traversal when the driver has no read limits.
pub fn[T] captured_managed_task_input(
  run : CapturedDAG,
  task : Int32,
  output : @execution.ManagedCompletedOutput[T],
  limits~ : @execution.ProducerReadDemand? = None,
  input_index~ : Int32 = 0,
) -> Result[@execution.ManagedProducerRead[T], RunIssue] {
  if run.stopped {
    return Err(Stopped)
  }
  if next_captured_task(run) != Some(task) ||
    input_index < 0 ||
    input_index >= run.inputs[task].length() {
    return Err(NotReady)
  }
  let mut selected : DataEdge? = None
  for edge in run.graph.data_iter() {
    if edge.consumer == task && edge.input == input_index {
      selected = Some(edge)
      break
    }
  }
  guard selected is Some(edge) &&
    !run.graph.is_capture_task(edge.producer) &&
    captured_managed_task_output_matches(
      run,
      edge.producer,
      edge.target,
      output,
    ) else {
    let issue = RunIssue::MissingOutput
    fail_captured_task(run, task, issue)
    return Err(issue)
  }
  let receiver = run.graph.owners_at(task).unwrap()
  let producer = run.graph.owners_at(edge.producer).unwrap()
  let source_input = edge.source_input.unwrap_or(input_index)
  let operation = edge.operation_input.filter(pair => {
    let (step, port) = pair
    @lower.node_at(@lower.bound_preparation(receiver), step).bind(node => {
      @lower.node_input_target(node, port)
    })
    is Some(@pipeline.Step(_))
  })
  let demand = match limits {
    Some(value) => value
    None => {
      guard @execution.managed_producer_read_demand(
          receiver,
          source_input,
          output,
          step_target=operation.map(_ => edge.target),
        )
        is Some(demand) else {
        let issue = RunIssue::Read(@execution.ProducerReadIssue::Limit)
        fail_captured_task(run, task, issue)
        return Err(issue)
      }
      demand
    }
  }
  let max_entries = @execution.producer_read_demand_entries(demand)
  let max_name_bytes = @execution.producer_read_demand_name_bytes(demand)
  let prepared = match operation {
    Some((step, port)) =>
      @execution.prepare_managed_operation_read(
        receiver, step, port, producer, output, max_entries,
      )
    None =>
      @execution.prepare_managed_producer_read(
        receiver, source_input, producer, output, max_entries, max_name_bytes,
      )
  }
  match prepared {
    Ok(read) => Ok(read)
    Err(Binding(issue)) => {
      let failure = RunIssue::Binding(issue)
      fail_captured_task(run, task, failure)
      Err(failure)
    }
    Err(View(issue)) => {
      let failure = RunIssue::Read(issue)
      fail_captured_task(run, task, failure)
      Err(failure)
    }
  }
}

///|
/// Prepare one non-Relation Carrier input at the exact ready graph edge. The
/// typed Carrier runtime remains responsible for payload access; this common
/// layer verifies only the checked edge and the type-erased use-site proof.
pub fn captured_carrier_managed_task_input(
  run : CapturedDAG,
  task : Int32,
  output : @execution.CarrierManagedCompletedOutput,
  carrier_read : @managed_carrier.ProducerReadReference,
  input_index~ : Int32 = 0,
) -> Result[@execution.CarrierManagedProducerRead, RunIssue] {
  if run.stopped {
    return Err(Stopped)
  }
  if next_captured_task(run) != Some(task) ||
    input_index < 0 ||
    input_index >= run.inputs[task].length() {
    return Err(NotReady)
  }
  let mut selected : DataEdge? = None
  for edge in run.graph.data_iter() {
    if edge.consumer == task && edge.input == input_index {
      selected = Some(edge)
      break
    }
  }
  guard selected is Some(edge) &&
    !run.graph.is_capture_task(edge.producer) &&
    captured_carrier_managed_task_output_matches(
      run,
      edge.producer,
      edge.target,
      output,
    ) else {
    let issue = RunIssue::MissingOutput
    fail_captured_task(run, task, issue)
    return Err(issue)
  }
  let prepared = match edge.operation_input {
    Some((consumer_step, operation_input)) =>
      @execution.prepare_carrier_managed_operation_read(
        run.graph.owners_at(task).unwrap(),
        consumer_step,
        operation_input,
        run.graph.owners_at(edge.producer).unwrap(),
        output,
        carrier_read,
      )
    None =>
      @execution.prepare_carrier_managed_producer_read(
        run.graph.owners_at(task).unwrap(),
        edge.source_input.unwrap_or(input_index),
        run.graph.owners_at(edge.producer).unwrap(),
        output,
        carrier_read,
      )
  }
  match prepared {
    Ok(read) => Ok(read)
    Err(_) => {
      let failure = RunIssue::ForeignCandidate
      fail_captured_task(run, task, failure)
      Err(failure)
    }
  }
}

///|
/// Exact producers of the next managed task in receiving input-port order.
/// Missing or incomplete topology returns an empty set. Producer zero denotes
/// the exact Acquisition output; concrete ordinary or managed completions are
/// still checked independently during preparation.
pub fn captured_next_managed_producers(run : CapturedDAG) -> Array[Int32] {
  build_captured_next_managed_producers(
    run,
    (count, initial) => Array::make(count, initial),
    producers => producers.mut_view(),
  )
}

///|
/// The JS bridge needs an actual fixed array backed by the same ordered slots.
pub fn captured_next_managed_producers_fixed(
  run : CapturedDAG,
) -> FixedArray[Int32] {
  build_captured_next_managed_producers(
    run,
    (count, initial) => FixedArray::make(count, initial),
    producers => producers.mut_view(),
  )
}

///|
fn[Output] build_captured_next_managed_producers(
  run : CapturedDAG,
  make : (Int32, Int32) -> Output,
  view : (Output) -> MutArrayView[Int32],
) -> Output {
  guard next_captured_task(run) is Some(task) && !run.inputs[task].is_empty() else {
    return make(0, -2)
  }
  let output = make(run.inputs[task].length(), -2)
  let producers = view(output)
  for edge in run.graph.data_iter() {
    if edge.consumer == task &&
      edge.input >= 0 &&
      edge.input < producers.length() &&
      edge.producer >= 0 {
      producers[edge.input] = edge.producer
    }
  }
  for input in run.graph.supplied_slots_iter() {
    if input.consumer == task &&
      input.input >= 0 &&
      input.input < producers.length() &&
      producers[input.input] == -2 {
      // -1 is the explicit Host-supplied Local input marker. It is not a task.
      producers[input.input] = -1
    }
  }
  for index in 0..<producers.length() {
    if producers[index] < -1 {
      return make(0, -2)
    }
  }
  output
}

///|
/// Original checked operation coordinate for one next-task physical input.
pub fn captured_next_managed_operation_input(
  run : CapturedDAG,
  input_index : Int32,
) -> (Int32, Int32)? {
  guard next_captured_task(run) is Some(task) else { return None }
  captured_managed_operation_input_at(run, task, input_index)
}

///|
fn captured_managed_operation_input_at(
  run : CapturedDAG,
  task : Int32,
  input_index : Int32,
) -> (Int32, Int32)? {
  for edge in run.graph.data_iter() {
    if edge.consumer == task && edge.input == input_index {
      return edge.operation_input
    }
  }
  for slot in run.graph.supplied_slots_iter() {
    if slot.consumer == task && slot.input == input_index {
      return slot.operation_input
    }
  }
  None
}

///|
/// Bind an input to the original operation of the next managed task.
pub fn captured_managed_operation_input_binding(
  run : CapturedDAG,
  index : Int32,
  binding : @execution.ManagedInputBinding,
) -> @execution.ManagedInputBinding? {
  guard next_captured_task(run) is Some(task) else { return None }
  match captured_managed_operation_input_at(run, task, index) {
    Some((step, operation_input)) =>
      run.graph
      .owners_at(task)
      .bind(owner => {
        @execution.managed_input_binding_for_operation(
          binding, owner, step, operation_input,
        )
      })
    None => Some(binding)
  }
}

///|
/// Exact checked input-port count for the next managed task. Unlike the
/// producer list, zero distinguishes a legitimate source-free operation from
/// an incomplete topology for a task that requires inputs.
pub fn captured_next_managed_input_count(run : CapturedDAG) -> Int32? {
  guard next_captured_task(run) is Some(task) else { return None }
  run.graph.input_counts_at(task)
}

///|
/// Compatibility accessor for callers that intentionally support unary tasks.
pub fn captured_next_managed_producer(run : CapturedDAG) -> Int32? {
  let producers = captured_next_managed_producers(run)
  if producers.length() == 1 {
    Some(producers[0])
  } else {
    None
  }
}

///|
/// Completed internal producers whose last checked consumer has finished.
/// Sink results remain live for the caller. A Stage publication is the checked
/// port used by graph edges, not normally an external-retention obligation.
/// Checked Effect dependency Results remain owned until explicit release or
/// Run cleanup; finishing a Compute consumer does not finish that obligation.
/// This is exact graph liveness, not GC or permission to discard a sink.
pub fn captured_releasable_managed_producers(run : CapturedDAG) -> Array[Int32] {
  captured_releasable_managed_producers_into(run, () => [], (released, producer) => {
    released.push(producer)
  })
}

///|
/// Append the same ordered release selection directly to the caller's collector.
pub fn[T] captured_releasable_managed_producers_into(
  run : CapturedDAG,
  make : () -> T,
  append : (T, Int32) -> Unit,
) -> T {
  let released = make()
  for producer in 1..<run.done.length() {
    if captured_managed_producer_releasable(run, producer) {
      append(released, producer)
    }
  }
  released
}

///|
/// The original Local consumer has finished copying these exact Relation
/// inputs and committed its own independent output. Preserve a parent's
/// retention if any of this consumer's inputs still use its original backing.
pub fn[T, R] acknowledge_captured_local_relation_copies(
  run : CapturedDAG,
  consumer : Int32,
  copies : FixedArray[R],
  read : (R) -> (Int32, @execution.ManagedProducerRead[T]),
) -> Unit {
  guard consumer >= 0 &&
    consumer < run.done.length() &&
    task_done(run, consumer) &&
    managed_task_output_reference(run, consumer) is Some(_) &&
    run.resources[consumer] is Some(resource) else {
    return
  }
  for index = resource.parents.length() - 1; index >= 0; index = index - 1 {
    let parent = resource.parents[index]
    guard managed_task_output_reference(run, parent) is Some(original) else {
      continue
    }
    let mut copied = true
    for edge in run.graph.data_iter() {
      if edge.consumer == consumer &&
        edge.producer == parent &&
        !copies.any(copy => {
          let (graph_input, input) = read(copy)
          graph_input == edge.input &&
          @execution.managed_producer_read_matches_reference(input, original)
        }) {
        copied = false
        break
      }
    }
    if copied {
      resource.parents.remove(index) |> ignore
    }
  }
}

///|
/// The Local owner calls this for a predecessor of a freshly acknowledged
/// consumer. A captured input, a published result, or a still-borrowed backing
/// remains with its original owner.
pub fn[T] close_consumed_captured_local_producer(
  run : CapturedDAG,
  producer : Int32,
  output : @execution.ManagedCompletedOutput[T],
) -> Bool {
  guard producer >= 0 &&
    !run.graph.is_capture_task(producer) &&
    producer < run.done.length() &&
    captured_managed_producer_releasable(run, producer) &&
    managed_task_output_reference(run, producer) is Some(reference) &&
    @execution.managed_completed_reference_matches(reference, output) &&
    !captured_task_has_retention_borrowers(run, producer) else {
    return false
  }
  @execution.close_consumed_managed_output(output)
  true
}

///|
/// A carrier owned by the Local task can close after the last checked
/// consumer finishes and returns its borrow.
pub fn captured_local_carrier_release_ready(
  run : CapturedDAG,
  producer : Int32,
) -> Bool {
  producer >= 0 &&
  !run.graph.is_capture_task(producer) &&
  producer < run.done.length() &&
  carrier_managed_task_output_reference(run, producer) is Some(_) &&
  captured_managed_producer_releasable(run, producer) &&
  !captured_task_has_retention_borrowers(run, producer)
}

///|
fn captured_managed_producer_releasable(
  run : CapturedDAG,
  producer : Int32,
) -> Bool {
  if !run.done[producer] ||
    !run.lifetimes[producer].live ||
    run.effect_dependency_outputs[producer] ||
    run.graph.results_iter().any(result => result.task == producer) ||
    (
      managed_task_output_reference(run, producer) is None &&
      carrier_managed_task_output_reference(run, producer) is None
    ) {
    return false
  }
  if run.resources[producer] is Some(resource) &&
    resource.holding is Some(holding) &&
    @resources.original_read_retains_holding(run.ledger, holding) {
    return false
  }
  let mut has_consumer = false
  for edge in run.graph.data_iter() {
    if edge.producer == producer {
      has_consumer = true
      if !run.done[edge.consumer] {
        return false
      }
    }
  }
  has_consumer
}

///|
/// No callback can inject arbitrary CompletedOutput as a task success.
/// The selected synchronous realization supplies execution, never a backend tag.
pub fn execute_captured_synchronous_task(
  run : CapturedDAG,
  task : Int32,
  compute : @connector.SynchronousCompute,
) -> Result[Unit, RunIssue] {
  if run.stopped {
    return Err(Stopped)
  }
  if next_captured_task(run) != Some(task) {
    return Err(NotReady)
  }
  if !consume_task_activation(run, task) {
    return Err(ActivationNotAuthorized)
  }
  let request = @connector.fixed_compute_candidate_request(
    @connector.synchronous_compute_candidate(compute),
  )
  if !strategy_candidate_matches(
      run,
      task,
      @connector.synchronous_compute_candidate(compute),
    ) {
    return Err(ForeignCandidate)
  }
  if !captured_request_inputs_match(run, task, request) {
    return Err(ForeignCandidate)
  }
  if !@connector.synchronous_compute_available(compute) {
    return Err(Compute(NotSelected))
  }
  for (step, required) in run.join_limits[task] {
    guard @connector.synchronous_compute_join_output_ceiling(compute, step)
      is Some(actual) &&
      actual <= required else {
      return Err(ForeignCandidate)
    }
  }
  if !aggregate_output_limits_satisfied(run.aggregate_limits[task], (
      step,
      name,
      unit,
    ) => {
      @connector.synchronous_compute_aggregate_output_ceiling(
        compute, step, name, unit,
      )
    }) {
    return Err(ForeignCandidate)
  }
  if !analytic_envelopes_satisfied(run.analytic_envelopes[task], step => {
      @connector.synchronous_compute_analytic_envelope(compute, step)
    }) {
    return Err(ForeignCandidate)
  }
  let capacity = @connector.synchronous_compute_capacity(compute)
  if strategy_task_envelope(run, task) is Some(selected) &&
    (
      capacity.retained_bytes > selected.retained_bytes ||
      capacity.execution_bytes > selected.execution_bytes
    ) {
    return Err(Physical(InvalidCharge))
  }
  let reservation = match
    @resources.reserve_attempt(
      run.ledger,
      0L,
      capacity.retained_bytes,
      capacity.execution_bytes,
      quantities=@resources.quantity_neutral_amounts(run.ledger),
    ) {
    Ok(reservation) => reservation
    Err(issue) => return Err(Physical(issue))
  }
  // Reserve the holding record before calculation too: a successful computation
  // must not discover afterward that its result cannot be retained.
  let holding = match
    @resources.retain_allocation(
      run.ledger,
      reservation,
      capacity.retained_bytes,
    ) {
    Ok(holding) => holding
    Err(issue) => {
      @resources.settle_reservation(run.ledger, reservation) |> ignore
      return Err(Physical(issue))
    }
  }
  let entry_issue : Ref[@resources.LedgerIssue?] = Ref(None)
  match
    @connector.execute_synchronous_compute(compute, enter=() => {
      match @resources.consume_reserved_attempt(run.ledger, reservation) {
        Ok(_) => true
        Err(issue) => {
          entry_issue.val = Some(issue)
          false
        }
      }
    }) {
    Ok(output) => {
      match
        commit_materialized_task_output(
          run,
          task,
          output,
          holding,
          MissingOutput,
          reservation,
          capacity.retained_bytes,
          0L,
        ) {
        Err(issue) => {
          @resources.release_allocation(run.ledger, holding) |> ignore
          @resources.settle_reservation(run.ledger, reservation) |> ignore
          fail_captured_task(run, task, issue)
          return Err(issue)
        }
        Ok(_) => ()
      }
      Ok(())
    }
    Err(issue) => {
      let failure : RunIssue = match entry_issue.val {
        Some(issue) => Physical(issue)
        None =>
          match issue {
            Compute(issue) => Compute(issue)
            MissingOutput => MissingOutput
          }
      }
      @resources.release_allocation(run.ledger, holding) |> ignore
      @resources.settle_reservation(run.ledger, reservation) |> ignore
      fail_captured_task(run, task, failure)
      Err(failure)
    }
  }
}

///|
/// Internal completed calculation only, not authority to publish a failed Program.
pub fn captured_task_output(
  run : CapturedDAG,
  task : Int32,
  target : @pipeline.Target,
) -> @execution.CompletedOutput? {
  if captured_task_target(run, task) != Some(target) ||
    !run.lifetimes[task].live {
    return None
  }
  let output = materialized_task_output(run, task)
  let lifetime = run.lifetimes[task]
  output.map(output => {
    @execution.restrict_completed_output(output, fn() { lifetime.live })
  })
}

///|
/// Bind the producer's original Relation to the existing task lifetime. This
/// read leaves the completion, retained allocation and release with its owner.
fn borrow_captured_managed_relation_for_input(
  run : CapturedDAG,
  task : Int32,
  target : @pipeline.Target,
  managed : @execution.ManagedCompletedOutput[Int32],
  original : @execution.CompletedOutput,
) -> Result[@execution.CompletedOutput, RunIssue] {
  guard captured_managed_task_output_matches(run, task, target, managed) &&
    @execution.managed_completed_output_original_occurrence(managed)
    is Some(occurrence) &&
    @execution.completed_output_occurrence_matches_original(
      occurrence, original,
    ) else {
    return Err(ForeignCandidate)
  }
  let lifetime = run.lifetimes[task]
  Ok(
    @execution.restrict_completed_output(original, () => {
      lifetime.live && @execution.managed_completed_output_available(managed)
    }),
  )
}

///|
/// Match the exact managed completed occurrence owned by this graph task.
/// This grants no read pin or use authority; the typed output is still checked
/// when preparing each downstream use-site.
pub fn[T] captured_managed_task_output_matches(
  run : CapturedDAG,
  task : Int32,
  target : @pipeline.Target,
  output : @execution.ManagedCompletedOutput[T],
) -> Bool {
  if captured_task_target(run, task) != Some(target) ||
    !run.lifetimes[task].live {
    return false
  }
  managed_task_output_reference(run, task)
  .map(reference => {
    @execution.managed_completed_reference_matches(reference, output)
  })
  .unwrap_or(false)
}

///|
/// Match an exact non-Relation Carrier completion owned by a graph task. This
/// grants neither typed payload access nor authority to retain the output.
pub fn captured_carrier_managed_task_output_matches(
  run : CapturedDAG,
  task : Int32,
  target : @pipeline.Target,
  output : @execution.CarrierManagedCompletedOutput,
) -> Bool {
  if captured_task_target(run, task) != Some(target) ||
    !run.lifetimes[task].live {
    return false
  }
  carrier_managed_task_output_reference(run, task)
  .map(reference => {
    @execution.carrier_managed_completed_reference_matches(reference, output)
  })
  .unwrap_or(false)
}

///|
/// Stops new work without revoking independent successful calculation results or
/// closing the caller-owned capture. In-flight asynchronous cleanup is separate.
pub fn stop_captured_dag(run : CapturedDAG) -> Unit {
  run.stopped = true
  run.effect_input_current = None
  clear_captured_task_activation(run)
  stop_captured_task_boundary_hooks(run)
  if run.running is Some((_, execution)) {
    // Revocation is not stop acknowledgement. The Host still owns cleanup.
    task_execution_cancel(execution)
  }
  for index in 0..<run.inputs.length() {
    clear_captured_inputs(run, index)
    // Stopped Runs cannot issue the Model/Effect export that consumes this
    // historical DATA. Drop it before the original control owner retires;
    // independent successful Result/physical cleanup owners are unchanged.
    run.lifetimes[index].completion = None
    // Each supplied Read is restricted by a closure over this same DAG.
    // Stop already revoked that gate and cancelled the original execution;
    // remove only our cached borrow instead of keeping the reciprocal root.
    // An active child retains its own admitted inputs until actual cleanup.
    // The Source owner still owns the original Read, bytes and physical ACK.
    for port in 0..<run.supplied_reads[index].length() {
      run.supplied_reads[index][port] = None
    }
  }
}

///|
fn fail_captured_task(
  run : CapturedDAG,
  task : Int32,
  issue : RunIssue,
) -> Unit {
  if run.failure is None {
    run.failure = Some((task, issue))
  }
  stop_captured_dag(run)
}

///|
/// First primary failure is retained even when later cleanup requests stop again.
pub fn captured_dag_failure(run : CapturedDAG) -> (Int32, RunIssue)? {
  run.failure
}

///|
/// One persistent Host ledger for the run, never replaced by a task choice.
pub fn captured_dag_ledger(run : CapturedDAG) -> @resources.Ledger {
  run.ledger
}

///|
/// Host-private execution progress, including changes to retained physical
/// copies. This is not a semantic identity or permission to reset search.
pub fn captured_dag_strategy_revision(run : CapturedDAG) -> Int32 {
  run.revisions
}

///|
pub fn captured_dag_generation(run : CapturedDAG) -> Int32 {
  run.generation
}

///|
fn clear_captured_inputs(run : CapturedDAG, task : Int32) -> Unit {
  for port in 0..<run.inputs[task].length() {
    run.inputs[task][port] = None
  }
  if run.stopped || !run.done[task] {
    run.lifetimes[task].result_reads = None
  }
}

///|
fn captured_request_inputs_match(
  run : CapturedDAG,
  task : Int32,
  request : @connector.FixedComputeRequest,
) -> Bool {
  let ports = run.inputs[task]
  if @connector.fixed_compute_request_input_count(request) != ports.length() {
    return false
  }
  for port in 0..<ports.length() {
    guard @connector.fixed_compute_request_input(request, port)
      is Some(expected) else {
      return false
    }
    match expected {
      @execution.CompletedRelation(actual) => {
        guard ports[port] is Some(bound) &&
          run.supplied_reads[task][port] is None &&
          @execution.producer_read_same_binding(actual, bound) else {
          return false
        }
      }
      @execution.SuppliedRelation(actual) => {
        guard ports[port] is None &&
          run.supplied_reads[task][port] is Some(bound) &&
          @execution.supplied_relation_read_same_binding(actual, bound) else {
          return false
        }
      }
    }
  }
  true
}

///|
/// Completion records the exact bound ports that were selected at start. This
/// identity check is independent of backend attempt or transport types.
fn captured_output_inputs_match(
  run : CapturedDAG,
  task : Int32,
  output : @execution.CompletedOutput,
) -> Bool {
  let mixed : Array[@execution.FixedRelationRead] = []
  let mut supplied = false
  for port in 0..<run.inputs[task].length() {
    if run.inputs[task][port] is Some(read) &&
      run.supplied_reads[task][port] is None {
      mixed.push(@execution.fixed_completed_relation_read(read))
    } else if run.inputs[task][port] is None &&
      run.supplied_reads[task][port] is Some(read) {
      supplied = true
      mixed.push(@execution.fixed_supplied_relation_read(read))
    } else {
      return false
    }
  }
  if supplied {
    return @execution.completed_output_matches_fixed_inputs(
      output,
      graph_task_selected_step(run.graph, task),
      mixed,
    )
  }
  let inputs = []
  for input in run.inputs[task] {
    guard input is Some(input) else { return false }
    inputs.push(input)
  }
  match graph_task_selected_step(run.graph, task) {
    Some(step) =>
      @execution.completed_output_matches_operation_inputs(output, step, inputs)
    None => @execution.completed_output_matches_inputs(output, inputs)
  }
}

///|
/// Verify an ordered mixture of managed Relation and Carrier use sites against
/// the exact producer occurrences retained by the common graph.
fn captured_mixed_managed_inputs_match(
  run : CapturedDAG,
  task : Int32,
  inputs : Array[@execution.ManagedInputBinding],
) -> Bool {
  if task < 0 ||
    run.graph.is_capture_task(task) ||
    task >= run.inputs.length() ||
    inputs.length() != run.inputs[task].length() {
    return false
  }
  for port, input in inputs {
    let mut selected : DataEdge? = None
    for edge in run.graph.data_iter() {
      if edge.consumer == task && edge.input == port {
        selected = Some(edge)
        break
      }
    }
    let mut operation = selected.bind(edge => edge.operation_input)
    if operation is None {
      for slot in run.graph.supplied_slots_iter() {
        if slot.consumer == task && slot.input == port {
          operation = slot.operation_input
          break
        }
      }
    }
    let position_matches = match operation {
      Some((step, operation_input)) =>
        @execution.managed_input_binding_matches_operation_input(
          input,
          run.graph.owners_at(task).unwrap(),
          step,
          operation_input,
        )
      None =>
        @execution.managed_input_binding_matches_input(
          input,
          run.graph.owners_at(task).unwrap(),
          port,
        )
    }
    if !position_matches {
      return false
    }
    let supplied_matches = run.supplied_reads[task][port]
      .map(read => {
        @execution.managed_input_binding_matches_supplied_read(input, read)
      })
      .unwrap_or(false)
    if selected is None {
      if !supplied_matches {
        return false
      }
      continue
    }
    let edge = selected.unwrap()
    guard edge.producer >= 0 else { return false }
    let ordinary_matches = run.inputs[task][port]
      .map(read => {
        @execution.managed_input_binding_matches_ordinary_read(input, read)
      })
      .unwrap_or(false)
    let relation_matches = managed_task_output_reference(run, edge.producer)
      .map(reference => {
        @execution.managed_input_binding_matches_relation_reference(
          input, reference,
        )
      })
      .unwrap_or(false)
    let carrier_matches = carrier_managed_task_output_reference(
        run,
        edge.producer,
      )
      .map(reference => {
        @execution.managed_input_binding_matches_carrier_reference(
          input, reference,
        )
      })
      .unwrap_or(false)
    let matches = (if ordinary_matches { 1 } else { 0 }) +
      (if relation_matches { 1 } else { 0 }) +
      (if carrier_matches { 1 } else { 0 }) +
      (if supplied_matches { 1 } else { 0 })
    if matches != 1 {
      return false
    }
  }
  true
}

///|
/// Read the already-owned application, never reconstruct a limit from a CID or
/// substitute the Host's execution settings for the selected checked contract.
/// The selected checked limit, not an estimate inferred from input row counts.
pub fn captured_task_join_output_limit(
  run : CapturedDAG,
  task : Int32,
  step : Int32,
) -> Int64? {
  run.join_limits
  .get(task)
  .bind(values => {
    for (position, claim) in values {
      if position == step {
        return Some(claim)
      }
    }
    None
  })
  .map(limit => limit)
}

///|
pub fn captured_task_join_output_count(
  run : CapturedDAG,
  task : Int32,
) -> Int32? {
  run.join_limits.get(task).map(items => items.length())
}

///|
pub fn captured_task_join_output_at(
  run : CapturedDAG,
  task : Int32,
  index : Int32,
) -> (Int32, Int64)? {
  run.join_limits.get(task).bind(items => items.get(index)).map(pair => pair)
}

///|
/// Selected checked interval-search bounds, retained by exact occurrence.
pub fn captured_task_interval_search_count(
  run : CapturedDAG,
  task : Int32,
) -> Int32? {
  run.interval_search_limits.get(task).map(items => items.length())
}

///|
pub fn captured_task_interval_search_at(
  run : CapturedDAG,
  task : Int32,
  index : Int32,
) -> (Int32, Int64)? {
  run.interval_search_limits
  .get(task)
  .bind(items => items.get(index))
  .map(pair => pair)
}

///|
/// Selected checked as-of-search bounds, retained by exact occurrence.
pub fn captured_task_asof_search_count(
  run : CapturedDAG,
  task : Int32,
) -> Int32? {
  run.asof_search_limits.get(task).map(items => items.length())
}

///|
pub fn captured_task_asof_search_at(
  run : CapturedDAG,
  task : Int32,
  index : Int32,
) -> (Int32, Int64)? {
  run.asof_search_limits
  .get(task)
  .bind(items => items.get(index))
  .map(pair => pair)
}

///|
/// Selected checked collection limits, retained by exact aggregate occurrence.
pub fn captured_task_aggregate_output_count(
  run : CapturedDAG,
  task : Int32,
) -> Int32? {
  run.aggregate_limits.get(task).map(items => items.length())
}

///|
pub fn captured_task_aggregate_output_at(
  run : CapturedDAG,
  task : Int32,
  index : Int32,
) -> @connector.AggregateOutputCeiling? {
  run.aggregate_limits.get(task).bind(items => items.get(index))
}

///|
pub fn captured_task_aggregate_output_limit(
  run : CapturedDAG,
  task : Int32,
  step : Int32,
  aggregate : String,
  unit : @connector.AggregateOutputUnit,
) -> Int64? {
  guard run.aggregate_limits.get(task) is Some(items) else { return None }
  for value in items {
    if @connector.aggregate_output_ceiling_step(value) == step &&
      @connector.aggregate_output_ceiling_name(value) == aggregate &&
      @connector.aggregate_output_ceiling_unit(value) == unit {
      return Some(@connector.aggregate_output_ceiling_maximum(value))
    }
  }
  None
}

///|
pub fn captured_task_analytic_envelope_count(
  run : CapturedDAG,
  task : Int32,
) -> Int32? {
  run.analytic_envelopes.get(task).map(items => items.length())
}

///|
pub fn captured_task_analytic_envelope_at(
  run : CapturedDAG,
  task : Int32,
  index : Int32,
) -> @connector.AnalyticEnvelope? {
  run.analytic_envelopes.get(task).bind(items => items.get(index))
}

///|
/// Callback-free correspondence to this original live captured port. This
/// neither invokes Source availability nor grants a read, dispatch or stop ACK.
pub fn captured_task_source_original_matches(
  run : CapturedDAG,
  task : Int32,
  source : @query.CapturedInputSource,
) -> Bool {
  task >= 0 &&
  run.graph.is_capture_task(task) &&
  run.lifetimes[task].live &&
  run.original_sources[task] is Some(expected) &&
  physical_equal(expected, source)
}

///|
/// Physical handoff checks the original opaque capture, not equal rows or CIDs.
pub fn captured_task_source_matches(
  run : CapturedDAG,
  task : Int32,
  source : @query.CapturedInputSource,
) -> Bool {
  guard captured_task_source_original_matches(run, task, source) &&
    @query.captured_source_available(source) else {
    return false
  }
  // The original verifier may retire this DAG port while its independently
  // owned Source remains live. Recheck the same port after that callback.
  // Stopping new work alone does not retire an original captured output.
  captured_task_source_original_matches(run, task, source)
}

///|
/// Exact live capture of the admitted Run, not only an equal Run definition.
pub fn captured_effect_run_matches_checked(
  run : CapturedEffectRunDAG,
  checked : CheckedEffectRunDAG,
) -> Bool {
  !run.captured.stopped && physical_equal(run.checked, checked)
}

///|
/// Observe tracked task/result obligations after stop and port retirement.
/// Caller-owned Source captures, resident environments and unrelated shared
/// Ledger reservations remain separate physical Host responsibilities.
pub fn captured_task_retirement_pending(run : CapturedDAG) -> Bool {
  !run.stopped ||
  run.running is Some(_) ||
  run.executions.any(execution => execution is Some(_)) ||
  run.resources.any(resource => resource is Some(_)) ||
  run.lifetimes.any(lifetime => lifetime.pins != 0)
}

///|
/// Observe terminal source-free task custody before revoking output ports.
/// The caller still owns the proof that it will never resume from these ports.
pub fn captured_source_free_outputs_can_retire(run : CapturedDAG) -> Bool {
  !run.stopped &&
  run.failure is None &&
  run.running is None &&
  graph_source_free_inputs_complete(run.graph) &&
  !graph_program_has_effects(run.graph) &&
  run.done.all(done => done) &&
  run.lifetimes.all(lifetime => lifetime.pins == 0)
}

///|
// Shared nominal input binding for Pure and Effect. Matching DATA cannot
// replace the checked owner, live original read or exact Source input slot.
fn source_inputs_original_reads(
  graph : CheckedDAG,
  sources : Array[@query.CapturedInputSource],
) -> Result[
  (
    Array[(Int32, Int32, @execution.SuppliedRelationRead)],
    Array[(Int32, Int32)],
    Array[(Int32, @query.CapturedInputSource)],
  ),
  RunIssue,
] {
  if graph.supplied_slots_count() == 0 {
    return Err(ForeignCapture)
  }
  let reads = []
  let seen : Array[(Int32, Int32)] = []
  let captures = []
  let mut next = 0
  // The checked Direct inventory is in task order. A Query must match the
  // next original capture owner; a Whole must bind its own receiving port.
  let required = graph.capture_count()
  for source in sources {
    if captures.length() < required {
      while next < graph_task_count(graph) && !graph.is_capture_task(next) {
        next += 1
      }
      if captured_source_matches_checked_slot(graph, next, source) {
        captures.push((next, source))
        next += 1
        continue
      }
    }
    guard source_input_original_read(graph, source) is Some((slot, read)) &&
      !seen.contains((slot.consumer, slot.input)) else {
      return Err(ForeignCapture)
    }
    seen.push((slot.consumer, slot.input))
    reads.push((slot.consumer, slot.input, read))
  }
  guard captures.length() == required else { return Err(ForeignCapture) }
  Ok((reads, seen, captures))
}

///|
fn source_input_original_read(
  graph : CheckedDAG,
  source : @query.CapturedInputSource,
) -> (LocalInputSlot, @execution.SuppliedRelationRead)? {
  guard @query.captured_source_original_input_read(source) is Some(read) else {
    return None
  }
  let mut selected = None
  for slot in graph.supplied_slots_iter() {
    let owner = graph.owners_at(slot.consumer).unwrap()
    if @query.captured_source_matches(
        source,
        @checked.source_identity(graph.program_value()),
        owner,
      ) &&
      @execution.supplied_relation_read_matches_input(
        read,
        owner,
        slot.source_input,
      ) {
      if selected is Some(_) {
        return None
      }
      selected = Some((slot, read))
    }
  }
  selected
}

///|
/// Supply whole Source reads to the same checked Effect tasks. These input
/// captures never enter completed task slots and keep their RowRun custody.
pub fn open_source_inputs_effect_run_dag(
  checked : CheckedEffectRunDAG,
  graph : CheckedDAG,
  sources : Array[@query.CapturedInputSource],
  ledger : @resources.Ledger,
  keyed~ : (Int32, Int32, @execution.SuppliedRelationRead)? = None,
  deferred_keyed~ : (Int32, Int32)? = None,
  deferred_source_keyed~ : Int32? = None,
  source_results~ : Array[
    (
      Int32,
      @execution.GeneratedSequence,
      Array[(Int32, Int32, @execution.ProducerRead)],
      @execution.CompletedSegmentInputs,
    ),
  ] = [],
) -> Result[CapturedEffectRunDAG, RunIssue] {
  guard @graph.source_inputs_dag_matches_original(
    graph,
    checked.computation.graph_value(),
  ) else {
    return Err(ForeignCapture)
  }
  if deferred_source_keyed is Some(task) {
    guard deferred_keyed is None &&
      keyed is None &&
      source_results.is_empty() &&
      @graph.graph_keyed_source_plan_input(graph) is Some(slot) &&
      slot.consumer == task else {
      return Err(ForeignCapture)
    }
  }
  let (reads, seen, captures) = match
    source_inputs_original_reads(graph, sources) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let graph = match keyed {
    None => graph
    Some((task, step, read)) => {
      guard @graph.graph_with_completed_keyed_model_input(
          graph, task, step, read,
        )
        is Some(selected) else {
        return Err(ForeignCapture)
      }
      let mut input = None
      for slot in selected.supplied_slots_iter() {
        if !seen.contains((slot.consumer, slot.input)) &&
          slot.consumer == task &&
          @execution.supplied_relation_read_matches_input(
            read,
            selected.owners_at(task).unwrap(),
            slot.source_input,
          ) {
          input = Some(slot.input)
        }
      }
      guard input is Some(input) else { return Err(ForeignCapture) }
      reads.push((task, input, read))
      selected
    }
  }
  if reads.length() != graph.supplied_slots_count() {
    return Err(ForeignCapture)
  }
  let completed_sources : Array[(Int32, @execution.CompletedOutput)] = []
  for (task, sequence, inputs, proof) in source_results {
    guard task >= 0 &&
      task < graph_task_count(graph) &&
      !completed_sources.any(original => original.0 == task) &&
      graph.owners_at(task) is Some(owner) &&
      physical_equal(@execution.generated_sequence_owner(sequence), owner) &&
      !inputs.is_empty() &&
      inputs.all(input => {
        sources.any(source => {
          @query.captured_source_matches(
            source,
            @checked.source_identity(graph.program_value()),
            owner,
          ) &&
          @query.captured_source_matches_segment_input(source, input.2)
        })
      }) &&
      @execution.completed_segment_inputs_output(proof, sequence, inputs)
      is Some(output) else {
      return Err(ForeignCapture)
    }
    completed_sources.push((task, output))
  }
  let dependencies = match
    effect_dependency_ports(checked.computation, 4096, 65536, 64) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let captured = match
    open_checked_dag(
      graph,
      captures,
      ledger,
      [],
      supplied_reads=reads,
      retained_source_tasks=completed_sources,
      deferred_keyed~,
      deferred_source_keyed=deferred_source_keyed is Some(_),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  for dependency in dependencies {
    captured.effect_dependency_outputs[dependency.task] = true
  }
  Ok({ checked, captured, })
}

///|
/// Attach only the completed original keyed input while its same consumer has
/// not been selected or started. Earlier committed task outputs remain intact.
pub fn bind_captured_effect_completed_keyed_input(
  value : CapturedEffectRunDAG,
  task : Int32,
  step : Int32,
  read : @execution.SuppliedRelationRead,
) -> Result[Unit, RunIssue] {
  let run = value.captured
  guard next_captured_task(run) == Some(task) &&
    run.managed_selections[task] is None &&
    !captured_task_activation_pending(run) &&
    graph_with_completed_keyed_model_input(run.graph, task, step, read)
    is Some(graph) else {
    return Err(NotReady)
  }
  bind_captured_keyed_input(run, graph, task, read)
}

///|
pub fn bind_captured_completed_keyed_source_input(
  run : CapturedDAG,
  task : Int32,
  read : @execution.SuppliedRelationRead,
) -> Result[Unit, RunIssue] {
  guard next_captured_task(run) == Some(task) &&
    run.managed_selections[task] is None &&
    !captured_task_activation_pending(run) &&
    @graph.graph_with_completed_keyed_source_input(run.graph, task, read)
    is Some(graph) else {
    return Err(NotReady)
  }
  bind_captured_keyed_input(run, graph, task, read)
}

///|
fn bind_captured_keyed_input(
  run : CapturedDAG,
  graph : CheckedDAG,
  task : Int32,
  read : @execution.SuppliedRelationRead,
) -> Result[Unit, RunIssue] {
  let slots = graph
    .supplied_slots_iter()
    .filter(slot => {
      slot.consumer == task &&
      @execution.supplied_relation_read_matches_input(
        read,
        graph.owners_at(task).unwrap(),
        slot.source_input,
      )
    })
    .collect()
  guard slots.length() == 1 &&
    run.supplied_reads[task][slots[0].input] is None &&
    next_captured_task(run) == Some(task) &&
    run.managed_selections[task] is None &&
    !captured_task_activation_pending(run) else {
    return Err(ForeignCapture)
  }
  let slot = slots[0]
  run.graph = graph
  retain_captured_original_supplied_read(run, task, slot.input, read)
  run.generation += 1
  Ok(())
}

///|
/// The pending prefix borrows the exact committed predecessor binding already
/// retained by this DAG. This predicate grants no new task or input lifetime.
pub fn captured_keyed_prefix_input_matches(
  run : CapturedDAG,
  task : Int32,
  step : Int32,
  port : Int32,
  read : @execution.ProducerRead,
) -> Bool {
  guard !run.stopped &&
    run.graph.owners_at(task) is Some(owner) &&
    @lower.node_at(@lower.bound_preparation(owner), step) is Some(node) &&
    @lower.node_input_target(node, port) is Some(@pipeline.Input(input)) &&
    run.inputs.get(task).bind(ports => ports.get(input)).bind(value => value)
    is Some(original) &&
    @execution.producer_read_same_binding(original, read) &&
    @execution.producer_read_matches_operation_input(read, owner, step, port) &&
    @execution.producer_read_available(read) else {
    return false
  }
  !run.stopped
}

///|
fn checked_supplied_slot(
  graph : CheckedDAG,
  task : Int32,
  port : Int32,
) -> LocalInputSlot? {
  for slot in graph.supplied_slots_iter() {
    if slot.consumer == task && slot.input == port {
      return Some(slot)
    }
  }
  None
}

///|
fn supplied_read_matches_checked_slot(
  graph : CheckedDAG,
  slot : LocalInputSlot,
  read : @execution.SuppliedRelationRead,
) -> Bool {
  let owner = graph.owners_at(slot.consumer).unwrap()
  @execution.supplied_relation_read_matches_input(
    read,
    owner,
    slot.source_input,
  ) &&
  (match slot.operation_input {
    None => true
    Some((step, input)) =>
      @execution.supplied_relation_read_matches_operation_input(
        read, owner, step, input,
      )
  })
}

///|
// Both initial and deferred supplied reads share this existing receiving-task
// lifetime fence. A completed keyed lookup cannot outlive the Run as a grant.
fn retain_captured_original_supplied_read(
  run : CapturedDAG,
  task : Int32,
  port : Int32,
  read : @execution.SuppliedRelationRead,
) -> Unit {
  let lifetime = run.lifetimes[task]
  run.supplied_reads[task][port] = Some(
    @execution.restrict_supplied_relation_read(read, fn() {
      lifetime.live && !run.done[task] && !run.stopped
    }),
  )
}

///|
/// Inspect the already bound original input of the SAME pending task. This is
/// used after its exact managed Result bridge has been retained in inputs;
/// it never changes the managed output inventory or issues another read.
pub fn captured_pending_task_input_output(
  run : CapturedDAG,
  task : Int32,
  input : Int32,
) -> @execution.CompletedOutput? {
  if run.stopped || next_captured_task(run) != Some(task) {
    return None
  }
  run.inputs
  .get(task)
  .bind(ports => ports.get(input))
  .bind(value => value)
  .bind(@execution.producer_read_original_output)
}

///|
/// Immutable presence of an original read already retained for the next task.
/// Selection observes no current callback; captured_task_input still verifies
/// that same bound read before the selected provider can consume it.
pub fn captured_next_task_has_prepared_input(
  run : CapturedDAG,
  input : Int32,
) -> Bool {
  guard !run.stopped && next_captured_task(run) is Some(task) else {
    return false
  }
  run.inputs.get(task).bind(ports => ports.get(input)).bind(value => value)
  is Some(_)
}

///|
/// Presence of the checked supplied input. This does not borrow the Read;
/// the selected driver still verifies its original binding and currentness.
pub fn captured_task_has_prepared_supplied_input(
  run : CapturedDAG,
  task : Int32,
  input : Int32,
) -> Bool {
  !run.stopped &&
  (
    run.supplied_reads.get(task).bind(ports => ports.get(input))
    is Some(Some(_)) ||
    run.supplied.get(task).bind(ports => ports.get(input)) is Some(Some(_))
  )
}

///|
/// Exact whole-input occurrence already supplied to this DAG. A finished task
/// can attest the original binding while its external Source is still held.
/// This does not make its expired receiving read usable again.
pub fn captured_source_input_original_matches(
  run : CapturedDAG,
  task : Int32,
  input : Int32,
  source : @query.CapturedInputSource,
  after_completion~ : Bool = false,
) -> Bool {
  // A verified Take can finish its task directly. Publication compares the
  // exact ordered receipt and original input in place of a supplied Read.
  if after_completion &&
    !run.stopped &&
    ordered_query_dag_input(run, task, source) == Some(input) {
    return !run.stopped && captured_task_completed(run, task)
  }
  guard !run.stopped &&
    task >= 0 &&
    task < run.supplied_reads.length() &&
    input >= 0 &&
    input < run.supplied_reads[task].length() &&
    run.supplied_reads[task][input] is Some(original) &&
    @query.captured_source_original_input_read(source) is Some(read) &&
    @execution.supplied_relation_read_same_binding(original, read) &&
    (if after_completion {
      task_done(run, task)
    } else {
      @execution.supplied_relation_read_available(original)
    }) &&
    @execution.supplied_relation_read_available(read) &&
    @query.captured_source_available(source) else {
    return false
  }
  !run.stopped &&
  run.supplied_reads[task][input] is Some(current) &&
  physical_equal(current, original)
}
