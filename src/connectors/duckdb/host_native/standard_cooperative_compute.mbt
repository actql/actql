///|
pub(all) struct CooperativeComputeObservation {
  completed : Bool
  stopped : Bool
  release : () -> Bool
  primary : String?
  rollback : String?
  cleanup : String?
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
  let plan = match
    prepare_native_strategy_task_plan(setup, run.import_limits, false) {
    Ok(value) => value
    Err(issue) => return Err(DuckDB(Start(Physical(issue))))
  }
  let transport = plan.transport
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
  guard capacity is [_, execution_bytes] else {
    return Err(DuckDB(Start(Physical(InvalidLimits))))
  }
  let (captured, authority) = match
    admit_native_strategy_task(setup, run.transfer_bytes, execution_bytes) {
    Ok(value) => value
    Err(issue) => return Err(DuckDB(Start(issue)))
  }
  let graph = @duckdb_standard_host.dispatch_run(run.dispatch)
  let execution = @duckdb_driver.captured_duckdb_execution(captured)
  let attempt = @duckdb_driver.captured_duckdb_attempt(captured)
  let require_current = () => run.accepting && current()
  run.cooperative_busy = true
  let beginning = begin_native_strategy_task(graph, captured)
  let task_failure : Ref[NativeStrategyComputeIssue?] = Ref(None)
  let observed = if beginning is Ok(_) {
    physical(
      run.database_memory_bytes,
      transport,
      {
        result: plan.compute_limits.physical,
        max_parameters: run.import_limits.max_parameters,
        max_sql_bytes: run.import_limits.max_sql_bytes,
        transfer_bytes: run.transfer_bytes,
      },
      bytes => {
        @strategy.charge_task_execution_transfer(graph, execution, bytes)
        is Ok(_)
      },
      (begin, command, commit) => {
        for step in native_strategy_transaction_steps(plan.imports) {
          if !require_current() {
            task_failure.val = Some(Physical(RuntimeState))
            return false
          }
          let succeeded = match step {
            BeginTransaction => begin()
            ImportInput(input) =>
              execute_cooperative_compute_import(
                input, command, require_current, task_failure,
              )
            ReadResult =>
              execute_cooperative_compute_query(
                attempt, transport, command, require_current, task_failure,
              )
            CommitTransaction => commit()
          }
          if !succeeded {
            return false
          }
        }
        true
      },
      require_current,
    )
  } else {
    {
      completed: false,
      stopped: true,
      release: () => true,
      primary: None,
      rollback: None,
      cleanup: None,
    }
  }
  run.cooperative_busy = false
  retain_cooperative_strategy_task(
    run.runtimes,
    task_index,
    graph,
    execution,
    authority,
    observed,
  )
  if beginning is Err(primary) {
    return Err(
      DuckDB(
        Execution({ primary, rollback: None, settlement: None, cleanup: None, }),
      ),
    )
  }
  guard require_current() && observed.completed && observed.stopped else {
    let primary = match task_failure.val {
      Some(issue) => issue
      None =>
        Physical(
          CooperativeTransport(
            observed.primary.unwrap_or("Task did not complete"),
          ),
        )
    }
    return Err(
      DuckDB(
        Execution({
          primary,
          rollback: observed.rollback.map(issue => @native_duckdb.Query(issue)),
          settlement: None,
          cleanup: observed.cleanup,
        }),
      ),
    )
  }
  match finish_native_strategy_task(graph, task_index, captured, authority) {
    Ok(output) =>
      Ok(
        Some({
          task: task_index,
          output,
          usage: native_strategy_attempt_usage(captured).map(
            native_standard_task_usage,
          ),
          holding: native_standard_task_holding(run, output),
        }),
      )
    Err(primary) =>
      Err(
        DuckDB(
          Execution({
            primary,
            rollback: None,
            settlement: None,
            cleanup: None,
          }),
        ),
      )
  }
}

///|
fn cooperative_strategy_task_failed(
  primary : Ref[NativeStrategyComputeIssue?],
  issue : NativeComputeExecutionIssue,
) -> Bool {
  if primary.val is None {
    primary.val = Some(Physical(issue))
  }
  false
}

///|
async fn execute_cooperative_compute_import(
  plan : NativeComputeImportPlan,
  command : CooperativeComputeCommand,
  current : () -> Bool,
  primary : Ref[NativeStrategyComputeIssue?],
) -> Bool noraise {
  let ignore_fields = _ => true
  let ignore_chunk = (_, _) => true
  if !command(
      @duckdb.fixed_import_create_sql(plan.imported),
      [],
      false,
      ignore_fields,
      ignore_chunk,
    ) {
    return false
  }
  for (row, count, sql, _) in plan.batches() {
    if !current() {
      return cooperative_strategy_task_failed(primary, RuntimeState)
    }
    let parameters = match plan.parameters(row, count) {
      Ok(value) => value
      Err(issue) => return cooperative_strategy_task_failed(primary, issue)
    }
    if !command(sql, parameters, true, ignore_fields, ignore_chunk) {
      return false
    }
  }
  true
}

///|
async fn execute_cooperative_compute_query(
  attempt : @duckdb_compute.DuckDBComputeAttempt,
  transport : @duckdb.TransportColumnLimits,
  command : CooperativeComputeCommand,
  current : () -> Bool,
  primary : Ref[NativeStrategyComputeIssue?],
) -> Bool noraise {
  guard current() && @duckdb_compute.duckdb_compute_inputs_ready(attempt) else {
    return cooperative_strategy_task_failed(primary, RuntimeState)
  }
  let query = @duckdb.fixed_compute_query(
    @duckdb_compute.duckdb_compute_attempt_plan(attempt),
  )
  let parameters = []
  for index in 0..<@duckdb.fixed_query_parameter_count(query) {
    guard @duckdb.fixed_query_parameter(query, index) is Some(parameter) else {
      return cooperative_strategy_task_failed(primary, ParameterCount)
    }
    parameters.push(parameter)
  }
  if !command(
      @duckdb.fixed_query_sql(query),
      parameters,
      false,
      fields => {
        if !current() {
          return cooperative_strategy_task_failed(primary, RuntimeState)
        }
        let value = match @duckdb.decode_physical_fields(fields, transport) {
          Ok(value) => value
          Err(issue) =>
            return cooperative_strategy_task_failed(primary, Fields(issue))
        }
        match @duckdb_compute.begin_duckdb_compute_result(attempt, value) {
          Ok(_) => true
          Err(issue) =>
            cooperative_strategy_task_failed(primary, Compute(issue))
        }
      },
      (rows, chunk) => {
        if !current() {
          return cooperative_strategy_task_failed(primary, RuntimeState)
        }
        let columns = match @duckdb.decode_transport_columns(chunk, transport) {
          Ok(value) => value
          Err(issue) =>
            return cooperative_strategy_task_failed(primary, Columns(issue))
        }
        match
          @duckdb_compute.receive_duckdb_compute_chunk(attempt, rows, columns) {
          Ok(_) => true
          Err(issue) =>
            cooperative_strategy_task_failed(primary, Compute(issue))
        }
      },
    ) {
    return false
  }
  match @duckdb_compute.finish_duckdb_compute_result(attempt) {
    Ok(_) => true
    Err(issue) => cooperative_strategy_task_failed(primary, Compute(issue))
  }
}
