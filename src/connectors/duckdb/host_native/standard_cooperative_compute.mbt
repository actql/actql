///|
pub(all) struct CooperativeComputeObservation {
  completed : Bool
  stopped : Bool
  release : () -> Bool
}

///|
pub type CooperativeComputeCommand = async (
  String,
  Array[@duckdb.PhysicalParameter],
  Bool,
  (String) -> Bool,
  (Int32, String) -> Bool,
) -> Bool noraise

///|
pub type CooperativeComputeTransaction = async (
  async () -> Bool noraise,
  CooperativeComputeCommand,
  async () -> Bool noraise,
) -> Bool noraise

///|
/// One physical connection with its own stop observation. Only the common
/// task can supply statements or admit their output.
pub type CooperativeCompute = async (
  Int64,
  @duckdb.TransportColumnLimits,
  CooperativePhysicalBounds,
  (Int64) -> Bool,
  CooperativeComputeTransaction,
  () -> Bool,
) -> CooperativeComputeObservation noraise

///|
fn activate_selected_standard_strategy_task(
  run : NativeStandardStrategyRun,
  task : Int32,
) -> Result[Unit, NativeStandardStrategyRunIssue] {
  // In-process compute consumes already admitted Source captures. Remote
  // dispatch and transfer retain their separate authority gates.
  if @strategy.authorize_captured_task_activation(
      @duckdb_standard_host.dispatch_run(run.dispatch),
      task,
      @strategy.task_activation_covered(),
    )
    is Err(_) {
    run.accepting = false
    run.stop_dispatch()
    return Err(InvalidSelection)
  }
  Ok(())
}

///|
pub async fn execute_next_cooperative_standard_strategy_task(
  run : NativeStandardStrategyRun,
  physical : CooperativeCompute,
  current : () -> Bool,
) -> Result[
  NativeStandardStrategyTaskCompletion?,
  NativeStandardStrategyRunIssue,
] noraise {
  let (task, selected, task_index) = match
    select_native_standard_strategy_task(run) {
    Ok(Some(value)) => value
    Ok(None) => return Ok(None)
    Err(issue) => return Err(issue)
  }
  let phase = SelectedTaskExecution(task_index)
  run.observe_phase_event(Begin(phase))
  let execution = if physical_equal(
      selected,
      @duckdb_standard_host.dispatch_local_registration(run.dispatch),
    ) {
    execute_selected_native_standard_strategy_task(
      run, task, selected, task_index,
    )
  } else {
    execute_cooperative_duckdb_task(
      run, task, selected, task_index, physical, current,
    )
  }
  run.observe_phase_event(End(phase, execution is Ok(_)))
  if execution is Err(_) {
    run.accepting = false
    run.stop_dispatch()
  }
  execution
}

///|
async fn execute_cooperative_duckdb_task(
  run : NativeStandardStrategyRun,
  task : @duckdb_standard_host.TaskDispatch,
  selected : @connector.CapabilityRegistration,
  task_index : Int32,
  physical : CooperativeCompute,
  current : () -> Bool,
) -> Result[
  NativeStandardStrategyTaskCompletion?,
  NativeStandardStrategyRunIssue,
] noraise {
  guard physical_equal(
    selected,
    @duckdb_standard_host.dispatch_duckdb_registration(run.dispatch),
  ) else {
    return Err(InvalidSelection)
  }
  // This transport handles a standalone database with exact in-memory output.
  // A resident or independently retained selection must supply its own physical
  // owner before it can start; do not reroute it to the standalone query.
  if run.retained_profile is Some(_) ||
    @duckdb_standard_host.dispatch_resource_binding(task) is Some(_) {
    return Err(DuckDBUnavailable)
  }
  if !current() {
    return Err(InvalidSelection)
  }
  match activate_selected_standard_strategy_task(run, task_index) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let setup = match @duckdb_standard_host.take_native_dispatch(task) {
    Ok(value) => value
    Err(issue) => return Err(Dispatch(issue))
  }
  let configuration = @duckdb_driver.configured_strategy_compute_configuration(
    setup,
  )
  let transport = @duckdb_driver.configured_compute_transport(configuration)
  guard @duckdb_driver.configured_compute_plan(configuration) is Some(plan) &&
    native_compute_import_plans(plan, transport, run.import_limits)
    is Ok(imports) else {
    return Err(CooperativeDuckDB)
  }
  let capacity = @duckdb_host.duckdb_node_capacity_quote(
    run.database_memory_bytes,
    run.transfer_bytes,
    run.import_limits.max_cells.to_int64(),
    transport.max_columns.to_int64(),
    run.import_limits.max_parameters.to_int64(),
    run.import_limits.max_sql_bytes.to_int64(),
    transport.max_rows.to_int64(),
    transport.max_bytes.to_int64(),
    0L,
    0L,
  )
  guard capacity is [_, execution_bytes] else { return Err(CooperativeDuckDB) }
  let authority : NativeComputeRuntimeAuthority = { settled: None, live: true, }
  let captured = match
    @duckdb_driver.start_configured_strategy_compute_host(
      setup,
      attempt => {
        authority.live &&
        authority.settled is Some(verified) &&
        physical_equal(verified, attempt)
      },
      run.transfer_bytes,
      execution_bytes,
    ) {
    Ok(value) => value
    Err(_) => return Err(CooperativeDuckDB)
  }
  let graph = @duckdb_standard_host.dispatch_run(run.dispatch)
  let execution = @duckdb_driver.captured_duckdb_execution(captured)
  let attempt = @duckdb_driver.captured_duckdb_attempt(captured)
  let require_current = () => run.accepting && current()
  run.cooperative_busy = true
  let observed = if @strategy.begin_task_execution_use(graph, execution)
    is Ok(_) {
    physical(
      run.database_memory_bytes,
      transport,
      {
        result: @duckdb_driver.configured_compute_limits(configuration).physical,
        max_parameters: run.import_limits.max_parameters,
        max_sql_bytes: run.import_limits.max_sql_bytes,
        transfer_bytes: run.transfer_bytes,
      },
      bytes => {
        @strategy.charge_task_execution_transfer(graph, execution, bytes)
        is Ok(_)
      },
      (begin, command, commit) => {
        require_current() &&
        begin() &&
        execute_cooperative_compute_commands(
          imports, attempt, transport, command, require_current,
        ) &&
        require_current() &&
        commit()
      },
      require_current,
    )
  } else {
    { completed: false, stopped: true, release: () => true, }
  }
  run.cooperative_busy = false
  let released = Ref(false)
  let disposed = Ref(false)
  run.cooperative_releases.push(() => {
    authority.live = false
    if !released.val {
      released.val = (observed.release)()
    }
    if observed.stopped && !released.val {
      return false
    }
    if close_native_strategy_task_execution(
        graph,
        execution,
        released.val,
        disposed.val,
      )
      is Err(_) {
      return false
    }
    disposed.val = true
    if released.val &&
      @strategy.refresh_task_execution_cleanup(graph, execution) is Ok(true) {
      authority.settled = None
      true
    } else {
      false
    }
  })
  guard require_current() && observed.completed && observed.stopped else {
    return Err(CooperativeDuckDB)
  }
  match finish_native_strategy_task(graph, task_index, captured, authority) {
    Ok(output) =>
      Ok(
        Some({
          task: task_index,
          output,
          usage: None,
          holding: native_standard_task_holding(run, output),
        }),
      )
    Err(_) => Err(CooperativeDuckDB)
  }
}

///|
async fn execute_cooperative_compute_commands(
  imports : Array[NativeComputeImportPlan],
  attempt : @duckdb_compute.DuckDBComputeAttempt,
  transport : @duckdb.TransportColumnLimits,
  command : CooperativeComputeCommand,
  current : () -> Bool,
) -> Bool noraise {
  let ignore_fields = _ => true
  let ignore_chunk = (_, _) => true
  for plan in imports {
    if !current() ||
      !command(
        @duckdb.fixed_import_create_sql(plan.imported),
        [],
        false,
        ignore_fields,
        ignore_chunk,
      ) {
      return false
    }
    for (row, count, sql, _) in plan.batches() {
      guard current() &&
        plan.parameters(row, count) is Ok(parameters) &&
        command(sql, parameters, true, ignore_fields, ignore_chunk) else {
        return false
      }
    }
  }
  guard current() && @duckdb_compute.duckdb_compute_inputs_ready(attempt) else {
    return false
  }
  let query = @duckdb.fixed_compute_query(
    @duckdb_compute.duckdb_compute_attempt_plan(attempt),
  )
  let parameters = []
  for index in 0..<@duckdb.fixed_query_parameter_count(query) {
    guard @duckdb.fixed_query_parameter(query, index) is Some(parameter) else {
      return false
    }
    parameters.push(parameter)
  }
  command(
    @duckdb.fixed_query_sql(query),
    parameters,
    false,
    fields => {
      current() &&
      @duckdb.decode_physical_fields(fields, transport) is Ok(value) &&
      @duckdb_compute.begin_duckdb_compute_result(attempt, value) is Ok(_)
    },
    (rows, chunk) => {
      current() &&
      @duckdb.decode_transport_columns(chunk, transport) is Ok(columns) &&
      @duckdb_compute.receive_duckdb_compute_chunk(attempt, rows, columns)
      is Ok(_)
    },
  ) &&
  @duckdb_compute.finish_duckdb_compute_result(attempt) is Ok(_)
}
