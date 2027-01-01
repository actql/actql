///|
/// The graph owns both the original operand and its slot in the receiving
/// Task. They can differ when consecutive operations share one Task.
fn client_task_edge_input(
  graph : @strategy.CheckedDAG,
  edge : @strategy.DataEdge,
) -> (String, @carrier.Carrier)? {
  guard @strategy.graph_task_owner(graph, edge.consumer) is Some(owner) else {
    return None
  }
  client_task_fragment_input(
    @lower.bound_preparation(owner),
    edge.input,
    @strategy.data_edge_input_origin(edge),
  )
}

///|
/// Checked AoA nodes, their producer edges, and checked Result/Effect roots. Supplied
/// source inputs still require physical capture and admission before a Run.
pub struct ClientTaskPlanGraph {
  wire : String
  transformations : Array[ClientResultTransformation]
  priv result_plans : Array[ClientResultPlanIdentity]
  priv standard_progress_keys : Array[String]?
}

///|
pub(all) enum ClientTaskPlanGraphIssue {
  InvalidLimits
  UnsupportedGraph
  Fragment(ClientTaskFragmentIssue)
  Serialization(ClientSerializationPlanGraphIssue)
  Root(ClientResultPlanPartsIssue)
  InvalidEdge
  ContractMismatch
  Encoding
}

///|
pub(all) enum ClientTaskPlanGraphAdmissionIssue {
  Issue(ClientTaskPlanGraphIssue)
  MismatchedGraph
}

///|
pub fn client_task_plan_graph_wire(value : ClientTaskPlanGraph) -> String {
  value.wire
}

///|
pub fn issue_prepared_client_task_plan_graph(
  value : PreparedClientProgram,
  sequence_limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientTaskPlanGraph, ClientTaskPlanGraphIssue] {
  issue_client_task_plan_graph(
    value, sequence_limits, max_wire_bytes, max_nodes, max_depth,
  )
}

///|
/// Splice the original Model component into its checked task position. The
/// common graph still validates every producer edge and issues Named Results.
pub fn issue_prepared_client_composed_task_plan_graph(
  value : PreparedClientProgram,
  infer : ClientInferPlanGraph,
  sequence_limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientTaskPlanGraph, ClientTaskPlanGraphIssue] {
  issue_client_task_plan_graph(
    value,
    sequence_limits,
    max_wire_bytes,
    max_nodes,
    max_depth,
    infer=Some(infer),
    serialization=infer.serialization.map(
      client_borrowed_serialization_task_component,
    ),
  )
}

///|
/// The complete checked Model inventory is required in graph order. Dropping,
/// duplicating or substituting one component cannot compile a partial Run.
pub fn issue_prepared_client_multi_infer_task_plan_graph(
  value : PreparedClientProgram,
  components : Array[ClientInferPlanGraph],
  sequence_limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  source_free_policy~ : @publication.CapturedEffectDependencyBody?,
) -> Result[ClientTaskPlanGraph, ClientTaskPlanGraphIssue] {
  prepare_client_task_model_bindings(value, components).bind(bindings => {
    issue_client_multi_infer_task_plan_graph(
      value,
      components,
      sequence_limits,
      max_wire_bytes,
      max_nodes,
      max_depth,
      bindings,
      source_free_policy~,
    ).map(issued => issued.0)
  })
}

///|
fn issue_client_multi_infer_task_plan_graph(
  value : PreparedClientProgram,
  components : Array[ClientInferPlanGraph],
  sequence_limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  bindings : ClientTaskModelBindings,
  source_free_policy~ : @publication.CapturedEffectDependencyBody?,
) -> Result[
  (ClientTaskPlanGraph, ClientSerializationPlanGraph?),
  ClientTaskPlanGraphIssue,
] {
  guard prepared_client_composed_infer_occurrences(value) is Some(occurrences) &&
    !occurrences.is_empty() &&
    occurrences.length() == components.length() else {
    return Err(UnsupportedGraph)
  }
  for index in 0..<occurrences.length() {
    if !client_infer_occurrence_matches_plan(
        occurrences[index],
        components[index],
      ) {
      return Err(UnsupportedGraph)
    }
  }
  let serialization = match
    select_client_terminal_model_content_output(
      value, components, source_free_policy,
    ) {
    Err(issue) => return Err(issue)
    Ok(NoCompilerContent) => None
    Ok(BorrowedCompilerContent(original)) =>
      Some(client_borrowed_serialization_task_component(original))
    Ok(CompilerContent(selected)) =>
      match
        issue_client_terminal_model_content_component(
          value, selected, sequence_limits, max_wire_bytes, max_nodes, max_depth,
        ) {
        Ok(content) => Some(content)
        Err(issue) => return Err(issue)
      }
  }
  issue_bound_client_task_plan_graph(
    value,
    sequence_limits,
    max_wire_bytes,
    max_nodes,
    max_depth,
    components,
    bindings,
    serialization,
    PureTaskPlan,
  ).map(graph => {
    (graph, serialization.map(component => component.serialization))
  })
}

///|
/// Select the original Model producer and its Content coordinates once.
/// Both compilation phases consume the exact same output selection.
fn select_client_terminal_model_content_output(
  value : PreparedClientProgram,
  components : Array[ClientInferPlanGraph],
  source_free_policy : @publication.CapturedEffectDependencyBody?,
) -> Result[ClientCompilerContentPlan, ClientTaskPlanGraphIssue] {
  let mut input_content = None
  for model in components {
    if model.serialization is Some(content) {
      guard (match input_content {
          None => true
          Some(original) => physical_equal(original, content)
        }) &&
        physical_equal(model.owner, value) &&
        client_infer_content_original_matches(model.occurrence, content) &&
        (match source_free_policy {
          Some(policy) => physical_equal(policy, content.policy)
          None => true
        }) else {
        return Err(Serialization(UnsupportedGraph))
      }
      input_content = Some(content)
    }
  }
  if input_content is Some(original) {
    return Ok(BorrowedCompilerContent(original))
  }
  let selected = match checked_client_content_producer(value.graph) {
    ModelContentInput => return Err(Serialization(UnsupportedGraph))
    ModelContentOutput(original) => original
    UnsupportedContent => return Err(Serialization(UnsupportedGraph))
    _ => return Ok(NoCompilerContent)
  }
  guard components.get(selected.slot) is Some(model) &&
    physical_equal(value, model.owner) &&
    client_infer_occurrence_coordinates(model.occurrence) == selected.model &&
    model.serialization is None else {
    return Err(Serialization(UnsupportedGraph))
  }
  let policy = if @strategy.graph_source_free_inputs_complete(value.graph) {
    source_free_policy
  } else {
    None
  }
  let (task, step) = selected.content
  select_client_compiler_content_output(value, task, step, Some(model), policy).map_err(issue => {
      match issue {
        MissingCeiling(_) | InvalidCeiling(_) => Serialization(InvalidLimits)
        _ => Serialization(UnsupportedGraph)
      }
    },
  )
}

///|
fn issue_client_terminal_model_content_component(
  value : PreparedClientProgram,
  selected : ClientCompilerContentOutput,
  sequence_limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientSerializationTaskComponent, ClientTaskPlanGraphIssue] {
  issue_selected_client_compiler_content_graph(
    value, selected, sequence_limits, max_wire_bytes, max_nodes, max_depth,
  )
  .map(content => {
    serialization: { ..content, model_producer: selected.model, },
    input: if selected.direct_model is Some(_) {
      content.output
    } else {
      content.input
    },
    output: content.output,
    graph: content.graph,
    external_ports: [],
  })
  .map_err(issue => Serialization(issue))
}

///|
fn client_borrowed_serialization_task_component(
  original : ClientSerializationPlanGraph,
) -> ClientSerializationTaskComponent {
  {
    serialization: original,
    input: original.input,
    output: original.output,
    graph: original.graph,
    external_ports: [],
  }
}

///|
// These are the original fragment issuer's limits, not execution authority.
// Only an equal sequence profile and no looser encoding bounds can supply the
// existing progress profile without regenerating the same immutable nodes.
fn client_task_graph_standard_progress_limits(
  sequence : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Bool {
  let standard = client_standard_values_sequence_limits()
  sequence.max_steps == standard.max_steps &&
  sequence.max_rows == standard.max_rows &&
  sequence.max_cells == standard.max_cells &&
  sequence.max_bindings == standard.max_bindings &&
  sequence.max_name_bytes == standard.max_name_bytes &&
  sequence.expressions == standard.expressions &&
  max_wire_bytes <= 1000000 &&
  max_nodes <= 100000 &&
  max_depth <= 100
}

///|
fn client_task_plan_inputs_plannable(
  value : PreparedClientProgram,
  components : Array[ClientInferPlanGraph],
) -> Bool {
  let graph = value.graph
  if @strategy.graph_ordered_inputs_complete(graph) ||
    @strategy_view.graph_direct_plan_inputs_complete(graph) {
    return true
  }
  if components.is_empty() {
    return @strategy_view.graph_keyed_source_plan_input(graph) is Some(_)
  }
  components.any(component => {
    physical_equal(component.owner, value) &&
    @strategy.graph_keyed_model_plan_inputs_complete(
      graph,
      component.task,
      component.source_ordinal,
    )
  })
}

///|
/// The early Pure Plan quote can decide only when no Model component is
/// needed. With Model tasks the compiler still checks its actual components.
pub fn prepared_client_pure_plan_inputs_unsupported(
  value : PreparedClientProgram,
) -> Bool {
  value.infer_inputs.is_empty() && !client_task_plan_inputs_plannable(value, [])
}

///|
/// The original Lookup task, expanded once in checked Model order.
priv struct ClientTaskLookupExpansion {
  joined : ClientTaskFragmentNode
  input_node : @canonical.CanonicalValue
  nodes : Array[@canonical.CanonicalValue]
  edges : Array[ClientKeyedPlanEdge]
}

///|
priv enum ClientTaskComponentEdge {
  ModelEdge(@canonical.CanonicalValue)
  LookupEdge(ClientKeyedPlanEdge)
}

///|
/// The checked Model originals and their shared Lookup expansion for one compiler.
pub struct ClientTaskModelBindings {
  priv models : Map[Int32, ClientInferPlanGraph]
  priv lookups : Map[Int32, ClientTaskLookupExpansion]
  priv left_destinations : Map[(Int32, Int32), Array[String]]
}

///|
pub impl Eq for ClientTaskModelBindings with fn equal(self, other) {
  self.models.length() == other.models.length() &&
  self.models
  .iter()
  .all(entry => {
    other.models
    .get(entry.0)
    .map(original => physical_equal(original, entry.1))
    .unwrap_or(false)
  })
}

///|
pub impl @debug.Debug for ClientTaskModelBindings with fn to_repr(self) {
  @debug.Repr::string(
    "checked Model task bindings: " + self.models.length().to_string(),
  )
}

///|
fn prepare_client_task_model_bindings(
  value : PreparedClientProgram,
  components : Array[ClientInferPlanGraph],
) -> Result[ClientTaskModelBindings, ClientTaskPlanGraphIssue] {
  let count = @strategy.graph_task_count(value.graph)
  let models : Map[Int32, ClientInferPlanGraph] = Map([])
  let keyed_models : Map[Int32, Array[ClientModelLookupGraph]] = Map([])
  for component in components {
    if !physical_equal(value, component.owner) ||
      component.task < 0 ||
      component.task >= count ||
      models.contains(component.task) {
      return Err(UnsupportedGraph)
    }
    models[component.task] = component
    if component.keyed is Some(lookup) {
      let original = lookup.component.original.fragments
      let task = original.task
      guard task >= 0 && task < count else { return Err(UnsupportedGraph) }
      match keyed_models.get(task) {
        None => keyed_models[task] = [lookup]
        Some(previous) => {
          guard previous.all(item => {
            item.component.joined.logical_cid ==
            lookup.component.joined.logical_cid
          }) else {
            return Err(UnsupportedGraph)
          }
          match
            previous
            .iter()
            .find_first(item => {
              item.component.original.fragments.right.input ==
              original.right.input
            }) {
            None => previous.push(lookup)
            Some(item) => {
              guard physical_equal(
                  item.component.original.fragments.acquisition.check,
                  original.acquisition.check,
                ) &&
                item.component.barrier.logical_cid ==
                lookup.component.barrier.logical_cid &&
                @publication.publication_contract_identity(
                  item.component.profile,
                ) ==
                @publication.publication_contract_identity(
                  lookup.component.profile,
                ) else {
                return Err(UnsupportedGraph)
              }
            }
          }
        }
      }
    }
  }
  let lookups : Map[Int32, ClientTaskLookupExpansion] = Map([])
  let left_destinations : Map[(Int32, Int32), Array[String]] = Map([])
  for task, components in keyed_models {
    guard components.get(0) is Some(first) else { return Err(UnsupportedGraph) }
    let nodes = [first.joined_node]
    let edges = []
    for lookup in components {
      let component = lookup.component
      nodes.push(lookup.left_node)
      nodes.push(lookup.barrier_node)
      edges.append(lookup.edges)
      let receiving = (task, component.original.fragments.left_input)
      match left_destinations.get(receiving) {
        Some(destinations) => destinations.push(component.left.node_id)
        None => left_destinations[receiving] = [component.left.node_id]
      }
    }
    lookups[task] = {
      joined: first.component.joined,
      input_node: first.joined_node,
      nodes,
      edges,
    }
  }
  Ok({ models, lookups, left_destinations, })
}

///|
fn client_task_binding_matches(
  bindings : ClientTaskModelBindings,
  component : ClientInferPlanGraph,
) -> Bool {
  bindings.models
  .get(component.task)
  .map(original => physical_equal(original, component))
  .unwrap_or(false)
}

///|
fn client_task_lookup_left_consumers(
  bindings : ClientTaskModelBindings,
  edge : @strategy.DataEdge,
) -> Iter[String] {
  match bindings.left_destinations.get((edge.consumer, edge.input)) {
    None => Iter::empty()
    Some(destinations) => destinations.iter()
  }
}

///|
fn issue_client_task_plan_graph(
  value : PreparedClientProgram,
  sequence_limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  infer~ : ClientInferPlanGraph? = None,
  infers~ : Array[ClientInferPlanGraph] = [],
  serialization~ : ClientSerializationTaskComponent? = None,
) -> Result[ClientTaskPlanGraph, ClientTaskPlanGraphIssue] {
  if max_wire_bytes <= 0 || max_nodes <= 0 || max_depth <= 0 {
    return Err(InvalidLimits)
  }
  if infer is Some(_) && !infers.is_empty() {
    return Err(UnsupportedGraph)
  }
  let components = match infer {
    Some(component) => [component]
    None => infers
  }
  prepare_client_task_model_bindings(value, components).bind(bindings => {
    issue_bound_client_task_plan_graph(
      value,
      sequence_limits,
      max_wire_bytes,
      max_nodes,
      max_depth,
      components,
      bindings,
      serialization,
      PureTaskPlan,
    )
  })
}

///|
priv enum ClientTaskPlanOwner {
  PureTaskPlan
  EffectTaskPlan(@strategy.CheckedEffectComputationDAG)
}

///|
fn issue_bound_client_task_plan_graph(
  value : PreparedClientProgram,
  sequence_limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  components : Array[ClientInferPlanGraph],
  bindings : ClientTaskModelBindings,
  serialization : ClientSerializationTaskComponent?,
  owner : ClientTaskPlanOwner,
) -> Result[ClientTaskPlanGraph, ClientTaskPlanGraphIssue] {
  let graph = value.graph
  let count = @strategy.graph_task_count(graph)
  let effect_members = graph.effect_members()
  let owner_matches = match owner {
    PureTaskPlan =>
      effect_members.is_empty() && !@strategy.graph_program_has_effects(graph)
    EffectTaskPlan(effect) =>
      !effect_members.is_empty() &&
      physical_equal(graph, @strategy.checked_effect_computation_graph(effect))
  }
  if count == 0 ||
    count > max_nodes ||
    (@strategy.graph_result_count(graph) == 0 && effect_members.is_empty()) ||
    !owner_matches ||
    !client_task_plan_inputs_plannable(value, components) ||
    bindings.models.length() != components.length() ||
    !components.all(component => {
      physical_equal(component.owner, value) &&
      client_task_binding_matches(bindings, component)
    }) {
    return Err(UnsupportedGraph)
  }
  let fragments : Array[ClientTaskFragmentNode] = []
  let input_fragments : Array[ClientTaskFragmentNode] = []
  let input_nodes : Array[@canonical.CanonicalValue] = []
  let model_edges : Array[ClientTaskComponentEdge] = []
  let transformations : Array[ClientResultTransformation] = []
  let result_plans : Array[ClientResultPlanIdentity] = []
  let nodes : Array[@canonical.CanonicalValue] = []
  if serialization is Some(component) {
    let original = component.serialization
    guard physical_equal(original.owner, value) &&
      original.task >= 0 &&
      original.task < count &&
      (match original.model_producer {
        Some(model) =>
          components.any(candidate => physical_equal(model, candidate))
        None =>
          (!effect_members.is_empty() && components.is_empty()) ||
          components.any(model => {
            model.serialization is Some(content) &&
            physical_equal(original, content)
          })
      }) else {
      return Err(UnsupportedGraph)
    }
  }
  for task in 0..<count {
    let selected = bindings.models.get(task)
    let content = match serialization {
      Some(component) if component.serialization.task == task => Some(component)
      _ => None
    }
    let lookup = bindings.lookups.get(task)
    guard lookup is None || (selected is None && content is None) else {
      return Err(UnsupportedGraph)
    }
    let fragment = match selected {
      Some(infer) if task == infer.task => infer.output
      _ if content is Some(component) => component.output
      _ if lookup is Some(original) => original.joined
      _ =>
        match
          issue_prepared_client_task_fragment(
            value, task, sequence_limits, max_wire_bytes, max_nodes, max_depth,
          ) {
          Ok(fragment) => fragment
          Err(issue) => return Err(Fragment(issue))
        }
    }
    let input = match selected {
      Some(infer) if task == infer.task => infer.input
      _ if content is Some(component) => component.input
      _ => fragment
    }
    let node = match lookup {
      Some(original) => original.input_node
      None => {
        guard parse_plan_identity_value(
            input.wire,
            max_wire_bytes,
            max_nodes,
            max_depth,
          )
          is Some(node) else {
          return Err(Encoding)
        }
        node
      }
    }
    fragments.push(fragment)
    input_fragments.push(input)
    input_nodes.push(node)
    match selected {
      Some(infer) if task == infer.task => {
        guard parse_plan_identity_value(
            infer.graph.wire,
            max_wire_bytes,
            max_nodes,
            max_depth,
          )
          is Some(component) &&
          @canonical.object_field(component, "nodes")
          is Some(@canonical.Array(component_nodes)) &&
          @canonical.object_field(component, "data_edges")
          is Some(@canonical.Array(component_edges)) &&
          @canonical.object_field(component, "root_refs")
          is Some(@canonical.Array(component_roots)) &&
          @canonical.array_values(component_roots).is_empty() &&
          infer.graph.transformations.is_empty() else {
          return Err(UnsupportedGraph)
        }
        for component_node in @canonical.array_values(component_nodes) {
          nodes.push(component_node)
        }
        for edge in @canonical.array_values(component_edges) {
          model_edges.push(ModelEdge(edge))
        }
      }
      _ if content is Some(component) => {
        guard parse_plan_identity_value(
            component.graph.wire,
            max_wire_bytes,
            max_nodes,
            max_depth,
          )
          is Some(component_graph) &&
          @canonical.object_field(component_graph, "nodes")
          is Some(@canonical.Array(component_nodes)) &&
          @canonical.object_field(component_graph, "data_edges")
          is Some(@canonical.Array(component_edges)) &&
          @canonical.object_field(component_graph, "root_refs")
          is Some(@canonical.Array(component_roots)) &&
          @canonical.array_values(component_roots).is_empty() &&
          component.graph.transformations.is_empty() else {
          return Err(UnsupportedGraph)
        }
        for component_node in @canonical.array_values(component_nodes) {
          nodes.push(component_node)
        }
        for edge in @canonical.array_values(component_edges) {
          model_edges.push(ModelEdge(edge))
        }
      }
      _ if lookup is Some(original) => {
        nodes.append(original.nodes)
        for edge in original.edges {
          model_edges.push(LookupEdge(edge))
        }
      }
      _ => nodes.push(node)
    }
  }
  let roots : Array[@canonical.CanonicalValue] = []
  let result_edges : Array[@canonical.CanonicalValue] = []
  for result in 0..<@strategy.graph_result_count(graph) {
    guard @strategy.graph_result_task(graph, result) is Some(task) &&
      fragments.get(task) is Some(fragment) else {
      return Err(UnsupportedGraph)
    }
    // A declared intermediate Content Result belongs to its authentic barrier,
    // not to the later task terminal. Reuse that checked producer; do not run
    // generation again or reconstruct its five fields from the final consumer.
    let content_result = match serialization {
      Some(component) if component.serialization.task == task =>
        match @strategy.graph_result_occurrence(graph, result) {
          Some(occurrence) if @results.port_target(
              @execution.managed_result_occurrence_port(occurrence),
            ) ==
            @pipeline.Step(component.serialization.step) =>
            Some(component.serialization)
          _ => None
        }
      _ => None
    }
    let infer_result = match bindings.models.get(task) {
      Some(component) => {
        guard client_infer_occurrence_matches_plan(
            component.occurrence,
            component,
          ) &&
          client_infer_result_producer(
            component.occurrence,
            result,
            component.result_producers,
          )
          is Some(producer) else {
          return Err(Root(Root(RequiresResultTransformation)))
        }
        Some((component.occurrence, producer))
      }
      None => None
    }
    let (producer_node, producer_port, producer_contract) = match infer_result {
      Some((_, (_, node, port, contract))) => (node, port, contract)
      None => {
        let producer = match content_result {
          Some(content) => content.output
          None => fragment
        }
        (producer.node_id, producer.output_port, producer.output_contract_cid)
      }
    }
    let parts = match
      issue_client_result_plan_parts(
        value,
        result,
        producer_node,
        producer_port,
        producer_contract,
        max_wire_bytes,
        max_nodes,
        max_depth,
        serialization_output=content_result.map(content => content.barrier),
        infer_output=infer_result.map(value => (value.0, value.1.0)),
      ) {
      Ok(parts) => parts
      Err(issue) => return Err(Root(issue))
    }
    if parts.transformation is Some((node, edge)) {
      nodes.push(node)
      result_edges.push(edge)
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
    let result_receiver = serialization.bind(component => {
      component.serialization.result_receiver
    })
    let emitted : Result[Unit, ClientTaskPlanGraphIssue] = emit_client_compilation_graph(
      writer,
      writer => {
        for index in 0..<@strategy.graph_data_count(graph) {
          let input = match
            select_client_task_plan_input(graph, index, result_receiver) {
            Ok(input) => input
            Err(issue) => return Err(issue)
          }
          let edge = input.edge
          let producer = @strategy.data_edge_producer(edge)
          let consumer = @strategy.data_edge_consumer(edge)
          if producer < 0 || producer >= consumer || consumer >= count {
            return Err(InvalidEdge)
          }
          guard fragments.get(producer) is Some(source) &&
            input_fragments.get(consumer) is Some(destination) &&
            client_task_carrier_kind(source.output_carrier) is Some(source_kind) &&
            @carrier.kind(input.carrier) == source_kind &&
            input_nodes.get(consumer) is Some(consumer_node) &&
            @canonical.object_field(consumer_node, "input_contracts")
            is Some(input_contracts) &&
            @canonical.object_field(input_contracts, input.destination_port)
            is Some(@canonical.String(input_contract_cid)) else {
            return Err(InvalidEdge)
          }
          let projection = match
            issue_client_task_result_input_projection(
              input, source, max_wire_bytes, max_nodes, max_depth,
            ) {
            Ok(value) => value
            Err(issue) => return Err(issue)
          }
          let (source_node, source_port, source_contract) = match projection {
            None =>
              (source.node_id, source.output_port, source.output_contract_cid)
            Some(projection) => {
              nodes.push(projection.node)
              result_edges.push(projection.edge)
              (
                projection.node_id,
                projection.output_port,
                projection.output_contract_cid,
              )
            }
          }
          if input_contract_cid != source_contract {
            return Err(ContractMismatch)
          }
          let mut redirected = false
          for left in client_task_lookup_left_consumers(bindings, edge) {
            emit_client_compilation_data_edge(
              writer,
              source.output_carrier,
              source_contract,
              source_node,
              source_port,
              left,
              input.destination_port,
              (value, writer) => @encode.string_value(writer, value),
            )
            redirected = true
          }
          if !redirected {
            emit_client_compilation_data_edge(
              writer,
              source.output_carrier,
              source_contract,
              source_node,
              source_port,
              destination.node_id,
              input.destination_port,
              (value, writer) => @encode.string_value(writer, value),
            )
          }
          if serialization is Some(component) &&
            component.serialization.task == consumer {
            for (name, node_id, port, cid) in component.external_ports {
              if name != input.declaration {
                continue
              }
              if cid != source_contract {
                return Err(ContractMismatch)
              }
              let extra = match projection {
                None =>
                  client_serialization_plan_edge(
                    source, node_id, port, max_wire_bytes, max_nodes, max_depth,
                  )
                Some(projected) =>
                  client_task_result_input_projection_edge(
                    projected, node_id, port, max_wire_bytes, max_nodes, max_depth,
                  )
              }
              guard extra is Some(extra) else { return Err(Encoding) }
              @canonical.emit_value(extra, writer)
            }
          }
        }
        for edge in model_edges {
          match edge {
            ModelEdge(body) => @canonical.emit_value(body, writer)
            LookupEdge(original) =>
              emit_client_keyed_plan_edge(writer, original)
          }
        }
        for edge in result_edges {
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
        for effect in effect_members {
          guard effect.producer_task() is Some(task) &&
            fragments.get(task) is Some(fragment) else {
            return Err(InvalidEdge)
          }
          emit_client_compilation_effect_root(
            writer,
            @syntax.effect_header_id(effect.header),
            fragment.node_id,
            fragment.output_port,
          )
        }
        Ok(())
      },
    )
    match emitted {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    let standard_progress_keys = if components.is_empty() &&
      serialization is None &&
      client_task_graph_standard_progress_limits(
        sequence_limits, max_wire_bytes, max_nodes, max_depth,
      ) {
      Some(fragments.map(fragment => fragment.node_id))
    } else {
      None
    }
    Ok({
      wire: @encode.finish(writer),
      transformations,
      result_plans,
      standard_progress_keys,
    })
  } catch {
    _ => Err(Encoding)
  }
}

///|
pub fn admit_prepared_client_task_plan_graph(
  value : PreparedClientProgram,
  saved_wire : String,
  sequence_limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientTaskPlanGraph, ClientTaskPlanGraphAdmissionIssue] {
  let issued = match
    issue_prepared_client_task_plan_graph(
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

///|
// The actual Effect graph issuer and its construction measurement share bytes.
fn emit_client_compilation_effect_root(
  writer : @encode.Writer,
  name : String,
  node_id : String,
  port : String,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  @encode.key(writer, "name")
  @encode.string_value(writer, name)
  @encode.key(writer, "ref")
  @encode.begin_object(writer)
  @encode.key(writer, "node_id")
  @encode.string_value(writer, node_id)
  @encode.key(writer, "port")
  @encode.string_value(writer, port)
  @encode.end_object(writer)
  @encode.key(writer, "role")
  @encode.string_value(writer, "effect_result")
  @encode.end_object(writer)
}
