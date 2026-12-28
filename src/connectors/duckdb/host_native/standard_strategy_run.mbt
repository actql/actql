///|
/// Product owner for one configured Local/DuckDB strategy Run on the native
/// target. The portable configured Host chooses the exact implementation;
/// this owner only connects that choice to synchronous Local execution or a
/// native DuckDB database and retains every common task owner.
struct NativeStandardStrategyRun {
  dispatch : @duckdb_standard_host.StrategyHostDispatch
  library : @native_duckdb.Library?
  runtimes : NativeStrategyComputeRun
  local_owners : Array[NativeStrategyLocalOwner]
  unfiled_local_owners : Array[NativeStrategyUnfiledLocalOwner]
  import_limits : NativeComputeImportLimits
  transfer_bytes : Int64
  database_memory_bytes : Int64
  database_path : String
  retained_profile : NativeStrategyRetainedOutputProfile?
  observe_phase : ((NativeStandardStrategyPhaseEvent) -> Unit)?
  performance_observation : NativePerformanceSession?
  resident_environments : Array[NativeResidentEnvironment]
  mut cooperative_busy : Bool
  mut cooperative_local : (Int32, NativeStrategyUnfiledLocalOwner)?
  mut resident_fault : NativeResidentFault?
  mut resident_task_demand_bytes : Int64
  mut accepting : Bool
  mut complete : Bool
  mut dispatch_stopped : Bool
}

///|
/// Observation of existing synchronous physical boundaries. These events do
/// not authorize work, assert cancellation or confirm cleanup. A trusted
/// caller may supply a clock; the ordinary Host installs no observer.
#derive(Eq)
pub(all) enum NativeStandardStrategyPhase {
  SelectedTaskExecution(Int32)
  ResidentEnvironment(Int32)
  ResidentInputImport(Int32, Int32)
  ResidentTask(Int32)
  TaskRelease(Int32)
  ResidentDatabaseClose(Int32)
  ResidentEnvironmentRelease(Int32)
}

///|
pub(all) enum NativeStandardStrategyPhaseEvent {
  Begin(NativeStandardStrategyPhase)
  End(NativeStandardStrategyPhase, Bool)
}

///|
fn NativeStandardStrategyRun::observe_phase_event(
  self : NativeStandardStrategyRun,
  event : NativeStandardStrategyPhaseEvent,
) -> Unit {
  if self.observe_phase is Some(observe) {
    observe(event)
  }
}

///|
/// Physical observation of the Run's resident DuckDB environments. Counts are
/// product diagnostics; `temporary_views` and `tables` are read from each
/// still-open environment database between tasks (-1 when unavailable).
#derive(Eq, Debug)
pub(all) struct NativeStandardResidentObservation {
  environments : Int32
  imports : Int32
  imported_rows : Int32
  borrowed_inputs : Int32
  /// Environments excluded from reuse because a transaction end was not
  /// confirmed; they are released only by destruction at Run release.
  unconfirmed_environments : Int32
  /// Native allowance of each environment's most recent import attempt (the
  /// largest across environments), as presented to `begin_resident_transfer`.
  import_scratch_bytes : Int64
  /// Last resident task's whole execution demand checked against its envelope.
  task_demand_bytes : Int64
  temporary_views : Int64
  tables : Int64
}

///|
pub(all) enum NativeStandardStrategyRunIssue {
  Closed
  InvalidSelection
  ForeignOriginalTask
  DuckDBUnavailable
  Dispatch(@duckdb_standard_host.DispatchIssue)
  Database(@native_duckdb.NativeDuckDBIssue)
  DuckDB(NativeStrategyComputeRunIssue)
  Local(NativeStrategyLocalIssue)
  Performance(NativeStandardPolicyIssue)
}

///|
pub fn NativeStandardStrategyRunIssue::is_data_rejection(self : Self) -> Bool {
  match self {
    Dispatch(issue) => issue.is_data_rejection()
    Local(issue) => issue.is_data_rejection()
    _ => self.is_signed64_sum_out_of_range()
  }
}

///|
pub fn NativeStandardStrategyRunIssue::is_signed64_sum_out_of_range(
  self : Self,
) -> Bool {
  guard self is DuckDB(Execution(failure)) &&
    failure.primary is Physical(Compute(issue)) else {
    return false
  }
  match issue {
    Receiving(Physical(Cell(_, _, Signed64SumOutOfRange)))
    | ManagedValues(Physical(Cell(_, _, Signed64SumOutOfRange))) => true
    _ => false
  }
}

///|
pub fn NativeStandardStrategyRunIssue::is_missing_task_offer(
  self : Self,
) -> Bool {
  self is Dispatch(Search(issue)) && issue.is_missing_task_offer()
}

///|
pub fn NativeStandardStrategyRunIssue::search_refusal(
  self : Self,
) -> @strategy.SearchIssue? {
  match self {
    Dispatch(Search(issue)) => Some(issue)
    Dispatch(Run(Physical(PlanningLimit))) => Some(Ledger(PlanningLimit))
    _ => None
  }
}

///|
pub(all) enum NativeComputeImportRefusal {
  Rows
  Cells
}

///|
/// Only a refusal before physical import belongs to this projection.
pub fn NativeStandardStrategyRunIssue::import_limit_refusal(
  self : Self,
) -> NativeComputeImportRefusal? {
  match self {
    DuckDB(Start(Physical(ImportRows))) => Some(Rows)
    DuckDB(Start(Physical(ImportCells))) => Some(Cells)
    _ => None
  }
}

///|
/// One exact task completed by the configured standard Host. The selected
/// Connector remains private to the Host; remote and publication adapters
/// receive only the checked task index and its admitted output.
pub(all) struct NativeStandardStrategyTaskCompletion {
  task : Int32
  output : @execution.CompletedOutput
  usage : NativeStandardStrategyTaskUsage?
  holding : NativeStandardStrategyTaskHolding?
}

///|
/// The sealed independent representation of this exact completed output.
pub(all) struct NativeStandardStrategyTaskHolding {
  rows : Int32
  rows_cid : String
  bytes : Int64
}

///|
/// What a task's measurement covers. The two scopes are not interchangeable.
pub(all) enum NativeStandardStrategyMeasurementScope {
  /// Logical input-plus-output value measurement of a DuckDB attempt.
  InputOutputValues
  /// Work the bounded Local provider reported across its advances. No values
  /// are measured, so measurement bytes and nodes are zero.
  ProviderWork
}

///|
/// Product measurements for the completed task's actual implementation.
/// Logical obligations and ledger capacity remain separate accounting axes.
pub(all) struct NativeStandardStrategyTaskUsage {
  measurement_scope : NativeStandardStrategyMeasurementScope
  measurement_work : Int32
  measurement_bytes : Int32
  measurement_nodes : Int32
  comparison_work : Int32
  comparison_bytes : Int32
  comparison_nodes : Int32
}

///|
fn native_standard_task_usage(
  measured : (Int32, Int32, Int32, Int32, Int32, Int32),
) -> NativeStandardStrategyTaskUsage {
  {
    measurement_scope: InputOutputValues,
    measurement_work: measured.0,
    measurement_bytes: measured.1,
    measurement_nodes: measured.2,
    comparison_work: measured.3,
    comparison_bytes: measured.4,
    comparison_nodes: measured.5,
  }
}

///|
fn native_standard_task_holding(
  run : NativeStandardStrategyRun,
  output : @execution.CompletedOutput,
) -> NativeStandardStrategyTaskHolding? {
  guard native_standard_retained_result(run, output) is Some(source) &&
    source.file.sealed_content() is Some((rows_cid, bytes)) else {
    return None
  }
  Some({ rows: @execution.completed_row_count(output), rows_cid, bytes, })
}

///|
/// Failures when borrowing the checked output for publication.
pub(all) enum NativeStandardRunPublicationIssue {
  Strategy(NativeStandardStrategyRunIssue)
  RetainedConversion(Int32, NativeComputeExecutionIssue)
}

///|
/// Select the retained Compute sequences and rate policies on this same DAG.
/// A physical input provider is independent of the implementations offered here.
pub fn prepare_native_standard_compute_dispatch(
  original_graph : @strategy.CheckedDAG,
  graph : @strategy.CheckedDAG,
  ledger : @resources.Ledger,
  generated : ArrayView[@execution.GeneratedSequence],
  limits : @duckdb_standard_host.TaskDispatchLimits,
  profiles : Array[@duckdb_standard_host.DispatchEstimateProfile],
  local_original~ : (
    @connector.CapabilityRegistry,
    @local_driver.LocalDispatchPreparation,
  )? = None,
) -> Result[
  (
    @duckdb_standard_host.StrategyDispatchPreparation,
    Array[@duckdb_standard_host.DispatchEstimateProfile],
  ),
  NativeStandardStrategyRunIssue,
] {
  let original_first = @strategy.graph_captured_prefix(original_graph)
  let original_count = @strategy.graph_task_count(original_graph)
  // A single trusted profile applies uniformly; otherwise each original
  // Compute task must have its own profile, with none silently ignored.
  if generated.length() != original_count ||
    (
      profiles.length() != 1 &&
      profiles.length() != original_count - original_first
    ) {
    return Err(InvalidSelection)
  }
  let selected : Array[@execution.GeneratedSequence] = []
  let estimates : Array[@duckdb_standard_host.DispatchEstimateProfile] = []
  let first = @strategy.graph_captured_prefix(graph)
  for task in first..<@strategy.graph_task_count(graph) {
    guard @strategy.graph_task_original_index(graph, task) is Some(original) &&
      generated.get(original) is Some(sequence) else {
      return Err(InvalidSelection)
    }
    let estimate = if profiles.length() == 1 {
      profiles.get(0)
    } else {
      profiles.get(original - original_first)
    }
    guard estimate is Some(profile) else { return Err(InvalidSelection) }
    selected.push(sequence)
    estimates.push(profile)
  }
  @duckdb_standard_host.prepare_declared_strategy_dispatch(
    graph,
    ledger,
    selected,
    limits,
    local_original~,
  )
  .map(value => (value, estimates))
  .map_err(issue => Dispatch(issue))
}

///|
/// Install the checked strategy on its original Run. The physical library is
/// optional because a cooperative Engine can lend operations at task entry.
pub fn bind_native_standard_compute_dispatch(
  run : @strategy.CapturedDAG,
  prepared : @duckdb_standard_host.StrategyDispatchPreparation,
  estimates : Array[@duckdb_standard_host.DispatchEstimateProfile],
  search : @strategy.SearchLimits,
  import_limits : NativeComputeImportLimits,
  transfer_bytes : Int64,
  execution_bytes : Int64,
  native_operations~ : NativeSourceOperations? = None,
  retained_profile~ : NativeStrategyRetainedOutputProfile? = None,
  selected_registration~ : String? = None,
) -> Result[NativeStandardStrategyRun, NativeStandardStrategyRunIssue] {
  @duckdb_standard_host.bind_strategy_dispatch(run, prepared)
  .map_err(issue => NativeStandardStrategyRunIssue::Dispatch(issue))
  .bind(dispatch => {
    @duckdb_standard_host.configure_dispatch_estimates(
      dispatch,
      estimates,
      search,
      selected_registration~,
    )
    .map_err(issue => NativeStandardStrategyRunIssue::Dispatch(issue))
    .bind(_ => {
      open_native_standard_strategy_run(
        dispatch,
        import_limits,
        transfer_bytes,
        execution_bytes,
        library=native_operations.map(operations => operations.library),
        retained_profile?,
      )
    })
  })
}

///|
pub fn open_native_standard_strategy_run(
  dispatch : @duckdb_standard_host.StrategyHostDispatch,
  import_limits : NativeComputeImportLimits,
  transfer_bytes : Int64,
  execution_bytes : Int64,
  library~ : @native_duckdb.Library? = None,
  database_path~ : String = "",
  retained_profile? : NativeStrategyRetainedOutputProfile,
  observe_phase? : (NativeStandardStrategyPhaseEvent) -> Unit,
  performance_configuration? : NativePerformanceConfiguration,
  performance_input? : NativePerformanceInput,
) -> Result[NativeStandardStrategyRun, NativeStandardStrategyRunIssue] {
  if transfer_bytes < 0 || execution_bytes <= 0 {
    return Err(InvalidSelection)
  }
  if retained_profile is Some(profile) && profile.max_file_bytes <= 0L {
    return Err(InvalidSelection)
  }
  if performance_input is Some(input) &&
    (
      performance_configuration is None ||
      !physical_equal(input.dispatch, dispatch)
    ) {
    return Err(InvalidSelection)
  }
  // Every realization this Host selects (Local, DuckDB, native) starts only
  // under a per-task activation grant held by the captured Run.
  @strategy.require_captured_task_activation(
    @duckdb_standard_host.dispatch_run(dispatch),
  )
  Ok({
    dispatch,
    library,
    runtimes: open_native_strategy_compute_run(),
    local_owners: [],
    unfiled_local_owners: [],
    import_limits,
    transfer_bytes,
    database_memory_bytes: execution_bytes,
    database_path,
    retained_profile,
    observe_phase,
    performance_observation: performance_configuration.map(configuration => {
      configuration,
      input: performance_input,
      trajectory: None,
      candidates: None,
      decisions: [],
      omitted: 0,
      unavailable_reason: None,
    }),
    resident_environments: [],
    cooperative_busy: false,
    cooperative_local: None,
    resident_fault: None,
    resident_task_demand_bytes: 0L,
    accepting: true,
    complete: false,
    dispatch_stopped: false,
  })
}

///|
fn NativeStandardStrategyRun::stop_dispatch(
  self : NativeStandardStrategyRun,
) -> Unit {
  if !self.dispatch_stopped {
    @duckdb_standard_host.stop_strategy_dispatch(self.dispatch)
    self.dispatch_stopped = true
  }
}

///|
/// Execute one checked-ready task through the exact implementation selected by
/// the portable Host. An assigned task must match the selected original index
/// before physical execution. `None` means the Run has no remaining task. Failure
/// stops admission but leaves task runtimes in this owner until explicit
/// cleanup confirms their release.
pub fn execute_next_native_standard_strategy_task(
  run : NativeStandardStrategyRun,
  original_task? : Int32,
) -> Result[
  NativeStandardStrategyTaskCompletion?,
  NativeStandardStrategyRunIssue,
] {
  let (task, selected, task_index) = match
    select_native_standard_strategy_task(run, original_task) {
    Ok(Some(value)) => value
    Ok(None) => return Ok(None)
    Err(issue) => return Err(issue)
  }
  let phase = SelectedTaskExecution(task_index)
  run.observe_phase_event(Begin(phase))
  let executed = execute_selected_native_standard_strategy_task(
    run, task, selected, task_index,
  )
  run.observe_phase_event(End(phase, executed is Ok(_)))
  executed
}

///|
fn select_native_standard_strategy_task(
  run : NativeStandardStrategyRun,
  original_task : Int32?,
  borrow_managed~ : @strategy.CapturedManagedRelationRead? = None,
) -> Result[
  (@duckdb_standard_host.TaskDispatch, @connector.CapabilityRegistration, Int32)?,
  NativeStandardStrategyRunIssue,
] {
  let (task_index, revision, selected) = match
    choose_native_standard_strategy_task(run, original_task) {
    Ok(Some(value)) => value
    Ok(None) => return Ok(None)
    Err(issue) => return Err(issue)
  }
  stage_native_standard_strategy_task(
    run,
    task_index,
    revision,
    borrow_managed~,
  ).map(task => Some((task, selected, task_index)))
}

///|
fn stage_native_standard_strategy_task(
  run : NativeStandardStrategyRun,
  task_index : Int32,
  revision : @strategy.StrategyRevision,
  borrow_managed~ : @strategy.CapturedManagedRelationRead? = None,
) -> Result[@duckdb_standard_host.TaskDispatch, NativeStandardStrategyRunIssue] {
  let task = match
    @duckdb_standard_host.prepare_selected_dispatch(
      run.dispatch,
      task_index,
      revision,
      borrow_managed~,
    ) {
    Ok(value) => value
    Err(issue) => {
      run.accepting = false
      run.stop_dispatch()
      return Err(Dispatch(issue))
    }
  }
  match @duckdb_standard_host.record_dispatch_selection(task) {
    Ok(_) => ()
    Err(issue) => {
      run.accepting = false
      run.stop_dispatch()
      return Err(Dispatch(issue))
    }
  }
  Ok(task)
}

///|
pub fn NativeStandardStrategyRun::configured_compute(
  self : Self,
) -> @builtin.ConfiguredComputeHost[@strategy.RunIssue] {
  @duckdb_standard_host.dispatch_configured_compute(self.dispatch)
}

///|
fn choose_native_standard_strategy_task(
  run : NativeStandardStrategyRun,
  original_task : Int32?,
) -> Result[
  (Int32, @strategy.StrategyRevision, @connector.CapabilityRegistration)?,
  NativeStandardStrategyRunIssue,
] {
  if !run.accepting {
    return Err(Closed)
  }
  if run.cooperative_busy || run.cooperative_local is Some(_) {
    return Err(InvalidSelection)
  }
  match prepare_native_standard_strategy_performance_choice(run) {
    Ok(_) => ()
    Err(issue) => {
      run.accepting = false
      run.stop_dispatch()
      return Err(issue)
    }
  }
  let selection = match
    @duckdb_standard_host.select_next_dispatch(run.dispatch) {
    Ok(value) => value
    Err(issue) => {
      run.accepting = false
      run.stop_dispatch()
      return Err(Dispatch(issue))
    }
  }
  guard selection is Some((task, revision, registration)) else {
    run.accepting = false
    run.complete = true
    run.stop_dispatch()
    return Ok(None)
  }
  if original_task is Some(expected) &&
    native_standard_strategy_original_task(run, task) != Some(expected) {
    run.accepting = false
    run.stop_dispatch()
    return Err(ForeignOriginalTask)
  }
  Ok(Some((task, revision, registration)))
}

///|
fn execute_selected_native_standard_strategy_task(
  run : NativeStandardStrategyRun,
  task : @duckdb_standard_host.TaskDispatch,
  selected : @connector.CapabilityRegistration,
  task_index : Int32,
) -> Result[
  NativeStandardStrategyTaskCompletion?,
  NativeStandardStrategyRunIssue,
] {
  match activate_selected_standard_strategy_task(run, task_index) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if physical_equal(
      selected,
      @duckdb_standard_host.dispatch_local_registration(run.dispatch),
    ) {
    if run.retained_profile is Some(profile) {
      let operations = match @duckdb_standard_host.take_local_dispatch(task) {
        Ok(value) => value
        Err(issue) => {
          run.accepting = false
          run.stop_dispatch()
          return Err(Dispatch(issue))
        }
      }
      let owner = match
        start_native_strategy_local_owner(operations, profile, task_index) {
        Ok(value) => value
        Err(issue) => {
          run.unfiled_local_owners.push({
            operations,
            closed: false,
            settled: false,
          })
          run.accepting = false
          run.stop_dispatch()
          return Err(Local(issue))
        }
      }
      run.local_owners.push(owner)
      match
        execute_native_strategy_local_owner(owner, input => {
          for previous in run.local_owners {
            if native_strategy_local_input_source(previous, input)
              is Some(source) {
              return Some(source)
            }
          }
          native_strategy_retained_input(run.runtimes, input)
        }) {
        Ok(_) => ()
        Err(issue) => {
          run.accepting = false
          run.stop_dispatch()
          return Err(Local(issue))
        }
      }
    } else {
      match @duckdb_standard_host.execute_synchronous_dispatch(task) {
        Err(issue) => {
          run.accepting = false
          run.stop_dispatch()
          return Err(Dispatch(issue))
        }
        Ok(_) => ()
      }
    }
    return finish_selected_standard_local_task(run, task_index)
  }
  if !physical_equal(
      selected,
      @duckdb_standard_host.dispatch_duckdb_registration(run.dispatch),
    ) {
    run.accepting = false
    run.stop_dispatch()
    return Err(InvalidSelection)
  }
  let setup = match @duckdb_standard_host.take_native_dispatch(task) {
    Ok(value) => value
    Err(issue) => {
      run.accepting = false
      run.stop_dispatch()
      return Err(Dispatch(issue))
    }
  }
  // Residency is the portable strategy's selection for this exact task. The
  // environment is provisioned under its own reservation; the task's whole
  // execution demand is then admitted against its envelope before any input
  // is imported or any native work for the task starts.
  let resident = match @duckdb_standard_host.dispatch_resource_binding(task) {
    None => None
    Some(binding) => {
      let prepared = match
        prepare_native_resident_environment(run, task_index, binding) {
        Ok(env) =>
          match native_resident_task_allowance(run, setup, task_index) {
            Ok(bytes) =>
              match import_native_resident_inputs(run, env, task_index) {
                Ok(_) => Ok((env, bytes))
                Err(issue) => Err(issue)
              }
            Err(issue) => Err(issue)
          }
        Err(issue) => Err(issue)
      }
      match prepared {
        Ok(value) => Some(value)
        Err(issue) => {
          run.accepting = false
          run.stop_dispatch()
          return Err(issue)
        }
      }
    }
  }
  let additional_retained_source = fn(input) {
    for owner in run.local_owners {
      if native_strategy_local_input_source(owner, input) is Some(source) {
        return Some(source)
      }
    }
    None
  }
  if resident is Some((env, execution_bytes)) {
    let phase = ResidentTask(task_index)
    run.observe_phase_event(Begin(phase))
    let executed = match
      borrow_native_resident_inputs(run, env, setup, task_index) {
      Err(issue) => Err(issue)
      Ok(binding) =>
        execute_native_strategy_task(
          run.runtimes,
          setup,
          env.database.unwrap(),
          run.import_limits,
          run.transfer_bytes,
          execution_bytes,
          retained_profile?=run.retained_profile,
          additional_retained_source~,
          resident=binding,
        ).map_err(issue => DuckDB(issue))
    }
    run.observe_phase_event(End(phase, executed is Ok(_)))
    return match executed {
      Ok(output) =>
        Ok(
          Some({
            task: task_index,
            output,
            usage: native_strategy_compute_task_usage(run.runtimes, task_index).map(
              native_standard_task_usage,
            ),
            holding: native_standard_task_holding(run, output),
          }),
        )
      Err(issue) => {
        run.accepting = false
        run.stop_dispatch()
        Err(issue)
      }
    }
  }
  guard run.library is Some(library) else {
    run.accepting = false
    run.stop_dispatch()
    return Err(DuckDBUnavailable)
  }
  // The driver reserves this engine budget plus its separately measured
  // transport/receiving scratch through the common execution ledger.
  let database = match
    library.open_database(
      {
        memory_bytes: run.database_memory_bytes,
        threads: 1,
        external_access: false,
        read_only: false,
      },
      path=run.database_path,
    ) {
    Ok(value) => value
    Err(issue) => {
      run.accepting = false
      run.stop_dispatch()
      return Err(Database(issue))
    }
  }
  match
    execute_native_strategy_compute_task(
      run.runtimes,
      setup,
      database,
      run.import_limits,
      run.transfer_bytes,
      run.database_memory_bytes,
      retained_profile?=run.retained_profile,
      additional_retained_source~,
    ) {
    Ok(output) =>
      Ok(
        Some({
          task: task_index,
          output,
          usage: native_strategy_compute_task_usage(run.runtimes, task_index).map(
            native_standard_task_usage,
          ),
          holding: native_standard_task_holding(run, output),
        }),
      )
    Err(issue) => {
      run.accepting = false
      run.stop_dispatch()
      Err(DuckDB(issue))
    }
  }
}

///|
fn native_standard_retained_result(
  run : NativeStandardStrategyRun,
  output : @execution.CompletedOutput,
) -> NativeComputeRetainedInput? {
  if native_strategy_retained_result(run.runtimes, output) is Some(source) {
    return Some(source)
  }
  for owner in run.local_owners {
    if native_strategy_local_result_source(owner, output) is Some(source) {
      return Some(source)
    }
  }
  None
}

///|
/// Consume an exact completed task through a fresh verified file reader.
/// The bounded projection is shared with formal publication and never adopts
/// a caller-provided path or a matching CID from another occurrence.
pub fn read_native_standard_task_output(
  run : NativeStandardStrategyRun,
  task : Int32,
  max_rows : Int32,
  values : @execution.ValueLimits,
  wire : @execution.RowWireLimits,
  max_batch_bytes : Int32,
) -> Result[@execution.CompletedOutput, NativeStandardRunPublicationIssue] {
  let captured = @duckdb_standard_host.dispatch_run(run.dispatch)
  guard @strategy.captured_task_target(captured, task) is Some(target) &&
    @strategy.captured_task_output(captured, task, target) is Some(output) else {
    return Err(Strategy(InvalidSelection))
  }
  match native_standard_retained_result(run, output) {
    None =>
      if run.retained_profile is Some(_) {
        Err(Strategy(InvalidSelection))
      } else {
        Ok(output)
      }
    Some(source) =>
      convert_native_retained_result_for_publication(
        output, source, max_rows, values, wire, max_batch_bytes,
      ).map_err(issue => RetainedConversion(task, issue))
  }
}

///|
pub fn native_standard_strategy_run_complete(
  run : NativeStandardStrategyRun,
) -> Bool {
  run.complete
}

///|
pub fn native_standard_strategy_run_task_count(
  run : NativeStandardStrategyRun,
) -> Int32 {
  native_strategy_compute_run_task_count(run.runtimes) +
  run.local_owners.length() +
  run.unfiled_local_owners.length()
}

///|
fn finish_selected_standard_local_task(
  run : NativeStandardStrategyRun,
  task_index : Int32,
) -> Result[
  NativeStandardStrategyTaskCompletion?,
  NativeStandardStrategyRunIssue,
] {
  guard @strategy.captured_task_target(
      @duckdb_standard_host.dispatch_run(run.dispatch),
      task_index,
    )
    is Some(target) &&
    @strategy.captured_task_output(
      @duckdb_standard_host.dispatch_run(run.dispatch),
      task_index,
      target,
    )
    is Some(output) else {
    run.accepting = false
    run.stop_dispatch()
    return Err(InvalidSelection)
  }
  // The bounded provider measures no values; its reported work is the
  // task's only measurement, scoped as such.
  let usage = if run.retained_profile is Some(_) {
    let last = run.local_owners[run.local_owners.length() - 1]
    match (last.operations.provider_work)() {
      Some(work) if work <= 2147483647L =>
        Some({
          measurement_scope: ProviderWork,
          measurement_work: work.to_int(),
          measurement_bytes: 0,
          measurement_nodes: 0,
          comparison_work: 0,
          comparison_bytes: 0,
          comparison_nodes: 0,
        })
      _ => None
    }
  } else {
    None
  }
  Ok(
    Some({
      task: task_index,
      output,
      usage,
      holding: native_standard_task_holding(run, output),
    }),
  )
}

///|
/// Stop new dispatch and release all retained common task owners. A false
/// result or error keeps the owner retryable; it is never inferred as cleanup.
pub fn close_native_standard_strategy_run(
  run : NativeStandardStrategyRun,
) -> Result[Bool, NativeStrategyComputeCleanupIssue] {
  run.accepting = false
  run.stop_dispatch()
  if run.cooperative_busy {
    return Ok(false)
  }
  let mut pending = false
  let mut first : NativeStrategyComputeCleanupIssue? = None
  // Cooperative connections are task-owned. Release them before closing
  // the resident environments and task owners with native borrowers.
  match close_native_strategy_compute_entries(run.runtimes, Some(true)) {
    Ok(true) => ()
    Ok(false) => pending = true
    Err(issue) => {
      pending = true
      first = Some(issue)
    }
  }
  // The Run's end is the only point at which a resident database stops.
  // Destroying it first confirms the stop of any task or import whose own
  // transaction end could not be observed.
  for index, env in run.resident_environments {
    let observed = !env.database_closed
    let phase = ResidentDatabaseClose(index)
    if observed {
      run.observe_phase_event(Begin(phase))
    }
    close_native_resident_database(env)
    if observed {
      run.observe_phase_event(End(phase, env.database_closed))
    }
  }
  if run.cooperative_local is Some((index, owner)) {
    end_cooperative_standard_local_task(run, index, owner, false)
  }
  for owner in run.unfiled_local_owners {
    match close_native_strategy_unfiled_local_owner(owner) {
      Ok(true) => ()
      Ok(false) => pending = true
      Err(issue) => {
        pending = true
        if first is None {
          first = Some(issue)
        }
      }
    }
  }
  for offset in 0..<run.local_owners.length() {
    let owner = run.local_owners[run.local_owners.length() - offset - 1]
    let observed = !owner.released
    let phase = TaskRelease(owner.task_index)
    if observed {
      run.observe_phase_event(Begin(phase))
    }
    let closed = close_native_strategy_local_owner(owner)
    if observed {
      run.observe_phase_event(End(phase, closed is Ok(true)))
    }
    match closed {
      Ok(true) => ()
      Ok(false) => pending = true
      Err(issue) => {
        pending = true
        if first is None {
          first = Some(issue)
        }
      }
    }
  }
  match
    close_native_strategy_compute_entries(
      run.runtimes,
      Some(false),
      observe_phase?=run.observe_phase,
    ) {
    Ok(true) => ()
    Ok(false) => pending = true
    Err(issue) => {
      pending = true
      if first is None {
        first = Some(issue)
      }
    }
  }
  // Borrowers returned at task settlement; only now can the shared capacity
  // and its remaining table allocations settle.
  let graph = @duckdb_standard_host.dispatch_run(run.dispatch)
  for index, env in run.resident_environments {
    let observed = !env.released
    let phase = ResidentEnvironmentRelease(index)
    if observed {
      run.observe_phase_event(Begin(phase))
    }
    let released = release_native_resident_environment(graph, env)
    if observed {
      run.observe_phase_event(End(phase, released is Ok(true)))
    }
    match released {
      Ok(true) => ()
      Ok(false) => pending = true
      Err(issue) => {
        pending = true
        if first is None {
          first = Some(Ledger(issue))
        }
      }
    }
  }
  match first {
    Some(issue) => Err(issue)
    None => {
      if !pending && run.performance_observation is Some(session) {
        session.input = None
        session.trajectory = None
        session.candidates = None
      }
      Ok(!pending)
    }
  }
}

///|
/// Reuse the Run's environment for the selected resource binding or provision
/// it once: the common reservation is taken first, the native database is
/// opened with exactly the reserved engine bytes, and only that confirmation
/// makes it usable. A failed provision keeps its release owner in the Run.
fn prepare_native_resident_environment(
  run : NativeStandardStrategyRun,
  task : Int32,
  binding : @connector.ResourceBinding,
) -> Result[NativeResidentEnvironment, NativeStandardStrategyRunIssue] {
  for env in run.resident_environments {
    if !env.released &&
      native_resident_environment_binding_matches(env, binding) {
      // A database whose last transaction end was not confirmed is never
      // borrowed again; it waits for destruction at Run release.
      if env.database_closed || env.database is None || env.unconfirmed {
        return Err(InvalidSelection)
      }
      return Ok(env)
    }
  }
  let phase = ResidentEnvironment(task)
  run.observe_phase_event(Begin(phase))
  let prepared = create_native_resident_environment(run, task)
  run.observe_phase_event(End(phase, prepared is Ok(_)))
  prepared
}

///|
fn create_native_resident_environment(
  run : NativeStandardStrategyRun,
  task : Int32,
) -> Result[NativeResidentEnvironment, NativeStandardStrategyRunIssue] {
  let graph = @duckdb_standard_host.dispatch_run(run.dispatch)
  guard run.library is Some(library) else { return Err(DuckDBUnavailable) }
  let environment = match
    @strategy.begin_resident_environment(graph, task, run.database_memory_bytes) {
    Ok(value) => value
    Err(issue) => return Err(DuckDB(Start(Strategy(issue))))
  }
  let env : NativeResidentEnvironment = {
    store: @duckdb_driver.prepare_resident_store(environment),
    database: None,
    database_closed: false,
    released: false,
    unsettled_transfers: [],
    imports: 0,
    imported_rows: 0,
    borrowed_inputs: 0,
    unconfirmed: false,
    import_scratch_bytes: 0L,
  }
  run.resident_environments.push(env)
  // An in-memory database: resident tables are run-private and are never
  // written into a source or caller-supplied database file.
  match
    library.open_database({
      memory_bytes: run.database_memory_bytes,
      threads: 1,
      external_access: false,
      read_only: false,
    }) {
    Ok(database) => env.database = Some(database)
    Err(issue) => {
      release_native_resident_environment(graph, env) |> ignore
      return Err(Database(issue))
    }
  }
  match
    @strategy.confirm_resident_environment(
      graph,
      environment,
      run.database_memory_bytes,
    ) {
    Ok(_) => Ok(env)
    Err(issue) => {
      release_native_resident_environment(graph, env) |> ignore
      Err(DuckDB(Start(Strategy(issue))))
    }
  }
}

///|
/// Import only producers that are not already committed tables of this exact
/// environment generation. A committed resident table is reused as is.
fn import_native_resident_inputs(
  run : NativeStandardStrategyRun,
  env : NativeResidentEnvironment,
  task : Int32,
) -> Result[Unit, NativeStandardStrategyRunIssue] {
  let graph = @duckdb_standard_host.dispatch_run(run.dispatch)
  guard @duckdb_standard_host.dispatch_resident_inputs(run.dispatch, task)
    is Some(inputs) else {
    return Err(InvalidSelection)
  }
  let environment = @duckdb_driver.resident_store_environment(env.store)
  let frame_bytes = match run.retained_profile {
    Some(profile) => profile.max_batch_bytes
    None => 1
  }
  for input in inputs {
    let (producer, bytes, entries, names) = input
    if @strategy.resident_table_at(graph, environment, producer) is Some(_) {
      env.borrowed_inputs += 1
      continue
    }
    let phase = ResidentInputImport(task, producer)
    run.observe_phase_event(Begin(phase))
    let imported = import_native_resident_table(
      graph,
      env,
      producer,
      bytes,
      entries,
      names,
      run.import_limits,
      run.transfer_bytes,
      frame_bytes,
      storage => native_standard_retained_storage(run, producer, storage),
    )
    run.observe_phase_event(End(phase, imported is Ok(_)))
    match imported {
      Ok(_) => ()
      Err(issue) => return Err(DuckDB(issue))
    }
  }
  Ok(())
}

///|
fn borrow_native_resident_inputs(
  run : NativeStandardStrategyRun,
  env : NativeResidentEnvironment,
  setup : @duckdb_driver.StrategyComputeHostConfiguration,
  task : Int32,
) -> Result[NativeResidentTaskBinding, NativeStandardStrategyRunIssue] {
  let graph = @duckdb_standard_host.dispatch_run(run.dispatch)
  guard @duckdb_standard_host.dispatch_resident_inputs(run.dispatch, task)
    is Some(inputs) &&
    inputs.length() > 0 else {
    return Err(InvalidSelection)
  }
  let environment = @duckdb_driver.resident_store_environment(env.store)
  let tables = []
  for input in inputs {
    guard @strategy.resident_table_at(graph, environment, input.0)
      is Some(table) else {
      return Err(InvalidSelection)
    }
    tables.push(table)
  }
  let (_, _, entries, names) = inputs[inputs.length() - 1]
  match
    @duckdb_driver.borrow_configured_resident_inputs(
      setup,
      env.store,
      tables,
      entries,
      names,
      run.import_limits.max_sql_bytes,
    ) {
    Ok(borrowed) => {
      let fault = run.resident_fault
      run.resident_fault = None
      Ok({
        environment: env,
        inputs: borrowed,
        max_sql_bytes: run.import_limits.max_sql_bytes,
        row_bytes: native_resident_row_bytes(run),
        fault,
      })
    }
    Err(issue) => Err(DuckDB(Start(Strategy(issue))))
  }
}

///|
/// Frame bound of any retained holding a resident task may re-read. The task
/// enforces it at use because its reservation is sized from it.
fn native_resident_row_bytes(run : NativeStandardStrategyRun) -> Int32 {
  match run.retained_profile {
    Some(profile) => profile.max_batch_bytes
    None => 1
  }
}

///|
/// Size the task's native allowance and admit the task's whole execution
/// demand (native allowance, the connector's receiver scratch, and the shared
/// engine reservation) against its selected envelope before any import or
/// native work. Common admission repeats the same check at start.
fn native_resident_task_allowance(
  run : NativeStandardStrategyRun,
  setup : @duckdb_driver.StrategyComputeHostConfiguration,
  task : Int32,
) -> Result[Int64, NativeStandardStrategyRunIssue] {
  let graph = @duckdb_standard_host.dispatch_run(run.dispatch)
  guard @duckdb_standard_host.dispatch_resident_inputs(run.dispatch, task)
    is Some(inputs) &&
    @duckdb_driver.configured_compute_plan(
      @duckdb_driver.configured_strategy_compute_configuration(setup),
    )
    is Some(plan) else {
    return Err(InvalidSelection)
  }
  let retained = match
    @duckdb_driver.configured_strategy_output_file_bytes(setup) {
    Some(bytes) => bytes > 0L
    None => false
  }
  guard native_resident_task_scratch_bytes(
      run.import_limits,
      inputs.length(),
      @resources.ledger_limits(@strategy.captured_dag_ledger(graph)).holdings,
      @duckdb.fixed_query_parameter_count(@duckdb.fixed_compute_query(plan)),
      run.retained_profile.map(profile => profile.max_batch_bytes),
    )
    is Some(native) &&
    @duckdb_driver.configured_strategy_scratch_capacity(setup, retained~)
    is Some(receiver) &&
    @strategy.strategy_task_envelope(graph, task) is Some(envelope) else {
    return Err(InvalidSelection)
  }
  let demand = native + receiver + run.database_memory_bytes
  run.resident_task_demand_bytes = demand
  if demand > envelope.execution_bytes {
    return Err(DuckDB(Start(Strategy(Physical(InvalidCharge)))))
  }
  Ok(native)
}

///|
/// The exact retained holding of a completed producer whose storage is being
/// copied into the environment. Selection is by producer occurrence, never by
/// content identity or path.
fn native_standard_retained_storage(
  run : NativeStandardStrategyRun,
  producer : Int32,
  storage : @execution.ProducerStorage,
) -> NativeComputeRetainedInput? {
  let graph = @duckdb_standard_host.dispatch_run(run.dispatch)
  guard @strategy.captured_task_target(graph, producer) is Some(target) &&
    @strategy.captured_task_output(graph, producer, target) is Some(output) &&
    @execution.producer_storage_retained_material(storage) is Some(material) &&
    @execution.retained_completed_material_matches(material, output) else {
    return None
  }
  // captured_task_output adds a fresh liveness restriction to the same owned
  // completion. Match its exact material, not the wrapper object's address;
  // the installed file resolver still requires that same retained occurrence.
  native_standard_retained_result(run, output)
}

///|
pub fn native_standard_strategy_run_resident_observation(
  run : NativeStandardStrategyRun,
) -> NativeStandardResidentObservation {
  let mut imports = 0
  let mut imported_rows = 0
  let mut borrowed_inputs = 0
  let mut temporary_views = 0L
  let mut tables = 0L
  for env in run.resident_environments {
    imports += env.imports
    imported_rows += env.imported_rows
    borrowed_inputs += env.borrowed_inputs
    if env.database is Some(database) && !env.database_closed {
      match
        database.query_i64(
          "SELECT count(*) FROM duckdb_views() WHERE temporary AND NOT internal",
        ) {
        Ok(count) if temporary_views >= 0L => temporary_views += count
        _ => temporary_views = -1L
      }
      match
        database.query_i64(
          "SELECT count(*) FROM duckdb_tables() WHERE NOT internal",
        ) {
        Ok(count) if tables >= 0L => tables += count
        _ => tables = -1L
      }
    }
  }
  {
    environments: run.resident_environments.length(),
    imports,
    imported_rows,
    borrowed_inputs,
    unconfirmed_environments: run.resident_environments
    .filter(env => env.unconfirmed)
    .length(),
    import_scratch_bytes: run.resident_environments.fold(init=0L, (bytes, env) => {
      Int64::max(bytes, env.import_scratch_bytes)
    }),
    task_demand_bytes: run.resident_task_demand_bytes,
    temporary_views,
    tables,
  }
}

///|
/// Original checked coordinate retained by the Owner's execution view.
/// The caller cannot supply or replace this mapping.
pub fn native_standard_strategy_original_task(
  run : NativeStandardStrategyRun,
  task : Int32,
) -> Int32? {
  @strategy.graph_task_original_index(
    @strategy.captured_dag_graph(
      @duckdb_standard_host.dispatch_run(run.dispatch),
    ),
    task,
  )
}
