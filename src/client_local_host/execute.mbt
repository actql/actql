///|
/// Retained Local Values execution over the original Compute task graph.
/// Checked strategy, resource Ledger and managed completions remain owned by
/// their existing modules; this adapter drives only their installed operations.
pub struct LocalValuesExecution {
  run : @strategy.CapturedDAG
  operations : @local_driver.LocalManagedDispatchOperations[Int32]
  completed : @execution.ManagedCompletedOutput[Int32]
  available : Ref[Bool]
  priv require_current : () -> Bool
  tasks : (
    (Int32) -> (
      @local_driver.LocalManagedDispatchOperations[Int32],
      @execution.ManagedCompletedOutput[Int32],
    )?,
    () -> Bool,
  )
}

///|
priv struct LocalValuesTaskExecution {
  operations : @local_driver.LocalManagedDispatchOperations[Int32]
  mut settled : Bool
  mut completed : @execution.ManagedCompletedOutput[Int32]?
}

///|
/// An observation of the original Local task table before the selected
/// receiver is registered. The table remains owned by its original execution.
struct LocalWholeTaskPreparation {
  run : @strategy.CapturedDAG
  task : Int32
  tasks : Array[LocalValuesTaskExecution?]
  available : Ref[Bool]
}

///|
/// Check the original receiver and lifetime without choosing another task.
pub fn local_whole_task_preparation_matches(
  value : LocalWholeTaskPreparation,
  run : @strategy.CapturedDAG,
  task : Int32,
) -> Bool {
  value.available.val &&
  physical_equal(value.run, run) &&
  value.task == task &&
  @strategy.next_captured_task(run) == Some(task) &&
  value.tasks.get(task) is Some(None)
}

///|
pub(all) enum LocalValuesExecutionIssue {
  /// Return this occurrence to its cleanup after the Run's waiting write is
  /// confirmed. The caller returns that Run's existing public state wire.
  ModelApprovalPending(String)
  InvalidLimits
  Fenced
  UnsupportedGraph
  MissingLocalModule
  Driver(@local_driver.LocalDispatchIssue)
  Estimate(@host_driver.AdaptiveEstimateIssue[@strategy.RunIssue])
  FinalizationLimit
  MissingOutput
}

///|
/// A failed physical Values occurrence retains only its cleanup owner.
/// Retrying cleanup cannot reopen the kernel or repeat Compute.
pub struct LocalValuesExecutionFailure {
  issue : LocalValuesExecutionIssue
  cleanup : () -> Bool
  mut cleaned : Bool
}

///|
pub fn local_values_execution_failure_issue(
  failure : LocalValuesExecutionFailure,
) -> LocalValuesExecutionIssue {
  failure.issue
}

///|
pub fn local_values_execution_failure_cleanup_pending(
  failure : LocalValuesExecutionFailure,
) -> Bool {
  !failure.cleaned
}

///|
pub fn retry_local_values_execution_failure_cleanup(
  failure : LocalValuesExecutionFailure,
) -> Bool {
  if !failure.cleaned {
    failure.cleaned = (failure.cleanup)()
  }
  failure.cleaned
}

///|
fn failed_local_values_execution(
  issue : LocalValuesExecutionIssue,
) -> LocalValuesExecutionFailure {
  { issue, cleanup: () => true, cleaned: true, }
}

///|
pub fn LocalValuesExecution::completed_output(
  self : LocalValuesExecution,
) -> @execution.ManagedCompletedOutput[Int32] {
  self.completed
}

///|
pub fn LocalValuesExecution::material(
  self : LocalValuesExecution,
) -> @execution.ManagedRetainedOutput[Int32]? {
  (self.operations.material)()
}

///|
pub fn LocalValuesExecution::rows(
  self : LocalValuesExecution,
) -> Result[Array[String], LocalValuesExecutionIssue] {
  if !self.available.val {
    return Err(MissingOutput)
  }
  if !(self.require_current)() || !self.available.val {
    return Err(Fenced)
  }
  let rows : Array[String] = []
  for index in 0..<(self.operations.output_rows)() {
    match (self.operations.output_row)(index) {
      Ok(row) => rows.push(row)
      Err(issue) => return Err(Driver(issue))
    }
  }
  if !(self.require_current)() || !self.available.val {
    return Err(Fenced)
  }
  Ok(rows)
}

///|
pub fn LocalValuesExecution::close(self : LocalValuesExecution) -> Bool {
  self.available.val = false
  (self.tasks.1)()
}
