///|
/// None means the original strategy picked Local. An external realization
/// advances and completes its own physical slot on this same DAG.
pub type LocalCapturedComputeSelection = (
  Int32,
  @strategy.CapturedManagedRelationRead,
) -> Result[
  ((Int32) -> Result[LocalValuesComputeTurn, LocalValuesExecutionIssue])?,
  LocalValuesExecutionIssue,
]

///|
/// The original execution's completed output handles. A physical result
/// already committed directly to the DAG needs no Local retained handle.
struct LocalCapturedTaskOutputs {
  run : @strategy.CapturedDAG
  available : Ref[Bool]
  tasks : ((Int32) -> ValuesResultRead?, () -> Bool)
}

///|
/// Cooperate with the original captured DAG when the installed Compute
/// registry has both a Local provider and an external realization.
pub fn prepare_installed_captured_compute_scope(
  plan : ClientInstalledManagedCapturePlan,
  setup : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  current : () -> Bool,
  acquire : async (Int32) -> Result[Unit, LocalValuesExecutionIssue] noraise,
  select : LocalCapturedComputeSelection,
  complete : (Int32) -> Result[Unit, LocalValuesExecutionIssue],
  carrier_storage~ : ((Int32) -> LocalCarrierSnapshotStorage?)? = None,
  cleanup_ready~ : (() -> Bool)? = None,
) -> Result[
  LocalValuesTaskExecutionScope[LocalCapturedTaskOutputs],
  LocalValuesExecutionFailure,
] {
  let run = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(setup),
  )
  guard physical_equal(plan.graph, @strategy.captured_dag_graph(run)) &&
    installed_capture_plan_is_duckdb(plan, plan.prepared) else {
    return Err(failed_local_values_execution(UnsupportedGraph))
  }
  let capacity = plan.capacity_plan
  guard local_finalization_round_bound(
      capacity.execution.max_work,
      capacity.execution.rows.max_rows,
      capacity.imports.wire.max_columns,
      capacity.execution.rows.output_values.max_nodes,
    )
    is Some(rounds) else {
    return Err(failed_local_values_execution(InvalidLimits))
  }
  prepare_local_tasks_guarded(
    setup,
    whole_file_current_work(),
    rounds,
    current,
    (run, available, _, tasks, _) => Ok({ run, available, tasks, }),
    first=@strategy.graph_captured_prefix(plan.graph),
    captured_source=Some(plan),
    acquire_prefix=Some(acquire),
    select_compute=Some(select),
    complete_local=Some(complete),
    carrier_storage~,
    cleanup_ready~,
  )
}

///|
pub fn LocalCapturedTaskOutputs::close(self : Self) -> Bool {
  self.available.val = false
  (self.tasks.1)()
}
