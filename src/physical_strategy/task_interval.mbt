///|
/// Original checked Unit and its half-open interval of authored operations.
/// The bound owner is the Task's original owner in the same CheckedDAG.
pub struct TaskInterval {
  unit : Int32
  first : Int32
  end : Int32
}

///|
/// The authored input position, independently of its slot in the receiver.
pub(all) enum TaskInputOrigin {
  DeclaredInput(Int32)
  OperationOperand(Int32, Int32)
}

///|
/// An output used outside its Task. Retain each edge and named occurrence
/// even if several refer to the same checked target.
pub(all) enum TaskOutputPort {
  TaskDataOutput(DataEdge)
  TaskNamedOutput(@execution.ManagedResultOccurrence)
}

///|
pub fn graph_task_interval(graph : CheckedDAG, task : Int32) -> TaskInterval? {
  guard graph_task_unit_index(graph, task) is Some(unit) &&
    graph.task_extents.get(task) is Some(extent) else {
    return None
  }
  let (first, end) = match extent {
    Stage =>
      (0, @lower.node_count(@lower.bound_preparation(graph.owners[task])))
    Prefix(last) => (0, last + 1)
    Step(step) => (step, step + 1)
  }
  Some({ unit, first, end, })
}

///|
pub fn graph_task_output_ports(
  graph : CheckedDAG,
  task : Int32,
) -> ArrayView[TaskOutputPort]? {
  graph.task_outputs.get(task).map(ports => ports[:])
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
