///|
/// Use the original DAG for a task whose selected physical owner completes the
/// task itself. The same prepared task waits for the physical result and then
/// confirms completion before the driver may select another task.
pub fn[Output] open_local_cooperative_task_scope(
  run : @strategy.CapturedDAG,
  current : () -> Bool,
  execute : async (Int32) -> Result[Unit, LocalValuesExecutionIssue] noraise,
  finish : () -> Output,
  cleanup : () -> Bool,
  execute_immediate? : (Int32) -> Result[Unit, LocalValuesExecutionIssue],
) -> LocalValuesTaskExecutionScope[Output] {
  // Bound the traversal by all original slots. The DAG alone determines
  // readiness, including which inputs have already been captured.
  let first = 0
  let count = @strategy.graph_task_count(@strategy.captured_dag_graph(run))
  let refuse = issue => LocalValuesExecutionFailure::{
    issue,
    task: None,
    cleanup,
    cleaned: false,
  }
  {
    run,
    first,
    count,
    prepare_original: expected => {
      if !current() {
        return Err(refuse(Fenced))
      }
      guard expected is Some(index) else { return Ok(None) }
      if index < first ||
        index >= count ||
        @strategy.captured_task_completed(run, index) {
        return Err(refuse(UnsupportedGraph))
      }
      Ok(
        Some({
          index,
          await_inputs: None,
          start_original: () => {
            Ok(
              Some(
                local_cooperative_task(run, index, current, refuse, () => {
                  match execute_immediate {
                    Some(call) => ComputePhysical(() => call(index))
                    None => ComputeWaitIo(() => execute(index))
                  }
                }),
              ),
            )
          },
        }),
      )
    },
    completion_confirmed: () => {
      for index in @strategy.host_task_steps(first, count) {
        if !@strategy.captured_task_completed(run, index) {
          return false
        }
      }
      true
    },
    finish_original: () => Ok(finish()),
    refuse_original: refuse,
  }
}

///|
fn local_cooperative_task(
  run : @strategy.CapturedDAG,
  index : Int32,
  current : () -> Bool,
  refuse : (LocalValuesExecutionIssue) -> LocalValuesExecutionFailure,
  physical : () -> LocalValuesComputeTurn,
) -> LocalValuesPreparedTask {
  let issued = Ref(false)
  local_cooperative_task_with_progress(run, index, current, refuse, () => {
    if issued.val {
      return ComputeFinished
    }
    issued.val = true
    physical()
  })
}

///|
fn local_cooperative_task_with_progress(
  run : @strategy.CapturedDAG,
  index : Int32,
  current : () -> Bool,
  refuse : (LocalValuesExecutionIssue) -> LocalValuesExecutionFailure,
  advance : () -> LocalValuesComputeTurn,
) -> LocalValuesPreparedTask {
  {
    advance_compute_original: _ => Ok(advance()),
    finalization: None,
    complete_original: () => {
      if !@strategy.captured_task_completed(run, index) {
        return Err(refuse(UnsupportedGraph))
      }
      Ok(())
    },
    current,
    refuse,
  }
}
