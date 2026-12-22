///|
/// The standard strategy runner keeps physical failures separate from common
/// DAG lifecycle failures. Neither category can manufacture the other one's
/// settlement or completion evidence.
pub(all) enum NativeStrategyComputeIssue {
  Physical(NativeComputeExecutionIssue)
  Strategy(@strategy.RunIssue)
  Settlement(@resources.LedgerIssue)
  MissingOutput
}

///|
/// Physical policy for a selected task's independent native file holding.
/// The exact byte reservation is supplied by the configured DuckDB dispatch.
pub(all) struct NativeStrategyRetainedOutputProfile {
  root_path : String
  run_occurrence : String
  max_file_bytes : Int64
  wire : @execution.RowWireLimits
  max_batch_bytes : Int32
  max_chunk_rows : Int32
}

///|
/// A failed physical release remains distinct from common ledger cleanup.
pub(all) enum NativeStrategyComputeCleanupIssue {
  Ledger(@resources.LedgerIssue)
  FileRelease(@retained_file.NativeRetainedTaskFileIssue)
  LocalCleanup
}

///|
pub(all) struct NativeStrategyComputeFailure {
  primary : NativeStrategyComputeIssue
  rollback : @native_duckdb.NativeDuckDBIssue?
  settlement : @resources.LedgerIssue?
  cleanup : String?
}

///|
priv struct NativeStrategyTaskPlan {
  transport : @duckdb.TransportColumnLimits
  compute_limits : @duckdb_compute.DuckDBComputeLimits
  imports : Array[NativeComputeImportPlan]
}

///|
/// Both transports use the selected attempt's checked plan. Resident inputs
/// are already committed tables, so their physical port has no task imports.
fn prepare_native_strategy_task_plan(
  setup : @duckdb_driver.StrategyComputeHostConfiguration,
  limits : NativeComputeImportLimits,
  resident : Bool,
) -> Result[NativeStrategyTaskPlan, NativeComputeExecutionIssue] {
  let compute = @duckdb_driver.configured_strategy_compute_configuration(setup)
  let transport = @duckdb_driver.configured_compute_transport(compute)
  let compute_limits = @duckdb_driver.configured_compute_limits(compute)
  guard @duckdb_driver.configured_compute_plan(compute) is Some(plan) else {
    return Err(RuntimeState)
  }
  if resident {
    Ok({ transport, compute_limits, imports: [], })
  } else {
    native_compute_import_plans(plan, transport, limits).map(imports => {
      transport,
      compute_limits,
      imports,
    })
  }
}

///|
fn admit_native_strategy_task(
  setup : @duckdb_driver.StrategyComputeHostConfiguration,
  transfer_bytes : Int64,
  execution_bytes : Int64,
  resident? : @duckdb_driver.DuckDBResidentInputs,
  retained_storage? : (Int64, () -> Bool),
) -> Result[
  (@duckdb_driver.CapturedDuckDBTask, NativeComputeRuntimeAuthority),
  NativeStrategyComputeIssue,
] {
  let authority : NativeComputeRuntimeAuthority = { settled: None, live: true, }
  match
    @duckdb_driver.start_configured_strategy_compute_host(
      setup,
      current => {
        authority.live &&
        authority.settled is Some(settled) &&
        physical_equal(settled, current)
      },
      transfer_bytes,
      execution_bytes,
      resident?,
      retained_storage?,
    ) {
    Ok(task) => Ok((task, authority))
    Err(issue) => {
      authority.live = false
      Err(Strategy(issue))
    }
  }
}

///|
/// Sequence for a task-owned connection. Only the physical operations differ
/// between the direct driver and the cooperative driver.
priv enum NativeStrategyTransactionStep {
  BeginTransaction
  ImportInput(NativeComputeImportPlan)
  ReadResult
  CommitTransaction
}

///|
fn native_strategy_transaction_steps(
  imports : Array[NativeComputeImportPlan],
) -> Iter[NativeStrategyTransactionStep] {
  let mut index = -1
  Iter(() => {
    let current = index
    index += 1
    if current < 0 {
      Some(BeginTransaction)
    } else if current < imports.length() {
      Some(ImportInput(imports[current]))
    } else if current == imports.length() {
      Some(ReadResult)
    } else if current == imports.length() + 1 {
      Some(CommitTransaction)
    } else {
      None
    }
  })
}

///|
fn begin_native_strategy_task(
  graph : @strategy.CapturedDAG,
  task : @duckdb_driver.CapturedDuckDBTask,
) -> Result[Unit, NativeStrategyComputeIssue] {
  @strategy.begin_task_execution_use(
    graph,
    @duckdb_driver.captured_duckdb_execution(task),
  ).map_err(issue => Settlement(issue))
}

///|
fn refresh_native_strategy_task_cleanup(
  graph : @strategy.CapturedDAG,
  execution : @strategy.TaskExecution,
  authority : NativeComputeRuntimeAuthority,
  physical_cleanup_confirmed~ : Bool = true,
) -> Result[Bool, @resources.LedgerIssue] {
  @strategy.refresh_task_execution_cleanup(graph, execution).map(released => {
    if released && physical_cleanup_confirmed {
      authority.settled = None
    }
    released
  })
}

///|
/// Standard native ownership of one dispatcher-selected strategy task. The
/// common TaskExecution owns reservation, settlement, publication and cleanup;
/// this runner owns only the physical DuckDB connection and observations.
struct NativeStrategyComputeRuntime {
  graph : @strategy.CapturedDAG
  task_index : Int32
  task : @duckdb_driver.CapturedDuckDBTask
  database : @native_duckdb.Database
  transport : @duckdb.TransportColumnLimits
  compute_limits : @duckdb_compute.DuckDBComputeLimits
  imports : Array[NativeComputeImportPlan]
  authority : NativeComputeRuntimeAuthority
  retained_profile : NativeStrategyRetainedOutputProfile?
  retained_bytes : Int64?
  retained_file : Ref[@retained_file.NativeRetainedTaskFile?]
  mut retained_output : @execution.RetainedOutputHandle[
    @retained_file.NativeRetainedTaskFile,
  ]?
  mut output : @execution.CompletedOutput?
  mut started : Bool
  mut physical_active : Bool
  mut database_closed : Bool
  mut task_disposed : Bool
  resident : NativeResidentTaskBinding?
}

///|
fn finish_native_strategy_task(
  graph : @strategy.CapturedDAG,
  task_index : Int32,
  task : @duckdb_driver.CapturedDuckDBTask,
  authority : NativeComputeRuntimeAuthority,
  resident_output~ : Bool = false,
) -> Result[@execution.CompletedOutput, NativeStrategyComputeIssue] {
  let attempt = @duckdb_driver.captured_duckdb_attempt(task)
  authority.settled = Some(attempt)
  match
    @strategy.settle_task_execution(
      graph,
      @duckdb_driver.captured_duckdb_execution(task),
      true,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Settlement(issue))
  }
  if resident_output {
    let execution = @duckdb_driver.captured_duckdb_execution(task)
    match @strategy.confirm_captured_resident_output(graph, execution) {
      Ok(_) => ()
      Err(issue) => return Err(Strategy(issue))
    }
  }
  match @duckdb_driver.complete_captured_duckdb_task(graph, task) {
    Ok(_) => ()
    Err(issue) => return Err(Strategy(issue))
  }
  let target = @duckdb.fixed_query_target(
    @duckdb.fixed_compute_query(
      @duckdb_compute.duckdb_compute_attempt_plan(attempt),
    ),
  )
  match @strategy.captured_task_output(graph, task_index, target) {
    Some(output) => Ok(output)
    None => Err(MissingOutput)
  }
}

///|
/// A task-owned database stops with its close. A borrowed resident database
/// belongs to the Run's environment: this task is stopped only by its own
/// confirmed transaction end or by the environment's destruction.
fn close_native_strategy_database(
  runtime : NativeStrategyComputeRuntime,
) -> Unit {
  if runtime.database_closed {
    return
  }
  match runtime.resident {
    Some(binding) =>
      if binding.environment.database_closed {
        runtime.database_closed = true
        runtime.physical_active = false
      }
    None => {
      runtime.database.close()
      runtime.database_closed = true
      runtime.physical_active = false
    }
  }
}

///|
fn dispose_native_strategy_task(
  runtime : NativeStrategyComputeRuntime,
) -> @resources.LedgerIssue? {
  let execution = @duckdb_driver.captured_duckdb_execution(runtime.task)
  let (disposed, settlement) = settle_native_strategy_task_cleanup(
    runtime.graph,
    execution,
    !runtime.physical_active,
    runtime.task_disposed,
    dispose_when_unsettled=true,
  )
  runtime.task_disposed = disposed
  settlement
}

///|
/// Closing a logical owner and proving that its physical use stopped are
/// independent. A failed native execution may close its consumer immediately;
/// the same ledger reservation still needs a confirmed settlement on retry.
fn settle_native_strategy_task_cleanup(
  graph : @strategy.CapturedDAG,
  execution : @strategy.TaskExecution,
  stopped : Bool,
  disposed : Bool,
  dispose_when_unsettled~ : Bool = false,
) -> (Bool, @resources.LedgerIssue?) {
  let failure = match
    @strategy.settle_task_execution(graph, execution, stopped) {
    Ok(_) => None
    Err(issue) => Some(issue)
  }
  if disposed {
    (true, failure)
  } else if failure is None || dispose_when_unsettled {
    @strategy.close_task_execution(graph, execution)
    (true, failure)
  } else {
    (false, failure)
  }
}

///|
/// Preflight uses only the already-selected plan and starts no reservation or
/// I/O. The common task is registered before the transaction can begin.
pub fn start_native_strategy_compute_runtime(
  setup : @duckdb_driver.StrategyComputeHostConfiguration,
  database : @native_duckdb.Database,
  import_limits : NativeComputeImportLimits,
  transfer_bytes : Int64,
  execution_bytes : Int64,
  retained_profile? : NativeStrategyRetainedOutputProfile,
) -> Result[NativeStrategyComputeRuntime, NativeStrategyComputeIssue] {
  start_native_strategy_runtime(
    setup,
    database,
    import_limits,
    transfer_bytes,
    execution_bytes,
    retained_profile?,
  )
}

///|
/// A resident start borrows the environment database and the exact committed
/// input tables selected by the portable strategy. Failure before common
/// admission returns those borrowers and never closes the shared database.
fn start_native_strategy_runtime(
  setup : @duckdb_driver.StrategyComputeHostConfiguration,
  database : @native_duckdb.Database,
  import_limits : NativeComputeImportLimits,
  transfer_bytes : Int64,
  execution_bytes : Int64,
  retained_profile? : NativeStrategyRetainedOutputProfile,
  resident? : NativeResidentTaskBinding,
) -> Result[NativeStrategyComputeRuntime, NativeStrategyComputeIssue] {
  let abandon = fn() {
    match resident {
      Some(binding) =>
        @duckdb_driver.cancel_resident_inputs(binding.inputs) |> ignore
      None => database.close()
    }
  }
  let plan = match
    prepare_native_strategy_task_plan(setup, import_limits, resident is Some(_)) {
    Ok(value) => value
    Err(issue) => {
      abandon()
      return Err(Physical(issue))
    }
  }
  let retained_bytes = @duckdb_driver.configured_strategy_output_file_bytes(
    setup,
  )
  match (retained_bytes, retained_profile) {
    (Some(bytes), Some(profile)) if bytes > 0L &&
      bytes == profile.max_file_bytes &&
      profile.root_path != "" &&
      profile.run_occurrence != "" &&
      profile.max_batch_bytes > 0 &&
      profile.max_batch_bytes <= plan.transport.max_bytes &&
      profile.max_chunk_rows > 0 &&
      profile.max_chunk_rows <= plan.transport.max_rows => ()
    (None, None) | (Some(0L), None) => ()
    _ => {
      abandon()
      return Err(Physical(InvalidLimits))
    }
  }
  let retained_file : Ref[@retained_file.NativeRetainedTaskFile?] = Ref(None)
  let retained_storage : (Int64, () -> Bool)? = match retained_bytes {
    Some(bytes) if bytes > 0L =>
      Some(
        (
          bytes,
          fn() {
            match retained_file.val {
              Some(file) => file.release_confirmed()
              None => true
            }
          },
        ),
      )
    _ => None
  }
  let (task, authority) = match
    admit_native_strategy_task(
      setup,
      transfer_bytes,
      execution_bytes,
      resident?=resident.map(binding => binding.inputs),
      retained_storage?,
    ) {
    Ok(value) => value
    Err(issue) => {
      abandon()
      return Err(issue)
    }
  }
  let (graph, task_index) = @duckdb_driver.configured_strategy_compute_graph(
    setup,
  )
  Ok({
    graph,
    task_index,
    task,
    database,
    transport: plan.transport,
    compute_limits: plan.compute_limits,
    imports: plan.imports,
    authority,
    retained_profile,
    retained_bytes,
    retained_file,
    retained_output: None,
    output: None,
    started: false,
    physical_active: false,
    database_closed: false,
    task_disposed: false,
    resident,
  })
}

///|
/// Run the physical transaction, prove native stop, settle the common task,
/// and only then cross the common DAG completion boundary.
pub fn execute_native_strategy_compute_runtime(
  runtime : NativeStrategyComputeRuntime,
  retained_source? : (@execution.ProducerRead) -> NativeComputeRetainedInput?,
) -> Result[@execution.CompletedOutput, NativeStrategyComputeFailure] {
  if runtime.started || runtime.task_disposed {
    return Err({
      primary: Physical(RuntimeState),
      rollback: None,
      settlement: None,
      cleanup: None,
    })
  }
  runtime.started = true
  // The registered task is now entering the actual Native driver. Consume
  // its original attempt before file/transaction work, never at preparation.
  match begin_native_strategy_task(runtime.graph, runtime.task) {
    Ok(_) => ()
    Err(primary) => {
      close_native_strategy_database(runtime)
      let settlement = dispose_native_strategy_task(runtime)
      return Err({ primary, rollback: None, settlement, cleanup: None, })
    }
  }
  let retained : NativeComputeRetainedOutput? = match
    (runtime.retained_profile, runtime.retained_bytes) {
    (Some(profile), Some(bytes)) => {
      let file = match
        @retained_file.begin_native_retained_task_file(
          profile.root_path,
          profile.run_occurrence + "-task-" + runtime.task_index.to_string(),
          bytes,
        ) {
        Ok(value) => value
        Err(issue) => {
          close_native_strategy_database(runtime)
          let settlement = dispose_native_strategy_task(runtime)
          return Err({
            primary: Physical(RetainedFile(issue)),
            rollback: None,
            settlement,
            cleanup: None,
          })
        }
      }
      runtime.retained_file.val = Some(file)
      Some({
        file,
        wire: profile.wire,
        max_batch_bytes: profile.max_batch_bytes,
        max_chunk_rows: profile.max_chunk_rows,
      })
    }
    _ => None
  }
  if runtime.resident is Some(binding) {
    return execute_native_resident_transaction(
      runtime, binding, retained, retained_source,
    )
  }
  let attempt = @duckdb_driver.captured_duckdb_attempt(runtime.task)
  let execution = @duckdb_driver.captured_duckdb_execution(runtime.task)
  for step in native_strategy_transaction_steps(runtime.imports) {
    let observed : Result[Unit, NativeComputeExecutionIssue] = match step {
      BeginTransaction => {
        runtime.physical_active = true
        runtime.database.begin_transaction().map_err(issue => Runtime(issue))
      }
      ImportInput(plan) =>
        execute_native_compute_import(
          runtime.database,
          plan,
          runtime.transport.max_bytes,
          attempt~,
          retained_source?,
          on_retained_bytes=bytes => {
            @strategy.charge_task_execution_transfer(
              runtime.graph,
              execution,
              bytes.to_int64(),
            ).map_err(issue => RetainedTransfer(issue))
          },
        )
      ReadResult =>
        execute_native_compute_query(
          attempt,
          runtime.database,
          runtime.transport,
          runtime.compute_limits,
          retained?,
        ).map(output => runtime.retained_output = output)
      CommitTransaction =>
        runtime.database.commit_transaction().map_err(issue => Runtime(issue))
    }
    if observed is Err(primary) {
      let rollback = match step {
        BeginTransaction => None
        _ =>
          match runtime.database.rollback_transaction() {
            Ok(_) => None
            Err(issue) => Some(issue)
          }
      }
      close_native_strategy_database(runtime)
      let settlement = dispose_native_strategy_task(runtime)
      let failure : NativeStrategyComputeIssue = match primary {
        RetainedTransfer(issue) => Strategy(Physical(issue))
        issue => Physical(issue)
      }
      return Err({ primary: failure, rollback, settlement, cleanup: None, })
    }
  }
  close_native_strategy_database(runtime)
  match
    finish_native_strategy_task(
      runtime.graph,
      runtime.task_index,
      runtime.task,
      runtime.authority,
    ) {
    Ok(output) => {
      runtime.output = Some(output)
      Ok(output)
    }
    Err(primary) => {
      let settlement = dispose_native_strategy_task(runtime)
      Err({ primary, rollback: None, settlement, cleanup: None, })
    }
  }
}

///|
pub fn native_strategy_compute_runtime_output(
  runtime : NativeStrategyComputeRuntime,
) -> Result[@execution.CompletedOutput, NativeStrategyComputeIssue] {
  if runtime.task_disposed {
    return Err(Physical(RuntimeState))
  }
  match runtime.output {
    Some(output) => Ok(output)
    None => Err(MissingOutput)
  }
}

///|
/// Close physical and common owners. A failed ledger transition remains
/// retryable through another call and is never converted to confirmed cleanup.
pub fn close_native_strategy_compute_runtime(
  runtime : NativeStrategyComputeRuntime,
) -> Result[Bool, NativeStrategyComputeCleanupIssue] {
  runtime.authority.live = false
  if runtime.retained_file.val is Some(file) {
    file.stop_use()
  }
  close_native_strategy_database(runtime)
  let execution = @duckdb_driver.captured_duckdb_execution(runtime.task)
  let (disposed, settlement) = settle_native_strategy_task_cleanup(
    runtime.graph,
    execution,
    !runtime.physical_active,
    runtime.task_disposed,
  )
  runtime.task_disposed = disposed
  if settlement is Some(issue) {
    return Err(Ledger(issue))
  }
  if runtime.physical_active {
    // A resident transaction whose end was not confirmed keeps its common
    // reservation until the shared database itself is destroyed.
    return Ok(false)
  }
  let file_failure = match runtime.retained_file.val {
    Some(file) =>
      match file.reclaim_readers() {
        Err(issue) => Some(issue)
        Ok(_) =>
          match file.release() {
            Ok(_) => None
            Err(issue) => Some(issue)
          }
      }
    None => None
  }
  let common = refresh_native_strategy_task_cleanup(
    runtime.graph,
    execution,
    runtime.authority,
    physical_cleanup_confirmed=file_failure is None,
  )
  if file_failure is Some(issue) {
    return Err(FileRelease(issue))
  }
  match common {
    Ok(released) => Ok(released)
    Err(issue) => Err(Ledger(issue))
  }
}
