///|
/// An execution view of one consumer and its checked retained inputs. Shared
/// receiving ports keep one original producer. The view does not establish
/// that omitted predecessors completed.
pub struct RetainedTaskProjection {
  original : CheckedDAG
  graph : CheckedDAG
  producer : Int32
  consumer : Int32
  target : @pipeline.Target
}

///|
pub fn prepare_retained_task_projection(
  original : CheckedDAG,
  consumer : Int32,
) -> Result[RetainedTaskProjection, RetainedTaskProjectionIssue] {
  if graph_program_has_effects(original) {
    return Err(UnsupportedGraph)
  }
  prepare_retained_task_projection_owned(original, consumer)
}

///|
fn prepare_retained_task_projection_owned(
  original : CheckedDAG,
  consumer : Int32,
) -> Result[RetainedTaskProjection, RetainedTaskProjectionIssue] {
  if consumer <= 0 ||
    consumer >= original.owners.length() ||
    original.task_inputs[consumer].length() < 1 ||
    original.targets[consumer] is None ||
    !original.supplied_slots.is_empty() {
    return Err(UnsupportedGraph)
  }
  let incoming = Array::make(original.task_inputs[consumer].length(), None)
  for edge in original.data {
    if edge.consumer == consumer {
      if edge.input < 0 ||
        edge.input >= incoming.length() ||
        incoming[edge.input] is Some(_) ||
        edge.producer < 0 ||
        edge.producer >= consumer {
        return Err(UnsupportedGraph)
      }
      incoming[edge.input] = Some(edge)
    }
  }
  let producers = []
  let targets = []
  let slots : Map[Int32, Int32] = Map([])
  let data = []
  for entry in incoming {
    guard entry is Some(edge) else { return Err(UnsupportedGraph) }
    let slot = match slots.get(edge.producer) {
      Some(slot) => {
        if targets[slot] != Some(edge.target) {
          return Err(UnsupportedGraph)
        }
        slot
      }
      None => {
        let slot = producers.length()
        slots[edge.producer] = slot
        producers.push(edge.producer)
        targets.push(Some(edge.target))
        slot
      }
    }
    data.push({ ..edge, producer: slot, })
  }
  let task = producers.length()
  let control = []
  for edge in original.control {
    if edge.consumer == consumer {
      // Independent controls need original successful task evidence. With
      // only transferred data, never invent completion for that predecessor.
      guard slots.get(edge.predecessor) is Some(predecessor) else {
        return Err(UnsupportedGraph)
      }
      control.push({ ..edge, predecessor, consumer: task, })
    }
  }
  let producer = producers[0]
  let target = targets[0].unwrap()
  let selected = producers
  selected.push(consumer)
  slots[consumer] = task
  targets.push(original.targets[consumer])
  let data = data.map(edge => { ..edge, consumer: task, })
  let results = original.results
    .filter(result => result.task == consumer)
    .map(result => { ..result, task, })
  // The retained view has only edges entering its one consumer. A
  // transitive Content ancestor is not in that view. Remap a direct edge
  // only when both original roles borrowed that same edge.
  let model_content_inputs = match
    original.model_content_inputs.bind(index => index.get(consumer)) {
    Some(input) if physical_equal(input.receiver, input.content) =>
      data
      .get(input.receiver.input)
      .map(edge => Map([(task, { receiver: edge, content: edge, })]))
    _ => None
  }
  let task_outputs = empty_checked_task_outputs(selected.length())
  record_checked_task_output_ports(task_outputs, data, results)
  let graph : CheckedDAG = {
    program: original.program,
    source_free_root: false,
    captured_prefix: task,
    original_tasks: selected.map(index => original.original_tasks[index]),
    original_task_count: original.original_task_count,
    owners: selected.map(index => original.owners[index]),
    stage_tasks: original.stage_tasks.map(tasks => {
      tasks.filter_map(index => slots.get(index))
    }),
    targets,
    task_inputs: selected.map(index => original.task_inputs[index]),
    task_intervals: selected.map(index => original.task_intervals[index]),
    source_decisions: source_decisions_for_projection(original),
    data,
    task_outputs,
    serialization_models: original.serialization_models,
    model_content_inputs,
    supplied_slots: [],
    control,
    operations: selected.map(index => original.operations[index]),
    numeric: selected.map(index => original.numeric[index]),
    results,
  }
  Ok({ original, graph, producer, consumer, target, })
}

///|
/// The original admitted Effect closure owns this initial two-task view. Do
/// not use the ordinary projection to discard Effect input retention.
pub fn prepare_retained_effect_task_projection(
  checked : CheckedEffectRunDAG,
) -> Result[RetainedTaskProjection, RetainedTaskProjectionIssue] {
  let original = checked.computation.graph
  if original.owners.length() != 2 ||
    original.captured_prefix != 1 ||
    original.results.length() != 1 ||
    original.results[0].task != 1 ||
    checked.computation.sources.length() != 1 ||
    checked.computation.table_sources.length() != 1 ||
    checked.computation.table_sources[0] is Some(_) ||
    checked.computation.sources[0] is None {
    return Err(UnsupportedGraph)
  }
  if checked.computation.sources[0].unwrap().task != 1 {
    return Err(UnsupportedGraph)
  }
  let projection = match prepare_retained_task_projection_owned(original, 1) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if projection.producer != 0 {
    return Err(UnsupportedGraph)
  }
  Ok(projection)
}

///|
/// The same checked view used by the retained-task opener. Borrowing this
/// immutable graph creates no capture, module, Run or execution authority.
pub fn retained_task_projection_graph(
  value : RetainedTaskProjection,
) -> CheckedDAG {
  value.graph
}

///|
pub fn retained_task_projection_producer(
  value : RetainedTaskProjection,
) -> Int32 {
  value.producer
}

///|
pub fn retained_task_projection_consumer(
  value : RetainedTaskProjection,
) -> Int32 {
  value.consumer
}

///|
pub fn retained_task_projection_target(
  value : RetainedTaskProjection,
) -> @pipeline.Target {
  value.target
}

///|
pub fn retained_task_projection_matches_output(
  value : RetainedTaskProjection,
  output : @execution.CompletedOutput,
) -> Bool {
  @execution.completed_output_available(output) &&
  @execution.completed_output_matches_port(
    output,
    value.original.owners[value.producer],
    value.target,
  )
}

///|
pub fn retained_task_projection_reference(
  value : RetainedTaskProjection,
  max_references : Int32,
  max_work : Int32,
) -> Result[CheckedTaskReference, CheckedTaskReferenceIssue] {
  prepare_checked_task_reference(
    value.graph,
    graph_captured_prefix(value.graph),
    max_references,
    max_work,
  )
}

///|
pub(all) enum RetainedTaskProjectionIssue {
  UnsupportedGraph
}
