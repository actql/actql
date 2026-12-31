///|
fn ordered_data_inputs_complete(
  input_counts : Iter[Int32],
  data : Array[DataEdge],
  supplied_slots~ : Iter[LocalInputSlot] = Iter::empty(),
  deferred_slot~ : LocalInputSlot? = None,
  captured_prefix~ : Int32 = 1,
  captures~ : CheckedDAG? = None,
) -> Bool {
  if captured_prefix < 0 {
    return false
  }
  let excluded = task => {
    task < captured_prefix ||
    (captures is Some(graph) && graph.is_capture_task(task))
  }
  let seen : Array[Array[Bool]] = []
  for count in input_counts {
    if count < 0 && !excluded(seen.length()) {
      return false
    }
    seen.push(Array::make(Int32::max(count, 0), false))
  }
  if seen.is_empty() || captured_prefix > seen.length() {
    return false
  }
  for edge in data {
    if excluded(edge.consumer) || edge.consumer >= seen.length() {
      return false
    }
    let inputs = seen[edge.consumer]
    if edge.input < 0 || edge.input >= inputs.length() || inputs[edge.input] {
      return false
    }
    inputs[edge.input] = true
  }
  for input in supplied_slots {
    if excluded(input.consumer) || input.consumer >= seen.length() {
      return false
    }
    let inputs = seen[input.consumer]
    if input.input < 0 || input.input >= inputs.length() || inputs[input.input] {
      return false
    }
    inputs[input.input] = true
  }
  if deferred_slot is Some(input) {
    if excluded(input.consumer) || input.consumer >= seen.length() {
      return false
    }
    let inputs = seen[input.consumer]
    if input.input < 0 || input.input >= inputs.length() || inputs[input.input] {
      return false
    }
    inputs[input.input] = true
  }
  for task in captured_prefix..<seen.length() {
    if excluded(task) {
      continue
    }
    for present in seen[task] {
      if !present {
        return false
      }
    }
  }
  true
}

///|
pub fn graph_ordered_inputs_complete(graph : CheckedDAG) -> Bool {
  let supplied = graph.supplied_slots_iter()
  let supplied = match graph.source_decisions {
    SourceDecisionsReady(decisions) =>
      supplied.concat(
        decisions.entries
        .iter()
        .filter_map(entry => {
          guard entry.delivery is Lookup(slot, _, _) &&
            !graph.supplied_slots.any(original => physical_equal(original, slot)) else {
            return None
          }
          Some(slot)
        }),
      )
    _ => supplied
  }
  ordered_data_inputs_complete(
    graph.input_counts_iter(),
    graph.data,
    supplied_slots=supplied,
    captured_prefix=graph_captured_prefix(graph),
    captures=Some(graph),
  )
}

///|
/// Borrow all Lookup slots of this task from the bound Source inventory.
/// The index and slot belong to the original full graph, even in a view.
pub fn graph_bound_source_lookup_ports(
  graph : CheckedDAG,
  task : Int32,
) -> Iter[(Int32, LocalInputSlot)] {
  guard graph.bound_source_decisions() is Ok(decisions) &&
    graph_task_original_index(graph, task) is Some(original) &&
    graph.task_source_decisions(task) is Ok(receiving) else {
    return Iter::empty()
  }
  receiving
  .iter()
  .filter_map(index => {
    if decisions.at(index) is Some({ delivery: Lookup(slot, _, _), .. }) &&
      slot.consumer == original {
      Some((index, slot))
    } else {
      None
    }
  })
}

///|
// A Source lookup may defer exactly the input of the single checked
// Keyed request. Resolve its declaration to a pipeline input (request ordinals
// exclude imported Result inputs).
pub fn graph_keyed_source_plan_input(graph : CheckedDAG) -> LocalInputSlot? {
  graph_keyed_source_join(graph).map(value => value.0)
}

///|
fn graph_keyed_source_join(graph : CheckedDAG) -> (LocalInputSlot, Int32)? {
  let mut deferred = None
  for index in 0..<@checked.source_execution_count(graph.program) {
    let check = @checked.source_execution_at(graph.program, index).unwrap()
    guard @checked.source_execution_kind(check)
      is @checked.KeyedRequest(binding) else {
      continue
    }
    guard deferred is None &&
      graph_checked_source_lookup_port(graph, check) is Some(slot) else {
      return None
    }
    deferred = Some((slot, @acquisition.keyed_join_step(binding.join)))
  }
  guard ordered_data_inputs_complete(
    graph.input_counts_iter(),
    graph.data,
    supplied_slots=graph.supplied_slots_iter(),
    deferred_slot=deferred.map(value => value.0),
    captured_prefix=graph_captured_prefix(graph),
    captures=Some(graph),
  ) else {
    return None
  }
  deferred
}

///|
/// Borrow this checked Lookup's right port before Source read selection.
pub fn graph_checked_source_lookup_port(
  graph : CheckedDAG,
  check : @checked.SourceExecution,
) -> LocalInputSlot? {
  guard @checked.source_execution_kind(check) is @checked.KeyedRequest(binding) else {
    return None
  }
  let subject = @checked.source_execution_subject(check)
  guard checked_lookup_receiving_coordinate(graph, subject, binding)
    is Some((task, step, input)) else {
    return None
  }
  lookup_source_receiving_port(graph, task, step, input)
}

///|
// Plan-only coordinates from the SAME checked Direct requests. Inline Sources
// beside an imported Unit have no produced data edge yet. Recording that exact
// original input obligation is not a live supplied read or a completed task.
fn graph_direct_plan_slots(graph : CheckedDAG) -> Array[LocalInputSlot]? {
  let slots = graph.supplied_slots.copy()
  let identity = @checked.source_identity(graph.program)
  for index in 0..<@checked.source_execution_count(graph.program) {
    let check = @checked.source_execution_at(graph.program, index).unwrap()
    guard @checked.source_execution_kind(check) is @checked.CarrierResponse else {
      continue
    }
    let subject = @checked.source_execution_subject(check)
    guard subject.request is @acquisition.Direct(mode, request) else {
      continue
    }
    guard physical_equal(subject.owner, identity) &&
      @context.program_identity_stage_requests(identity, subject.stage)
      is Some(requests) &&
      @acquisition.pipeline_request_at(requests, subject.input)
      is Some(@acquisition.Direct(original_mode, original_request)) &&
      physical_equal(mode, original_mode) &&
      physical_equal(request, original_request) &&
      @checked.unit_pipeline(graph.program, subject.stage) is Some(pipeline) &&
      @pipeline.lookup(
        pipeline,
        @acquisition.declaration(@acquisition.mode_input(mode)).input_name,
      )
      is Some(@pipeline.Input(input)) else {
      return None
    }
    let receiving = stage_declared_source_ports(graph, subject.stage, input)
    if receiving.is_empty() {
      guard checked_direct_source_has_no_receiving_use(graph.program, check) else {
        return None
      }
      continue
    }
    for port in receiving {
      if graph.is_capture_task(port.consumer) {
        continue
      }
      if graph.data.any(edge => {
          edge.consumer == port.consumer && edge.input == port.input
        }) ||
        !admit_planned_source_slot(slots, port) {
        return None
      }
    }
  }
  Some(slots)
}

///|
fn admit_planned_source_slot(
  slots : Array[LocalInputSlot],
  port : LocalInputSlot,
) -> Bool {
  let mut found = false
  for slot in slots {
    if slot.consumer == port.consumer && slot.input == port.input {
      if found ||
        slot.source_input != port.source_input ||
        slot.operation_input != port.operation_input {
        return false
      }
      found = true
    }
  }
  if !found {
    slots.push(port)
  }
  true
}

///|
/// Prove the future Direct inputs of this plan without lending a live read.
pub fn graph_direct_plan_inputs_complete(graph : CheckedDAG) -> Bool {
  guard graph_direct_plan_slots(graph) is Some(slots) else { return false }
  ordered_data_inputs_complete(
    graph.input_counts_iter(),
    graph.data,
    supplied_slots=slots.iter(),
    captured_prefix=graph_captured_prefix(graph),
    captures=Some(graph),
  )
}

///|
/// Close the plan over the real Lookup ports while requiring an original
/// Lookup in this Model operation's checked lineage. No receipt is lent here.
pub fn graph_keyed_model_plan_inputs_complete(
  graph : CheckedDAG,
  consumer : Int32,
  model_step : Int32,
) -> Bool {
  guard graph_task_interval(graph, consumer) is Some(interval) &&
    model_step >= interval.first &&
    model_step < interval.end &&
    graph_stage_operation_task(graph, interval.unit, model_step) ==
    Some(consumer) &&
    graph_task_owner(graph, consumer) is Some(owner) &&
    @lower.node_at(@lower.bound_preparation(owner), model_step) is Some(model) &&
    @lower.payload(model) is @lower.Infer(_) &&
    graph_direct_plan_slots(graph) is Some(planned_sources) &&
    checked_plan_source_lineage(
      graph,
      interval.unit,
      @pipeline.Step(model_step),
    )
    is Ok(lineage) else {
    return false
  }
  let mut owns_lookup = false
  for index in 0..<@checked.source_execution_count(graph.program) {
    let check = @checked.source_execution_at(graph.program, index).unwrap()
    guard @checked.source_execution_kind(check)
      is @checked.KeyedRequest(binding) else {
      continue
    }
    let stage = @checked.source_execution_subject(check).stage
    let join = @acquisition.keyed_join_step(binding.join)
    guard graph_checked_source_lookup_port(graph, check) is Some(slot) &&
      admit_planned_source_slot(planned_sources, slot) else {
      return false
    }
    owns_lookup = owns_lookup || lineage.reaches_step(stage, join)
  }
  owns_lookup &&
  ordered_data_inputs_complete(
    graph.input_counts_iter(),
    graph.data,
    supplied_slots=planned_sources.iter(),
    captured_prefix=graph_captured_prefix(graph),
    captures=Some(graph),
  )
}
