///|
const LOCAL_TASK_COMPUTE_QUANTUM : Int32 = 8192

///|
priv enum LocalValuesTaskContinuation {
  NextTask
  StartTask(LocalComputeTaskPlan)
  StartAfterInputs(LocalComputeTaskPlan)
  ComputeTask(Int32, LocalValuesPreparedTask)
}

///|
/// The installed Model returns its already retained physical use after the
/// original Read returns. Awaiting it never prepares another task or call.
pub(all) enum LocalScheduledModelStep {
  ModelYield
  ModelComplete
  ModelAwaitPhysical(() -> Result[Unit, LocalValuesExecutionIssue])
  ModelAwaitIo(async () -> Result[Unit, LocalValuesExecutionIssue] noraise)
}

///|
/// Select once from the already started managed task. Ordinary task pauses
/// keep the existing failure path, including when no Model step was selected.
pub type LocalScheduledModelDriver = (
  Int32,
  @local_driver.LocalManagedDispatchOperations[Int32],
) -> ((Int32) -> Result[LocalScheduledModelStep, LocalValuesExecutionIssue])?

///|
pub(all) enum LocalValuesComputeTurn {
  ComputeFinished
  ComputeNextTurn
  ComputePhysical(() -> Result[Unit, LocalValuesExecutionIssue])
  ComputeWaitIo(async () -> Result[Unit, LocalValuesExecutionIssue] noraise)
}

///|
fn local_values_compute_observation(
  progress : @local_driver.LocalManagedAdvance,
) -> Result[LocalValuesComputeTurn, LocalValuesExecutionIssue] {
  match @local_driver.local_compute_advance(progress) {
    ComputeYield => Ok(ComputeNextTurn)
    ComputePaused => Err(Driver(Configuration(InputUnavailable)))
    ComputeComplete => Ok(ComputeFinished)
  }
}

///|
fn local_values_model_compute_turn(
  progress : LocalScheduledModelStep,
) -> LocalValuesComputeTurn {
  match progress {
    ModelYield => ComputeNextTurn
    ModelComplete => ComputeFinished
    ModelAwaitPhysical(wait) => ComputePhysical(wait)
    ModelAwaitIo(wait) => ComputeWaitIo(wait)
  }
}

///|
priv enum LocalValuesTaskTurn[Output] {
  AwaitAuthorization(LocalComputeTaskPlan)
  AwaitSchedule(Int32, LocalValuesPreparedTask)
  AwaitSourceInputs(
    LocalComputeTaskPlan,
    async () -> Result[Unit, LocalValuesExecutionIssue] noraise,
  )
  AwaitIo(
    Int32,
    LocalValuesPreparedTask,
    async () -> Result[Unit, LocalValuesExecutionIssue] noraise,
  )
  AfterTaskCommit(Int32)
  AllTasksComplete(Output)
}

///|
fn[T] with_local_values_task_boundary(
  turn : ((Int32, () -> Unit) -> Bool)?,
  task : Int32,
  advance : () -> T,
) -> T? {
  match turn {
    None => Some(advance())
    Some(with_turn) => {
      let mut result = None
      if with_turn(task, () => result = Some(advance())) {
        result
      } else {
        None
      }
    }
  }
}

///|
// Advance the original scope until it finishes or its physical caller needs
// to wait. Both callers use the same task slots, start, completion and refusal.
fn[Output] LocalValuesTaskExecutionScope::drive_until_wait(
  self : Self[Output],
  slots : Iter[Int32],
  quantum : Int32,
  initial : LocalValuesTaskContinuation,
  started : (Int32) -> Unit,
  completed : (Int32) -> Unit,
  with_task_boundary_turn? : (Int32, () -> Unit) -> Bool,
  yield_committed~ : Bool = false,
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
        return Ok(AwaitAuthorization(plan))
      }
      StartTask(plan) =>
        match plan.await_inputs {
          Some(wait) => {
            if @strategy.captured_dag_graph(self.run).is_capture_task(
                plan.index,
              ) {
              started(plan.index)
            }
            return Ok(AwaitSourceInputs(plan, wait))
          }
          None => continue StartAfterInputs(plan)
        }
      StartAfterInputs(plan) if @strategy.captured_task_completed_by_ordered_source(
          self.run,
          plan.index,
        ) =>
        // The installed Source may have completed this exact task while
        // supplying the input. Its output already belongs to the DAG.
        continue NextTask
      StartAfterInputs(plan) => {
        guard with_local_values_task_boundary(
            with_task_boundary_turn,
            plan.index,
            plan.start_original,
          )
          is Some(outcome) else {
          return Err((self.refuse_original)(Fenced))
        }
        match outcome {
          Ok(Some(task)) => {
            started(plan.index)
            continue ComputeTask(plan.index, task)
          }
          Ok(None) if @strategy.captured_dag_graph(self.run).is_capture_task(
              plan.index,
            ) => {
            // The checked Query receipt owns completion of this task.
            completed(plan.index)
            if yield_committed {
              return Ok(AfterTaskCommit(plan.index))
            }
            continue NextTask
          }
          Ok(None) => break
          Err(issue) => return Err(issue)
        }
      }
      ComputeTask(index, task) =>
        match task.poll_compute(quantum) {
          Ok(ComputePhysical(wait)) => {
            if wait() is Err(issue) {
              return Err((task.refuse)(issue))
            }
            continue ComputeTask(index, task)
          }
          Ok(ComputeFinished) => {
            // A scheduled Model may return its Request between physical
            // settlement and managed completion. Borrow it at this boundary.
            match
              with_local_values_task_boundary(with_task_boundary_turn, index, () => {
                task.finish_compute()
              }) {
              Some(Ok(_)) => ()
              Some(Err(issue)) => return Err(issue)
              None => return Err((task.refuse)(Fenced))
            }
            completed(index)
            // A debug owner must inspect the committed boundary before the
            // next call to next_captured_task consumes another task slot.
            if yield_committed {
              return Ok(AfterTaskCommit(index))
            }
            continue NextTask
          }
          Ok(ComputeNextTurn) => return Ok(AwaitSchedule(index, task))
          Ok(ComputeWaitIo(wait)) => return Ok(AwaitIo(index, task, wait))
          Err(issue) => return Err(issue)
        }
    }
  }
  if !(self.completion_confirmed)() {
    return Err((self.refuse_original)(UnsupportedGraph))
  }
  (self.finish_original)().map(output => AllTasksComplete(output))
}

///|
pub fn[Output] drive_local_task_execution_scope(
  scope : LocalValuesTaskExecutionScope[Output],
) -> Result[Output, LocalValuesExecutionFailure] {
  let slots = @strategy.host_task_steps(scope.first, scope.count)
  // A blocking caller has already admitted this scope and services turns immediately.
  for step = NextTask {
    match
      scope.drive_until_wait(slots, LOCAL_TASK_COMPUTE_QUANTUM, step, _ => (), _ => {
        ()
      }) {
      Ok(AfterTaskCommit(_)) => continue NextTask
      Ok(AwaitAuthorization(plan)) => continue StartTask(plan)
      Ok(AwaitSchedule(index, task)) => continue ComputeTask(index, task)
      Ok(AwaitSourceInputs(_, _)) =>
        return Err(
          (scope.refuse_original)(Driver(Configuration(InputUnavailable))),
        )
      Ok(AwaitIo(_, task, _)) =>
        return Err((task.refuse)(Driver(Configuration(InputUnavailable))))
      Ok(AllTasksComplete(output)) => return Ok(output)
      Err(issue) => return Err(issue)
    }
  }
}

///|
/// Lend only the task table of this captured Effect. The input receiver still
/// checks the producer's completed occurrence, checked edge and live output.
pub fn[Output] LocalValuesTaskExecutionScope::borrow_effect_predecessors(
  self : Self[Output],
  captured : @strategy.CapturedEffectRunDAG,
) -> @strategy.CapturedManagedRelationRead? {
  self.borrow_original_predecessors(@strategy.captured_effect_run_dag(captured))
}

///|
/// Borrow only the retained task table of this exact DAG.
pub fn[Output] LocalValuesTaskExecutionScope::borrow_original_predecessors(
  self : Self[Output],
  run : @strategy.CapturedDAG,
) -> @strategy.CapturedManagedRelationRead? {
  guard physical_equal(self.run, run) &&
    self.retained_results is Some((available, lookup)) &&
    available.val else {
    return None
  }
  Some(borrow_local_model_predecessors(available, lookup))
}

///|
fn borrow_local_model_predecessors(
  available : Ref[Bool],
  lookup : (Int32) -> ValuesResultRead?,
) -> @strategy.CapturedManagedRelationRead {
  producer => {
    guard available.val &&
      lookup(producer) is Some(value) &&
      (value.original_output)() is Some(output) &&
      available.val else {
      return None
    }
    Some((value.completed, output))
  }
}

///|
pub fn LocalWholeTaskPreparation::borrow_predecessors(
  self : Self,
  run : @strategy.CapturedDAG,
  task : Int32,
) -> @strategy.CapturedManagedRelationRead? {
  guard local_whole_task_preparation_matches(self, run, task) else {
    return None
  }
  Some(
    borrow_local_model_predecessors(self.available, producer => {
      self.tasks
      .get(producer)
      .bind(slot => slot)
      .bind(value => value.result_read())
    }),
  )
}

///|
/// Run the original upstream tasks, leaving their task table with the caller.
/// The checked keyed consumer remains unselected until its actual read arrives.
pub async fn drive_effect_sources_before_keyed(
  scope : LocalValuesTaskExecutionScope[LocalValuesExecution],
  task : Int32,
  current : () -> Bool,
  yield_turn : async () -> Bool noraise,
  with_turn : (Int32, () -> Unit) -> Bool,
) -> Result[Unit, LocalValuesExecutionFailure] noraise {
  let run = scope.run
  guard @graph.graph_keyed_source_plan_input(@strategy.captured_dag_graph(run))
    is Some(slot) &&
    slot.consumer == task else {
    return Err((scope.refuse_original)(UnsupportedGraph))
  }
  let upstream : LocalValuesTaskExecutionScope[Unit] = {
    run,
    retained_results: None,
    first: scope.first,
    count: scope.count,
    prepare_original: next => {
      match next {
        Some(index) if index < task => (scope.prepare_original)(next)
        Some(index) if index == task => Ok(None)
        _ => Err((scope.refuse_original)(UnsupportedGraph))
      }
    },
    completion_confirmed: () => @strategy.next_captured_task(run) == Some(task),
    finish_original: () => {
      if current() {
        Ok(())
      } else {
        Err((scope.refuse_original)(Fenced))
      }
    },
    refuse_original: scope.refuse_original,
  }
  let result : Result[
    (Unit, Array[(Int32, Double)]),
    (LocalValuesExecutionFailure, Unit?),
  ] = drive_scheduled_local_tasks(
    upstream,
    _ => if current() { Ok(()) } else { Err(()) },
    () => 0.0,
    yield_turn,
    with_task_turn=Some(with_turn),
  )
  result.map(_ => ()).map_err(failure => failure.0)
}

///|
pub fn close_retained_effect_task_scope(
  scope : LocalValuesTaskExecutionScope[LocalValuesExecution],
) -> Bool {
  (scope.refuse_original)(Fenced).cleaned
}

///|
/// Drive the admitted scope with the ordinary Local compute quantum.
pub async fn[Output, Cause] drive_scheduled_local_tasks(
  scope : LocalValuesTaskExecutionScope[Output],
  authorize : async (Int32) -> Result[Unit, Cause] noraise,
  now : () -> Double,
  yield_turn : async () -> Bool noraise,
  observe_task~ : ((Int32, Double?) -> Unit)? = None,
  with_task_turn~ : ((Int32, () -> Unit) -> Bool)? = None,
  with_task_boundary_turn~ : ((Int32, () -> Unit) -> Bool)? = None,
  after_commit~ : (async (Int32) -> Bool noraise)? = None,
) -> Result[
  (Output, Array[(Int32, Double)]),
  (LocalValuesExecutionFailure, Cause?),
] noraise {
  drive_scheduled_local_task_execution(
    scope,
    LOCAL_TASK_COMPUTE_QUANTUM,
    authorize,
    now,
    yield_turn,
    observe_task~,
    with_task_turn~,
    with_task_boundary_turn~,
    after_commit~,
  )
}

///|
/// Drive the accepted task scope with the installed scheduler. Physical
/// waits retain the selected task and continue it when its original port
/// returns.
pub async fn[Output, Cause] drive_scheduled_local_task_execution(
  scope : LocalValuesTaskExecutionScope[Output],
  quantum : Int32,
  authorize : async (Int32) -> Result[Unit, Cause] noraise,
  now : () -> Double,
  yield_turn : async () -> Bool noraise,
  observe_task~ : ((Int32, Double?) -> Unit)? = None,
  with_task_turn~ : ((Int32, () -> Unit) -> Bool)? = None,
  with_task_boundary_turn~ : ((Int32, () -> Unit) -> Bool)? = None,
  after_commit~ : (async (Int32) -> Bool noraise)? = None,
) -> Result[
  (Output, Array[(Int32, Double)]),
  (LocalValuesExecutionFailure, Cause?),
] noraise {
  let slots = @strategy.host_task_steps(scope.first, scope.count)
  let entered = Ref(0.0)
  let completed : Array[(Int32, Double)] = []
  let observed_start : Ref[Double?] = Ref(None)
  let started = index => {
    if observe_task is Some(observe) {
      observed_start.val = Some(now())
      observe(index, None)
    }
  }
  let record = index => {
    let finished = now()
    completed.push((index, finished - entered.val))
    if observe_task is Some(observe) && observed_start.val is Some(started) {
      observe(index, Some(finished - started))
    }
  }
  for step = NextTask {
    let task = match step {
      NextTask => None
      StartTask(plan) | StartAfterInputs(plan) => Some(plan.index)
      ComputeTask(index, _) => Some(index)
    }
    let advance = () => {
      scope.drive_until_wait(
        slots,
        quantum,
        step,
        started,
        record,
        with_task_boundary_turn?,
        yield_committed=after_commit is Some(_),
      )
    }
    let progress = match (task, with_task_turn) {
      (Some(index), Some(with_turn)) => {
        let mut result = None
        if !with_turn(index, () => result = Some(advance())) || result is None {
          return Err(((scope.refuse_original)(Fenced), None))
        }
        result.unwrap()
      }
      _ => advance()
    }
    match progress {
      Ok(AfterTaskCommit(index)) => {
        guard after_commit is Some(advance) && advance(index) else {
          return Err(((scope.refuse_original)(Fenced), None))
        }
        continue NextTask
      }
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
      Ok(AwaitSourceInputs(plan, wait)) => {
        if wait() is Err(issue) {
          return Err(((scope.refuse_original)(issue), None))
        }
        continue StartAfterInputs(plan)
      }
      Ok(AwaitIo(index, task, wait)) => {
        if wait() is Err(issue) {
          return Err(((task.refuse)(issue), None))
        }
        continue ComputeTask(index, task)
      }
      Ok(AllTasksComplete(output)) => return Ok((output, completed))
      Err(issue) => return Err((issue, None))
    }
  }
}
