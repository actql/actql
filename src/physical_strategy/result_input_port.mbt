///|
/// A checked Result dependency is not its producer's unprojected terminal.
/// Resolve the original import at the checked Unit/input coordinate. Internal
/// operation edges and supplied inputs never become inferred Result ports.
pub fn graph_result_input_port(
  graph : CheckedDAG,
  edge_index : Int32,
) -> Result[@ports.ResultPort?, GraphIssue] {
  guard graph_data_at(graph, edge_index) is Some(edge) else {
    return Err(ForeignPort(-1, edge_index))
  }
  guard graph_task_unit_index(graph, edge.consumer) is Some(unit) else {
    return Err(ForeignPort(edge.consumer, edge.input))
  }
  checked_graph_result_input_port(graph, edge, unit)
}

///|
fn checked_graph_result_input_port(
  graph : CheckedDAG,
  edge : DataEdge,
  unit : Int32,
) -> Result[@ports.ResultPort?, GraphIssue] {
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
        Some(@pipeline.Step(_)) => return Ok(None)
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
    _ => return Ok(None)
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
  Ok(Some(port))
}
