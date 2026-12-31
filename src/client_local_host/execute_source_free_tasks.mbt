///|
/// Maximum completed row work between durable observations during Whole
/// File transfer. Acquisition uses the same budget for its bounded advances.
pub fn whole_file_current_work() -> Int32 {
  @bounded.current_work_interval()
}

///|
// Same original Local dispatch/task finalization, with retained outputs for
// every checked predecessor. There is no synthetic combined Program, another
// scheduler, Ledger, physical start or authorization decision here.
fn close_local_values_tasks(
  run : @strategy.CapturedDAG,
  tasks : Array[LocalValuesTaskExecution?],
  placed? : Map[Int32, PlacedValuesTaskOwner],
) -> Bool {
  close_local_task_scope(
    run,
    0,
    @strategy.graph_task_count(@strategy.captured_dag_graph(run)),
    false,
    index => {
      if tasks.get(index) is Some(Some(task)) {
        (task.operations.close)()
      } else if placed.bind(table => table.get(index)) is Some(owner) {
        (owner.physical.close)()
      }
    },
    () => @strategy.stop_captured_dag(run),
    index => {
      match tasks.get(index) {
        Some(Some(task)) => finish_local_values_task_cleanup(task)
        _ => reclaim_placed_values_task(placed, index)
      }
    },
  )
}

///|
fn finish_local_values_task_cleanup(task : LocalValuesTaskExecution) -> Bool {
  if !(task.operations.execution_stopped)() {
    // This original provider was already cancelled. Its stopped advance
    // acknowledges the cancellation without restarting Compute.
    (task.operations.advance)(1) |> ignore
    if !(task.operations.execution_stopped)() {
      return false
    }
  }
  if !task.settled {
    match (task.operations.settle)() {
      Ok(_) => task.settled = true
      Err(_) => ()
    }
  }
  // A stopped local provider can retire several paid slices before its
  // cleanup acknowledges. Stop if this same owner cannot make progress.
  let mut cursor = (task.operations.cleanup_local_continuation)()
  while !(task.operations.cleanup_refresh)() {
    let next = (task.operations.cleanup_local_continuation)()
    if !task.settled || next < 0L || next <= cursor {
      return false
    }
    cursor = next
  }
  task.settled
}

///|
/// Borrow the next task's output obligations from the configured Host. Both
/// typed Carrier and Relation dispatch use the same captured DAG and bound.
pub fn configured_local_next_managed_obligations(
  setup : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
) -> Result[@execution.ManagedObligations, @execution.ManagedObligationIssue] {
  @strategy.captured_next_managed_obligations(
    @host_driver.dispatch_driver_run(@builtin.configured_host_driver(setup)),
    @host_driver.compute_host_max_entries(
      @builtin.configured_host_runtime(setup),
    ),
  )
}

///|
/// Execute a finite source-free ordinary Local graph on its already admitted
/// original Run. Each task is selected by that same DAG; managed predecessor
/// wire is admitted through the existing exact transfer bridge before Compute.
pub fn execute_source_free_local_tasks_guarded(
  setup : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  finalization_quantum : Int32,
  max_finalization_rounds : Int32,
  require_current : () -> Bool,
  scheduled_model~ : LocalScheduledModelDriver? = None,
  drive_task~ : ((Int32, @local_driver.LocalManagedDispatchOperations[Int32]) -> Result[
    Unit,
    LocalValuesExecutionIssue,
  ])? = None,
  cleanup_ready~ : (() -> Bool)? = None,
) -> Result[LocalValuesExecution, LocalValuesExecutionFailure] {
  open_source_free_local_tasks_guarded(
    setup,
    finalization_quantum,
    max_finalization_rounds,
    require_current,
    scheduled_model~,
    drive_task~,
    cleanup_ready~,
  ).bind(drive_local_task_execution_scope)
}

///|
/// The installed snapshot owner supplies its original cleanup observation
/// and a round trip through its Store for an intermediate carrier. The
/// caller retains any unreturned lease for retry through the existing cleanup.
pub(all) struct LocalCarrierSnapshotStorage {
  required_relation : Bool
  released : () -> Bool
  round_trip : (@local_driver.LocalManagedSnapshot, () -> Bool) -> Result[
    Unit,
    LocalValuesExecutionIssue,
  ]
  round_trip_relation : (@local_driver.LocalManagedRelationSnapshot, () -> Bool) -> Result[
    Unit,
    LocalValuesExecutionIssue,
  ]
}

///|
/// A Named Result taken directly from a Stage input borrows a completed
/// Relation through the bounded Store handoff. A generated intermediate
/// alias with no Named Result keeps the ordinary in-process transfer.
pub fn input_stage_relation_snapshot_tasks(
  prepared : @publication_host.PreparedClientProgram,
) -> Set[Int32] {
  let graph = @publication_host.prepared_client_graph(prepared)
  let inputs : Map[Int32, Int32] = Map([])
  for index in 0..<@strategy.graph_result_count(graph) {
    let task = @strategy.graph_result_task(graph, index).unwrap()
    if @strategy.graph_task_target(graph, task) is Some(@pipeline.Input(input)) {
      let owner = @strategy.graph_task_owner(graph, task).unwrap()
      let pipeline = @lower.pipeline(@lower.bound_preparation(owner))
      if @pipeline.step_count(pipeline) == 0 {
        inputs[task] = input
      }
    }
  }
  let selected : Set[Int32] = Set([])
  if inputs.is_empty() {
    return selected
  }
  for index in 0..<@strategy.graph_data_count(graph) {
    let edge = @strategy.graph_data_at(graph, index).unwrap()
    if inputs.get(@strategy.data_edge_consumer(edge)) ==
      Some(@strategy.data_edge_input(edge)) &&
      @strategy.data_edge_operation_input(edge) is None {
      let producer = @strategy.data_edge_producer(edge)
      let owner = @strategy.graph_task_owner(graph, producer).unwrap()
      if @lower.preparation_carrier_at(
          @lower.bound_preparation(owner),
          @strategy.data_edge_target(edge),
        )
        is Some(carrier) &&
        @carrier.kind(carrier) == RelationKind {
        selected.insert(producer)
      }
    }
  }
  selected
}

///|
pub fn open_source_free_local_tasks_guarded(
  setup : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  finalization_quantum : Int32,
  max_finalization_rounds : Int32,
  require_current : () -> Bool,
  drive_task~ : ((Int32, @local_driver.LocalManagedDispatchOperations[Int32]) -> Result[
    Unit,
    LocalValuesExecutionIssue,
  ])? = None,
  relation_commit~ : ((Int32) -> ((
    @execution.ManagedCompletedOutput[Int32],
    @execution.CompletedOutput?,
  ) -> Unit)?)? = None,
  cleanup_ready~ : (() -> Bool)? = None,
  scheduled_model~ : LocalScheduledModelDriver? = None,
  carrier_storage~ : ((Int32) -> LocalCarrierSnapshotStorage?)? = None,
) -> Result[
  LocalValuesTaskExecutionScope[LocalValuesExecution],
  LocalValuesExecutionFailure,
] {
  prepare_local_tasks_guarded(
    setup,
    finalization_quantum,
    max_finalization_rounds,
    require_current,
    finish_local_values_execution,
    first=0,
    prepare_source_receipt=(_, _) => Ok(None),
    drive_task~,
    relation_commit~,
    cleanup_ready~,
    scheduled_model~,
    carrier_storage~,
  )
}

///|
/// Execute the original task chain supplied by this retained Whole Source
/// Plan. Equal Graphs or a Host from another Run cannot replace its binding.
/// Source custody remains with the caller through execution and cleanup.
pub fn prepare_installed_whole_source_values_scope(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  setup : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  finalization_quantum : Int32,
  max_finalization_rounds : Int32,
  require_current : () -> Bool,
  scheduled_model~ : LocalScheduledModelDriver? = None,
  drive_task~ : ((Int32, @local_driver.LocalManagedDispatchOperations[Int32]) -> Result[
    Unit,
    LocalValuesExecutionIssue,
  ])? = None,
  cleanup_ready~ : (() -> Bool)? = None,
  on_first_compute_yield~ : (() -> Unit)? = None,
  prepare_task~ : ((Int32, LocalTaskPreparation) -> Result[
    Unit,
    LocalValuesExecutionIssue,
  ])? = None,
  carrier_storage~ : ((Int32) -> LocalCarrierSnapshotStorage?)? = None,
  select_placed~ : InstalledPlacedValuesSelection? = None,
  observe_placed~ : InstalledPlacedValuesObservation? = None,
  compute~ : LocalCapturedCompute? = None,
) -> Result[
  LocalValuesTaskExecutionScope[LocalValuesExecution],
  LocalValuesExecutionFailure,
] {
  let run = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(setup),
  )
  guard installed_managed_preparation_admission_original(
      owner, prepared, request,
    )
    is Some(_) &&
    owner.captured_preparation is Some(plan) &&
    physical_equal(plan.prepared, prepared) &&
    physical_equal(plan.request, request) &&
    installed_plan_source_count(plan) > 0 &&
    owner.source_free_captured is Some(original) &&
    physical_equal(original, run) &&
    physical_equal(plan.graph, @strategy.captured_dag_graph(run)) &&
    (
      physical_equal(
        plan.graph,
        @publication_host.prepared_client_graph(prepared),
      ) ||
      @strategy.source_inputs_dag_matches_original(
        plan.graph,
        @publication_host.prepared_client_graph(prepared),
      )
    ) else {
    return Err(failed_local_values_execution(UnsupportedGraph))
  }
  let whole = !plan.whole_sources.is_empty()
  prepare_local_tasks_guarded(
    setup,
    finalization_quantum,
    max_finalization_rounds,
    require_current,
    if compute is Some(_) {
      finish_captured_compute_execution
    } else {
      finish_local_values_execution
    },
    first=@strategy.graph_captured_prefix(plan.graph),
    prepare_source_receipt=(_, _) => Ok(None),
    scheduled_model~,
    drive_task~,
    cleanup_ready~,
    whole_source=if whole { Some(plan) } else { None },
    captured_source=if whole { None } else { Some(plan) },
    on_first_compute_yield~,
    prepare_task~,
    carrier_storage~,
    select_placed~,
    observe_placed~,
    compute~,
  )
}

///|
/// Continue only the original checked Effect computation. Completed Source
/// and Model tasks stay on this same captured DAG; they are not dispatched
/// again. The caller keeps their original output uses until this execution's
/// cleanup returns, including when a later task cannot be started.
pub fn execute_retained_effect_local_tasks_guarded(
  setup : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  captured : @strategy.CapturedEffectRunDAG,
  finalization_quantum : Int32,
  max_finalization_rounds : Int32,
  require_current : () -> Bool,
) -> Result[LocalValuesExecution, LocalValuesExecutionFailure] {
  let run = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(setup),
  )
  let graph = @strategy.captured_dag_graph(run)
  if !physical_equal(run, @strategy.captured_effect_run_dag(captured)) ||
    !@strategy.graph_program_has_effects(graph) {
    return Err(failed_local_values_execution(UnsupportedGraph))
  }
  let first = @strategy.graph_captured_prefix(graph)
  if first > 0 && first == @strategy.graph_task_count(graph) {
    if finalization_quantum <= 0 || max_finalization_rounds <= 0 {
      return Err(failed_local_values_execution(InvalidLimits))
    }
    let cleanup = () => close_local_values_tasks(run, [])
    for task in 0..<first {
      if !@strategy.captured_task_completed(run, task) {
        return Err({
          issue: UnsupportedGraph,
          task: Some(task),
          cleanup,
          cleaned: cleanup(),
        })
      }
    }
    if !@strategy.bind_captured_effect_input_current(run, require_current) {
      return Err(failed_local_values_execution(Fenced))
    }
    if !require_current() {
      return Err({ issue: Fenced, task: None, cleanup, cleaned: cleanup(), })
    }
    // The Effect exports the existing Source pins from this same DAG.
    // No Local Compute task or managed row reader owns those outputs.
    return Ok({
      run,
      primary: None,
      available: Ref(true),
      require_current,
      tasks: (_ => None, cleanup),
    })
  }
  open_retained_effect_local_tasks_guarded(
    setup, captured, finalization_quantum, max_finalization_rounds, require_current,
  ).bind(drive_local_task_execution_scope)
}

///|
/// Keep the same Effect Task continuation across an installed Model wait.
/// The configured Host, captured DAG and task completion remain the same.
pub fn open_retained_effect_local_tasks_guarded(
  setup : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  captured : @strategy.CapturedEffectRunDAG,
  finalization_quantum : Int32,
  max_finalization_rounds : Int32,
  require_current : () -> Bool,
  scheduled_model~ : LocalScheduledModelDriver? = None,
  carrier_storage~ : ((Int32) -> LocalCarrierSnapshotStorage?)? = None,
  cleanup_ready~ : (() -> Bool)? = None,
) -> Result[
  LocalValuesTaskExecutionScope[LocalValuesExecution],
  LocalValuesExecutionFailure,
] {
  let run = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(setup),
  )
  let graph = @strategy.captured_dag_graph(run)
  if !physical_equal(run, @strategy.captured_effect_run_dag(captured)) ||
    !@strategy.graph_program_has_effects(graph) {
    return Err(failed_local_values_execution(UnsupportedGraph))
  }
  let first = @strategy.graph_captured_prefix(graph)
  prepare_local_tasks_guarded(
    setup,
    finalization_quantum,
    max_finalization_rounds,
    require_current,
    finish_local_values_execution,
    scheduled_model~,
    carrier_storage~,
    cleanup_ready~,
    first~,
    prepare_source_receipt=(_, _) => Ok(None),
    retained_effect=Some(captured),
  )
}

///|
/// Continue the single original Row capture through its checked Common tail.
/// The original Host must already have authorized physical work. This entry
/// neither admits a Run nor claims a Source task or supplies authorization.
/// Source custody stays with the caller and must outlive every Compute borrow.
/// The outer Host must reserve the explicit control quote before this call and
/// retain it until all returned execution or failure cleanup has completed.
pub fn execute_captured_local_tasks_guarded(
  setup : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  capture : @row_source_host.RowSourceCapture,
  requirements : ClientLocalRequirements,
  finalization_quantum : Int32,
  max_finalization_rounds : Int32,
  require_current : () -> Bool,
  cleanup_ready~ : (() -> Bool)? = None,
) -> Result[LocalValuesExecution, LocalValuesExecutionFailure] {
  let run = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(setup),
  )
  // The original outer Host reserves captured_local_tasks_control_capacity
  // before entering here. These wrappers retain borrowed originals only.
  let guarded_current = () => {
    require_current() &&
    captured_local_tasks_current(run, capture, requirements)
  }
  execute_local_tasks_guarded(
    setup,
    finalization_quantum,
    max_finalization_rounds,
    guarded_current,
    first=1,
    cleanup_ready~,
  )
}

///|
// Recheck original custody after callbacks. Equal preparations, copied source
// wrappers and captures on another Ledger cannot stand in for these originals.
fn captured_local_tasks_current(
  run : @strategy.CapturedDAG,
  capture : @row_source_host.RowSourceCapture,
  requirements : ClientLocalRequirements,
) -> Bool {
  requirements.capacity_plan.graph_offset == 1 &&
  physical_equal(
    @publication_host.prepared_client_graph(requirements.prepared),
    @strategy.captured_dag_graph(run),
  ) &&
  @row_source_host.check_row_capture_compute_binding(capture, run, 0)
}

///|
// No caller-provided skip count: the original Plan owns every captured task.
// Recheck both the acquisition's RowRun and that exact capture's DAG input;
// equal rows/schema or another capture of the same declaration are insufficient.
fn installed_captured_local_tasks_nominal(
  owner : ClientInstalledManagedRun,
  plan : ClientInstalledManagedCapturePlan,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  run : @strategy.CapturedDAG,
  captures : Array[@row_source_host.RowSourceCapture],
) -> Bool {
  let first = @strategy.graph_captured_prefix(plan.graph)
  guard first > 0 &&
    !@strategy.graph_program_has_effects(plan.graph) &&
    plan.whole_sources.is_empty() &&
    plan.captures.length() == first &&
    captures.length() == first &&
    owner.reads.length() == first &&
    owner.original is Some(original_owner) &&
    physical_equal(original_owner, owner) &&
    owner.preparation is Some(PureManaged(_, original_prepared)) &&
    physical_equal(original_prepared, prepared) &&
    owner.captured_preparation is Some(original) &&
    physical_equal(original, plan) &&
    physical_equal(plan.prepared, prepared) &&
    physical_equal(plan.request, request) &&
    physical_equal(owner.request, request) &&
    owner.source_free_captured is Some(original_run) &&
    physical_equal(original_run, run) &&
    physical_equal(plan.graph, @strategy.captured_dag_graph(run)) &&
    owner.ledger is Some(ledger) &&
    physical_equal(ledger, @strategy.captured_dag_ledger(run)) else {
    return false
  }
  // This eager entry requires an entirely captured prefix above. Only there
  // do task, occurrence and packed Query index coincide.
  for index in 0..<first {
    guard plan.captures[index].acquisition is Some(acquisition) &&
      owner.reads[index] is Some(read) &&
      read.acquisition is Some(original_acquisition) &&
      physical_equal(original_acquisition, acquisition) &&
      read.managed_run is Some((original_owner, occurrence)) &&
      physical_equal(original_owner, owner) &&
      occurrence == index &&
      read.ledger is Some(original_ledger) &&
      physical_equal(original_ledger, ledger) &&
      read.run is Some(row_run) &&
      @row_source_host.check_row_query_capture_run(captures[index], row_run) &&
      @row_source_host.check_row_capture_compute_original(
        captures[index],
        run,
        index,
      ) else {
      return false
    }
  }
  true
}

///|
fn installed_captured_local_tasks_current(
  owner : ClientInstalledManagedRun,
  plan : ClientInstalledManagedCapturePlan,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  run : @strategy.CapturedDAG,
  captures : Array[@row_source_host.RowSourceCapture],
) -> Bool {
  if !installed_captured_local_tasks_nominal(
      owner, plan, prepared, request, run, captures,
    ) {
    return false
  }
  for index in 0..<captures.length() {
    if !@row_source_host.check_row_capture_compute_binding(
        captures[index],
        run,
        index,
      ) {
      return false
    }
  }
  // A later Source verifier can synchronously retire/replace an earlier read.
  // Recheck the complete original inventory without another callback, not only
  // the last successful Source. This does not replace the Account/current gate.
  installed_captured_local_tasks_nominal(
    owner, plan, prepared, request, run, captures,
  )
}

///|
/// Continue the original finite Query captures on their SAME installed Plan.
/// The caller retains physical readers and the separately quoted loop controls
/// through execution/failure cleanup. This neither starts a Source nor claims
/// a Run, and never skips a task selected by a caller-supplied index.
pub fn execute_installed_captured_local_tasks_guarded(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  setup : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  captures : Array[@row_source_host.RowSourceCapture],
  finalization_quantum : Int32,
  max_finalization_rounds : Int32,
  require_current : () -> Bool,
  scheduled_model~ : LocalScheduledModelDriver? = None,
  drive_task~ : ((Int32, @local_driver.LocalManagedDispatchOperations[Int32]) -> Result[
    Unit,
    LocalValuesExecutionIssue,
  ])? = None,
  cleanup_ready~ : (() -> Bool)? = None,
) -> Result[LocalValuesExecution, LocalValuesExecutionFailure] {
  let run = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(setup),
  )
  guard owner.captured_preparation is Some(plan) &&
    captures.length() == plan.captures.length() &&
    captures.length() == @strategy.graph_captured_prefix(plan.graph) &&
    !captures.is_empty() else {
    return Err(failed_local_values_execution(UnsupportedGraph))
  }
  // Snapshot only the bounded reference vector, before any Source/current
  // callback. Its actual allocation is in this entry's existing control quote;
  // rows, readers and acquisition originals are borrowed, never reconstructed.
  let captures = captures.copy()
  guard installed_captured_local_tasks_current(
    owner, plan, prepared, request, run, captures,
  ) else {
    return Err(failed_local_values_execution(UnsupportedGraph))
  }
  // Retain the finite input snapshot; each callback-return check binds every
  // entry again to the Plan/read/DAG originals before dispatch or publication.
  let current = () => {
    require_current() &&
    installed_captured_local_tasks_current(
      owner, plan, prepared, request, run, captures,
    )
  }
  execute_local_tasks_guarded(
    setup,
    finalization_quantum,
    max_finalization_rounds,
    current,
    first=@strategy.graph_captured_prefix(plan.graph),
    scheduled_model~,
    drive_task~,
    cleanup_ready~,
    captured_source=Some(plan),
  )
}

///|
fn execute_local_tasks_guarded(
  setup : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  finalization_quantum : Int32,
  max_finalization_rounds : Int32,
  require_current : () -> Bool,
  first~ : Int32,
  scheduled_model~ : LocalScheduledModelDriver? = None,
  drive_task~ : ((Int32, @local_driver.LocalManagedDispatchOperations[Int32]) -> Result[
    Unit,
    LocalValuesExecutionIssue,
  ])? = None,
  cleanup_ready~ : (() -> Bool)? = None,
  retained_effect~ : @strategy.CapturedEffectRunDAG? = None,
  whole_source~ : ClientInstalledManagedCapturePlan? = None,
  on_first_compute_yield~ : (() -> Unit)? = None,
  captured_source~ : ClientInstalledManagedCapturePlan? = None,
  prepare_task~ : ((Int32, LocalTaskPreparation) -> Result[
    Unit,
    LocalValuesExecutionIssue,
  ])? = None,
) -> Result[LocalValuesExecution, LocalValuesExecutionFailure] {
  prepare_local_tasks_guarded(
    setup,
    finalization_quantum,
    max_finalization_rounds,
    require_current,
    finish_local_values_execution,
    first~,
    prepare_source_receipt=(_, _) => Ok(None),
    scheduled_model~,
    drive_task~,
    cleanup_ready~,
    retained_effect~,
    whole_source~,
    on_first_compute_yield~,
    captured_source~,
    prepare_task~,
  ).bind(drive_local_task_execution_scope)
}

///|
/// Address of a pending physical acquisition in the original checked Plan.
pub struct ClientInstalledPendingSourceSlot {
  occurrence : Int32
  task : Int32
  subject : @checked.SourceExecutionSubject
}

///|
/// Lend a Model input's checked coordinates to its existing physical Read.
/// This borrows the backed Plan before a Model starts, without opening a task.
pub fn installed_model_source_slot(
  owner : ClientInstalledManagedRun,
  request : @publication_host.ClientRequestIdentity,
  prepared : @publication_host.PreparedClientProgram,
  occurrence : Int32,
) -> ClientInstalledPendingSourceSlot? {
  guard owner.captured_preparation is Some(plan) &&
    plan.direct_occurrences is Some(direct) &&
    installed_managed_source_occurrence(owner, prepared, request, occurrence)
    is Ok((_, _, task)) &&
    @publication_host.client_direct_acquisition_occurrence_subject(
      direct, occurrence,
    )
    is Some(subject) else {
    return None
  }
  Some({ occurrence, task, subject, })
}

///|
/// The terminal prefix consumes the same checked acquisition coordinates as
/// the scheduled Source task, without constructing an unused scheduler.
pub fn installed_terminal_source_slot(
  owner : ClientInstalledManagedRun,
  request : @publication_host.ClientRequestIdentity,
  prepared : @publication_host.PreparedClientProgram,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  occurrence : Int32,
) -> ClientInstalledPendingSourceSlot? {
  guard terminal_serialization_run_matches(
      owner, request, prepared, compiled, definition,
    ) &&
    owner.captured_preparation is Some(plan) &&
    plan.direct_occurrences is Some(direct) &&
    @publication_host.client_direct_acquisition_occurrence_at(
      direct, occurrence,
    )
    is Some((_, _, task)) &&
    @publication_host.client_direct_acquisition_occurrence_subject(
      direct, occurrence,
    )
    is Some(subject) else {
    return None
  }
  Some({ occurrence, task, subject, })
}

///|
/// The keyed lookup borrows the original Direct capture at its receiving task.
pub(all) struct ClientInstalledPendingKeyedInput {
  acquisition : @publication_host.ClientKeyedAcquisition
  compiled : @publication_host.ClientCompiledRun
  definition : @publication.PublicationContract
  retain_cleanup : (() -> Bool) -> Unit
  yield_turn : async () -> Bool noraise
  receive : async (
    @publication_host.ClientKeyedLeftRead,
    Array[@row_source_host.RowSourceCapture],
    @resources.Ledger,
  ) -> Result[
    @publication_host.ClientKeyedLookupInput,
    LocalValuesExecutionIssue,
  ] noraise
  refuse : (@publication_host.ClientKeyedRequestIssue) -> LocalValuesExecutionIssue
}

///|
/// The selected task receives either its original RowRun or a borrowed
/// input whose provider retains the original Holding through cleanup.
pub(all) enum ClientInstalledPendingCapture {
  OriginalRows(@row_source_host.RowSourceCapture)
  BorrowedInput(
    @planning.QueryRequirement,
    @query.CapturedInputSource,
    @resources.Holding,
  )
}

///|
/// The common task scope selects both the acquisition and the Compute that
/// can consume it. The physical port borrows the same managed Run and Ledger
/// to acquire the selected slot. Completion uses that slot's original Read.
pub fn prepare_installed_pending_source_scope(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  setup : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  finalization_quantum : Int32,
  max_finalization_rounds : Int32,
  require_current : () -> Bool,
  acquire : async (
    ClientInstalledPendingSourceSlot,
    ClientInstalledManagedRun,
    @resources.Ledger,
  ) -> Result[ClientInstalledPendingCapture, LocalValuesExecutionIssue] noraise,
  refuse_capture : (ClientInstalledPendingCaptureIssue) -> LocalValuesExecutionIssue,
  capture_received~ : (() -> Result[Unit, LocalValuesExecutionIssue])? = None,
  cleanup_ready~ : (() -> Bool)? = None,
  on_first_compute_yield~ : (() -> Unit)? = None,
  keyed~ : ClientInstalledPendingKeyedInput?,
  scheduled_model~ : LocalScheduledModelDriver?,
  prepare_task~ : ((Int32, LocalTaskPreparation) -> Result[
    Unit,
    LocalValuesExecutionIssue,
  ])?,
  carrier_storage~ : ((Int32) -> LocalCarrierSnapshotStorage?)? = None,
  select_placed~ : InstalledPlacedValuesSelection? = None,
  observe_placed~ : InstalledPlacedValuesObservation? = None,
  compute~ : LocalCapturedCompute? = None,
) -> Result[
  LocalValuesTaskExecutionScope[LocalValuesExecution],
  LocalValuesExecutionFailure,
] {
  let run = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(setup),
  )
  guard owner.captured_preparation is Some(plan) &&
    physical_equal(plan.prepared, prepared) &&
    physical_equal(plan.request, request) &&
    owner.source_free_captured is Some(original) &&
    physical_equal(original, run) &&
    physical_equal(plan.graph, @strategy.captured_dag_graph(run)) &&
    plan.graph.bound_source_decisions() is Ok(decisions) else {
    return Err(failed_local_values_execution(UnsupportedGraph))
  }
  let deferred_queries : Map[Int32, ClientInstalledPendingCapture] = Map([])
  let receive = async fn(
    task,
    acquisition,
    decision : @graph.SourceDecision,
  ) noraise {
    guard decision.direct_read_index() is Some(occurrence) else {
      return Err(UnsupportedGraph)
    }
    let (first, receives) = match decision.delivery {
      @graph.Completed(port, _) => (port.task, port.task == task)
      @graph.Supply(ports) | @graph.OrderedCandidate({ supply: ports, .. }) => {
        guard ports.get(0) is Some(port) else { return Err(UnsupportedGraph) }
        (port.consumer, ports.iter().any(port => port.consumer == task))
      }
      @graph.Lookup(_, _, _) => return Err(UnsupportedGraph)
    }
    let saved = match deferred_queries.get(occurrence) {
      Some(_) as retained => retained
      None =>
        installed_pending_source_capture_original(owner, occurrence).map(capture => {
          OriginalRows(capture)
        })
    }
    let receipt = match saved {
      Some(original) => Ok(original)
      None => {
        // Only a previously unopened Read can enter the physical provider.
        // When the Model needs evidence first, keep the real Task coordinate.
        guard (task == first || !receives) &&
          owner.reads.get(occurrence) is Some(None) else {
          return Err(refuse_capture(PendingCaptureRead))
        }
        let subject = @checked.source_execution_subject(decision.original)
        let slot = { occurrence, task: first, subject, }
        acquire(slot, owner, @strategy.captured_dag_ledger(run))
      }
    }
    let completed = receipt.bind(receipt => {
      if receives {
        complete_installed_pending_source_capture(
          owner, run, task, acquisition, receipt,
        )
        .map(_ => deferred_queries.remove(occurrence))
        .map_err(refuse_capture)
      } else {
        // A Model can require the original Source evidence before the Source
        // has a ready consumer. Retain the receipt without committing that Task.
        if !require_current() {
          return Err(Fenced)
        }
        check_installed_pending_source_receipt(owner, run, acquisition, receipt)
        .map(checked => {
          checked.retain_original()
          if receipt is BorrowedInput(_, _, _) {
            deferred_queries[occurrence] = receipt
          }
        })
        .map_err(refuse_capture)
      }
    })
    completed.bind(_ => {
      if !require_current() {
        return Err(Fenced)
      }
      let receipt = if receives && @strategy.captured_task_completed(run, task) {
        let generation = @strategy.captured_dag_generation(run)
        ReceivedTask(() => {
          @strategy.captured_dag_generation(run) == generation &&
          @strategy.captured_task_completed(run, task)
        })
      } else {
        InputsSupplied
      }
      match capture_received {
        Some(record) if saved is None => record().map(_ => receipt)
        _ => Ok(receipt)
      }
    })
  }
  let whole = !plan.whole_sources.is_empty()
  let receive_lookup = async fn(
    task,
    acquisition,
    decision : @graph.SourceDecision,
    borrow_managed,
  ) noraise {
    guard keyed is Some(input) &&
      decision.delivery is @graph.Lookup(port, binding, _) &&
      port.consumer == task &&
      physical_equal(
        @publication_host.client_keyed_acquisition_check(input.acquisition),
        decision.original,
      ) &&
      decisions.lookup_left_acquisitions(acquisition) is Some(left_acquisitions) else {
      return Err(UnsupportedGraph)
    }
    let left_target = @sourceviews.keyed_join_left(binding.join)
    let captures = Array(capacity=left_acquisitions.length())
    let mut direct_left = None
    for number in left_acquisitions {
      guard decisions.at(number) is Some(dependency) &&
        dependency.direct_read_index() is Some(index) &&
        installed_pending_source_capture_original(owner, index) is Some(capture) else {
        return Err(UnsupportedGraph)
      }
      captures.push(capture)
      if dependency.delivery is @graph.Completed(completed, _) &&
        completed.target == left_target &&
        @checked.source_execution_subject(dependency.original).stage ==
        binding.stage &&
        @strategy.captured_task_completed(run, completed.task) {
        direct_left = Some(capture)
      }
    }
    let left = match direct_left {
      Some(capture) =>
        @row_source_host.row_capture_source(capture)
        .map_err(_ => UnsupportedGraph)
        .bind(source => {
          @publication_host.prepare_client_keyed_capture_left_read(
            input.acquisition,
            source,
            plan.capacity_plan.execution.rows.operation_entries,
            Int32::min(
              @publication_host.prepared_client_values_sequence_limits(prepared).max_name_bytes,
              plan.capacity_plan.measurement.max_bytes,
            ),
          ).map_err(input.refuse)
        })
      None =>
        drive_installed_query_keyed_prefix(
          owner, plan, run, acquisition, input, captures, borrow_managed, require_current,
        )
    }
    guard left is Ok(left) else { return left.map(_ => InputsSupplied) }
    let lookup = (input.receive)(
      left,
      captures,
      @strategy.captured_dag_ledger(run),
    )
    lookup.bind(value => {
      @publication_host.complete_client_keyed_lookup_dag_input(
        value, run, acquisition,
      )
      .map(_ => InputsSupplied)
      .map_err(input.refuse)
    })
  }
  let prepare_source_receipt = fn(task, borrow_managed) {
    guard plan.graph.task_source_decisions(task) is Ok(receiving) else {
      return Err(UnsupportedGraph)
    }
    let model = plan.compilation is Some(@publication_host.Tasks(compilation)) &&
      compilation.infers.any(component => {
        @publication_host.client_infer_occurrence_coordinates(
          component.occurrence,
        ).0 ==
        task
      })
    let unfilled = (port : @graph.LocalInputSlot) => {
      port.consumer == task &&
      !@strategy.captured_task_has_prepared_supplied_input(
        run,
        task,
        port.input,
      )
    }
    let needs_model_receipt = (decision : @graph.SourceDecision) => {
      guard model && decision.direct_read_index() is Some(occurrence) else {
        return false
      }
      if decision.delivery is @graph.Completed(port, _) &&
        @strategy.captured_task_completed(run, port.task) {
        return false
      }
      !deferred_queries.contains(occurrence) &&
      !(owner.reads.get(occurrence) is Some(Some(read)) &&
      read.capture is Some(_))
    }
    let needs_receipt = acquisition => {
      guard decisions.at(acquisition) is Some(decision) else { return true }
      match decision.delivery {
        @graph.Completed(port, _) =>
          (port.task == task && !@strategy.captured_task_completed(run, task)) ||
          needs_model_receipt(decision)
        @graph.Supply(ports) | @graph.OrderedCandidate({ supply: ports, .. }) =>
          ports.iter().any(unfilled) || needs_model_receipt(decision)
        @graph.Lookup(port, _, _) => unfilled(port)
      }
    }
    let lookup_receipt = acquisition => {
      needs_receipt(acquisition) &&
      decisions.at(acquisition)
      is Some({ delivery: @graph.Lookup(_, _, _), .. })
    }
    let pending_receipts = () => {
      if model {
        // The existing Run commits its Direct Source evidence before any
        // Model egress. Use the same receiver and nominal inventory order.
        decisions
        .direct_acquisitions()
        .concat(receiving.iter().filter(lookup_receipt))
      } else {
        receiving.iter()
      }
    }
    if !pending_receipts().any(needs_receipt) {
      return Ok(None)
    }
    Ok(
      Some(async fn() noraise {
        let order = if model {
          pending_receipts()
        } else if receiving.iter().find_first(lookup_receipt) is Some(selected) {
          guard decisions.lookup_left_acquisitions(selected) is Some(left) else {
            return Err(UnsupportedGraph)
          }
          // Only the selected Lookup's own left Sources precede it. A
          // different Task's output remains an ordinary dependency edge.
          let needed = acquisition => {
            left.iter().any(original => original == acquisition)
          }
          receiving
          .iter()
          .filter(needed)
          .concat([selected].iter())
          .concat(
            receiving
            .iter()
            .filter(acquisition => {
              acquisition != selected && !needed(acquisition)
            }),
          )
        } else {
          pending_receipts()
        }
        let pending = order.filter(needs_receipt)
        let mut received = false
        for acquisition in pending {
          if received && !require_current() {
            return Err(Fenced)
          }
          received = true
          guard decisions.at(acquisition) is Some(decision) else {
            return Err(UnsupportedGraph)
          }
          let result = match decision.delivery {
            @graph.Lookup(_, _, _) =>
              receive_lookup(task, acquisition, decision, borrow_managed)
            @graph.Completed(_, _)
            | @graph.Supply(_)
            | @graph.OrderedCandidate(_) => receive(task, acquisition, decision)
          }
          match result {
            Ok(InputsSupplied) => ()
            Ok(ReceivedTask(_) as receipt) => {
              guard pending.next() is None else { return Err(UnsupportedGraph) }
              return Ok(receipt)
            }
            Err(issue) => return Err(issue)
          }
        }
        Ok(InputsSupplied)
      }),
    )
  }
  prepare_local_tasks_guarded(
    setup,
    finalization_quantum,
    max_finalization_rounds,
    require_current,
    if compute is Some(_) {
      finish_captured_compute_execution
    } else {
      finish_local_values_execution
    },
    first=@strategy.graph_captured_prefix(plan.graph),
    whole_source=if whole { Some(plan) } else { None },
    captured_source=if whole { None } else { Some(plan) },
    cleanup_ready~,
    on_first_compute_yield~,
    prepare_source_receipt~,
    scheduled_model~,
    prepare_task~,
    carrier_storage~,
    select_placed~,
    observe_placed~,
    compute~,
  )
}

///|
/// The original task table stays live across advances and Result selection.
struct LocalValuesTaskExecutionScope[Output] {
  run : @strategy.CapturedDAG
  retained_results : (Ref[Bool], (Int32) -> ValuesResultRead?)?
  first : Int32
  count : Int32
  prepare_original : (Int32?) -> Result[
    LocalComputeTaskPlan?,
    LocalValuesExecutionFailure,
  ]
  completion_confirmed : () -> Bool
  finish_original : () -> Result[Output, LocalValuesExecutionFailure]
  refuse_original : (LocalValuesExecutionIssue) -> LocalValuesExecutionFailure
}

///|
priv struct LocalComputeTaskPlan {
  index : Int32
  await_inputs : (async () -> Result[
    LocalValuesInputReceipt,
    LocalValuesExecutionIssue,
  ] noraise)?
  start_original : () -> Result[
    LocalValuesPreparedTask?,
    LocalValuesExecutionFailure,
  ]
}

///|
/// The exact started operation stays in the task table throughout Compute.
/// Hosts may drive its physical steps before completing the original Task.
priv struct LocalValuesPreparedTask {
  advance_compute_original : (Int32) -> Result[
    LocalValuesComputeTurn,
    LocalValuesExecutionIssue,
  ]
  finalization : LocalValuesTaskFinalization?
  complete_original : () -> Result[Unit, LocalValuesExecutionFailure]
  current : () -> Bool
  refuse : (LocalValuesExecutionIssue) -> LocalValuesExecutionFailure
}

///|
priv struct LocalValuesTaskFinalization {
  rounds : Int32
  observe_between_rounds : Bool
  prepare : () -> Result[Bool, LocalValuesExecutionFailure]
  advance : () -> Result[
    @local_driver.LocalManagedAdvance,
    LocalValuesExecutionFailure,
  ]
}

///|
fn LocalValuesPreparedTask::finalize(
  self : Self,
) -> Result[Unit, LocalValuesExecutionFailure] {
  if self.finalization is Some(work) {
    let pending = match (work.prepare)() {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if !(self.current)() {
      return Err((self.refuse)(Fenced))
    }
    if pending {
      let mut complete = false
      // Keep the physical slices and bound; observe durable cancellation
      // at the same work interval as the preceding Whole File handoff.
      let interval = whole_file_current_work().to_int64()
      let mut remaining = interval
      for _ in 0..<work.rounds {
        if work.observe_between_rounds && remaining <= 0L {
          if !(self.current)() {
            return Err((self.refuse)(Fenced))
          }
          remaining = interval
        }
        let progress = match (work.advance)() {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        if progress.complete {
          complete = true
          break
        }
        if progress.work <= 0L {
          break
        }
        if work.observe_between_rounds {
          remaining -= progress.work
        }
      }
      if !(self.current)() {
        return Err((self.refuse)(Fenced))
      }
      if !complete {
        return Err((self.refuse)(FinalizationLimit))
      }
    }
  }
  (self.complete_original)()
}

///|
fn LocalValuesPreparedTask::poll_compute(
  self : Self,
  quantum : Int32,
) -> Result[LocalValuesComputeTurn, LocalValuesExecutionFailure] {
  if !(self.current)() {
    return Err((self.refuse)(Fenced))
  }
  match (self.advance_compute_original)(quantum) {
    Ok(progress) => Ok(progress)
    Err(issue) => Err((self.refuse)(issue))
  }
}

///|
/// Both drivers finish the same completed Compute under the current scope.
fn LocalValuesPreparedTask::finish_compute(
  self : Self,
) -> Result[Unit, LocalValuesExecutionFailure] {
  if !(self.current)() {
    return Err((self.refuse)(Fenced))
  }
  self.finalize()
}

///|
fn[Output] prepare_local_tasks_guarded(
  setup : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  finalization_quantum : Int32,
  max_finalization_rounds : Int32,
  require_current : () -> Bool,
  finish : (
    @strategy.CapturedDAG,
    Ref[Bool],
    () -> Bool,
    ((Int32) -> ValuesResultRead?, () -> Bool),
    Int32,
  ) -> Result[Output, LocalValuesExecutionIssue],
  first~ : Int32,
  drive_task~ : ((Int32, @local_driver.LocalManagedDispatchOperations[Int32]) -> Result[
    Unit,
    LocalValuesExecutionIssue,
  ])? = None,
  relation_commit~ : ((Int32) -> ((
    @execution.ManagedCompletedOutput[Int32],
    @execution.CompletedOutput?,
  ) -> Unit)?)? = None,
  cleanup_ready~ : (() -> Bool)? = None,
  scheduled_model~ : LocalScheduledModelDriver? = None,
  retained_effect~ : @strategy.CapturedEffectRunDAG? = None,
  whole_source~ : ClientInstalledManagedCapturePlan? = None,
  on_first_compute_yield~ : (() -> Unit)? = None,
  captured_source~ : ClientInstalledManagedCapturePlan? = None,
  prepare_task~ : ((Int32, LocalTaskPreparation) -> Result[
    Unit,
    LocalValuesExecutionIssue,
  ])? = None,
  prepare_source_receipt~ : (Int32, @strategy.CapturedManagedRelationRead) -> Result[
    (async () -> Result[LocalValuesInputReceipt, LocalValuesExecutionIssue] noraise)?,
    LocalValuesExecutionIssue,
  ],
  carrier_storage~ : ((Int32) -> LocalCarrierSnapshotStorage?)? = None,
  select_placed~ : InstalledPlacedValuesSelection? = None,
  observe_placed~ : InstalledPlacedValuesObservation? = None,
  compute~ : LocalCapturedCompute? = None,
) -> Result[LocalValuesTaskExecutionScope[Output], LocalValuesExecutionFailure] {
  if finalization_quantum <= 0 || max_finalization_rounds <= 0 {
    return Err(failed_local_values_execution(InvalidLimits))
  }
  let run = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(setup),
  )
  let graph = @strategy.captured_dag_graph(run)
  let count = @strategy.graph_task_count(graph)
  // Do not size the retained task table from an unsupported graph. Stopping
  // this original run is still its caller-owned cleanup, not another attempt.
  let first_pending = @strategy.next_captured_task(run)
    .map(task => Int32::min(first, task))
    .unwrap_or(first)
  if count < first ||
    (count == first && (compute is None || first_pending == first)) {
    let cleanup = () => {
      cleanup_ready.map(ready => ready()).unwrap_or(true) &&
      close_local_values_tasks(run, [])
    }
    return Err({
      issue: UnsupportedGraph,
      task: None,
      cleanup,
      cleaned: cleanup(),
    })
  }
  if retained_effect is Some(_) &&
    !@strategy.bind_captured_effect_input_current(run, require_current) {
    return Err(failed_local_values_execution(Fenced))
  }
  let tasks : Array[LocalValuesTaskExecution?] = Array::make(count, None)
  let placed : Map[Int32, PlacedValuesTaskOwner]? = select_placed.map(_ => {
    Map([])
  })
  let placed_result = (index : Int32) => {
    placed.bind(table => table.get(index)).bind(owner => owner.result)
  }
  let available = Ref(true)
  let current = () => available.val && require_current() && available.val
  // Open task outputs share the Run's lifetime. The last acknowledged Local
  // consumer can close an individual producer's original retention port.
  let retained = () => available.val
  // The same cleanup closure retains the tasks on either exit. A Host pause
  // can fail to restore the physical Compute scope before disposal.
  let cleanup = () => {
    cleanup_ready.map(ready => ready()).unwrap_or(true) &&
    close_local_values_tasks(run, tasks, placed?)
  }
  let reject_with_task = fn(
    issue : LocalValuesExecutionIssue,
    task : Int32?,
  ) -> LocalValuesExecutionFailure {
    available.val = false
    { issue, task, cleanup, cleaned: cleanup(), }
  }
  let reject = issue => reject_with_task(issue, None)
  if !current() {
    return Err(reject(Fenced))
  }
  let continuation = retained_effect is Some(original) &&
    physical_equal(@strategy.captured_effect_run_dag(original), run) &&
    @strategy.graph_program_has_effects(graph)
  // A captured plan may start with Compute before a later Query receipt.
  // The source-free entry still requires a graph with no external inputs.
  let supplied_whole = whole_source is Some(_)
  if @strategy.graph_captured_prefix(graph) != first ||
    (
      !continuation &&
      (
        (
          first == 0 &&
          !supplied_whole &&
          captured_source is None &&
          !@strategy.graph_source_free_inputs_complete(graph)
        ) ||
        @strategy.graph_program_has_effects(graph) ||
        @strategy.next_captured_task(run) != Some(first_pending)
      )
    ) {
    return Err(reject(UnsupportedGraph))
  }
  guard @builtin.configured_local_module(
      @builtin.configured_host_modules(setup),
    )
    is Some(installed) else {
    return Err(reject(MissingLocalModule))
  }
  let start_original = fn(
    expected : Int32?,
  ) -> Result[LocalValuesPreparedTask?, LocalValuesExecutionFailure] {
    if !current() {
      return Err(reject(Fenced))
    }
    // This entry starts the exact managed candidate below. The installed
    // fallback estimator belongs to the legacy prepare-next-task boundary;
    // its full materializing envelope cannot preflight this managed request.
    // The retained Model can have completed intermediate tasks already. None
    // only ends dispatch here; the original Result output is still required.
    if continuation && @strategy.next_captured_task(run) is None {
      return Ok(None)
    }
    guard @strategy.next_captured_task(run) is Some(index) &&
      (expected is None || expected == Some(index)) &&
      index >= first &&
      index < count &&
      tasks[index] is None &&
      @strategy.graph_task_owner(graph, index) is Some(_) else {
      return Err(reject(UnsupportedGraph))
    }
    let reject_task = issue => reject_with_task(issue, Some(index))
    if prepare_task is Some(prepare) {
      let original : LocalTaskPreparation = {
        run,
        task: index,
        tasks,
        available,
      }
      match prepare(index, original) {
        Ok(_) => ()
        Err(issue) => return Err(reject(issue))
      }
      if !current() || @strategy.next_captured_task(run) != Some(index) {
        return Err(reject(Fenced))
      }
    }
    if compute is Some(selected_compute) {
      let selected = (selected_compute.select)(index, producer => {
        guard tasks.get(producer) is Some(Some(task)) &&
          task.completed is Some(completed) &&
          (task.operations.publication_output)(completed) is Some(output) else {
          return None
        }
        Some((completed, output))
      })
      match selected {
        Err(issue) => return Err(reject_task(issue))
        Ok(Some(advance)) =>
          return Ok(
            Some(
              local_cooperative_task_with_progress(
                run, index, current, reject_task, advance,
              ),
            ),
          )
        Ok(None) => ()
      }
    }
    // Keep carrier custody with the installed Store through finalization.
    let snapshot = carrier_storage.bind(storage => storage(index))
    let carrier_path = @local_driver.local_dispatch_next_carrier_path(installed)
    if carrier_path && snapshot is None {
      return Err(reject(UnsupportedGraph))
    }
    let producers = @strategy.captured_next_managed_producers(run)
    let inputs : Array[@local_driver.LocalManagedAvailableOutput[Int32]] = []
    let mut first_carrier_advance = false
    for input_index, producer in producers {
      if producer >= 0 &&
        @strategy.captured_next_task_has_prepared_input(run, input_index) {
        inputs.push(@local_driver.local_managed_captured_relation_input())
        continue
      }
      if producer == -1 &&
        @strategy.captured_task_has_prepared_supplied_input(
          run, index, input_index,
        ) {
        inputs.push(@local_driver.local_managed_supplied_relation_input())
        continue
      }
      if (continuation || compute is Some(_)) &&
        producer >= 0 &&
        producer < count &&
        tasks[producer] is None &&
        @strategy.captured_task_completed(run, producer) {
        // The common DAG binds the receiver to this exact original output.
        // This does not fabricate a ManagedCompletedOutput or its provider.
        inputs.push(@local_driver.local_managed_captured_relation_input())
        continue
      }
      if (supplied_whole && graph.is_capture_task(producer)) ||
        (first == 1 && producer == 0) ||
        (captured_source is Some(_) && producer >= 0 && producer < first) {
        inputs.push(@local_driver.local_managed_captured_relation_input())
        continue
      }
      if placed_result(producer) is Some(result) {
        inputs.push(
          @local_driver.local_managed_relation_output(result.completed),
        )
        continue
      }
      guard producer >= first &&
        producer < count &&
        tasks[producer] is Some(task) else {
        return Err(reject(MissingOutput))
      }
      if task.completed is Some(output) {
        inputs.push(@local_driver.local_managed_relation_output(output))
      } else if (task.operations.completed_carrier_input)() is Some(output) {
        inputs.push(output)
        first_carrier_advance = true
      } else {
        return Err(reject(MissingOutput))
      }
    }
    let obligations = match configured_local_next_managed_obligations(setup) {
      Ok(value) => value
      Err(_) => return Err(reject(Driver(Configuration(InvalidLimits))))
    }
    // Prepare one Local candidate with the received inputs. No provider or
    // output starts until the driver chooses where to run this slot.
    let local_preparation = @local_driver.prepare_local_managed_dispatch_with_outputs(
      installed, inputs, obligations, 0L,
    )
    if select_placed is Some(select) && placed is Some(table) {
      let local_estimate = match local_preparation {
        Ok(Some(candidate)) =>
          Some(
            @local_driver.local_managed_dispatch_duration(candidate)
            .map(milliseconds => @cost.DurationEstimate::Complete(milliseconds))
            .unwrap_or(@cost.Unknown),
          )
        Ok(None) | Err(Configuration(CommonInputRows)) => None
        Err(issue) => return Err(reject_task(Driver(issue)))
      }
      match select(index, local_estimate) {
        Err(issue) => return Err(reject(issue))
        Ok(None) => ()
        Ok(Some(physical)) => {
          let owner : PlacedValuesTaskOwner = {
            physical,
            result: None,
            yield_before_observation: false,
          }
          table[index] = owner
          if !current() || @strategy.next_captured_task(run) != Some(index) {
            return Err(reject(Fenced))
          }
          return Ok(
            Some(
              local_cooperative_task_with_progress(
                run,
                index,
                current,
                reject,
                _ => Ok(owner.advance(run, index)),
              ),
            ),
          )
        }
      }
    }
    let prepared = match local_preparation {
      Ok(Some(value)) => value
      Ok(None) => return Err(reject(UnsupportedGraph))
      Err(issue) => return Err(reject_task(Driver(issue)))
    }
    if !current() {
      return Err(reject(Fenced))
    }
    // The same original Source-free Host has one selected Local module.
    // Commit its actual managed candidate only after preparing this next
    // Task with its real inputs; no whole-Run future DATA reservation is
    // needed. The start boundary still admits its complete simultaneous cost.
    if continuation ||
      first == 0 ||
      supplied_whole ||
      captured_source is Some(_) {
      match
        @strategy.select_captured_managed_registration(
          run,
          index,
          @local_driver.local_dispatch_registration(installed),
        ) {
        Ok(_) => ()
        Err(issue) => return Err(reject(Driver(Execution(issue))))
      }
    }
    let operations = match
      @local_driver.start_local_managed_dispatch_node(
        prepared,
        on_relation_commit=relation_commit.bind(select => select(index)),
        retained_relation=snapshot
          .map(port => port.required_relation)
          .unwrap_or(false),
      ) {
      Ok(value) => value
      Err(issue) => return Err(reject_task(Driver(issue)))
    }
    // Retain actual operations before the next current callback can fail.
    let task : LocalValuesTaskExecution = {
      operations,
      settled: false,
      completed: None,
    }
    tasks[index] = Some(task)
    if !current() {
      return Err(reject(Fenced))
    }
    if !operations.retained_inputs.is_empty() {
      return Err(reject(UnsupportedGraph))
    }
    for transfer in operations.inputs {
      if !current() {
        return Err(reject(Fenced))
      }
      let input = transfer.graph_input
      guard producers.get(input) is Some(producer) else {
        return Err(reject(MissingOutput))
      }
      let (output, initialize, copy_row) = match tasks.get(producer) {
        Some(Some(original)) if original.completed is Some(output) =>
          (
            output,
            () => {
              (original.operations.transfer_original_row)(transfer, None).map_err(issue => {
                  Driver(issue)
                },
              )
            },
            row => {
              (original.operations.transfer_original_row)(transfer, Some(row)).map_err(issue => {
                  Driver(issue)
                },
              )
            },
          )
        _ => {
          guard placed_result(producer) is Some(original) else {
            return Err(reject(MissingOutput))
          }
          (
            original.completed,
            () => Ok(()),
            row => {
              (original.output_row)(row).bind(wire => {
                (transfer.append)(wire).map_err(issue => Driver(issue))
              })
            },
          )
        }
      }
      guard @execution.managed_producer_read_matches_reference(
        transfer.input,
        @execution.managed_completed_reference(output),
      ) else {
        return Err(reject(MissingOutput))
      }
      // Borrow the immutable predecessor in the original transfer slices.
      // A durable observation follows its own completed-work budget.
      let rows = @execution.managed_completed_output_row_count(output)
      if rows > 0 {
        match initialize() {
          Ok(_) => ()
          Err(issue) => return Err(reject(issue))
        }
      }
      let shared = if rows > 0 &&
        !continuation &&
        tasks.get(producer) is Some(Some(_)) {
        let mut fenced = false
        match
          @local_driver.share_local_managed_original_input(transfer, () => {
            fenced = !current()
            !fenced
          }) {
          Ok(value) => value
          Err(_) if fenced => return Err(reject(Fenced))
          Err(issue) => return Err(reject_task(Driver(issue)))
        }
      } else {
        false
      }
      let transfer_quantum = if supplied_whole {
        finalization_quantum
      } else {
        rows
      }
      let mut observed_at = 0
      for offset = (if shared { rows } else { 0 }); offset < rows; {
        let end = offset + Int32::min(transfer_quantum, rows - offset)
        for row in offset..<end {
          match copy_row(row) {
            Ok(_) => ()
            Err(issue) => return Err(reject(issue))
          }
        }
        if !available.val {
          return Err(reject(Fenced))
        }
        if end < rows && end - observed_at >= whole_file_current_work() {
          if !current() {
            return Err(reject(Fenced))
          }
          observed_at = end
        }
        continue end
      }
      if !current() {
        return Err(reject(Fenced))
      }
      match (transfer.finish)() {
        Ok(_) => ()
        Err(issue) => return Err(reject_task(Driver(issue)))
      }
      if !current() {
        return Err(reject(Fenced))
      }
    }
    // The selected Host may advance this one task across physical pauses.
    // Finalization below still requires these operations' actual completion.
    let mut observe = if supplied_whole { on_first_compute_yield } else { None }
    let advance_task = quantum => {
      match drive_task {
        None => {
          // Give control a turn after the verified carrier handoff and the
          // first bounded slice of its consumer. Later slices use the full
          // scheduler quantum, as do tasks with only Relation inputs.
          let slice = if first_carrier_advance {
            first_carrier_advance = false
            Int32::min(quantum, 1024)
          } else {
            quantum
          }
          let progress = advance_local_compute_turn(
            operations.advance,
            slice,
            observe is Some(_),
          )
          if progress is Ok(ComputeNextTurn) && observe is Some(call) {
            observe = None
            call()
          }
          progress
        }
        Some(drive) => {
          let fenced = Ref(false)
          let enter = () => {
            fenced.val = fenced.val || !current()
            !fenced.val
          }
          let guarded = @local_driver.guard_local_managed_compute_entry(
            operations,
            enter,
            observe_synchronous=supplied_whole,
          )
          let driven = drive(index, guarded)
          if fenced.val {
            Err(Fenced)
          } else {
            driven.map(_ => ComputeFinished)
          }
        }
      }
    }
    let prepare_finalization = () => {
      if (operations.carrier_material)() is Some(_) {
        guard snapshot is Some(port) else {
          return Err(reject(UnsupportedGraph))
        }
        let snapshot = match
          (operations.prepare_carrier_snapshot)(port.released) {
          Ok(value) => value
          Err(issue) => return Err(reject_task(Driver(issue)))
        }
        if snapshot is Some(original) {
          match (port.round_trip)(original, current) {
            Ok(_) => ()
            Err(issue) => return Err(reject(issue))
          }
        }
        return Ok(false)
      }
      if snapshot is Some(port) {
        match (operations.prepare_relation_snapshot)(port.released) {
          Ok(Some(snapshot)) =>
            match (port.round_trip_relation)(snapshot, current) {
              Ok(_) => ()
              Err(issue) => return Err(reject(issue))
            }
          Ok(None) => ()
          Err(issue) => return Err(reject_task(Driver(issue)))
        }
      }
      (operations.prepare_finalization)(
        index,
        operations.storage_bytes,
        retained,
      )
      .map(_ => true)
      .map_err(issue => reject_task(Driver(issue)))
    }
    let advance_finalization = () => {
      (operations.advance_finalization)(finalization_quantum).map_err(issue => {
        reject_task(Driver(issue))
      })
    }
    let commit_original = fn() -> Result[Unit, LocalValuesExecutionFailure] {
      match (operations.settle)() {
        Ok(_) => task.settled = true
        Err(issue) => return Err(reject_task(Driver(issue)))
      }
      if !current() {
        return Err(reject(Fenced))
      }
      if (operations.carrier_material)() is Some(_) {
        match (operations.complete_carrier)() {
          Ok(_) => ()
          Err(issue) => return Err(reject_task(Driver(issue)))
        }
      } else {
        task.completed = match
          (operations.complete)(index, operations.storage_bytes, retained) {
          Ok(value) => Some(value)
          Err(issue) => return Err(reject_task(Driver(issue)))
        }
      }
      if !current() {
        return Err(reject(Fenced))
      }
      if !continuation && !operations.inputs.is_empty() {
        @strategy.acknowledge_captured_local_relation_copies(
          run,
          index,
          operations.inputs,
          transfer => (transfer.graph_input, transfer.input),
        )
        // Completion acknowledges this consumer. Keep the established Model
        // restoration lifetimes and every physical cleanup that is still pending.
        for producer in producers {
          if tasks.get(producer) is Some(Some(original)) &&
            original.completed is Some(output) &&
            @strategy.close_consumed_captured_local_producer(
              run, producer, output,
            ) {
            (original.operations.close)()
            if finish_local_values_task_cleanup(original) {
              tasks[producer] = None
            }
          } else if placed is Some(table) &&
            table.get(producer) is Some(owner) &&
            owner.result is Some(output) &&
            @strategy.close_consumed_captured_local_producer(
              run,
              producer,
              output.completed,
            ) {
            (owner.physical.close)()
            reclaim_placed_values_task(placed, producer) |> ignore
          }
        }
      }
      if carrier_path {
        for producer in producers {
          if tasks.get(producer) is Some(Some(original)) &&
            (original.operations.completed_carrier_input)() is Some(_) &&
            @strategy.captured_local_carrier_release_ready(run, producer) {
            (original.operations.close)()
            if finish_local_values_task_cleanup(original) {
              tasks[producer] = None
            }
          }
        }
      }
      match compute {
        Some(selected) => (selected.complete_local)(index).map_err(reject_task)
        None => Ok(())
      }
    }
    let scheduled = scheduled_model.bind(select => select(index, operations))
    Ok(
      Some({
        advance_compute_original: quantum => {
          match scheduled {
            Some(advance) =>
              advance(quantum).map(local_values_model_compute_turn)
            None => advance_task(quantum)
          }
        },
        finalization: Some({
          rounds: max_finalization_rounds,
          observe_between_rounds: supplied_whole,
          prepare: prepare_finalization,
          advance: advance_finalization,
        }),
        complete_original: commit_original,
        current,
        refuse: reject_task,
      }),
    )
  }
  let lookup = (task : Int32) => {
    match tasks.get(task) {
      Some(Some(original)) => original.result_read()
      _ => placed_result(task)
    }
  }
  let finish_original = fn() -> Result[Output, LocalValuesExecutionFailure] {
    let result = match retained_effect {
      None => @strategy.graph_result_task(graph, 0).unwrap_or(count - 1)
      Some(original) =>
        // A Model introduces its own retained Result root. The Effect's primary
        // output is selected from its checked source ports, not that Model root.
        @strategy.captured_effect_run_source_at(original, 0)
        .map(@strategy.checked_effect_source_task)
        .unwrap_or(-1)
    }
    finish(run, available, require_current, (lookup, cleanup), result).map_err(
      reject,
    )
  }
  let borrow = borrow_local_model_predecessors(available, lookup)
  Ok({
    run,
    retained_results: Some((available, lookup)),
    first: first_pending,
    count,
    prepare_original: expected => {
      if !current() {
        return Err(reject(Fenced))
      }
      guard expected is Some(index) else {
        return if continuation {
          Ok(None)
        } else {
          Err(reject(UnsupportedGraph))
        }
      }
      let source_receipt = match prepare_source_receipt(index, borrow) {
        Ok(receipt) => receipt
        Err(issue) => return Err(reject(issue))
      }
      let await_inputs = if source_receipt is None && observe_placed is None {
        None
      } else {
        Some(async fn() noraise {
          if !current() {
            return Err(Fenced)
          }
          if source_receipt is Some(receive) {
            if carrier_storage is None &&
              @local_driver.local_dispatch_next_carrier_path(installed) {
              return Err(UnsupportedGraph)
            }
            match receive() {
              Ok(InputsSupplied) => ()
              Ok(ReceivedTask(confirmed)) =>
                return Ok(ReceivedTask(() => current() && confirmed()))
              Err(issue) => return Err(issue)
            }
          }
          if observe_placed is Some(observe) {
            // A supplied input may have suspended across cancellation.
            if !current() {
              return Err(Fenced)
            }
            observe(index)
          }
          Ok(InputsSupplied)
        })
      }
      Ok(
        Some({
          index,
          await_inputs,
          start_original: () => start_original(expected),
        }),
      )
    },
    completion_confirmed: () => @strategy.next_captured_task(run) is None,
    finish_original,
    refuse_original: reject,
  })
}

///|
/// Cleanup only the SAME retained Query prefix's original DAG ports, including
/// a failed Host binding that returned no setup. This neither retires Source
/// readers nor reports physical stop. Actual pending task/resource/pin custody
/// refuses completion; no current/availability callback can substitute for it.
pub fn retire_installed_query_capture_ports(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
) -> Bool {
  retire_installed_capture_ports(owner, prepared, request, false)
}

///|
/// Retire only the SAME complete-input DAG ports before original physical
/// Source children return. This is not a Source/reader/Host retirement ACK.
pub fn retire_installed_whole_source_ports(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
) -> Bool {
  retire_installed_capture_ports(owner, prepared, request, true)
}

///|
fn retire_installed_capture_ports(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  whole : Bool,
) -> Bool {
  guard owner.original is Some(original) &&
    physical_equal(original, owner) &&
    owner.captured_preparation is Some(plan) &&
    physical_equal(plan.prepared, prepared) &&
    physical_equal(plan.request, request) &&
    physical_equal(owner.request, request) &&
    owner.preparation is Some(PureManaged(_, original_prepared)) &&
    physical_equal(original_prepared, prepared) &&
    !@strategy.graph_program_has_effects(plan.graph) &&
    (if whole {
      !plan.whole_sources.is_empty() &&
      plan.direct_occurrences is Some(direct) &&
      @publication_host.client_direct_acquisition_occurrence_count(direct) ==
      plan.whole_sources.length() + plan.captures.length()
    } else {
      !plan.captures.is_empty() &&
      owner.reads.length() == installed_plan_source_count(plan)
    }) &&
    !owner.source_free_opening else {
    return false
  }
  match owner.source_free_captured {
    None => true
    Some(run) => {
      guard physical_equal(plan.graph, @strategy.captured_dag_graph(run)) &&
        owner.ledger is Some(ledger) &&
        physical_equal(ledger, @strategy.captured_dag_ledger(run)) else {
        return false
      }
      close_local_values_tasks(run, []) &&
      !@strategy.captured_task_retirement_pending(run) &&
      !@strategy.captured_task_boundary_cleanup_pending(run)
    }
  }
}

///|
fn advance_local_compute_turn(
  advance : (Int32) -> Result[
    @local_driver.LocalManagedAdvance,
    @local_driver.LocalDispatchIssue,
  ],
  quantum : Int32,
  observe_first : Bool,
) -> Result[LocalValuesComputeTurn, LocalValuesExecutionIssue] {
  // A provider can return after a single metadata step. Keep its poll
  // boundary, but spend at most the original turn's work before yielding.
  for remaining = quantum {
    let poll = match advance(remaining) {
      Err(issue) => break Err(Driver(issue))
      Ok(value) => value
    }
    let progress = local_values_compute_observation(poll)
    guard progress is Ok(ComputeNextTurn) else { break progress }
    if observe_first {
      break progress
    }
    if poll.work <= 0L || poll.work >= remaining.to_int64() {
      break progress
    }
    continue remaining - poll.work.to_int()
  }
}
