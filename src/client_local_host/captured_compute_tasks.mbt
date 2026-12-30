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
pub(all) struct LocalCapturedCompute {
  select : LocalCapturedComputeSelection
  complete_local : (Int32) -> Result[Unit, LocalValuesExecutionIssue]
}

///|
fn finish_captured_compute_execution(
  run : @strategy.CapturedDAG,
  available : Ref[Bool],
  require_current : () -> Bool,
  tasks : ((Int32) -> ValuesResultRead?, () -> Bool),
  _result : Int32,
) -> Result[LocalValuesExecution, LocalValuesExecutionIssue] {
  Ok({ run, available, require_current, tasks, primary: None, })
}
