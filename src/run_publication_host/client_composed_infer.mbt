///|
/// One INFER occurrence selected from the original checked task graph. This
/// connects compilation to the Model component; it grants no dispatch or
/// egress authority and does not replace the checked Effect owner.
pub struct ClientInferOccurrence {
  owner : PreparedClientProgram
  task : Int32
  stage : Int32
  step : Int32
  preparation : @lower.BoundPrepared
  priv input : CheckedInferInput
}

///|
/// The checked prefix is [first, step), including an empty prefix at the
/// actual Task boundary. The existing operand evidence owns imports and edges.
priv struct CheckedInferInput {
  task : Int32
  stage : Int32
  first : Int32
  step : Int32
  preparation : @lower.BoundPrepared
  provenance : @strategy_view.CheckedOperandProvenance
}

///|
pub fn client_infer_occurrence_coordinates(
  value : ClientInferOccurrence,
) -> (Int32, Int32, Int32) {
  (value.task, value.stage, value.step)
}

///|
/// Reuse the operand selected at Check for settlement and Checkpoint restore.
pub fn client_infer_occurrence_source_receipts(
  value : ClientInferOccurrence,
) -> Result[
  Set[@strategy_view.SourceOccurrenceAddress],
  @strategy_view.GraphIssue,
] {
  @strategy_view.checked_operand_source_receipts(value.input.provenance)
}

///|
/// Installed provider selection uses the Task retained by the original
/// checked occurrence. This identity is never a dispatch authorization.
pub fn client_infer_occurrence_model_task_cid(
  value : ClientInferOccurrence,
) -> String? {
  client_infer_occurrence_original_task(value).map(task => {
    @environment.model_task_identity(task).2
  })
}

///|
pub fn client_infer_occurrence_original_task(
  value : ClientInferOccurrence,
) -> @environment.ModelTaskContract? {
  checked_occurrence_infer(value).map(infer => @infer.model_task(infer))
}

///|
/// Recovery must follow the original checked occurrence's failure policy.
pub fn client_infer_occurrence_fails_on_non_success(
  value : ClientInferOccurrence,
) -> Bool? {
  checked_occurrence_infer(value).map(infer => @infer.result_mode(infer) is Fail)
}

///|
fn checked_occurrence_infer(
  value : ClientInferOccurrence,
) -> @infer.CheckedInfer? {
  guard client_infer_occurrence_matches(value, value.owner) &&
    @lower.node_at(@lower.bound_preparation(value.preparation), value.step)
    is Some(node) &&
    @lower.payload(node) is @lower.Infer(infer) else {
    return None
  }
  Some(infer)
}

///|
/// Share immutable execution material only inside the same checked Program
/// and original Task. The candidate still needs its own Scope and authority.
pub fn client_infer_occurrences_share_model_execution(
  original : ClientInferOccurrence,
  candidate : ClientInferOccurrence,
  execution : @environment.ModelExecutionContract,
) -> Bool {
  guard physical_equal(original.owner, candidate.owner) &&
    client_infer_occurrence_original_task(original) is Some(first) &&
    client_infer_occurrence_original_task(candidate) is Some(second) else {
    return false
  }
  physical_equal(first, second) &&
  physical_equal(first, @environment.model_execution_task(execution))
}

///|
pub fn read_client_infer_occurrence_model_execution(
  value : ClientInferOccurrence,
  body : Bytes,
  expected_cid : String,
  limits : @environment.Limits,
  max_work : Int32,
) -> Result[@environment.ModelExecutionContract, ClientInferPlanGraphIssue] {
  if !client_infer_occurrence_matches(value, value.owner) {
    return Err(UnsupportedProgram)
  }
  read_client_infer_owner_model_execution(
    value.preparation,
    value.step,
    body,
    expected_cid,
    limits,
    max_work,
  )
}

///|
pub fn client_infer_occurrence_matches(
  value : ClientInferOccurrence,
  owner : PreparedClientProgram,
) -> Bool {
  physical_equal(value.owner, owner) &&
  value.input.task == value.task &&
  value.input.stage == value.stage &&
  value.input.step == value.step &&
  physical_equal(value.input.preparation, value.preparation) &&
  @strategy.graph_stage_operation_task(owner.graph, value.stage, value.step) ==
  Some(value.task) &&
  client_infer_occurrence_output_step(value)
  .map(last => value.step <= last)
  .unwrap_or(false) &&
  @strategy.graph_task_owner(owner.graph, value.task)
  .map(preparation => physical_equal(preparation, value.preparation))
  .unwrap_or(false)
}

///|
/// Select by checked ownership and task boundaries, never Program JSON. A
/// selected Compute task cannot claim an INFER elsewhere in the same Unit.
/// A retained prefix keeps the same complete Model occurrence and its original
/// Stage inputs; independently selected suffix tasks cannot claim that Model.
pub fn prepared_client_composed_infer_occurrence(
  owner : PreparedClientProgram,
) -> ClientInferOccurrence? {
  guard prepared_client_composed_infer_occurrences(owner) is Some(occurrences) &&
    occurrences.length() == 1 else {
    return None
  }
  occurrences.get(0)
}

///|
/// Borrow the planned inputs in graph order. A different prepared view does
/// not gain a new input selection or dispatch authority.
pub fn prepared_client_composed_infer_occurrences(
  owner : PreparedClientProgram,
) -> Array[ClientInferOccurrence]? {
  let occurrences = owner.infer_inputs.map(input => {
    checked_client_infer_occurrence(owner, input)
  })
  if occurrences.all(occurrence => {
      client_infer_occurrence_matches(occurrence, owner)
    }) {
    Some(occurrences)
  } else {
    None
  }
}

///|
pub fn prepared_client_has_infer_tasks(owner : PreparedClientProgram) -> Bool {
  !owner.infer_inputs.is_empty()
}

///|
/// Resolve the input while admitting the original checked graph, so a closed
/// GraphIssue cannot become a missing Reader during execution or recovery.
fn prepare_checked_infer_inputs(
  graph : @strategy.CheckedDAG,
) -> Result[Array[CheckedInferInput], @strategy_view.GraphIssue] {
  let inputs = []
  visit_checked_client_infer_occurrences(graph, (
    task,
    stage,
    first,
    step,
    preparation,
  ) => {
    @strategy_view.checked_operand_provenance(graph, task, step, 0).map(provenance => {
      inputs.push({ task, stage, first, step, preparation, provenance, })
    })
  }).map(_ => inputs)
}

///|
fn visit_checked_client_infer_occurrences(
  graph : @strategy.CheckedDAG,
  visit : (Int32, Int32, Int32, Int32, @lower.BoundPrepared) -> Result[
    Unit,
    @strategy_view.GraphIssue,
  ],
) -> Result[Unit, @strategy_view.GraphIssue] {
  for task in 0..<@strategy.graph_task_count(graph) {
    guard @strategy.graph_task_owner(graph, task) is Some(preparation) &&
      @strategy.graph_task_interval(graph, task) is Some(interval) else {
      return Err(ForeignPipeline(task))
    }
    let prepared = @lower.bound_preparation(preparation)
    let count = @lower.node_count(prepared)
    if count == 0 {
      guard client_task_output_target(graph, task) is Some(@pipeline.Input(_)) else {
        return Err(ForeignPipeline(task))
      }
      continue
    }
    guard interval.first >= 0 &&
      interval.first < interval.end &&
      interval.end <= count else {
      return Err(ForeignPipeline(task))
    }
    let mut model_found = false
    for step in interval.first..<interval.end {
      guard @lower.node_at(prepared, step) is Some(node) else {
        return Err(ForeignPipeline(task))
      }
      if @lower.payload(node) is @lower.Infer(_) {
        guard !model_found && @lower.node_input_count(node) == 1 else {
          return Err(ForeignPort(task, step))
        }
        match visit(task, interval.unit, interval.first, step, preparation) {
          Ok(_) => ()
          Err(issue) => return Err(issue)
        }
        model_found = true
      }
    }
  }
  Ok(())
}

///|
pub fn client_infer_occurrence_target_name(
  occurrence : ClientInferOccurrence,
) -> String? {
  if !client_infer_occurrence_matches(occurrence, occurrence.owner) {
    return None
  }
  client_infer_owner_target_name(occurrence.preparation, occurrence.step)
}

///|
/// Retain the same private compiler view already used by Effect compilation.
/// No Effect-free Program is reconstructed or checked again.
pub fn prepared_client_effect_infer_occurrence(
  owner : PreparedClientEffectComputation,
) -> ClientInferOccurrence? {
  prepared_client_composed_infer_occurrence(client_effect_program_view(owner))
}

///|
/// Keep the existing component constructor's admitted input scope. Composed
/// execution obtains its occurrence from compilation, never this fallback.
pub fn prepared_client_infer_execution_occurrence(
  owner : PreparedClientProgram,
  step : Int32,
) -> ClientInferOccurrence? {
  let mut selected = None
  for input in owner.infer_inputs {
    if input.step == step {
      guard selected is None else { return None }
      selected = Some(input)
    }
  }
  selected.map(input => checked_client_infer_occurrence(owner, input))
}

///|
/// Only the Relation preparation escapes; the private Effect compiler view
/// is never returned as an Effect-free prepared Program.
pub fn client_infer_occurrence_preparation(
  occurrence : ClientInferOccurrence,
) -> @lower.BoundPrepared {
  occurrence.preparation
}

///|
/// The checked slot is absent when the Model consumes an in-task prefix.
pub fn client_infer_occurrence_operand_slot(
  occurrence : ClientInferOccurrence,
) -> Int32? {
  client_infer_checked_receiver(occurrence).map(receiver => receiver.0)
}

///|
/// Check a sequence carrying just this occurrence's original boundary.
pub fn client_infer_boundary_sequence_matches(
  occurrence : ClientInferOccurrence,
  sequence : @execution.GeneratedSequence,
) -> Bool {
  physical_equal(
    occurrence.preparation,
    @execution.generated_sequence_owner(sequence),
  ) &&
  @execution.generated_sequence_infer_boundary(sequence) ==
  Some(occurrence.input.step)
}

///|
// The original operation slot identifies a selected Model even before a
// Source supplies it. A declared slot selects a Model only when the checked
// operand has a producer edge, as for a single imported Result.
fn client_infer_checked_receiver(
  occurrence : ClientInferOccurrence,
) -> (Int32, @execution.TaskInputOrigin, Int32?)? {
  let graph = occurrence.owner.graph
  let task = occurrence.task
  let plan = occurrence.input
  guard client_infer_occurrence_matches(occurrence, occurrence.owner) &&
    plan.first == plan.step &&
    plan.provenance.operand_slot() is Some(slot) &&
    @strategy.graph_task_input_origin_at(graph, task, slot) is Some(origin) else {
    return None
  }
  let provenance = plan.provenance
  let edge = provenance.operand_edge(graph, task)
  guard origin is @execution.OperationOperand(_, _) || edge is Some(_) else {
    return None
  }
  Some((slot, origin, edge))
}

///|
fn client_infer_checked_receiving_edge(
  occurrence : ClientInferOccurrence,
) -> Int32? {
  client_infer_checked_receiver(occurrence).bind(receiver => receiver.2)
}

///|
/// The original physical operand planned for this occurrence, independent of
/// whether the consumer has prepared, accepted or committed its Reader.
pub fn client_infer_occurrence_operand_edge(
  occurrence : ClientInferOccurrence,
  graph : @strategy_view.CheckedDAG,
) -> (Int32, @strategy_view.DataEdge)? {
  guard client_infer_occurrence_matches(occurrence, occurrence.owner) &&
    occurrence.input.provenance.operand_edge(graph, occurrence.task)
    is Some(index) &&
    @strategy.graph_data_at(graph, index) is Some(edge) else {
    return None
  }
  Some((index, edge))
}

///|
pub fn client_infer_occurrence_terminal(
  occurrence : ClientInferOccurrence,
) -> Bool {
  client_infer_occurrence_matches(occurrence, occurrence.owner) &&
  client_infer_occurrence_output_step(occurrence) == Some(occurrence.step)
}

///|
/// The original physical task's checked output, not the terminal of a later
/// independently owned suffix in the same authored Unit.
pub fn client_infer_occurrence_output_step(
  occurrence : ClientInferOccurrence,
) -> Int32? {
  client_task_output_step(
    occurrence.owner.graph,
    occurrence.task,
    @lower.node_count(@lower.bound_preparation(occurrence.preparation)),
  )
}

///|
pub fn client_infer_occurrence_matches_plan(
  occurrence : ClientInferOccurrence,
  plan : ClientInferPlanGraph,
) -> Bool {
  client_infer_occurrence_matches(occurrence, plan.owner) &&
  occurrence.task == plan.task &&
  occurrence.stage == plan.stage &&
  occurrence.step == plan.source_ordinal
}

///|
pub fn client_infer_occurrence_matches_compiled_run(
  occurrence : ClientInferOccurrence,
  compiled : ClientCompiledRun,
) -> Bool {
  client_infer_occurrence_matches(occurrence, compiled.owner) &&
  client_compiled_run_infers(compiled).any(plan => {
    client_infer_occurrence_matches_plan(occurrence, plan)
  })
}

///|
pub fn client_infer_occurrence_has_checked_sources(
  occurrence : ClientInferOccurrence,
) -> Bool {
  prepared_client_has_checked_sources(occurrence.owner)
}

///|
pub fn client_infer_occurrence_matches_effect(
  occurrence : ClientInferOccurrence,
  owner : PreparedClientEffectComputation,
) -> Bool {
  physical_equal(occurrence.owner.source, owner.source) &&
  physical_equal(
    occurrence.owner.graph,
    @strategy.checked_effect_computation_graph(owner.graph),
  ) &&
  occurrence.owner.check_environment_cid == owner.check_environment_cid
}

///|
pub fn client_infer_occurrence_matches_egress(
  occurrence : ClientInferOccurrence,
  admission : ClientInferEgressAdmission,
  plan : ClientInferPlanGraph,
) -> Bool {
  client_infer_occurrence_matches_plan(occurrence, plan) &&
  client_infer_egress_matches(admission, occurrence.owner, plan)
}

///|
pub fn client_infer_occurrence_host_ceilings(
  occurrence : ClientInferOccurrence,
) -> Result[(Int64, Int64), ClientInferHostCapacityIssue] {
  if !client_infer_occurrence_matches(occurrence, occurrence.owner) {
    return Err(UnsupportedProgram)
  }
  let items = match
    read_client_infer_host_ceiling(
      occurrence.owner,
      "max_infer_items",
      MissingItemCeiling,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  read_client_infer_host_ceiling(
    occurrence.owner,
    "max_model_request_bytes_per_item",
    MissingRequestCeiling,
  ).map(bytes => (items, bytes))
}

///|
/// Exact checked Effect occurrences in the existing task order. This borrows
/// its private compiler view without issuing an Effect-free preparation.
pub fn prepared_client_effect_infer_occurrences(
  owner : PreparedClientEffectComputation,
) -> Array[ClientInferOccurrence]? {
  prepared_client_composed_infer_occurrences(client_effect_program_view(owner))
}

///|
pub fn prepared_client_composed_infer_count(
  owner : PreparedClientProgram,
) -> Int32? {
  Some(owner.infer_inputs.length())
}

///|
pub fn prepared_client_effect_infer_count(
  owner : PreparedClientEffectComputation,
) -> Int32? {
  prepared_client_composed_infer_count(client_effect_program_view(owner))
}
