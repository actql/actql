///|
priv struct LocalMaterializingTask {
  operations : @local_driver.LocalDispatchOperations
  mut settled : Bool
}

///|
fn LocalMaterializingTask::settle(
  self : Self,
) -> Result[Unit, @local_driver.LocalDispatchIssue] {
  if self.settled {
    return Ok(())
  }
  (self.operations.settle)().map(_ => self.settled = true)
}

///|
/// The caller has already admitted the Run. This scope uses the installed
/// materializing capability and keeps its original operations until release.
pub fn open_local_materializing_tasks(
  setup : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  require_current : () -> Bool,
) -> LocalValuesTaskExecutionScope[() -> Bool] {
  let runtime = @builtin.configured_host_runtime(setup)
  let driver = @builtin.configured_host_driver(setup)
  let run = @host_driver.dispatch_driver_run(driver)
  let first = @strategy.captured_compute_first_task(run)
  let count = @strategy.graph_task_count(@strategy.captured_dag_graph(run))
  let tasks : Array[LocalMaterializingTask?] = Array::make(count, None)
  let available = Ref(true)
  let current = () => available.val && require_current() && available.val
  let release = fn() {
    let stopped = !available.val
    available.val = false
    close_local_task_scope(
      run,
      first,
      count,
      stopped,
      index => if tasks[index] is Some(task) { (task.operations.close)() },
      () => @host_driver.stop_dispatch_driver(driver),
      index => {
        guard tasks[index] is Some(task) else { return true }
        // Refresh acknowledges the actual physical stop before releasing
        // the reservation held by this original materializing attempt.
        let operations = task.operations
        if !(operations.execution_stopped)() {
          ignore((operations.cleanup_refresh)())
        }
        (operations.execution_stopped)() &&
        task.settle() is Ok(_) &&
        (operations.cleanup_refresh)()
      },
    )
  }
  let refuse = issue => LocalValuesExecutionFailure::{
    issue,
    task: None,
    cleanup: release,
    cleaned: release(),
  }
  let prepare_original = fn(expected) {
    if !current() {
      return Err(refuse(Fenced))
    }
    guard expected is Some(index) else { return Ok(None) }
    let ticket = match @host_driver.prepare_next_compute_task(runtime, ()) {
      Ok(Some(value)) => value
      Ok(None) => return Ok(None)
      Err(Estimate(issue)) => return Err(refuse(Estimate(issue)))
      Err(Dispatch(Dispatch(issue))) =>
        return Err(refuse(Driver(Dispatch(issue))))
      Err(Dispatch(Implementation(issue))) =>
        return Err(refuse(Driver(Execution(issue))))
      Err(_) => return Err(refuse(UnsupportedGraph))
    }
    if @host_driver.prepared_task_index(ticket) != index ||
      index < first ||
      index >= count ||
      tasks[index] is Some(_) {
      return Err(refuse(Fenced))
    }
    let start_original = fn() {
      if !current() {
        return Err(refuse(Fenced))
      }
      let operations = match
        @builtin.dispatch_local(
          @builtin.configured_host_modules(setup),
          @host_driver.compute_host_dispatch(runtime),
          ticket,
        ) {
        Ok(value) => value
        Err(Implementation(issue)) =>
          return Err(refuse(Driver(Execution(issue))))
        Err(MissingImplementation) => return Err(refuse(MissingLocalModule))
      }
      let task : LocalMaterializingTask = { operations, settled: false, }
      tasks[index] = Some(task)
      if !operations.inputs.is_empty() || operations.output is Some(_) {
        return Err(refuse(UnsupportedGraph))
      }
      let commit_original = fn() {
        task
        .settle()
        .bind(_ => (operations.complete)())
        .map_err(issue => refuse(Driver(issue)))
      }
      Ok(
        Some({
          advance_compute_original: quantum => {
            (operations.advance)(quantum)
            .map_err(issue => Driver(issue))
            .bind(local_values_compute_observation)
          },
          finalization: None,
          complete_original: commit_original,
          current,
          refuse,
        }),
      )
    }
    Ok(
      Some({
        index,
        prepare_predecessors: None,
        await_inputs: None,
        start_original,
      }),
    )
  }
  let completion_confirmed = fn() {
    for task in @strategy.host_task_steps(first, count) {
      if !@strategy.captured_task_completed(run, task) {
        return false
      }
    }
    true
  }
  {
    run,
    retained_results: None,
    first,
    count,
    prepare_original,
    completion_confirmed,
    finish_original: () => Ok(release),
    refuse_original: refuse,
  }
}
