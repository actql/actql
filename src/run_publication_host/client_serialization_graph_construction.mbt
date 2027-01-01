///|
/// Original codec geometry for the existing Content Graph constructor. This
/// is sizing DATA only: no Graph, policy, Result selection or identity is
/// issued. Prefix/Result arrays describe the whole co-held construction,
/// including a later writer or Result refusal.
#derive(Eq, Debug)
pub(all) struct ClientSerializationGraphConstruction {
  prefix : ClientTaskFragmentConstruction?
  input_contract : (Int32, Int32, Int32)?
  output_contract : (Int32, Int32, Int32)
  barrier : (Int32, Int32, Int32)
  node : (Int32, Int32, Int32)
  input_edge : (Int32, Int32, Int32)?
  results : Array[(Int32, Int32, Int32)]
  projections : Array[ClientResultGraphConstruction]
  nodes : Array[(Int32, Int32, Int32)]
  edges : Array[(Int32, Int32, Int32)]
  roots : Array[(Int32, Int32, Int32)]
  graph : (Int32, Int32, Int32)
}

///|
/// Measure exactly the same barrier/node emitters and checked prefix/Result
/// inventory before their wires/trees exist. Possible direct/transformed
/// Results are conservatively co-counted; real construction still chooses
/// its original branch and validates every policy and producer binding.
pub fn measure_prepared_client_serialization_graph_construction(
  owner : PreparedClientProgram,
  task : Int32,
  step : Int32,
  max_rows : Int32,
  max_bytes : Int32,
  max_preparation_work : Int32,
  sequence_limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  include_results~ : Bool = true,
  model_input~ : ClientInferPlanGraph? = None,
) -> Result[
  ClientSerializationGraphConstruction,
  ClientSerializationPlanGraphIssue,
] {
  measure_client_serialization_graph_construction_owned(
    owner,
    task,
    step,
    max_rows,
    max_bytes,
    max_preparation_work,
    sequence_limits,
    max_wire_bytes,
    max_nodes,
    max_depth,
    include_results,
    model_input~,
  ).map(measured => measured.0)
}

///|
fn measure_client_serialization_graph_construction_owned(
  owner : PreparedClientProgram,
  task : Int32,
  step : Int32,
  max_rows : Int32,
  max_bytes : Int32,
  max_preparation_work : Int32,
  sequence_limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  include_results : Bool,
  model_input~ : ClientInferPlanGraph? = None,
) -> Result[
  (ClientSerializationGraphConstruction, ClientContentResultReceiver?),
  ClientSerializationPlanGraphIssue,
] {
  if max_rows < 0 ||
    max_bytes < 0 ||
    max_preparation_work <= 0 ||
    max_wire_bytes <= 0 ||
    max_nodes <= 0 ||
    max_depth <= 0 {
    return Err(InvalidLimits)
  }
  if model_input is Some(model) &&
    (
      !physical_equal(model.owner, owner) ||
      client_terminal_model_content_coordinates(model.occurrence) !=
      Some((task, step))
    ) {
    return Err(UnsupportedGraph)
  }
  let barrier = match
    prepare_client_serialization(
      owner,
      task,
      step,
      max_work=max_preparation_work,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Preparation(issue))
  }
  let preparation = @lower.bound_preparation(
    @lower.serialization_owner(barrier),
  )
  guard @lower.preparation_output_target(preparation)
    is Some(@pipeline.Step(terminal)) &&
    terminal >= step &&
    (!include_results || terminal == step) &&
    @lower.node_at(preparation, step) is Some(output) &&
    select_client_serialization_graph_input(
      owner.graph,
      task,
      barrier,
      model_input
      .map(model => {
        client_serialization_model_output_direct(model.occurrence, task, step)
      })
      .unwrap_or(false),
    )
    is Some(input_selection) else {
    return Err(UnsupportedGraph)
  }
  let prefix = if input_selection.constructs_prefix() {
    Some(
      match
        measure_prepared_client_serialization_prefix_construction(
          owner, task, step, max_preparation_work, sequence_limits, max_wire_bytes,
          max_nodes, max_depth,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Input(issue))
      },
    )
  } else {
    None
  }
  guard measure_client_task_carrier_contract(
      @lower.node_output_carrier(output),
      max_wire_bytes,
      max_nodes,
      max_depth,
    )
    is Some(output_contract) else {
    return Err(UnsupportedGraph)
  }
  let input_contract = match prefix {
    Some(_) => None // The prefix already retains this original contract geometry.
    None => {
      guard @lower.node_input_target(output, 0) is Some(target) &&
        @lower.preparation_carrier_at(preparation, target) is Some(carrier) &&
        measure_client_task_carrier_contract(
          carrier, max_wire_bytes, max_nodes, max_depth,
        )
        is Some(value) else {
        return Err(UnsupportedGraph)
      }
      Some(value)
    }
  }
  let (row_guard, byte_guard) = @lower.serialization_author_guards(barrier)
  let rows = match row_guard {
    Some(value) if value < max_rows.to_int64() => value.to_int()
    _ => max_rows
  }
  let bytes = match byte_guard {
    Some(value) if value < max_bytes.to_int64() => value.to_int()
    _ => max_bytes
  }
  let barrier_id = client_serialization_node_id(task, step)
  let output_port = @lower.node_id(output)
  try {
    let writer = @encode.measuring_writer(max_wire_bytes, max_nodes, max_depth)
    emit_client_serialization_barrier_body(
      writer,
      barrier,
      barrier_id,
      output_port,
      (),
      rows,
      bytes,
      Some(()),
      measure_client_fragment_cid,
    )
    let body = @encode.finish_measurement_usage(writer)
    let writer = @encode.measuring_writer(max_wire_bytes, max_nodes, max_depth)
    emit_client_barrier_node_body(
      writer,
      body,
      emit_client_task_pipeline_measurement,
      barrier_id,
      output_port,
      (),
      (),
      measure_client_fragment_cid,
      barrier_contract_cid=@environment.compiler_content_barrier_contract_cid(),
      kind="content_barrier",
      profile_id="actql-content/0.1",
    )
    let node = @encode.finish_measurement_usage(writer)
    let nodes = []
    let edges = []
    let roots = []
    let results = []
    let projections = []
    let input_edge = match prefix {
      None => None
      Some(prefix) => {
        nodes.push(prefix.fragment)
        let writer = @encode.measuring_writer(
          max_wire_bytes, max_nodes, max_depth,
        )
        @encode.begin_object(writer)
        @encode.key(writer, "carrier")
        @encode.string_value(writer, "relation")
        @encode.key(writer, "contract_cid")
        measure_client_fragment_cid((), writer)
        @encode.key(writer, "from")
        @encode.begin_object(writer)
        @encode.key(writer, "node_id")
        @encode.string_value(writer, prefix.node_id)
        @encode.key(writer, "port")
        @encode.string_value(writer, prefix.output_port)
        @encode.end_object(writer)
        @encode.key(writer, "to")
        @encode.begin_object(writer)
        @encode.key(writer, "node_id")
        @encode.string_value(writer, barrier_id)
        @encode.key(writer, "port")
        @encode.string_value(writer, "input_0")
        @encode.end_object(writer)
        @encode.end_object(writer)
        let edge = @encode.finish_measurement_usage(writer)
        edges.push(edge)
        Some(edge)
      }
    }
    nodes.push(node)
    for
      result in 0..<(if include_results {
        @strategy.graph_result_count(owner.graph)
      } else {
        0
      }) {
      if @strategy.graph_result_task(owner.graph, result) != Some(task) {
        return Err(UnsupportedGraph)
      }
      let projection = match
        measure_prepared_client_result_graph_construction(
          owner, result, barrier_id, output_port, max_wire_bytes, max_nodes, max_depth,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Root(issue))
      }
      let plan = match
        measure_prepared_client_result_plan(
          owner, result, max_wire_bytes, max_nodes, max_depth,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Root(Root(ResultPlan(issue))))
      }
      // The same original constructor may retain a projected node/edge or
      // direct root. Do not guess its admitted branch during measurement.
      nodes.push(projection.node)
      edges.push(projection.edge)
      roots.push(
        (
          Int32::max(projection.root.0, projection.direct_root.0),
          Int32::max(projection.root.1, projection.direct_root.1),
          Int32::max(projection.root.2, projection.direct_root.2),
        ),
      )
      projections.push(projection)
      results.push(plan)
    }
    // The final writer is one bounded output; partial prefix/Result bodies
    // above stay separately represented even if this assembled graph refuses.
    let writer = @encode.measuring_writer(2147483647, 2147483647, 2147483647)
    @encode.begin_object(writer)
    @encode.key(writer, "data_edges")
    client_plan_emit_array(writer, edges, emit_client_task_pipeline_measurement)
    @encode.key(writer, "nodes")
    client_plan_emit_array(writer, nodes, emit_client_task_pipeline_measurement)
    @encode.key(writer, "root_refs")
    client_plan_emit_array(writer, roots, emit_client_task_pipeline_measurement)
    @encode.end_object(writer)
    let measured : ClientSerializationGraphConstruction = {
      prefix,
      input_contract,
      output_contract,
      barrier: body,
      node,
      input_edge,
      results,
      projections,
      nodes,
      edges,
      roots,
      graph: client_compilation_successful_geometry(
        @encode.finish_measurement_usage(writer),
        max_wire_bytes,
        max_nodes,
        max_depth,
      ),
    }
    Ok((measured, input_selection.result_receiver()))
  } catch {
    _ => Err(Encoding)
  }
}
