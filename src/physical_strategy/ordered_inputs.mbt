///|
fn ordered_data_inputs_complete(
  input_counts : Array[Int32],
  data : Array[DataEdge],
  supplied_slots~ : Iter[LocalInputSlot] = Iter::empty(),
  deferred_slot~ : LocalInputSlot? = None,
  captured_prefix~ : Int32 = 1,
  captures~ : CheckedDAG? = None,
) -> Bool {
  if input_counts.is_empty() ||
    captured_prefix < 0 ||
    captured_prefix > input_counts.length() {
    return false
  }
  let seen : Array[Array[Bool]] = Array::makei(input_counts.length(), task => {
    let count = input_counts[task]
    if count < 0 {
      []
    } else {
      Array::make(count, false)
    }
  })
  let excluded = task => {
    task < captured_prefix ||
    (captures is Some(graph) && graph.is_capture_task(task))
  }
  for edge in data {
    if excluded(edge.consumer) || edge.consumer >= input_counts.length() {
      return false
    }
    let inputs = seen[edge.consumer]
    if edge.input < 0 || edge.input >= inputs.length() || inputs[edge.input] {
      return false
    }
    inputs[edge.input] = true
  }
  for input in supplied_slots {
    if excluded(input.consumer) || input.consumer >= input_counts.length() {
      return false
    }
    let inputs = seen[input.consumer]
    if input.input < 0 || input.input >= inputs.length() || inputs[input.input] {
      return false
    }
    inputs[input.input] = true
  }
  if deferred_slot is Some(input) {
    if excluded(input.consumer) || input.consumer >= input_counts.length() {
      return false
    }
    let inputs = seen[input.consumer]
    if input.input < 0 || input.input >= inputs.length() || inputs[input.input] {
      return false
    }
    inputs[input.input] = true
  }
  for task in captured_prefix..<input_counts.length() {
    if excluded(task) {
      continue
    }
    if input_counts[task] < 0 {
      return false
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
  ordered_data_inputs_complete(
    graph.input_counts,
    graph.data,
    supplied_slots=graph.supplied_slots_iter(),
    captured_prefix=graph_captured_prefix(graph),
    captures=Some(graph),
  )
}

///|
/// Borrow the one Lookup input of this receiving Task from its binding.
pub fn graph_bound_source_lookup_slot(
  graph : CheckedDAG,
  task : Int32,
) -> LocalInputSlot? {
  guard graph.bound_source_decisions() is Ok(decisions) &&
    graph.task_source_decisions(task) is Ok(receiving) else {
    return None
  }
  let mut lookup = None
  for index in receiving {
    if decisions.at(index) is Some({ delivery: Lookup(slot, _, _), .. }) &&
      slot.consumer == task {
      guard lookup is None else { return None }
      lookup = Some(slot)
    }
  }
  lookup
}

///|
/// A bound Lookup is an input obligation until the original read is delivered.
/// Check every other input against the same graph, including existing slots.
pub fn graph_bound_source_lookup_inputs_complete(
  graph : CheckedDAG,
  task : Int32,
) -> Bool {
  guard graph_bound_source_lookup_slot(graph, task) is Some(deferred) else {
    return false
  }
  ordered_data_inputs_complete(
    graph.input_counts,
    graph.data,
    supplied_slots=graph.supplied_slots_iter().filter(slot => {
      slot.consumer != task || slot.input != deferred.input
    }),
    deferred_slot=Some(deferred),
    captured_prefix=graph_captured_prefix(graph),
    captures=Some(graph),
  )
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
  let identity = @checked.source_identity(graph.program)
  let mut deferred = None
  for index in 0..<@checked.source_execution_count(graph.program) {
    let check = @checked.source_execution_at(graph.program, index).unwrap()
    guard @checked.source_execution_kind(check)
      is @checked.KeyedRequest(binding) else {
      continue
    }
    let subject = @checked.source_execution_subject(check)
    let stage = subject.stage
    let step = @acquisition.keyed_join_step(binding.join)
    guard deferred is None &&
      physical_equal(subject.owner, identity) &&
      binding.stage == stage &&
      subject.input == @acquisition.keyed_join_input(binding.join) &&
      @context.program_identity_stage_requests(identity, stage)
      is Some(requests) &&
      @acquisition.pipeline_request_at(requests, subject.input)
      is Some(@acquisition.Keyed(mode, request)) &&
      subject.request is @acquisition.Keyed(original_mode, original_request) &&
      physical_equal(mode, original_mode) &&
      physical_equal(request, original_request) &&
      physical_equal(@acquisition.keyed_join_request(binding.join), request) &&
      graph_stage_operation_task(graph, stage, step) is Some(consumer) &&
      graph.owners.get(consumer) is Some(owner) &&
      !(graph.task_extents[consumer] is Step(_)) &&
      @checked.unit_pipeline(graph.program, stage) is Some(pipeline) else {
      return None
    }
    let prepared = @lower.bound_preparation(owner)
    guard physical_equal(@lower.pipeline(prepared), pipeline) &&
      @lower.node_at(prepared, step) is Some(join) &&
      @lower.node_input_target(join, 0) ==
      Some(@acquisition.keyed_join_left(binding.join)) &&
      @pipeline.lookup(
        pipeline,
        @acquisition.declaration(subject.source).input_name,
      )
      is Some(@pipeline.Input(input)) &&
      @lower.node_input_target(join, 1) == Some(@pipeline.Input(input)) else {
      return None
    }
    let slot : LocalInputSlot = {
      consumer,
      input,
      source_input: input,
      operation_input: None,
    }
    deferred = Some((slot, step))
  }
  guard ordered_data_inputs_complete(
    graph.input_counts,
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
      graph_stage_operation_task(graph, subject.stage, 0) is Some(task) &&
      graph.owners.get(task) is Some(owner) &&
      @checked.unit_pipeline(graph.program, subject.stage) is Some(pipeline) &&
      physical_equal(pipeline, @lower.pipeline(@lower.bound_preparation(owner))) &&
      @pipeline.lookup(
        pipeline,
        @acquisition.declaration(@acquisition.mode_input(mode)).input_name,
      )
      is Some(@pipeline.Input(input)) else {
      return None
    }
    if task < graph.captured_prefix {
      continue
    }
    guard !(graph.task_extents[task] is Step(_)) &&
      input >= 0 &&
      input < graph.input_counts[task] &&
      !graph.data.any(edge => edge.consumer == task && edge.input == input) else {
      return None
    }
    let present = slots.filter(slot => {
      slot.consumer == task && slot.input == input
    })
    if present.length() > 1 ||
      present.any(slot => {
        slot.source_input != input || slot.operation_input is Some(_)
      }) {
      return None
    }
    if present.is_empty() {
      slots.push({
        consumer: task,
        input,
        source_input: input,
        operation_input: None,
      })
    }
  }
  Some(slots)
}

///|
/// Prove the future Direct inputs of this plan without lending a live read.
pub fn graph_direct_plan_inputs_complete(graph : CheckedDAG) -> Bool {
  guard graph_direct_plan_slots(graph) is Some(slots) else { return false }
  ordered_data_inputs_complete(
    graph.input_counts,
    graph.data,
    supplied_slots=slots.iter(),
    captured_prefix=graph_captured_prefix(graph),
    captures=Some(graph),
  )
}

///|
/// Plan completeness only. The existing Direct-prefix constructor may retain a
/// downstream keyed request before Model input. Its exact checked request and
/// upstream key port describe a future producer, not startup CapturedRows.
/// Never insert these requirements into the graph's live supplied inventory.
fn graph_keyed_model_checked_slot(
  graph : CheckedDAG,
  consumer : Int32,
  model_step : Int32,
) -> LocalInputSlot? {
  if (
      graph.captured_prefix < 1 &&
      !(graph.captured_prefix == 0 && !graph.supplied_slots.is_empty())
    ) ||
    model_step < 0 ||
    consumer < graph.captured_prefix ||
    consumer >= graph.owners.length() ||
    graph.task_extents[consumer] is Step(_) {
    return None
  }
  if graph.task_extents[consumer] is Prefix(last) && last < model_step {
    return None
  }
  let mut stage = -1
  for index in 0..<graph.stage_tasks.length() {
    let tasks = graph.stage_tasks[index]
    if (tasks.length() == 1 && tasks[0] == consumer) ||
      tasks.get(model_step) == Some(consumer) {
      stage = index
      break
    }
  }
  if stage < graph.captured_prefix {
    return None
  }
  if graph.stage_tasks[stage].length() != 1 {
    for step in 0..<(model_step + 1) {
      if graph.stage_tasks[stage].get(step) != Some(consumer) {
        return None
      }
    }
  }
  let prepared = @lower.bound_preparation(graph.owners[consumer])
  let pipeline = @lower.pipeline(prepared)
  guard @checked.unit_pipeline(graph.program, stage) is Some(original_pipeline) &&
    physical_equal(pipeline, original_pipeline) &&
    @lower.node_at(prepared, model_step) is Some(model) &&
    @lower.payload(model) is @lower.Infer(_) else {
    return None
  }
  let identity = @checked.source_identity(graph.program)
  let mut deferred : LocalInputSlot? = None
  for index in 0..<@checked.source_execution_count(graph.program) {
    let check = @checked.source_execution_at(graph.program, index).unwrap()
    let subject = @checked.source_execution_subject(check)
    if subject.stage != stage {
      continue
    }
    guard @checked.source_execution_kind(check)
      is @checked.KeyedRequest(binding) else {
      continue
    }
    let step = @acquisition.keyed_join_step(binding.join)
    let left = @acquisition.keyed_join_left(binding.join)
    let left_complete = match left {
      @pipeline.Step(upstream) =>
        upstream >= 0 &&
        upstream < step &&
        @lower.node_at(prepared, upstream) is Some(_)
      @pipeline.Input(input) => {
        // A genuine imported Result needs no preceding operation. Its ONE
        // checked input port must still point to the exact producer/edge;
        // two Source ancestors do not create two consumer input ports.
        let incoming = graph.data.filter(edge => {
          edge.consumer == consumer && edge.input == input
        })
        match
          (
            @pipeline.input_at(pipeline, input),
            @pipeline.input_producer(pipeline, input),
            @checked.unit_input_completeness(graph.program, stage, input),
          ) {
          (Some((name, _)), Some(producer), Some(completeness)) =>
            match completeness.binding {
              @checked.Imported(interface, original) =>
                physical_equal(original, producer) &&
                interface.input_name == name &&
                incoming.length() == 1 &&
                incoming[0].target == @pipeline.producer_target(producer) &&
                graph.owners
                .get(incoming[0].producer)
                .map(owner => {
                  physical_equal(
                    @pipeline.producer_pipeline(producer),
                    @lower.pipeline(@lower.bound_preparation(owner)),
                  )
                })
                .unwrap_or(false)
              _ => false
            }
          _ => false
        }
      }
    }
    guard left_complete &&
      physical_equal(subject.owner, identity) &&
      binding.stage == stage &&
      subject.input == @acquisition.keyed_join_input(binding.join) &&
      step < model_step &&
      @lower.node_at(prepared, step) is Some(join) &&
      @lower.node_input_target(join, 0) == Some(left) &&
      @pipeline.lookup(
        pipeline,
        @acquisition.declaration(subject.source).input_name,
      )
      is Some(@pipeline.Input(source_input)) &&
      @lower.node_input_target(join, 1) == Some(@pipeline.Input(source_input)) &&
      @context.program_identity_stage_requests(identity, stage)
      is Some(requests) &&
      @acquisition.pipeline_request_at(requests, subject.input)
      is Some(@acquisition.Keyed(mode, request)) &&
      subject.request is @acquisition.Keyed(original_mode, original_request) &&
      physical_equal(mode, original_mode) &&
      physical_equal(request, original_request) &&
      physical_equal(@acquisition.keyed_join_request(binding.join), request) else {
      return None
    }
    if deferred is Some(_) {
      return None
    }
    // Source request ordinals exclude imported Result ports. Resolve the
    // original declared name into the pipeline before marking its plan slot.
    deferred = Some({
      consumer,
      input: source_input,
      source_input,
      operation_input: None,
    })
  }
  deferred
}

///|
/// Close the plan with all checked LOOKUP ports, not with synthetic reads.
/// At execution only the selected task may install the corresponding read.
fn graph_keyed_model_plan_input(
  graph : CheckedDAG,
  consumer : Int32,
  model_step : Int32,
) -> LocalInputSlot? {
  guard graph_keyed_model_checked_slot(graph, consumer, model_step)
    is Some(slot) &&
    graph_direct_plan_slots(graph) is Some(planned_sources) else {
    return None
  }
  for index in 0..<@checked.source_execution_count(graph.program) {
    let check = @checked.source_execution_at(graph.program, index).unwrap()
    guard @checked.source_execution_kind(check)
      is @checked.KeyedRequest(binding) else {
      continue
    }
    let stage = @checked.source_execution_subject(check).stage
    let join = @acquisition.keyed_join_step(binding.join)
    guard graph_stage_operation_task(graph, stage, join) is Some(task) else {
      return None
    }
    let selected = if task == consumer {
      slot
    } else {
      let prepared = @lower.bound_preparation(graph.owners[task])
      let mut next = None
      for step in (join + 1)..<@pipeline.step_count(@lower.pipeline(prepared)) {
        if @lower.node_at(prepared, step) is Some(node) &&
          @lower.payload(node) is @lower.Infer(_) {
          next = graph_keyed_model_checked_slot(graph, task, step)
          break
        }
      }
      guard next is Some(other) else { return None }
      other
    }
    let existing = planned_sources.filter(actual => {
      actual.consumer == selected.consumer && actual.input == selected.input
    })
    if existing.length() > 1 ||
      existing.any(actual => {
        actual.source_input != selected.source_input ||
        actual.operation_input != selected.operation_input
      }) {
      return None
    }
    if existing.is_empty() {
      planned_sources.push(selected)
    }
  }
  guard ordered_data_inputs_complete(
    graph.input_counts,
    graph.data,
    supplied_slots=planned_sources.iter(),
    captured_prefix=graph_captured_prefix(graph),
    captures=Some(graph),
  ) else {
    return None
  }
  Some(slot)
}

///|
pub fn graph_keyed_model_plan_inputs_complete(
  graph : CheckedDAG,
  consumer : Int32,
  model_step : Int32,
) -> Bool {
  graph_keyed_model_plan_input(graph, consumer, model_step) is Some(_)
}

///|
// Runtime binding only: an actual currently readable checked keyed input is
// required. The original graph and its plan-only supplied inventory stay
// unchanged; this private physical view borrows the same original Owners.
pub fn graph_with_completed_keyed_model_input(
  graph : CheckedDAG,
  consumer : Int32,
  model_step : Int32,
  read : @execution.SuppliedRelationRead,
) -> CheckedDAG? {
  guard graph_keyed_model_plan_input(graph, consumer, model_step) is Some(slot) &&
    @execution.supplied_relation_read_matches_input(
      read,
      graph.owners[consumer],
      slot.source_input,
    ) &&
    @execution.supplied_relation_read_available(read) else {
    return None
  }
  if graph.supplied_slots.any(actual => {
      actual.consumer == slot.consumer &&
      actual.input == slot.input &&
      actual.source_input == slot.source_input &&
      actual.operation_input == slot.operation_input
    }) {
    return Some(graph)
  }
  let supplied_slots = graph.supplied_slots.copy()
  supplied_slots.push(slot)
  Some({ ..graph, supplied_slots, })
}
