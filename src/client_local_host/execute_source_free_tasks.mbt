///|
/// Maximum completed row work between durable observations during Whole
/// File transfer. Acquisition uses the same budget for its bounded advances.
pub fn whole_file_current_work() -> Int32 {
  1024
}

///|
// Same original Local dispatch/task finalization, with retained outputs for
// every checked predecessor. There is no synthetic combined Program, another
// scheduler, Ledger, physical start or authorization decision here.
fn close_local_values_tasks(
  run : @strategy.CapturedDAG,
  tasks : Array[LocalValuesTaskExecution?],
) -> Bool {
  close_local_task_scope(
    run,
    0,
    @strategy.graph_task_count(@strategy.captured_dag_graph(run)),
    false,
    index => {
      if tasks.get(index) is Some(Some(task)) {
        (task.operations.close)()
      }
    },
    () => @strategy.stop_captured_dag(run),
    index => {
      match tasks.get(index) {
        Some(Some(task)) => finish_local_values_task_cleanup(task)
        _ => true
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
/// Execute a finite source-free ordinary Local graph on its already admitted
/// original Run. Each task is selected by that same DAG; managed predecessor
/// wire is admitted through the existing exact transfer bridge before Compute.
pub fn execute_source_free_local_tasks_guarded(
  setup : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  finalization_quantum : Int32,
  max_finalization_rounds : Int32,
  require_current : () -> Bool,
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
    drive_task~,
    cleanup_ready~,
  ).bind(drive_local_task_execution_scope)
}

///|
fn open_source_free_local_tasks_guarded(
  setup : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  finalization_quantum : Int32,
  max_finalization_rounds : Int32,
  require_current : () -> Bool,
  drive_task~ : ((Int32, @local_driver.LocalManagedDispatchOperations[Int32]) -> Result[
    Unit,
    LocalValuesExecutionIssue,
  ])? = None,
  cleanup_ready~ : (() -> Bool)? = None,
) -> Result[
  LocalValuesTaskExecutionScope[LocalValuesExecution],
  LocalValuesExecutionFailure,
] {
  prepare_local_tasks_guarded(
    setup,
    finalization_quantum,
    max_finalization_rounds,
    require_current,
    first=0,
    drive_task~,
    cleanup_ready~,
  )
}

///|
/// Execute the original task chain supplied by this retained Whole Source
/// Plan. Equal Graphs or a Host from another Run cannot replace its binding.
/// Source custody remains with the caller through execution and cleanup.
pub fn execute_installed_whole_source_values_guarded(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  setup : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  finalization_quantum : Int32,
  max_finalization_rounds : Int32,
  require_current : () -> Bool,
  drive_task~ : ((Int32, @local_driver.LocalManagedDispatchOperations[Int32]) -> Result[
    Unit,
    LocalValuesExecutionIssue,
  ])? = None,
  cleanup_ready~ : (() -> Bool)? = None,
  on_first_compute_yield~ : (() -> Unit)? = None,
  prepare_task~ : ((Int32, LocalWholeTaskPreparation) -> Result[
    Unit,
    LocalValuesExecutionIssue,
  ])? = None,
) -> Result[LocalValuesExecution, LocalValuesExecutionFailure] {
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
    !plan.whole_sources.is_empty() &&
    owner.source_free_captured is Some(original) &&
    physical_equal(original, run) &&
    physical_equal(plan.graph, @strategy.captured_dag_graph(run)) &&
    @strategy.source_inputs_dag_matches_original(
      plan.graph,
      @publication_host.prepared_client_graph(prepared),
    ) else {
    return Err(failed_local_values_execution(UnsupportedGraph))
  }
  execute_local_tasks_guarded(
    setup,
    finalization_quantum,
    max_finalization_rounds,
    require_current,
    first=0,
    drive_task~,
    cleanup_ready~,
    whole_source=Some(plan),
    on_first_compute_yield~,
    prepare_whole_task=prepare_task,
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
  if !physical_equal(run, @strategy.captured_effect_run_dag(captured)) ||
    !@strategy.graph_program_has_effects(@strategy.captured_dag_graph(run)) {
    return Err(failed_local_values_execution(UnsupportedGraph))
  }
  execute_local_tasks_guarded(
    setup,
    finalization_quantum,
    max_finalization_rounds,
    require_current,
    first=@strategy.graph_captured_prefix(@strategy.captured_dag_graph(run)),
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
  drive_task~ : ((Int32, @local_driver.LocalManagedDispatchOperations[Int32]) -> Result[
    Unit,
    LocalValuesExecutionIssue,
  ])? = None,
  cleanup_ready~ : (() -> Bool)? = None,
  retained_effect~ : @strategy.CapturedEffectRunDAG? = None,
  whole_source~ : ClientInstalledManagedCapturePlan? = None,
  on_first_compute_yield~ : (() -> Unit)? = None,
  captured_source~ : ClientInstalledManagedCapturePlan? = None,
  prepare_whole_task~ : ((Int32, LocalWholeTaskPreparation) -> Result[
    Unit,
    LocalValuesExecutionIssue,
  ])? = None,
) -> Result[LocalValuesExecution, LocalValuesExecutionFailure] {
  prepare_local_tasks_guarded(
    setup,
    finalization_quantum,
    max_finalization_rounds,
    require_current,
    first~,
    drive_task~,
    cleanup_ready~,
    retained_effect~,
    whole_source~,
    on_first_compute_yield~,
    captured_source~,
    prepare_whole_task~,
  ).bind(drive_local_task_execution_scope)
}

///|
fn drive_local_task_execution_scope(
  scope : LocalValuesTaskExecutionScope[LocalValuesExecution],
) -> Result[LocalValuesExecution, LocalValuesExecutionFailure] {
  for _ in scope.steps() {
    match scope.advance() {
      Ok(true) => ()
      Ok(false) => break
      Err(issue) => return Err(issue)
    }
  }
  scope.finish()
}

///|
/// The original task table stays live across advances and Result selection.
struct LocalValuesTaskExecutionScope[Output] {
  run : @strategy.CapturedDAG
  first : Int32
  count : Int32
  prepare_original : (Int32?) -> Result[
    LocalComputeTaskPlan?,
    LocalValuesExecutionFailure,
  ]
  finish_original : () -> Result[Output, LocalValuesExecutionFailure]
  refuse_original : (LocalValuesExecutionIssue) -> LocalValuesExecutionFailure
}

///|
struct LocalComputeTaskPlan {
  index : Int32
  start_original : () -> Result[
    LocalValuesPreparedTask?,
    LocalValuesExecutionFailure,
  ]
}

///|
/// The exact started operation stays in the task table throughout Compute.
/// Hosts may drive its physical steps before completing the original Task.
struct LocalValuesPreparedTask {
  advance_compute_original : (Int32) -> Result[
    @local_driver.LocalComputeAdvance,
    @local_driver.LocalDispatchIssue,
  ]
  drive_original : () -> Result[Unit, LocalValuesExecutionFailure]
  finalize_original : () -> Result[Unit, LocalValuesExecutionFailure]
  current : () -> Bool
  refuse : (LocalValuesExecutionIssue) -> LocalValuesExecutionFailure
}

///|
pub fn[Output] LocalValuesTaskExecutionScope::steps(
  self : Self[Output],
) -> Iter[Int32] {
  @strategy.host_task_steps(self.first, self.count)
}

///|
fn[Output] LocalValuesTaskExecutionScope::advance(
  self : Self[Output],
) -> Result[Bool, LocalValuesExecutionFailure] {
  match
    self
    .prepare()
    .bind(plan => {
      match plan {
        Some(value) => value.start()
        None => Ok(None)
      }
    }) {
    Ok(None) => Ok(false)
    Ok(Some(task)) =>
      (task.drive_original)()
      .bind(_ => task.finish_compute_step(ComputeComplete))
    Err(issue) => Err(issue)
  }
}

///|
/// Select the next original DAG task before the installed capability prepares
/// that exact task's physical operands. Both callers start this same plan.
pub fn[Output] LocalValuesTaskExecutionScope::prepare(
  self : Self[Output],
) -> Result[LocalComputeTaskPlan?, LocalValuesExecutionFailure] {
  (self.prepare_original)(@strategy.next_captured_task(self.run))
}

///|
pub fn LocalComputeTaskPlan::index(self : Self) -> Int32 {
  self.index
}

///|
pub fn LocalComputeTaskPlan::start(
  self : Self,
) -> Result[LocalValuesPreparedTask?, LocalValuesExecutionFailure] {
  (self.start_original)()
}

///|
pub fn LocalValuesPreparedTask::advance_compute(
  self : Self,
  quantum : Int32,
) -> Result[Bool, LocalValuesExecutionFailure] {
  if !(self.current)() {
    return Err((self.refuse)(Fenced))
  }
  match (self.advance_compute_original)(quantum) {
    Ok(progress) => self.finish_compute_step(progress)
    Err(issue) => Err((self.refuse)(Driver(issue)))
  }
}

///|
// A scheduler may drive the work synchronously or yield between physical
// slices. The exact same readiness decision releases it to finalization.
fn LocalValuesPreparedTask::finish_compute_step(
  self : Self,
  progress : @local_driver.LocalComputeAdvance,
) -> Result[Bool, LocalValuesExecutionFailure] {
  match progress {
    ComputeYield => Ok(false)
    ComputePaused => Err((self.refuse)(Driver(Configuration(InputUnavailable))))
    ComputeComplete =>
      if !(self.current)() {
        Err((self.refuse)(Fenced))
      } else {
        (self.finalize_original)().map(_ => true)
      }
  }
}

///|
pub fn[Output] LocalValuesTaskExecutionScope::finish(
  self : Self[Output],
) -> Result[Output, LocalValuesExecutionFailure] {
  (self.finish_original)()
}

///|
pub fn[Output] LocalValuesTaskExecutionScope::fail(
  self : Self[Output],
  issue : LocalValuesExecutionIssue,
) -> LocalValuesExecutionFailure {
  (self.refuse_original)(issue)
}

///|
fn prepare_local_tasks_guarded(
  setup : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  finalization_quantum : Int32,
  max_finalization_rounds : Int32,
  require_current : () -> Bool,
  first~ : Int32,
  drive_task~ : ((Int32, @local_driver.LocalManagedDispatchOperations[Int32]) -> Result[
    Unit,
    LocalValuesExecutionIssue,
  ])? = None,
  cleanup_ready~ : (() -> Bool)? = None,
  retained_effect~ : @strategy.CapturedEffectRunDAG? = None,
  whole_source~ : ClientInstalledManagedCapturePlan? = None,
  on_first_compute_yield~ : (() -> Unit)? = None,
  captured_source~ : ClientInstalledManagedCapturePlan? = None,
  prepare_whole_task~ : ((Int32, LocalWholeTaskPreparation) -> Result[
    Unit,
    LocalValuesExecutionIssue,
  ])? = None,
) -> Result[
  LocalValuesTaskExecutionScope[LocalValuesExecution],
  LocalValuesExecutionFailure,
] {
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
  if count <= first {
    let cleanup = () => {
      cleanup_ready.map(ready => ready()).unwrap_or(true) &&
      close_local_values_tasks(run, [])
    }
    return Err({ issue: UnsupportedGraph, cleanup, cleaned: cleanup(), })
  }
  if retained_effect is Some(_) &&
    !@strategy.bind_captured_effect_input_current(run, require_current) {
    return Err(failed_local_values_execution(Fenced))
  }
  let tasks : Array[LocalValuesTaskExecution?] = Array::make(count, None)
  let available = Ref(true)
  let current = () => available.val && require_current() && available.val
  // Open task outputs share the Run's lifetime. The last acknowledged Local
  // consumer can close an individual producer's original retention port.
  let retained = () => available.val
  // The same cleanup closure retains the tasks on either exit. A Host pause
  // can fail to restore the physical Compute scope before disposal.
  let cleanup = () => {
    cleanup_ready.map(ready => ready()).unwrap_or(true) &&
    close_local_values_tasks(run, tasks)
  }
  let reject = fn(
    issue : LocalValuesExecutionIssue,
  ) -> LocalValuesExecutionFailure {
    available.val = false
    { issue, cleanup, cleaned: cleanup(), }
  }
  if !current() {
    return Err(reject(Fenced))
  }
  let continuation = retained_effect is Some(original) &&
    physical_equal(@strategy.captured_effect_run_dag(original), run) &&
    @strategy.graph_program_has_effects(graph)
  // Only the original Whole Plan entrance above supplies this private binding.
  // The public Source-free entry still has no such input or purpose switch.
  let supplied_whole = whole_source is Some(_)
  if @strategy.graph_captured_prefix(graph) != first ||
    (
      !continuation &&
      (
        (
          first == 0 &&
          !supplied_whole &&
          !@strategy.graph_source_free_inputs_complete(graph)
        ) ||
        @strategy.graph_program_has_effects(graph) ||
        @strategy.next_captured_task(run) != Some(first)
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
    // Carrier snapshots remain with their existing physical Store owner.
    // This entry does not turn a missing Carrier custody into row storage.
    if @local_driver.local_dispatch_next_carrier_path(installed) {
      return Err(reject(UnsupportedGraph))
    }
    if supplied_whole && prepare_whole_task is Some(prepare) {
      let original : LocalWholeTaskPreparation = {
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
    let producers = @strategy.captured_next_managed_producers(run)
    let inputs : Array[@local_driver.LocalManagedAvailableOutput[Int32]] = []
    for input_index, producer in producers {
      if supplied_whole &&
        prepare_whole_task is Some(_) &&
        producer >= 0 &&
        @strategy.captured_next_task_has_prepared_input(run, input_index) {
        inputs.push(@local_driver.local_managed_captured_relation_input())
        continue
      }
      if (continuation || supplied_whole) && producer == -1 {
        inputs.push(@local_driver.local_managed_supplied_relation_input())
        continue
      }
      if continuation &&
        producer >= 0 &&
        producer < count &&
        tasks[producer] is None &&
        @strategy.captured_task_completed(run, producer) {
        // The common DAG binds the receiver to this exact original output.
        // This does not fabricate a ManagedCompletedOutput or its provider.
        inputs.push(@local_driver.local_managed_captured_relation_input())
        continue
      }
      if (first == 1 && producer == 0) ||
        (captured_source is Some(_) && producer >= 0 && producer < first) {
        inputs.push(@local_driver.local_managed_captured_relation_input())
        continue
      }
      guard producer >= first &&
        producer < count &&
        tasks[producer] is Some(task) &&
        task.completed is Some(output) else {
        return Err(reject(MissingOutput))
      }
      inputs.push(@local_driver.local_managed_relation_output(output))
    }
    let obligations = match
      @strategy.captured_next_managed_obligations(
        run,
        @host_driver.compute_host_max_entries(
          @builtin.configured_host_runtime(setup),
        ),
      ) {
      Ok(value) => value
      Err(_) => return Err(reject(Driver(Configuration(InvalidLimits))))
    }
    let prepared = match
      @local_driver.prepare_local_managed_dispatch_with_outputs(
        installed, inputs, obligations, 0L,
      ) {
      Ok(Some(value)) => value
      Ok(None) => return Err(reject(UnsupportedGraph))
      Err(issue) => return Err(reject(Driver(issue)))
    }
    if !current() {
      return Err(reject(Fenced))
    }
    // The same original Source-free Host has one selected Local module.
    // Commit its actual managed candidate only after preparing this next
    // Task with its real inputs; no whole-Run future DATA reservation is
    // needed. The start boundary still admits its complete simultaneous cost.
    if continuation || first == 0 || captured_source is Some(_) {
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
      @local_driver.start_local_managed_dispatch_node(prepared) {
      Ok(value) => value
      Err(issue) => return Err(reject(Driver(issue)))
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
      let input = @execution.managed_producer_read_input_index(transfer.input)
      guard input >= 0 &&
        input < producers.length() &&
        tasks[producers[input]] is Some(producer) &&
        producer.completed is Some(output) &&
        @execution.managed_producer_read_matches_reference(
          transfer.input,
          @execution.managed_completed_reference(output),
        ) else {
        return Err(reject(MissingOutput))
      }
      // Borrow the immutable predecessor in the original transfer slices.
      // A durable observation follows its own completed-work budget.
      let rows = @execution.managed_completed_output_row_count(output)
      if rows > 0 {
        match (producer.operations.transfer_original_row)(transfer, None) {
          Ok(_) => ()
          Err(issue) => return Err(reject(Driver(issue)))
        }
      }
      let transfer_quantum = if supplied_whole {
        finalization_quantum
      } else {
        rows
      }
      let mut observed_at = 0
      for offset = 0; offset < rows; {
        let end = offset + Int32::min(transfer_quantum, rows - offset)
        for row in offset..<end {
          match
            (producer.operations.transfer_original_row)(transfer, Some(row)) {
            Ok(_) => ()
            Err(issue) => return Err(reject(Driver(issue)))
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
        Err(issue) => return Err(reject(Driver(issue)))
      }
      if !current() {
        return Err(reject(Fenced))
      }
    }
    // The selected Host may advance this one task across physical pauses.
    // Finalization below still requires these operations' actual completion.
    let drive_native = () => {
      let executed = match drive_task {
        None if supplied_whole =>
          match
            @local_driver.execute_local_managed_dispatch_guarded(
              operations,
              current,
              on_first_yield=on_first_compute_yield,
            ) {
            Err(issue) => Err(Driver(issue))
            Ok(true) => Ok(())
            Ok(_) => Err(Fenced)
          }
        None =>
          match (operations.execute)() {
            Err(issue) => Err(Driver(issue))
            Ok(_) => Ok(())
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
            driven
          }
        }
      }
      executed.map_err(reject)
    }
    let begin_finalization_original = fn() -> Result[
      Unit,
      LocalValuesExecutionFailure,
    ] {
      match
        (operations.prepare_finalization)(
          index,
          operations.storage_bytes,
          retained,
        ) {
        Ok(_) => ()
        Err(issue) => return Err(reject(Driver(issue)))
      }
      if !current() {
        return Err(reject(Fenced))
      }
      Ok(())
    }
    let advance_finalization_original = () => {
      (operations.advance_finalization)(finalization_quantum).map_err(issue => {
        reject(Driver(issue))
      })
    }
    let commit_original = fn() -> Result[Unit, LocalValuesExecutionFailure] {
      match (operations.settle)() {
        Ok(_) => task.settled = true
        Err(issue) => return Err(reject(Driver(issue)))
      }
      if !current() {
        return Err(reject(Fenced))
      }
      task.completed = match
        (operations.complete)(index, operations.storage_bytes, retained) {
        Ok(value) => Some(value)
        Err(issue) => return Err(reject(Driver(issue)))
      }
      if !current() {
        return Err(reject(Fenced))
      }
      if !continuation && !operations.inputs.is_empty() {
        @strategy.acknowledge_captured_local_relation_copies(
          run,
          index,
          operations.inputs,
          transfer => transfer.input,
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
          }
        }
      }
      Ok(())
    }
    let finalize_native = fn() -> Result[Unit, LocalValuesExecutionFailure] {
      if begin_finalization_original() is Err(issue) {
        return Err(issue)
      }
      let mut complete = false
      // Whole File work can observe a durable cancellation between slices.
      // The ordinary Values path keeps its synchronous local stop checks.
      for round in 0..<max_finalization_rounds {
        if supplied_whole && round > 0 && !current() {
          return Err(reject(Fenced))
        }
        let progress = match advance_finalization_original() {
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
      }
      if !current() {
        return Err(reject(Fenced))
      }
      if !complete {
        return Err(reject(FinalizationLimit))
      }
      commit_original()
    }
    Ok(
      Some({
        advance_compute_original: quantum => {
          (operations.advance)(quantum).map(@local_driver.local_compute_advance)
        },
        drive_original: drive_native,
        finalize_original: finalize_native,
        current,
        refuse: reject,
      }),
    )
  }
  let finish_original = fn() -> Result[
    LocalValuesExecution,
    LocalValuesExecutionFailure,
  ] {
    if @strategy.next_captured_task(run) is Some(_) {
      return Err(reject(UnsupportedGraph))
    }
    let result = match retained_effect {
      None => @strategy.graph_result_task(graph, 0).unwrap_or(count - 1)
      Some(original) =>
        // A Model introduces its own retained Result root. The Effect's primary
        // output is selected from its checked source ports, not that Model root.
        @strategy.captured_effect_run_source_at(original, 0)
        .map(@strategy.checked_effect_source_task)
        .unwrap_or(-1)
    }
    guard result >= 0 &&
      result < count &&
      tasks[result] is Some(primary) &&
      primary.completed is Some(completed) else {
      return Err(reject(MissingOutput))
    }
    let lookup = fn(task : Int32) {
      guard tasks.get(task) is Some(Some(original)) &&
        original.completed is Some(output) else {
        return None
      }
      Some((original.operations, output))
    }
    Ok({
      run,
      operations: primary.operations,
      completed,
      available,
      require_current,
      tasks: Some((lookup, cleanup)),
    })
  }
  Ok({
    run,
    first,
    count,
    prepare_original: expected => {
      if !current() {
        return Err(reject(Fenced))
      }
      match expected {
        Some(index) =>
          Ok(Some({ index, start_original: () => start_original(expected), }))
        None if continuation => Ok(None)
        None => Err(reject(UnsupportedGraph))
      }
    },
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
      plan.captures.is_empty() &&
      !plan.whole_sources.is_empty() &&
      plan.direct_occurrences is Some(direct) &&
      @publication_host.client_direct_acquisition_occurrence_count(direct) ==
      plan.whole_sources.length()
    } else {
      plan.whole_sources.is_empty() && !plan.captures.is_empty()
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
fn prepare_local_values_task(
  run : @strategy.CapturedDAG,
  graph : @strategy.CheckedDAG,
  installed : @local_driver.LocalDispatchModule,
  tasks : Array[LocalValuesTaskExecution?],
  first : Int32,
  continuation : Bool,
  supplied_whole : Bool,
  captured_prefix : Bool,
  max_entries : Int32,
) -> Result[
  (Int32, Array[Int32], @local_driver.LocalManagedDispatchConfiguration[Int32]),
  LocalValuesExecutionIssue,
] {
  guard @strategy.next_captured_task(run) is Some(index) &&
    index >= first &&
    index < tasks.length() &&
    tasks[index] is None &&
    @strategy.graph_task_owner(graph, index) is Some(_) else {
    return Err(UnsupportedGraph)
  }
  // Carrier snapshots remain with their existing physical Store owner.
  // This entry does not turn a missing Carrier custody into row storage.
  if @local_driver.local_dispatch_next_carrier_path(installed) {
    return Err(UnsupportedGraph)
  }
  let producers = @strategy.captured_next_managed_producers(run)
  let inputs : Array[@local_driver.LocalManagedAvailableOutput[Int32]] = []
  for producer in producers {
    if (continuation || supplied_whole) && producer == -1 {
      inputs.push(@local_driver.local_managed_supplied_relation_input())
      continue
    }
    if continuation &&
      producer >= 0 &&
      producer < tasks.length() &&
      tasks[producer] is None &&
      @strategy.captured_task_completed(run, producer) {
      // The common DAG binds the receiver to this exact original output.
      // This does not fabricate a ManagedCompletedOutput or its provider.
      inputs.push(@local_driver.local_managed_captured_relation_input())
      continue
    }
    if (first == 1 && producer == 0) ||
      (captured_prefix && producer >= 0 && producer < first) {
      inputs.push(@local_driver.local_managed_captured_relation_input())
      continue
    }
    guard producer >= first &&
      producer < tasks.length() &&
      tasks[producer] is Some(task) &&
      task.completed is Some(output) else {
      return Err(MissingOutput)
    }
    inputs.push(@local_driver.local_managed_relation_output(output))
  }
  let obligations = match
    @strategy.captured_next_managed_obligations(run, max_entries) {
    Ok(value) => value
    Err(_) => return Err(Driver(Configuration(InvalidLimits)))
  }
  let prepared = match
    @local_driver.prepare_local_managed_dispatch_with_outputs(
      installed, inputs, obligations, 0L,
    ) {
    Ok(Some(value)) => value
    Ok(None) => return Err(UnsupportedGraph)
    Err(issue) => return Err(Driver(issue))
  }
  Ok((index, producers, prepared))
}

///|
fn start_local_values_task(
  run : @strategy.CapturedDAG,
  index : Int32,
  installed : @local_driver.LocalDispatchModule,
  prepared : @local_driver.LocalManagedDispatchConfiguration[Int32],
  select_registration : Bool,
  canonical_managed_rows~ : Bool = false,
) -> Result[
  @local_driver.LocalManagedDispatchOperations[Int32],
  LocalValuesExecutionIssue,
] {
  // The same original Source-free Host has one selected Local module.
  // Commit its actual managed candidate only after preparing this next
  // Task with its real inputs; no whole-Run future DATA reservation is
  // needed. The start boundary still admits its complete simultaneous cost.
  if select_registration {
    match
      @strategy.select_captured_managed_registration(
        run,
        index,
        @local_driver.local_dispatch_registration(installed),
      ) {
      Ok(_) => ()
      Err(issue) => return Err(Driver(Execution(issue)))
    }
  }
  let operations = match
    @local_driver.start_local_managed_dispatch_node(
      prepared,
      canonical_managed_rows~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Driver(issue))
  }
  Ok(operations)
}
