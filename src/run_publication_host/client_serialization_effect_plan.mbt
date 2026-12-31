///|
/// Checked compiler material, not another execution or custody owner. The
/// original Effect graph supplies every external producer; internal edges
/// retain the actual Content barrier and ordinary pure consumer fragments.
priv struct ClientSerializationTaskComponent {
  serialization : ClientSerializationPlanGraph
  input : ClientTaskFragmentNode
  output : ClientTaskFragmentNode
  graph : ClientTaskPlanGraph
  external_ports : Array[(String, String, String, String)]
  result_receiver : ClientContentResultReceiver?
}

///|
pub(all) enum ClientSerializationEffectPlanIssue {
  UnsupportedGraph
  Capacity(@environment.CapacityIssue)
  MissingCeiling(String)
  InvalidCeiling(String)
  Preparation(ClientSerializationPreparationIssue)
  Generation(ClientSerializationPlanGraphIssue)
  Consumer(ClientTaskFragmentIssue)
  InvalidEdge
  Encoding
}

///|
// The checked output and producer selection are shared by measurement and
// issuance. This record owns no Graph wire or physical capacity.
priv struct ClientCompilerContentOutput {
  task : Int32
  step : Int32
  terminal : Int32
  rows : Int32
  bytes : Int32
  model : ClientInferPlanGraph?
  direct_model : ClientInferPlanGraph?
  policy : @publication.CapturedEffectDependencyBody?
  result_receiver : ClientContentResultReceiver?
}

///|
priv struct ClientContentResultReceiver {
  graph : @strategy.CheckedDAG
  task : Int32
  slot : Int32
}

///|
priv enum ClientCompilerContentPlan {
  NoCompilerContent
  CompilerContent(ClientCompilerContentOutput)
  BorrowedCompilerContent(ClientSerializationPlanGraph)
}

///|
fn select_client_serialization_effect_output(
  owner : PreparedClientProgram,
  source_free_policy : @publication.CapturedEffectDependencyBody?,
) -> Result[ClientCompilerContentPlan, ClientSerializationEffectPlanIssue] {
  let occurrences = prepared_client_serialization_occurrences(owner)
  if occurrences.is_empty() {
    if source_free_policy is Some(_) {
      return Err(UnsupportedGraph)
    }
    return Ok(NoCompilerContent)
  }
  guard occurrences.length() == 1 &&
    @strategy.graph_program_has_effects(owner.graph) else {
    return Err(UnsupportedGraph)
  }
  let source_free = @strategy.graph_source_free_inputs_complete(owner.graph)
  if source_free {
    if source_free_policy is None {
      return Err(UnsupportedGraph)
    }
  } else if source_free_policy is Some(_) {
    return Err(UnsupportedGraph)
  }
  let (task, step) = occurrences[0]
  select_client_compiler_content_output(
    owner,
    task,
    step,
    None,
    source_free_policy,
  )
}

///|
// Resolve the actual checked Content output and its generation limits once.
// A Model's dedicated Content task ends at the chosen barrier. A Relation
// task may retain ordinary checked operations after the same barrier.
fn select_client_compiler_content_output(
  owner : PreparedClientProgram,
  task : Int32,
  step : Int32,
  model : ClientInferPlanGraph?,
  policy : @publication.CapturedEffectDependencyBody?,
) -> Result[ClientCompilerContentPlan, ClientSerializationEffectPlanIssue] {
  let (rows, bytes) = match
    read_client_content_bounds(owner, model is Some(_)) {
    Ok(bounds) => bounds
    Err(issue) => return Err(issue)
  }
  guard @strategy.graph_task_owner(owner.graph, task) is Some(preparation) &&
    @lower.node_at(@lower.bound_preparation(preparation), step) is Some(node) &&
    @lower.payload(node) is @lower.Serialize(serialization) &&
    client_task_output_step(
      owner.graph,
      task,
      @lower.node_count(@lower.bound_preparation(preparation)),
    )
    is Some(output) &&
    output >= step else {
    return Err(UnsupportedGraph)
  }
  let terminal = if model is Some(_) { step } else { output }
  let direct_model = model.filter(model => {
    client_serialization_model_output_direct(model.occurrence, task, step)
  })
  let result_receiver = if direct_model is None &&
    @pipeline.serialization_sort(serialization) is None &&
    @lower.node_input_target(node, 0) is Some(@pipeline.Input(_)) {
    @strategy_view.graph_task_operation_receiving_slot(
      owner.graph,
      task,
      preparation,
      step,
      0,
    ).map(slot => { graph: owner.graph, task, slot, })
  } else {
    None
  }
  Ok(
    CompilerContent({
      task,
      step,
      terminal,
      rows,
      bytes,
      model,
      direct_model,
      policy,
      result_receiver,
    }),
  )
}

///|
fn issue_selected_client_compiler_content_graph(
  owner : PreparedClientProgram,
  selected : ClientCompilerContentOutput,
  sequence_limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientSerializationPlanGraph, ClientSerializationPlanGraphIssue] {
  match selected.policy {
    Some(original) =>
      issue_client_serialization_plan_graph_with_source_free_policy(
        owner,
        selected.task,
        selected.step,
        original,
        selected.rows,
        selected.bytes,
        max_nodes,
        sequence_limits,
        max_wire_bytes,
        max_nodes,
        max_depth,
        include_results=false,
        model_input=selected.direct_model.map(model => model.output),
      )
    None if @strategy.graph_source_free_inputs_complete(owner.graph) =>
      Err(UnsupportedGraph)
    None =>
      issue_acquired_client_serialization_plan_graph(
        owner,
        selected.task,
        selected.step,
        selected.rows,
        selected.bytes,
        max_nodes,
        sequence_limits,
        max_wire_bytes,
        max_nodes,
        max_depth,
        false,
        effect_component=@strategy.graph_program_has_effects(owner.graph),
        model_input=selected.model,
      )
  }
}

///|
// The Model's existing prefix path needs only the checked Content Graph.
fn issue_client_serialization_effect_plan(
  owner : PreparedClientProgram,
  sequence_limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  source_free_policy~ : @publication.CapturedEffectDependencyBody?,
) -> Result[ClientSerializationPlanGraph?, ClientSerializationEffectPlanIssue] {
  match select_client_serialization_effect_output(owner, source_free_policy) {
    Err(issue) => Err(issue)
    Ok(NoCompilerContent) => Ok(None)
    Ok(BorrowedCompilerContent(original)) => Ok(Some(original))
    Ok(CompilerContent(selected)) =>
      issue_selected_client_compiler_content_graph(
        owner, selected, sequence_limits, max_wire_bytes, max_nodes, max_depth,
      )
      .map(value => Some(value))
      .map_err(issue => Generation(issue))
  }
}

///|
/// Compose ordinary consumers only after selecting the authentic Content
/// barrier. Mixed Model callers retain that same barrier in their own checked
/// component instead of reconstructing a prefix or dropping generation.
fn issue_client_serialization_effect_component(
  owner : PreparedClientProgram,
  selected : ClientCompilerContentOutput,
  sequence_limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  ClientSerializationTaskComponent,
  ClientSerializationEffectPlanIssue,
] {
  let serialization = match
    issue_selected_client_compiler_content_graph(
      owner, selected, sequence_limits, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Generation(issue))
  }
  let task = selected.task
  let step = selected.step
  let terminal = selected.terminal
  let barrier = serialization.barrier
  let preparation = @lower.bound_preparation(
    @lower.serialization_owner(barrier),
  )
  let base = parse_plan_identity_value(
    serialization.graph.wire,
    max_wire_bytes,
    max_nodes,
    max_depth,
  )
  guard base is Some(base) &&
    @canonical.object_field(base, "nodes") is Some(@canonical.Array(base_nodes)) &&
    @canonical.object_field(base, "data_edges")
    is Some(@canonical.Array(base_edges)) &&
    @canonical.object_field(base, "root_refs") is Some(@canonical.Array(roots)) &&
    @canonical.array_values(roots).is_empty() else {
    return Err(Encoding)
  }
  let nodes = @canonical.array_values(base_nodes).copy()
  let edges = @canonical.array_values(base_edges).copy()
  let producers = [serialization.output]
  if serialization.input.output_port != serialization.output.output_port {
    producers.push(serialization.input)
  }
  let external_ports = []
  let mut output = serialization.output
  for next in (step + 1)..<(terminal + 1) {
    if nodes.length() >= max_nodes {
      return Err(UnsupportedGraph)
    }
    let fragment = match
      issue_client_serialized_compute_fragment(
        serialization, terminal, next, sequence_limits, max_wire_bytes, max_nodes,
        max_depth,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Consumer(issue))
    }
    guard parse_plan_identity_value(
        fragment.wire,
        max_wire_bytes,
        max_nodes,
        max_depth,
      )
      is Some(node) &&
      @canonical.object_field(node, "input_contracts") is Some(contracts) &&
      @lower.node_at(preparation, next) is Some(consumer) else {
      return Err(Encoding)
    }
    nodes.push(node)
    for port in 0..<@lower.node_input_count(consumer) {
      if edges.length() + external_ports.length() >= max_nodes {
        return Err(UnsupportedGraph)
      }
      let port_name = "input_" + port.to_string()
      guard @canonical.object_field(contracts, port_name)
        is Some(@canonical.String(contract_cid)) else {
        return Err(InvalidEdge)
      }
      match @lower.node_input_target(consumer, port) {
        Some(@pipeline.Step(source)) => {
          guard @lower.node_at(preparation, source) is Some(source_node) else {
            return Err(InvalidEdge)
          }
          let mut producer : ClientTaskFragmentNode? = None
          for candidate in producers {
            if candidate.output_port == @lower.node_id(source_node) {
              if producer is Some(_) {
                return Err(InvalidEdge)
              }
              producer = Some(candidate)
            }
          }
          if producer is None && source < step {
            // A later consumer can also borrow a pure branch from before the
            // Content barrier. Bind that original checked output to the same
            // captured inputs; it is not another acquisition or a Values copy.
            if nodes.length() >= max_nodes {
              return Err(UnsupportedGraph)
            }
            let prefix = match
              issue_client_compute_prefix_fragment_for_owner(
                @lower.serialization_owner(barrier),
                source,
                source,
                client_content_prefix_reference_node_id(task, source),
                sequence_limits,
                max_wire_bytes,
                max_nodes,
                max_depth,
              ) {
              Ok(value) => value
              Err(issue) => return Err(Consumer(issue))
            }
            guard parse_plan_identity_value(
                prefix.wire,
                max_wire_bytes,
                max_nodes,
                max_depth,
              )
              is Some(node) &&
              @canonical.object_field(node, "input_contracts")
              is Some(contracts) else {
              return Err(Encoding)
            }
            for input in 0..<@pipeline.input_count(@lower.pipeline(preparation)) {
              if edges.length() + external_ports.length() >= max_nodes {
                return Err(UnsupportedGraph)
              }
              guard @pipeline.input_at(@lower.pipeline(preparation), input)
                is Some((name, _)) &&
                @canonical.object_field(contracts, name)
                is Some(@canonical.String(cid)) else {
                return Err(InvalidEdge)
              }
              external_ports.push((name, prefix.node_id, name, cid))
            }
            nodes.push(node)
            producers.push(prefix)
            producer = Some(prefix)
          }
          guard producer is Some(producer) &&
            producer.output_contract_cid == contract_cid else {
            return Err(InvalidEdge)
          }
          let edge = client_serialization_plan_edge(
            producer,
            fragment.node_id,
            port_name,
            max_wire_bytes,
            max_nodes,
            max_depth,
          )
          guard edge is Some(edge) else { return Err(Encoding) }
          edges.push(edge)
        }
        Some(@pipeline.Input(index)) => {
          guard @pipeline.input_at(@lower.pipeline(preparation), index)
            is Some((name, carrier)) &&
            client_task_carrier_contract(
              carrier, max_wire_bytes, max_nodes, max_depth,
            )
            is Some(("relation", cid)) &&
            cid == contract_cid else {
            return Err(InvalidEdge)
          }
          external_ports.push((name, fragment.node_id, port_name, contract_cid))
        }
        _ => return Err(InvalidEdge)
      }
    }
    producers.push(fragment)
    output = fragment
  }
  try {
    let writer = @encode.writer(max_wire_bytes, max_nodes, max_depth)
    @encode.begin_object(writer)
    @encode.key(writer, "data_edges")
    client_plan_emit_array(writer, edges, @canonical.emit_value)
    @encode.key(writer, "nodes")
    client_plan_emit_array(writer, nodes, @canonical.emit_value)
    @encode.key(writer, "root_refs")
    @encode.begin_array(writer)
    @encode.end_array(writer)
    @encode.end_object(writer)
    Ok({
      serialization,
      input: serialization.input,
      output,
      graph: {
        wire: @encode.finish(writer),
        transformations: [],
        result_plans: [],
        standard_progress_keys: None,
      },
      external_ports,
      result_receiver: selected.result_receiver,
    })
  } catch {
    _ => Err(Encoding)
  }
}

///|
fn client_serialization_plan_edge(
  source : ClientTaskFragmentNode,
  node_id : String,
  port : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> @canonical.CanonicalValue? {
  try {
    let writer = @encode.writer(max_wire_bytes, max_nodes, max_depth)
    emit_client_compilation_data_edge(
      writer,
      source.output_carrier,
      source.output_contract_cid,
      source.node_id,
      source.output_port,
      node_id,
      port,
      (value, writer) => @encode.string_value(writer, value),
    )
    parse_plan_identity_value(
      @encode.finish(writer),
      max_wire_bytes,
      max_nodes,
      max_depth,
    )
  } catch {
    _ => None
  }
}
