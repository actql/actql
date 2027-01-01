///|
/// Common output contract for a trusted realization. Contains no evaluator
/// contexts, counters, storage or success evidence. An admitted registry and
/// owned semantic sequence do not authorize publication by themselves.
struct CompletionPreparation {
  contracts : RegisteredRelationContracts
  sequence : @lower.PreparedSequence
  retained_ids : Array[String]
  input_origins : ArrayView[TaskInputOrigin]
  selected_step : Int32?
  selected_terminal_step : Int32?
  prepaid_output_nodes : Int32?
  // The checked byte-generation verifier, not the internal sort, completes
  // the logical metadata output at this coordinate.
  serialization_output : Int32?
}

///|
/// The checked receiving ports do not change the generated execution range.
priv enum GeneratedCompletionScope {
  AuthoredSequence
  CheckedTaskInputs(ArrayView[TaskInputOrigin])
}

///|
pub fn prepare_completion(
  contracts : RegisteredRelationContracts,
  sequence : @lower.PreparedSequence,
  retained_ids : Array[String],
  max_work : Int32,
  max_entries : Int32,
) -> Result[CompletionPreparation, SequenceRunIssue] {
  if max_work < 0 || max_entries < 0 {
    return Err(InvalidLimits)
  }
  let control = { remaining: max_work, max_frames: 0, }
  let workspace = row_workspace(max_entries)
  match
    prepare_wiring(
      @lower.sequence_owner(sequence),
      retained_ids,
      control,
      workspace,
    ) {
    Err(issue) => return Err(Wiring(issue))
    Ok(_) => ()
  }
  if !reserve_slots(workspace, retained_ids.length()) ||
    !spend_control(control, retained_ids.length()) {
    return Err(InputLimit)
  }
  Ok({
    contracts,
    sequence,
    retained_ids: retained_ids.copy(),
    input_origins: declared_completion_input_origins(
      @lower.sequence_owner(sequence),
    ),
    selected_step: None,
    selected_terminal_step: None,
    prepaid_output_nodes: None,
    serialization_output: None,
  })
}

///|
/// A read-only projection; existing Local preparation has already validated
/// and defensively copied these fields. No contexts escape into this contract.
pub fn generated_completion_preparation(
  generated : GeneratedSequence,
) -> CompletionPreparation {
  let owner = generated_sequence_owner(generated)
  let origins = match generated.completion_scope {
    CheckedTaskInputs(origins) => origins
    AuthoredSequence =>
      match generated.selected_steps {
        Some(steps) =>
          completion_interval_input_origins(
            owner,
            steps[0],
            steps[steps.length() - 1] + 1,
          )
        None => declared_completion_input_origins(owner)
      }
  }
  completion_preparation_with_origins(generated, origins)
}

///|
fn completion_preparation_with_origins(
  generated : GeneratedSequence,
  origins : ArrayView[TaskInputOrigin],
) -> CompletionPreparation {
  {
    contracts: generated.contracts,
    sequence: generated.sequence,
    retained_ids: generated.retained_ids,
    input_origins: origins,
    selected_step: match generated.selected_steps {
      Some([step]) => Some(step)
      _ => None
    },
    selected_terminal_step: match generated.selected_steps {
      Some(steps) => steps.get(steps.length() - 1)
      None => generated.selected_prefix_end
    },
    prepaid_output_nodes: generated.prepaid_output_nodes,
    serialization_output: None,
  }
}

///|
fn declared_completion_input_origins(
  owner : @lower.BoundPrepared,
) -> ArrayView[TaskInputOrigin] {
  let count = @lower.preparation_input_count(@lower.bound_preparation(owner))
  Array::makei(count, index => DeclaredInput(index))[:]
}

///|
fn completion_interval_input_origins(
  owner : @lower.BoundPrepared,
  first : Int32,
  end : Int32,
) -> ArrayView[TaskInputOrigin] {
  let prepared = @lower.bound_preparation(owner)
  let origins = []
  for step in first..<end {
    guard @lower.node_at(prepared, step) is Some(node) else { continue }
    for operand in 0..<@lower.node_input_count(node) {
      match @lower.node_input_target(node, operand) {
        Some(Step(producer)) if producer >= first && producer < end => ()
        Some(_) => origins.push(OperationOperand(step, operand))
        None => ()
      }
    }
  }
  origins[:]
}

///|
/// Lend the prepared Task's checked receiving slots to its physical
/// provider after selection and pricing have used the original sequence.
pub fn bind_generated_task_completion_inputs(
  generated : GeneratedSequence,
  completion : CompletionPreparation,
  prepaid_output_nodes : Int32?,
) -> GeneratedSequence? {
  guard physical_equal(generated.sequence, completion.sequence) &&
    physical_equal(generated.contracts, completion.contracts) &&
    generated.retained_ids == completion.retained_ids else {
    return None
  }
  Some({
    ..generated,
    completion_scope: CheckedTaskInputs(completion.input_origins),
    prepaid_output_nodes,
  })
}

///|
fn prepaid_output_values_within(
  prepaid : Int32?,
  original : ValueLimits,
) -> ValueLimits {
  match prepaid {
    None => original
    Some(nodes) =>
      { ..original, max_nodes: Int32::min(original.max_nodes, nodes), }
  }
}

///|
pub fn generated_prepaid_output_values(
  sequence : GeneratedSequence,
  original : ValueLimits,
) -> ValueLimits {
  prepaid_output_values_within(sequence.prepaid_output_nodes, original)
}

///|
/// Retain the checked Task's exact authored inputs in receiving slot order. The
/// checked owner must be the same owner whose output contract is sealed.
pub fn generated_task_completion_preparation(
  generated : GeneratedSequence,
  owner : @lower.BoundPrepared,
  origins : ArrayView[TaskInputOrigin],
) -> CompletionPreparation? {
  guard physical_equal(generated_sequence_owner(generated), owner) else {
    return None
  }
  Some(completion_preparation_with_origins(generated, origins))
}

///|
/// Original checked coordinate selected for one internal physical task.
pub fn completion_preparation_selected_step(
  value : CompletionPreparation,
) -> Int32? {
  value.selected_step
}

///|
/// Number of receiving ports on the checked completion contract.
pub fn completion_preparation_input_count(
  value : CompletionPreparation,
) -> Int32 {
  value.input_origins.length()
}

///|
/// Exact output step for a selected single occurrence or fused prefix.
pub fn completion_preparation_terminal_step(
  value : CompletionPreparation,
) -> Int32 {
  value.selected_terminal_step.unwrap_or(
    @lower.sequence_count(value.sequence) - 1,
  )
}

///|
pub fn completion_preparation_owner(
  value : CompletionPreparation,
) -> @lower.BoundPrepared {
  @lower.sequence_owner(value.sequence)
}

///|
pub fn completion_preparation_sequence(
  value : CompletionPreparation,
) -> @lower.PreparedSequence {
  value.sequence
}

///|
/// A compiler-selected internal sort has the input Relation schema, not the
/// later Content metadata schema at its enclosing logical coordinate.
fn completion_preparation_schema(
  value : CompletionPreparation,
  target : @pipeline.Target,
) -> @schema.Schema? {
  if target is Step(index) &&
    value.serialization_output != Some(index) &&
    @lower.sequence_serialization_input_kernel(value.sequence, index)
    is Some(kernel) {
    return Some(@lower.kernel_output_schema(kernel))
  }
  @lower.preparation_schema_at(
    @lower.bound_preparation(completion_preparation_owner(value)),
    target,
  )
}
