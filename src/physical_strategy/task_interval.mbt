///|
/// Original checked Unit and its half-open interval of authored operations.
/// The bound owner is the Task's original owner in the same CheckedDAG.
pub struct TaskInterval {
  unit : Int32
  first : Int32
  end : Int32
}

///|
pub using @execution {type TaskInputOrigin}

///|
/// An output used outside its Task. Retain each edge and named occurrence
/// even if several refer to the same checked target.
pub(all) enum TaskOutputPort {
  TaskDataOutput(DataEdge)
  TaskNamedOutput(@execution.ManagedResultOccurrence)
}

///|
pub fn graph_task_interval(graph : CheckedDAG, task : Int32) -> TaskInterval? {
  graph.task_intervals.get(task)
}

///|
fn task_interval_is_full_unit(graph : CheckedDAG, task : Int32) -> Bool {
  guard graph_task_interval(graph, task) is Some(interval) &&
    graph.owners.get(task) is Some(owner) else {
    return false
  }
  interval.first == 0 &&
  interval.end == @lower.node_count(@lower.bound_preparation(owner))
}

///|
pub fn graph_task_output_ports(
  graph : CheckedDAG,
  task : Int32,
) -> ArrayView[TaskOutputPort]? {
  graph.task_outputs.get(task).map(ports => ports[:])
}

///|
/// The actual authored ports in Task input slot order.
pub fn graph_task_input_origins(
  graph : CheckedDAG,
  task : Int32,
) -> ArrayView[TaskInputOrigin]? {
  graph.task_inputs.get(task).map(inputs => inputs[:])
}

///|
/// The authored port at an actual Task input slot, including pending Source
/// ports before a physical acquisition has been selected.
pub fn graph_task_input_origin_at(
  graph : CheckedDAG,
  task : Int32,
  input : Int32,
) -> TaskInputOrigin? {
  graph_task_input_origins(graph, task).bind(inputs => inputs.get(input))
}

///|
pub fn data_edge_input_origin(edge : DataEdge) -> TaskInputOrigin {
  match edge.operation_input {
    Some((step, operand)) => OperationOperand(step, operand)
    None => DeclaredInput(edge.source_input.unwrap_or(edge.input))
  }
}

///|
pub fn local_input_slot_origin(slot : LocalInputSlot) -> TaskInputOrigin {
  match slot.operation_input {
    Some((step, operand)) => OperationOperand(step, operand)
    None => DeclaredInput(slot.source_input)
  }
}

///|
fn empty_checked_task_outputs(count : Int32) -> Array[Array[TaskOutputPort]] {
  Array::makei(count, _ => [])
}

///|
fn record_checked_task_output_ports(
  outputs : Array[Array[TaskOutputPort]],
  data : Array[DataEdge],
  results : Array[CheckedResultOccurrence],
) -> Unit {
  for edge in data {
    outputs[edge.producer].push(TaskDataOutput(edge))
  }
  for result in results {
    outputs[result.task].push(TaskNamedOutput(result.occurrence))
  }
}

///|
fn index_checked_task_outputs(
  count : Int32,
  data : Array[DataEdge],
  results : Array[CheckedResultOccurrence],
  work : Ref[Int32],
) -> Array[Array[TaskOutputPort]] raise CarrierWorkStop {
  carrier_work(work, amount=count)
  carrier_work(work, amount=data.length())
  carrier_work(work, amount=results.length())
  let outputs = empty_checked_task_outputs(count)
  record_checked_task_output_ports(outputs, data, results)
  outputs
}
