///|
/// A checked Result dependency is not its producer's unprojected terminal.
/// Resolve the original import at the checked Unit/input coordinate. Internal
/// operation edges and supplied inputs never become inferred Result ports.
pub fn graph_result_input_port(
  graph : CheckedDAG,
  edge_index : Int32,
) -> Result[@ports.ResultPort?, GraphIssue] {
  graph_result_input_binding(graph, edge_index).map(binding => {
    binding.map(value => value.1)
  })
}

///|
/// Resolve the authored interface and the concrete producer from the same
/// checked edge. Neither value alone identifies the original receiving port.
pub fn graph_result_input_binding(
  graph : CheckedDAG,
  edge_index : Int32,
) -> Result[(@checked.BuiltResultInterface, @ports.ResultPort)?, GraphIssue] {
  guard graph_data_at(graph, edge_index) is Some(edge) else {
    return Err(ForeignPort(-1, edge_index))
  }
  guard graph_task_unit_index(graph, edge.consumer) is Some(unit) else {
    return Err(ForeignPort(edge.consumer, edge.input))
  }
  checked_graph_data_input_binding(graph, edge, unit).map(binding => {
    match binding {
      ResultImport(interface, port) => Some((interface, port))
      UnitStep(_) | DeclaredData => None
    }
  })
}

///|
priv enum CheckedDataInputBinding {
  ResultImport(@checked.BuiltResultInterface, @ports.ResultPort)
  UnitStep(Int32)
  DeclaredData
}

///|
fn checked_graph_result_input_port(
  graph : CheckedDAG,
  edge : DataEdge,
  unit : Int32,
) -> Result[@ports.ResultPort?, GraphIssue] {
  checked_graph_data_input_binding(graph, edge, unit).map(binding => {
    match binding {
      ResultImport(_, port) => Some(port)
      UnitStep(_) | DeclaredData => None
    }
  })
}

///|
fn checked_graph_data_input_binding(
  graph : CheckedDAG,
  edge : DataEdge,
  unit : Int32,
) -> Result[CheckedDataInputBinding, GraphIssue] {
  let consumer = data_edge_consumer(edge)
  let foreign = ForeignPort(consumer, data_edge_input(edge))
  guard graph_task_owner(graph, consumer) is Some(owner) else {
    return Err(foreign)
  }
  let prepared = @lower.bound_preparation(owner)
  let origin = data_edge_input_origin(edge)
  guard graph_task_input_origin_at(graph, consumer, edge.input) == Some(origin) else {
    return Err(foreign)
  }
  let index = match origin {
    OperationOperand(step, position) => {
      guard graph_task_interval(graph, consumer) is Some(interval) &&
        step >= interval.first &&
        step < interval.end else {
        return Err(foreign)
      }
      guard @lower.node_at(prepared, step) is Some(node) else {
        return Err(foreign)
      }
      match @lower.node_input_target(node, position) {
        Some(@pipeline.Input(index)) => index
        Some(@pipeline.Step(previous)) => {
          guard edge.source_input is None &&
            edge.target == @pipeline.Step(previous) &&
            graph_stage_operation_task(graph, unit, previous) ==
            Some(edge.producer) else {
            return Err(foreign)
          }
          return Ok(UnitStep(previous))
        }
        None => return Err(foreign)
      }
    }
    DeclaredInput(input) => input
  }
  guard @checked.unit_input_completeness(graph_program(graph), unit, index)
    is Some(completeness) else {
    return Err(foreign)
  }
  let (interface, producer) = match completeness.binding {
    @checked.Imported(interface, producer) => (interface, producer)
    _ => return Ok(DeclaredData)
  }
  guard @pipeline.input_at(@lower.pipeline(prepared), index) is Some((name, _)) &&
    @pipeline.input_producer(@lower.pipeline(prepared), index) is Some(actual) &&
    physical_equal(actual, producer) &&
    interface.input_name == name else {
    return Err(foreign)
  }
  let site = @context.result_import_type_site(interface.row)
  guard site.stage == unit &&
    site.requirement is @context.Result(import_name, _, imported) &&
    import_name == name &&
    physical_equal(@results.input_producer(imported), producer) &&
    graph_task_owner(graph, data_edge_producer(edge)) is Some(source) &&
    physical_equal(
      @pipeline.producer_pipeline(producer),
      @lower.pipeline(@lower.bound_preparation(source)),
    ) &&
    @pipeline.producer_target(producer) == data_edge_target(edge) else {
    return Err(foreign)
  }
  let port = @results.input_port(imported)
  if @ports.port_target(port) != data_edge_target(edge) ||
    !physical_equal(@ports.port_input(port), producer) {
    return Err(foreign)
  }
  Ok(ResultImport(interface, port))
}

///|
/// A Unit import and its actual receiving edge on the original operand
/// path. It identifies the producer and receiver without lending any Read.
pub struct CheckedOperandResultImport {
  ordinal : Int32
  interface : @checked.BuiltResultInterface
  edge_index : Int32
  receiver : DataEdge
  port : @ports.ResultPort
}

///|
pub struct CheckedOperandProvenance {
  priv graph : CheckedDAG
  priv task : Int32
  priv lineage : CheckedSourceLineage
  priv imports : Array[CheckedOperandResultImport]
  priv ordinals : Array[Int32]
  priv non_result_input_count : Int32
  priv receiving_edges : Array[Int32]
  priv operand_target : @pipeline.Target
  priv operand_slot : Int32?
  priv operand_edge : Int32?
}

///|
pub fn CheckedOperandProvenance::result_import_ordinals(
  self : Self,
) -> ArrayView[Int32] {
  self.ordinals[:]
}

///|
pub fn CheckedOperandProvenance::non_result_inputs(self : Self) -> Int32 {
  self.non_result_input_count
}

///|
pub fn CheckedOperandProvenance::result_imports(
  self : Self,
) -> ArrayView[CheckedOperandResultImport] {
  self.imports[:]
}

///|
pub fn CheckedOperandProvenance::reaches_step(
  self : Self,
  unit : Int32,
  step : Int32,
) -> Bool {
  self.lineage.reaches_step(unit, step)
}

///|
pub fn CheckedOperandProvenance::receives_input(
  self : Self,
  unit : Int32,
  input : Int32,
) -> Bool {
  self.lineage.receives(unit, input)
}

///|
pub fn CheckedOperandProvenance::receiving_edges(
  self : Self,
  graph : CheckedDAG,
  consumer : Int32,
) -> ArrayView[Int32]? {
  if self.task == consumer &&
    graph_has_original_task_bindings(graph, self.graph) {
    Some(self.receiving_edges[:])
  } else {
    None
  }
}

///|
pub fn CheckedOperandProvenance::operand_target(
  self : Self,
) -> @pipeline.Target {
  self.operand_target
}

///|
/// The physical input slot, including a slot supplied directly by the Host.
pub fn CheckedOperandProvenance::operand_slot(self : Self) -> Int32? {
  self.operand_slot
}

///|
/// The physical edge of this operand itself, when it crosses a Task boundary.
pub fn CheckedOperandProvenance::operand_edge(
  self : Self,
  graph : CheckedDAG,
  consumer : Int32,
) -> Int32? {
  guard self.task == consumer &&
    graph_has_original_task_bindings(graph, self.graph) else {
    return None
  }
  self.operand_edge
}

///|
/// Resolve the consumed operand, so sibling operations in the same Unit do
/// not add imports. For an unsplit Task, its declared edge is shared by all
/// uses of the same authored input. A split Task has one edge per use.
pub fn checked_operand_provenance(
  graph : CheckedDAG,
  task : Int32,
  step : Int32,
  operand : Int32,
) -> Result[CheckedOperandProvenance, GraphIssue] {
  let foreign = ForeignPort(task, operand)
  guard graph_task_interval(graph, task) is Some(interval) &&
    graph_stage_operation_task(graph, interval.unit, step) == Some(task) &&
    graph_task_owner(graph, task) is Some(owner) &&
    @lower.node_at(@lower.bound_preparation(owner), step) is Some(node) &&
    @lower.node_input_target(node, operand) is Some(target) else {
    return Err(foreign)
  }
  let slot = graph_task_operation_receiving_slot(
    graph, task, owner, step, operand,
  )
  checked_operand_provenance_from_target(
    graph,
    task,
    interval,
    owner,
    target,
    Some((step, operand, slot)),
  )
}

///|
/// Read the same provenance for a pinned Unit Result, including private
/// Results that are absent from the graph's public output inventory.
pub fn checked_result_provenance(
  graph : CheckedDAG,
  task : Int32,
  result : @execution.ManagedResultOccurrence,
) -> Result[CheckedOperandProvenance, GraphIssue] {
  let port = @execution.managed_result_occurrence_port(result)
  let name = @execution.managed_result_occurrence_name(result)
  let target = @ports.port_target(port)
  guard graph_task_interval(graph, task) is Some(interval) &&
    graph_task_owner(graph, task) is Some(owner) &&
    physical_equal(owner, @execution.managed_result_occurrence_owner(result)) &&
    graph_stage_target_task(graph, interval.unit, target) == Some(task) &&
    checked_unit_result_port(graph, interval.unit, name) is Some(original) &&
    physical_equal(original, port) else {
    return Err(ForeignPort(task, 0))
  }
  checked_operand_provenance_from_target(
    graph,
    task,
    interval,
    owner,
    target,
    None,
  )
}

///|
/// The exact checked local port is present even when no public name exports it.
pub fn checked_unit_result_port(
  graph : CheckedDAG,
  unit : Int32,
  name : String,
) -> @ports.ResultPort? {
  let wiring = @context.program_incoming_wiring(
    @context.incoming_links_requirements(
      @context.program_incoming_gates_owner(
        @checked.incoming_gates(graph.program),
      ),
    ),
  )
  @results.wiring_stage_at(wiring, unit).bind(stage => {
    @ports.lookup_port(@results.stage_port_publications(stage), name)
  })
}

///|
fn checked_operand_provenance_from_target(
  graph : CheckedDAG,
  task : Int32,
  interval : TaskInterval,
  owner : @lower.BoundPrepared,
  target : @pipeline.Target,
  operand : (Int32, Int32, Int32?)?,
) -> Result[CheckedOperandProvenance, GraphIssue] {
  let foreign = ForeignPort(task, operand.map(value => value.1).unwrap_or(0))
  let operand_slot = operand.bind(value => value.2)
  let unit = interval.unit
  let lineage = match checked_plan_source_lineage(graph, unit, target) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let count = @checked.unit_result_import_count(graph.program, unit).unwrap()
  let by_name : Map[String, (Int32, @checked.BuiltResultInterface)] = Map([])
  for ordinal in 0..<count {
    let interface = @checked.unit_result_import_at(graph.program, unit, ordinal).unwrap()
    guard !by_name.contains(interface.input_name) else { return Err(foreign) }
    by_name[interface.input_name] = (ordinal, interface)
  }
  let imports = []
  let reached = Set([])
  let receiving_edges = []
  let mut operand_edge = None
  for edge_index, receiver in graph.data {
    guard receiver.consumer <= task &&
      graph_task_unit_index(graph, receiver.consumer) == Some(unit) &&
      (match receiver.operation_input {
        Some((receiving_step, receiving_operand)) =>
          if operand is Some((step, position, _)) && receiving_step == step {
            receiving_operand == position
          } else {
            lineage.reaches_step(unit, receiving_step)
          }
        None =>
          receiver.source_input is Some(input) && lineage.receives(unit, input)
      }) else {
      continue
    }
    if receiver.consumer == task {
      receiving_edges.push(edge_index)
      if operand_slot == Some(receiver.input) {
        guard operand_edge is None else { return Err(foreign) }
        operand_edge = Some(edge_index)
      }
    }
    match checked_graph_data_input_binding(graph, receiver, unit) {
      Ok(DeclaredData) => ()
      Ok(UnitStep(previous)) => {
        guard lineage.reaches_step(unit, previous) else { return Err(foreign) }
      }
      Err(issue) => return Err(issue)
      Ok(ResultImport(interface, port)) => {
        guard by_name.get(interface.input_name) is Some((ordinal, original)) &&
          physical_equal(interface, original) else {
          return Err(foreign)
        }
        imports.push({ ordinal, interface, edge_index, receiver, port, })
        reached.insert(ordinal)
      }
    }
  }
  let ordinals = []
  for ordinal in 0..<count {
    if reached.contains(ordinal) {
      ordinals.push(ordinal)
    }
  }
  let pipeline = @lower.pipeline(@lower.bound_preparation(owner))
  let mut non_result_input_count = 0
  for input in 0..<@pipeline.input_count(pipeline) {
    if lineage.receives(unit, input) &&
      !(@checked.unit_input_completeness(graph.program, unit, input)
      is Some({ binding: @checked.Imported(_, _), .. })) {
      non_result_input_count += 1
    }
  }
  Ok({
    graph,
    task,
    lineage,
    imports,
    ordinals,
    non_result_input_count,
    receiving_edges,
    operand_target: target,
    operand_slot,
    operand_edge,
  })
}
