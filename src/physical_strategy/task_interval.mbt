///|
/// Original checked Unit and its half-open interval of authored operations.
/// The bound owner is the Task's original owner in the same CheckedDAG.
pub struct TaskInterval {
  unit : Int32
  first : Int32
  end : Int32
  execution : CheckedTaskExecution
}

///|
/// A physical Task borrows one original Unit interval. An acquisition may
/// later make that same interval executable, without changing its kind.
pub(all) enum CheckedTaskExecution {
  UnpartitionedUnit
  IdentityTask
  RelationTask
  CarrierTask
  ModelTask
  ContentTask
}

///|
fn managed_task_execution(
  prepared : @lower.Prepared,
  first : Int32,
) -> CheckedTaskExecution {
  match @lower.node_at(prepared, first) {
    None => IdentityTask
    Some(node) =>
      match @lower.node_managed_operation(node).placement {
        RelationInterval | FamilyRelationInterval => RelationTask
        CarrierOperation => CarrierTask
        ModelSend => ModelTask
        ContentCreation => ContentTask
      }
  }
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
/// Whether the compiler can use the Task owner as a whole checked Unit.
pub fn graph_task_covers_unit(graph : CheckedDAG, task : Int32) -> Bool {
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
/// Find the unique Task slot for this original operation operand. An
/// unsplit Unit uses its declared input for the same external operand.
pub fn graph_task_operation_receiving_slot(
  graph : CheckedDAG,
  task : Int32,
  owner : @lower.BoundPrepared,
  step : Int32,
  operand : Int32,
) -> Int32? {
  guard graph_task_interval(graph, task) is Some(interval) &&
    step >= interval.first &&
    step < interval.end &&
    graph_stage_operation_task(graph, interval.unit, step) == Some(task) &&
    graph_task_owner(graph, task) is Some(original) &&
    physical_equal(owner, original) &&
    @lower.node_at(@lower.bound_preparation(original), step) is Some(node) &&
    @lower.node_input_target(node, operand) is Some(target) &&
    graph_task_input_origins(graph, task) is Some(origins) else {
    return None
  }
  let mut selected = None
  for slot, origin in origins {
    let matches = match origin {
      OperationOperand(original_step, original_operand) =>
        original_step == step && original_operand == operand
      DeclaredInput(input) => target == @pipeline.Input(input)
    }
    if matches {
      guard selected is None else { return None }
      selected = Some(slot)
    }
  }
  selected
}

///|
/// Resolve a compact receiving slot to its exact authored pipeline input.
fn task_declared_source_port(
  graph : CheckedDAG,
  task : Int32,
  slot : Int32,
  source_input : Int32,
) -> LocalInputSlot? {
  let operation_input = match graph_task_input_origin_at(graph, task, slot) {
    Some(DeclaredInput(original)) if original == source_input => None
    Some(OperationOperand(step, operand)) => {
      guard graph_task_interval(graph, task) is Some(interval) &&
        step >= interval.first &&
        step < interval.end &&
        graph_task_owner(graph, task) is Some(owner) &&
        @lower.node_at(@lower.bound_preparation(owner), step) is Some(node) &&
        @lower.node_input_target(node, operand) ==
        Some(@pipeline.Input(source_input)) else {
        return None
      }
      Some((step, operand))
    }
    _ => return None
  }
  Some({ consumer: task, input: slot, source_input, operation_input, })
}

///|
fn stage_declared_source_ports(
  graph : CheckedDAG,
  stage : Int32,
  source_input : Int32,
) -> Iter[LocalInputSlot] {
  guard graph.stage_tasks.get(stage) is Some(tasks) else {
    return Iter::empty()
  }
  let mut step = 0
  let mut slot = 0
  let mut finished_task = -1
  Iter::new(fn() {
    while step < tasks.length() {
      let task = tasks[step]
      if task != finished_task {
        while slot < graph.task_inputs[task].length() {
          let input = slot
          slot += 1
          if task_declared_source_port(graph, task, input, source_input)
            is Some(port) {
            return Some(port)
          }
        }
        finished_task = task
      }
      step += 1
      slot = 0
    }
    None
  })
}

///|
/// Borrow the receiving slots of the original checked Source acquisition.
/// Their order is the source decision's delivery order, across all Tasks.
pub fn graph_whole_source_ports(
  graph : CheckedDAG,
  acquisition : @acquisition.SourceAcquisition,
) -> Iter[LocalInputSlot] {
  let stage = @acquisition.declaration(
      @acquisition.mode_input(@acquisition.source_acquisition_mode(acquisition)),
    ).stage_index
  guard @context.program_identity_stage_requests(
      @checked.source_identity(graph.program),
      stage,
    )
    is Some(requests) &&
    physical_equal(requests, @acquisition.source_acquisition_owner(acquisition)) &&
    @acquisition.source_acquisition_input(acquisition) is @pipeline.Input(input) &&
    @checked.unit_pipeline(graph.program, stage) is Some(pipeline) &&
    physical_equal(
      pipeline,
      @acquisition.source_acquisition_pipeline(acquisition),
    ) else {
    return Iter::empty()
  }
  stage_declared_source_ports(graph, stage, input)
}

///|
/// A keyed request has one right operand in its checked Join, even when the
/// same declared Source appears at other ports of the enclosing Unit.
fn lookup_source_receiving_port(
  graph : CheckedDAG,
  task : Int32,
  step : Int32,
  source_input : Int32,
) -> LocalInputSlot? {
  guard graph_task_owner(graph, task) is Some(owner) &&
    graph_task_operation_receiving_slot(graph, task, owner, step, 1)
    is Some(slot) else {
    return None
  }
  task_declared_source_port(graph, task, slot, source_input)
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
