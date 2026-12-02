///|
/// Output custody belongs to the accepted model execution, not to a caller's
/// ModelCaptureBundle. Keep this owner until its downstream publication ends.
struct ModelOutputPreparation {
  execution : ModelExecution
  materialization : @relation.AdmittedOutputPreparation
  port : @relation.InferOutcomePort
  task_workspace : @strategy.TaskOutputWorkspace?
  mut completed : @relation.CompletedOutput?
  mut reclaimed : Bool
}

///|
fn model_output_cell(
  state : ModelState,
  schema : @schema.Schema,
  row : Int32,
  column : Int32,
) -> @admitted.Value? {
  if !state.accepted || state.reclaimed {
    return None
  }
  guard state.outcomes.get(row) is Some(outcome) &&
    @schema.field_at(schema, column) is Some(field) else {
    return None
  }
  let owner = @relation.prepared_infer_rows_owner(state.rows)
  let name = @schema.reference_name(field.name)
  if name == "outcome" {
    return @admitted.text_value(adopted_model_slot_outcome(outcome), 32)
  }
  if name == "value" {
    return match outcome {
      Success(index) =>
        state.captures.get(index).map(value => value.value.value)
      NoResponseFailure(_) => Some(@admitted.null_value())
      UnresolvedUnknown => None
    }
  }
  for key in 0..<@infer.key_count(owner) {
    if @infer.key_at(owner, key) is Some(binding) && binding.field == field.name {
      return @relation.prepared_infer_rows_key(state.rows, row, key).map(value => {
        value.value
      })
    }
  }
  None
}

///|
/// Exact typed target selection and a private accepted execution are both
/// required. Raw captures, even with matching CIDs, cannot complete a task.
pub fn start_model_output_preparation(
  execution : ModelExecution,
  completion : @relation.CompletionPreparation,
  max_rows : Int32,
  values : @relation.ValueLimits,
  max_step_work : Int32,
  max_workspace_slots : Int32,
  working~ : @relation.GeneratedSequence? = None,
  task_workspace~ : @strategy.TaskOutputWorkspace? = None,
) -> Result[ModelOutputPreparation, ModelExecutionIssue] {
  let state = execution.state
  if check_model_original_resources_mutable(state) is Err(issue) {
    return Err(issue)
  }
  if !state.accepted ||
    state.reclaimed ||
    state.output_uses == 2147483647 ||
    !@relation.infer_completion_matches_rows(completion, state.rows) {
    return Err(OutputIdentity)
  }
  let owner = @relation.completion_preparation_owner(completion)
  let target = @pipeline.Step(
    @relation.completion_preparation_terminal_step(completion),
  )
  let schema = @infer.output_schema(
    @relation.prepared_infer_rows_owner(state.rows),
  )
  // Field dispatch is small and admitted before execution; nested values are
  // checked incrementally, not hidden inside one callback or row operation.
  if @schema.field_count(schema) > 256 {
    return Err(InvalidLimits)
  }
  let output = match
    @relation.prepare_admitted_output(owner, target, max_rows, values) {
    Ok(value) => value
    Err(_) => return Err(OutputValue)
  }
  let materialization = match
    @relation.start_admitted_output_preparation(
      output,
      state.outcomes.length(),
      max_step_work,
      max_workspace_slots,
      (row, column) => model_output_cell(state, schema, row, column),
      working~,
    ) {
    Ok(value) => value
    Err(_) => return Err(OutputValue)
  }
  let issuer = state.original_startup.bind(startup => {
    startup.shared_mock.bind(purpose => purpose.outcome.map(pair => pair.1))
  })
  let live = () => state.accepted && !state.reclaimed
  let prepared = match issuer {
    Some(value) =>
      @relation.prepare_bound_infer_outcome_port(
        value,
        completion,
        state.rows,
        materialization,
        live,
      )
    None =>
      @relation.prepare_infer_outcome_port(
        completion,
        state.rows,
        materialization,
        live,
      )
  }
  let port = match prepared {
    Ok(value) => value
    Err(_) => {
      @relation.cancel_admitted_output_preparation(materialization) |> ignore
      @relation.advance_admitted_output_preparation(materialization, 1)
      |> ignore
      @relation.cleanup_admitted_output_preparation(materialization) |> ignore
      return Err(OutputIdentity)
    }
  }
  state.output_uses += 1
  Ok({
    execution,
    materialization,
    port,
    task_workspace,
    completed: None,
    reclaimed: false,
  })
}

///|
pub fn advance_model_output_preparation(
  value : ModelOutputPreparation,
  quantum : Int32,
) -> Result[@relation.AdmittedOutputPoll, ModelExecutionIssue] {
  if check_model_original_resources_mutable(value.execution.state) is Err(issue) {
    return Err(issue)
  }
  @relation.advance_admitted_output_preparation(value.materialization, quantum).map_err(issue => {
      Session(issue)
    },
  )
}

///|
pub fn complete_model_output(
  value : ModelOutputPreparation,
) -> Result[@relation.CompletedOutput, ModelExecutionIssue] {
  if value.reclaimed {
    return Err(OutputIdentity)
  }
  if value.completed is Some(output) {
    return Ok(output)
  }
  if check_model_original_resources_mutable(value.execution.state) is Err(issue) {
    return Err(issue)
  }
  let state = value.execution.state
  let recorder = state.original_startup.bind(startup => {
    startup.shared_mock.bind(purpose => purpose.outcome)
  })
  let completed = match recorder {
    Some((original, _)) =>
      @publication_host.complete_original_whole_model_outcome(
        original,
        value.port,
        task_workspace=value.task_workspace,
      )
    None => @relation.complete_infer_outcome_port(value.port).to_option()
  }
  match completed {
    Some(output) => {
      value.completed = Some(output)
      Ok(output)
    }
    None => Err(OutputIdentity)
  }
}

///|
pub fn cancel_model_output_preparation(value : ModelOutputPreparation) -> Bool {
  if check_model_original_resources_mutable(value.execution.state) is Err(_) {
    return false
  }
  @relation.cancel_admitted_output_preparation(value.materialization)
}

///|
pub fn cleanup_model_output_preparation(
  value : ModelOutputPreparation,
) -> Result[Bool, ModelExecutionIssue] {
  if value.reclaimed {
    return Ok(true)
  }
  if check_model_original_resources_mutable(value.execution.state) is Err(issue) {
    return Err(issue)
  }
  match @relation.cleanup_admitted_output_preparation(value.materialization) {
    Ok(false) => Ok(false)
    Ok(true) => {
      value.execution.state.output_uses -= 1
      value.completed = None
      value.reclaimed = true
      Ok(true)
    }
    Err(issue) => Err(Session(issue))
  }
}
