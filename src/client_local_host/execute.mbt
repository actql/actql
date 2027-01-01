///|
/// Retain the original Compute task graph and any Local result readers.
/// A registered physical engine can complete the same graph without a Local
/// reader for its result.
pub struct LocalValuesExecution {
  run : @strategy.CapturedDAG
  priv primary : ValuesResultRead?
  available : Ref[Bool]
  priv require_current : () -> Bool
  priv tasks : ((Int32) -> ValuesResultRead?, () -> Bool)
}

///|
fn finish_local_values_execution(
  run : @strategy.CapturedDAG,
  available : Ref[Bool],
  require_current : () -> Bool,
  tasks : ((Int32) -> ValuesResultRead?, () -> Bool),
  result : Int32,
) -> Result[LocalValuesExecution, LocalValuesExecutionIssue] {
  let primary = (tasks.0)(result)
  guard primary is Some(_) ||
    @strategy.captured_task_completed_by_ordered_source(run, result) else {
    return Err(MissingOutput)
  }
  Ok({ run, primary, available, require_current, tasks, })
}

///|
priv struct LocalValuesTaskExecution {
  operations : @local_driver.LocalManagedDispatchOperations[Int32]
  mut settled : Bool
  mut completed : @execution.ManagedCompletedOutput[Int32]?
}

///|
/// Read and material custody of one completed relation. Publication borrows
/// these operations without acquiring the producer's execution or cleanup.
priv struct ValuesResultRead {
  completed : @execution.ManagedCompletedOutput[Int32]
  material : () -> @execution.ManagedRetainedOutput[Int32]?
  output_rows : () -> Int32
  output_row : (Int32) -> Result[String, LocalValuesExecutionIssue]
  original_output : () -> @execution.CompletedOutput?
}

///|
fn LocalValuesTaskExecution::result_read(self : Self) -> ValuesResultRead? {
  self.completed.map(completed => {
    let operations = self.operations
    {
      completed,
      material: operations.material,
      output_rows: operations.output_rows,
      output_row: index => {
        (operations.output_row)(index).map_err(issue => Driver(issue))
      },
      original_output: () => (operations.publication_output)(completed),
    }
  })
}

///|
/// An observation of the original Local task table before the selected
/// receiver is registered. The table remains owned by its original execution.
struct LocalTaskPreparation {
  run : @strategy.CapturedDAG
  task : Int32
  tasks : Array[LocalValuesTaskExecution?]
  available : Ref[Bool]
}

///|
/// Check the original receiver and lifetime without choosing another task.
pub fn local_task_preparation_matches(
  value : LocalTaskPreparation,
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
pub(all) enum LocalModelDispatchRefusal {
  CredentialUnavailable
  AuthorizationRefused
  PreparationUnavailable
  AdditionalRequestRefused
  InputEgressRejected(
    @connector.ModelInputEgressRefusal,
    stage~ : Int32,
    step~ : Int32,
  )
}

///|
pub(all) enum LocalValuesExecutionIssue {
  /// Return this occurrence to its cleanup after the Run's waiting write is
  /// confirmed. The caller returns that Run's existing public state wire.
  ModelApprovalPending(String)
  ModelActivationRefused
  ModelDispatchRefused(LocalModelDispatchRefusal)
  InvalidLimits
  Fenced
  UnsupportedGraph
  MissingLocalModule
  Driver(@local_driver.LocalDispatchIssue)
  Estimate(@host_driver.AdaptiveEstimateIssue[@strategy.RunIssue])
  FinalizationLimit
  MissingOutput
  Compute(Error)
  ReturnAfterFailure(LocalValuesExecutionIssue, Error)
}

///|
/// Keep the original classification while the execution result retains the
/// secondary return failure for its owning caller.
pub fn LocalValuesExecutionIssue::primary(self : Self) -> Self {
  match self {
    ReturnAfterFailure(original, _) => original.primary()
    _ => self
  }
}

///|
/// A failed physical Values occurrence retains only its cleanup owner.
/// Retrying cleanup cannot reopen the kernel or repeat Compute.
pub struct LocalValuesExecutionFailure {
  issue : LocalValuesExecutionIssue
  task : Int32?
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
pub fn local_values_execution_failure_task(
  failure : LocalValuesExecutionFailure,
) -> Int32? {
  failure.task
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
  { issue, task: None, cleanup: () => true, cleaned: true, }
}

///|
pub fn LocalValuesExecution::completed_output(
  self : LocalValuesExecution,
) -> @execution.ManagedCompletedOutput[Int32]? {
  self.primary.map(primary => primary.completed)
}

///|
pub fn LocalValuesExecution::material(
  self : LocalValuesExecution,
) -> @execution.ManagedRetainedOutput[Int32]? {
  self.primary.bind(primary => (primary.material)())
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
  guard self.primary is Some(primary) else { return Err(MissingOutput) }
  let rows : Array[String] = []
  for index in 0..<(primary.output_rows)() {
    match (primary.output_row)(index) {
      Ok(row) => rows.push(row)
      Err(issue) => return Err(issue)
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
