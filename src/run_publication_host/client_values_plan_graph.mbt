///|
/// Checked graph material for one source-free Values task. This is a Plan
/// component, not an Executable Plan or admission decision.
pub struct ClientValuesPlanGraph {
  wire : String
  transformations : Array[ClientResultTransformation]
  priv result_plans : Array[ClientResultPlanIdentity]
}

///|
pub(all) enum ClientValuesPlanGraphIssue {
  InvalidLimits
  UnsupportedGraph
  Fragment(ClientValuesFragmentIssue)
  Root(ClientResultPlanPartsIssue)
  Encoding
}

///|
pub(all) enum ClientValuesPlanGraphAdmissionIssue {
  Issue(ClientValuesPlanGraphIssue)
  MismatchedGraph
}

///|
pub fn client_values_plan_graph_wire(value : ClientValuesPlanGraph) -> String {
  value.wire
}

///|
/// Close the fragment and every requested Result root over the same checked
/// single-task Values graph, with checked publication transformations when
/// needed. These fragments are executed by the existing Result exporter.
pub fn issue_prepared_client_values_plan_graph(
  value : PreparedClientProgram,
  sequence_limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientValuesPlanGraph, ClientValuesPlanGraphIssue] {
  issue_prepared_client_values_plan_graph_parts(
    value, sequence_limits, max_wire_bytes, max_nodes, max_depth,
  ).map(parts => parts.0)
}

///|
fn issue_prepared_client_values_plan_graph_parts(
  value : PreparedClientProgram,
  sequence_limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  (ClientValuesPlanGraph, ClientValuesFragmentNode, ClientValuesAoAParts),
  ClientValuesPlanGraphIssue,
] {
  if max_wire_bytes <= 0 || max_nodes <= 0 || max_depth <= 0 {
    return Err(InvalidLimits)
  }
  let graph = value.graph
  if @strategy.graph_task_count(graph) != 1 ||
    @strategy.graph_result_count(graph) == 0 ||
    @strategy.graph_task_input_count(graph, 0) != Some(0) {
    return Err(UnsupportedGraph)
  }
  let (fragment, aoa) = match
    issue_client_values_fragment_parts_graph(
      graph,
      0,
      sequence_limits,
      max_wire_bytes,
      max_nodes,
      max_depth,
      preparation=Some(value),
    ) {
    Ok(parts) => parts
    Err(issue) => return Err(Fragment(issue))
  }
  guard parse_plan_identity_value(
      fragment.wire,
      max_wire_bytes,
      max_nodes,
      max_depth,
    )
    is Some(node) else {
    return Err(Encoding)
  }
  let roots : Array[@canonical.CanonicalValue] = []
  let transformations : Array[ClientResultTransformation] = []
  let result_plans : Array[ClientResultPlanIdentity] = []
  let nodes = [node]
  let edges : Array[@canonical.CanonicalValue] = []
  for result in 0..<@strategy.graph_result_count(graph) {
    let parts = match
      issue_client_result_plan_parts(
        value,
        result,
        fragment.node_id,
        fragment.node_id,
        fragment.output_contract_cid,
        max_wire_bytes,
        max_nodes,
        max_depth,
      ) {
      Ok(parts) => parts
      Err(issue) => return Err(Root(issue))
    }
    if parts.transformation is Some((node, edge)) {
      nodes.push(node)
      edges.push(edge)
    }
    roots.push(parts.root)
    result_plans.push(parts.plan)
    if parts.selection is Some(selection) {
      transformations.push(selection)
    }
  }
  let writer = @encode.writer(max_wire_bytes, max_nodes, max_depth) catch {
    _ => return Err(Encoding)
  }
  try {
    let emitted : Result[Unit, ClientValuesPlanGraphIssue] = emit_client_compilation_graph(
      writer,
      writer => {
        for edge in edges {
          @canonical.emit_value(edge, writer)
        }
        Ok(())
      },
      writer => {
        for node in nodes {
          @canonical.emit_value(node, writer)
        }
      },
      writer => {
        for root in roots {
          @canonical.emit_value(root, writer)
        }
        Ok(())
      },
    )
    match emitted {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    Ok(
      (
        { wire: @encode.finish(writer), transformations, result_plans, },
        fragment,
        aoa,
      ),
    )
  } catch {
    _ => Err(Encoding)
  }
}

///|
/// Recheck saved graph material against the exact checked Program before Plan
/// admission. A canonical graph from another checked Values Program fails.
pub fn admit_prepared_client_values_plan_graph(
  value : PreparedClientProgram,
  saved_wire : String,
  sequence_limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientValuesPlanGraph, ClientValuesPlanGraphAdmissionIssue] {
  let issued = match
    issue_prepared_client_values_plan_graph(
      value, sequence_limits, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(graph) => graph
    Err(issue) => return Err(Issue(issue))
  }
  if saved_wire != issued.wire {
    return Err(MismatchedGraph)
  }
  Ok(issued)
}
