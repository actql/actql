///|
/// Advance the already selected Model through the task scheduler. Each turn
/// returns its original Read before the scheduler can perform the physical
/// wait or move on to the next task.
pub fn NativeClientMockModelWork::original_scheduled_model_driver(
  self : Self,
  with_read : (() -> Result[Unit, NativeClientMockModelIssue]) -> Result[
    Unit,
    @local.LocalValuesExecutionIssue,
  ],
  settle : () -> Result[Unit, @local.LocalValuesExecutionIssue],
  await_original_io : () -> Result[
    @local.LocalScheduledModelStep,
    @local.LocalValuesExecutionIssue,
  ],
  waiting : () -> Result[
    @local.LocalScheduledModelStep,
    @local.LocalValuesExecutionIssue,
  ],
  observe_terminal : () -> Unit,
) -> @local.LocalScheduledModelDriver {
  let task_index = @host.client_infer_occurrence_coordinates(
      self.graph.occurrence,
    ).0
  (task, operations) => {
    guard task == task_index else { return None }
    Some(quantum => {
      advance_original_model_task_turn(
        () => with_read(() => self.observe_step_in_original_read()),
        () => (operations.advance)(quantum),
        () => {
          if self.needs_entry_persistence() {
            Some(() => with_read(() => self.persist_entry_in_original_read()))
          } else {
            None
          }
        },
        settle,
        await_original_io,
        waiting,
        observe_terminal,
      )
    })
  }
}

///|
fn advance_original_model_task_turn(
  observe : () -> Result[Unit, @local.LocalValuesExecutionIssue],
  advance : () -> Result[
    @local_driver.LocalManagedAdvance,
    @local_driver.LocalDispatchIssue,
  ],
  pending_entry : () -> (() -> Result[Unit, @local.LocalValuesExecutionIssue])?,
  settle : () -> Result[Unit, @local.LocalValuesExecutionIssue],
  await_original_io : () -> Result[
    @local.LocalScheduledModelStep,
    @local.LocalValuesExecutionIssue,
  ],
  waiting : () -> Result[
    @local.LocalScheduledModelStep,
    @local.LocalValuesExecutionIssue,
  ],
  observe_terminal : () -> Unit,
) -> Result[@local.LocalScheduledModelStep, @local.LocalValuesExecutionIssue] {
  observe().bind(_ => {
    let progress = match advance() {
      Ok(value) => value
      Err(issue) => {
        observe_terminal()
        return Err(@local.Driver(issue))
      }
    }
    if progress.complete {
      return Ok(@local.ModelComplete)
    }
    if progress.waiting {
      return waiting()
    }
    if pending_entry() is Some(persist) {
      return persist().map(_ => @local.ModelYield)
    }
    if progress.settlement is Some(_) {
      return settle().map(_ => @local.ModelYield)
    }
    if progress.await_io {
      return await_original_io()
    }
    Ok(@local.ModelYield)
  })
}
