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
  priv provenance : Result[
    @strategy_view.CheckedOperandProvenance,
    @strategy_view.GraphIssue,
  ]
}

///|
pub fn client_infer_occurrence_coordinates(
  value : ClientInferOccurrence,
) -> (Int32, Int32, Int32) {
  (value.task, value.stage, value.step)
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
/// Enumerate exact checked occurrences in graph order. Each component retains
/// the checked physical task that owns it, including selected boundaries. A
/// single physical task must have one provider. This grants no dispatch.
pub fn prepared_client_composed_infer_occurrences(
  owner : PreparedClientProgram,
) -> Array[ClientInferOccurrence]? {
  prepared_client_composed_infer_occurrences_into(owner, () => [], (rows, row) => {
    rows.push(row)
  })
}

///|
/// Read the checked Model capability without materializing its occurrences.
pub fn prepared_client_has_infer_tasks(owner : PreparedClientProgram) -> Bool {
  let mut found = false
  let valid = visit_checked_client_infer_occurrences(owner.graph, (_, _, _, _) => {
    found = true
  })
  valid && found
}

///|
/// Collect the same checked occurrences directly into the caller's carrier.
pub fn[T] prepared_client_composed_infer_occurrences_into(
  owner : PreparedClientProgram,
  make : () -> T,
  append : (T, ClientInferOccurrence) -> Unit,
) -> T? {
  let selected = make()
  if visit_checked_client_infer_occurrences(owner.graph, (
      task,
      stage,
      step,
      preparation,
    ) => {
      append(
        selected,
        checked_client_infer_occurrence(owner, task, stage, step, preparation),
      )
    }) {
    Some(selected)
  } else {
    None
  }
}

///|
fn visit_checked_client_infer_occurrences(
  graph : @strategy.CheckedDAG,
  visit : (Int32, Int32, Int32, @lower.BoundPrepared) -> Unit,
) -> Bool {
  for task in 0..<@strategy.graph_task_count(graph) {
    guard @strategy.graph_task_owner(graph, task) is Some(preparation) &&
      @strategy.graph_task_interval(graph, task) is Some(interval) else {
      return false
    }
    let count = @pipeline.step_count(
      @lower.pipeline(@lower.bound_preparation(preparation)),
    )
    if count == 0 {
      // A checked input-only task has a real receiving Carrier, not a
      // fabricated output operation. Keep the same owner/target validation.
      guard client_task_output_target(graph, task) is Some(@pipeline.Input(_)) else {
        return false
      }
      continue
    }
    if interval.first < 0 ||
      interval.first >= interval.end ||
      interval.end > count {
      return false
    }
    let mut model_found = false
    for step in interval.first..<interval.end {
      guard @lower.node_at(@lower.bound_preparation(preparation), step)
        is Some(node) else {
        return false
      }
      if @lower.payload(node) is @lower.Infer(_) {
        // A physical task cannot supply two Model providers. Consecutive
        // checked boundaries use distinct tasks from the same DAG.
        if model_found {
          return false
        }
        visit(task, interval.unit, step, preparation)
        model_found = true
      }
    }
  }
  true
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
  client_infer_metadata_owner(owner, 0, step).map(preparation => {
    checked_client_infer_occurrence(owner, 0, 0, step, preparation)
  })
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
/// The checked DAG owns a selected Model's receiving operation port directly.
pub fn client_infer_occurrence_is_selected(
  occurrence : ClientInferOccurrence,
) -> Bool {
  client_infer_checked_receiver(occurrence) is Some(_)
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
  guard client_infer_occurrence_matches(occurrence, occurrence.owner) &&
    @strategy_view.graph_task_interval(graph, task) is Some(interval) &&
    interval.first == occurrence.step &&
    @strategy.graph_task_input_count(graph, task) == Some(1) &&
    @strategy_view.graph_task_operation_receiving_slot(
      graph,
      task,
      occurrence.preparation,
      occurrence.step,
      0,
    )
    is Some(slot) &&
    @strategy.graph_task_input_origin_at(graph, task, slot) is Some(origin) &&
    occurrence.provenance is Ok(provenance) else {
    return None
  }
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
// Count the SAME checked task/step selection without allocating its occurrence
// vector. Used only to quote actual Host wrappers before exposing that vector;
// this performs no parser, normalizer, admission, Task policy or authorization.
pub fn prepared_client_composed_infer_count(
  owner : PreparedClientProgram,
) -> Int32? {
  let mut count = 0
  if visit_checked_client_infer_occurrences(owner.graph, (_, _, _, _) => {
      count += 1
    }) {
    Some(count)
  } else {
    None
  }
}

///|
pub fn prepared_client_effect_infer_count(
  owner : PreparedClientEffectComputation,
) -> Int32? {
  prepared_client_composed_infer_count(client_effect_program_view(owner))
}
