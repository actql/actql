///|
priv enum LocalValuesTaskDriveMode {
  Synchronous
  Sliced(Int32)
}

///|
priv enum LocalValuesTaskContinuation {
  NextTask
  StartTask(LocalComputeTaskPlan)
  ComputeTask(Int32, LocalValuesPreparedTask)
}

///|
priv enum LocalValuesTaskTurn[Output] {
  AwaitAuthorization(LocalComputeTaskPlan)
  AwaitSchedule(Int32, LocalValuesPreparedTask)
  AllTasksComplete(Output)
}

///|
// Advance the original scope until it finishes or its physical caller needs
// to wait. Both callers use the same task slots, start, completion and refusal.
fn[Output] LocalValuesTaskExecutionScope::drive_until_wait(
  self : Self[Output],
  slots : Iter[Int32],
  mode : LocalValuesTaskDriveMode,
  initial : LocalValuesTaskContinuation,
  completed : (Int32) -> Unit,
) -> Result[LocalValuesTaskTurn[Output], LocalValuesExecutionFailure] {
  for step = initial {
    match step {
      NextTask => {
        if slots.next() is None {
          break
        }
        let task = @strategy.next_captured_task(self.run)
        let plan = match (self.prepare_original)(task) {
          Ok(Some(value)) => value
          Ok(None) => break
          Err(issue) => return Err(issue)
        }
        match mode {
          Synchronous => continue StartTask(plan)
          Sliced(_) => return Ok(AwaitAuthorization(plan))
        }
      }
      StartTask(plan) =>
        match (plan.start_original)() {
          Ok(Some(task)) => continue ComputeTask(plan.index, task)
          Ok(None) => break
          Err(issue) => return Err(issue)
        }
      ComputeTask(index, task) => {
        let finished = match mode {
          Synchronous =>
            (task.drive_original)().bind(_ => {
              task.finish_compute_step(ComputeComplete)
            })
          Sliced(quantum) => task.advance_compute(quantum)
        }
        match finished {
          Ok(true) => {
            completed(index)
            continue NextTask
          }
          Ok(false) => return Ok(AwaitSchedule(index, task))
          Err(issue) => return Err(issue)
        }
      }
    }
  }
  if !(self.completion_confirmed)() {
    return Err((self.refuse_original)(UnsupportedGraph))
  }
  (self.finish_original)().map(output => AllTasksComplete(output))
}

///|
fn drive_local_task_execution_scope(
  scope : LocalValuesTaskExecutionScope[LocalValuesExecution],
) -> Result[LocalValuesExecution, LocalValuesExecutionFailure] {
  let slots = @strategy.host_task_steps(scope.first, scope.count)
  match scope.drive_until_wait(slots, Synchronous, NextTask, _ => ()) {
    Ok(AllTasksComplete(output)) => Ok(output)
    Ok(_) => Err((scope.refuse_original)(UnsupportedGraph))
    Err(issue) => Err(issue)
  }
}

///|
/// Drive the accepted task scope with the installed scheduler. Authorization
/// and a scheduling turn are the only waits between synchronous transitions.
pub async fn[Output, Cause] drive_scheduled_local_task_execution(
  scope : LocalValuesTaskExecutionScope[Output],
  quantum : Int32,
  authorize : async (Int32) -> Result[Unit, Cause] noraise,
  now : () -> Double,
  yield_turn : async () -> Bool noraise,
) -> Result[
  (Output, Array[(Int32, Double)]),
  (LocalValuesExecutionFailure, Cause?),
] noraise {
  let slots = @strategy.host_task_steps(scope.first, scope.count)
  let entered = Ref(0.0)
  let completed : Array[(Int32, Double)] = []
  let record = index => completed.push((index, now() - entered.val))
  for step = NextTask {
    match scope.drive_until_wait(slots, Sliced(quantum), step, record) {
      Ok(AwaitAuthorization(plan)) => {
        if authorize(plan.index) is Err(cause) {
          return Err(((scope.refuse_original)(Fenced), Some(cause)))
        }
        entered.val = now()
        continue StartTask(plan)
      }
      Ok(AwaitSchedule(index, task)) => {
        if !yield_turn() {
          return Err(((scope.refuse_original)(Fenced), None))
        }
        continue ComputeTask(index, task)
      }
      Ok(AllTasksComplete(output)) => return Ok((output, completed))
      Err(issue) => return Err((issue, None))
    }
  }
}
