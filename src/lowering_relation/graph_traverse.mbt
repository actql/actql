///|
priv struct PreparedGraphTraverseHop {
  checked : @graph.TraversalHop
  edge_predicate : Expression?
  node_predicate : Expression?
}

///|
struct PreparedGraphTraverse {
  node : PreparedNode
  checked : @graph.CheckedTraverse
  hops : Array[PreparedGraphTraverseHop]
  output_guard : Int64?
  start_predicate : Expression?
  target_predicate : Expression?
}

///|
pub fn graph_traverse_shortest(
  value : PreparedGraphTraverse,
) -> @graph.CheckedShortest? {
  @graph.traverse_shortest(value.checked)
}

///|
fn graph_traverse_operation(checked : @graph.CheckedTraverse) -> String {
  if @graph.traverse_shortest(checked) is Some(_) {
    "SGA.shortest_path"
  } else if @graph.traverse_is_reach(checked) {
    "SGA.reachable"
  } else {
    "SGA.traverse"
  }
}

///|
pub fn graph_traverse_target_predicate(
  value : PreparedGraphTraverse,
) -> Expression? {
  value.target_predicate
}

///|
pub fn graph_traverse_target_selector(
  value : PreparedGraphTraverse,
) -> @graph.CheckedSelector? {
  graph_traverse_shortest(value).map(@graph.shortest_targets)
}

///|
pub fn graph_traverse_is_reach(value : PreparedGraphTraverse) -> Bool {
  @graph.traverse_is_reach(value.checked)
}

///|
pub fn graph_traverse_graph_path_mode(
  value : PreparedGraphTraverse,
) -> @graph.GraphPathMode {
  @graph.traverse_graph_path_mode(value.checked)
}

///|
/// The checked Relation schema produced by this traversal occurrence.
pub fn graph_traverse_output_schema(
  value : PreparedGraphTraverse,
) -> @schema.Schema {
  value.node.output_schema.unwrap()
}

///|
pub fn graph_traverse_has_endpoint_properties(
  value : PreparedGraphTraverse,
) -> Bool {
  @graph.traverse_endpoint_property_count(value.checked) > 0
}

///|
pub fn graph_traverse_endpoint_at(
  value : PreparedGraphTraverse,
  field : @schema.FieldName,
) -> (Int32, Bool)? {
  guard @graph.traverse_endpoint_property_index(value.checked, field)
    is Some(index) &&
    @graph.traverse_endpoint_property_at(value.checked, index)
    is Some((start, _, _)) else {
    return None
  }
  Some((index, start))
}

///|
pub fn graph_traverse_endpoint_position(
  value : PreparedGraphTraverse,
  index : Int32,
  definition : Int32,
) -> Int32? {
  @graph.traverse_endpoint_property_position(value.checked, index, definition)
}

///|
/// Whether the authored traversal uses an exact per-hop pattern.
pub fn graph_traverse_patterned(value : PreparedGraphTraverse) -> Bool {
  @graph.traverse_patterned(value.checked)
}

///|
/// The checked homogeneous hop bounds. Patterned traversal returns None.
pub fn graph_traverse_bounds(value : PreparedGraphTraverse) -> (Int64, Int64)? {
  if graph_traverse_patterned(value) {
    return None
  }
  let (minimum, maximum) = @graph.traverse_bounds(value.checked)
  guard @scalar.read_safe_integer(minimum) is Some(minimum) &&
    @scalar.read_safe_integer(maximum) is Some(maximum) else {
    return None
  }
  Some((minimum, maximum))
}

///|
/// Whether this occurrence emits complete paths rather than reached nodes.
pub fn graph_traverse_emits_paths(value : PreparedGraphTraverse) -> Bool {
  @graph.traverse_emission(value.checked) != @graph.TraversedNodes
}

///|
/// The resolved optional output row guard.
pub fn graph_traverse_output_guard(value : PreparedGraphTraverse) -> Int64? {
  value.output_guard
}

///|
/// Number of checked literal identities in the start selector.
pub fn graph_traverse_start_id_count(value : PreparedGraphTraverse) -> Int32 {
  @graph.selector_id_count(@graph.traverse_start(value.checked))
}

///|
pub fn graph_traverse_start_predicate(
  value : PreparedGraphTraverse,
) -> Expression? {
  value.start_predicate
}

///|
pub fn graph_traverse_start_fields(
  value : PreparedGraphTraverse,
) -> @carrier.Knowledge? {
  @graph.selector_fields(@graph.traverse_start(value.checked))
}

///|
pub fn graph_traverse_start_property_position(
  value : PreparedGraphTraverse,
  definition : Int32,
  field : Int32,
) -> Int32? {
  @graph.selector_property_position(
    @graph.traverse_start(value.checked),
    definition,
    field,
  )
}

///|
/// One checked literal start identity in authored order.
pub fn graph_traverse_start_id_at(
  value : PreparedGraphTraverse,
  index : Int32,
) -> @value.CheckedValue? {
  @graph.selector_id_at(@graph.traverse_start(value.checked), index)
}

///|
/// The selected field for a Relation-backed start selector.
pub fn graph_traverse_start_relation_field(
  value : PreparedGraphTraverse,
) -> @schema.FieldName? {
  match @graph.selector_form(@graph.traverse_start(value.checked)) {
    @graph.RelationIds(field~, ..) => Some(field)
    _ => None
  }
}

///|
/// Number of exact hop specifications available to the kernel.
pub fn graph_traverse_hop_count(value : PreparedGraphTraverse) -> Int32 {
  value.hops.length()
}

///|
/// Direction of one checked hop specification.
pub fn graph_traverse_hop_direction(
  value : PreparedGraphTraverse,
  index : Int32,
) -> @graph.Direction? {
  value.hops.get(index).map(hop => @graph.hop_direction(hop.checked))
}

///|
/// Number of edge labels on one hop, preserving absence versus an empty list.
pub fn graph_traverse_hop_type_count(
  value : PreparedGraphTraverse,
  index : Int32,
) -> Int32? {
  value.hops.get(index).bind(hop => @graph.hop_type_count(hop.checked))
}

///|
/// One checked edge label in authored order.
pub fn graph_traverse_hop_type_at(
  value : PreparedGraphTraverse,
  hop_index : Int32,
  type_index : Int32,
) -> String? {
  value.hops
  .get(hop_index)
  .bind(hop => @graph.hop_type_at(hop.checked, type_index))
}

///|
pub fn graph_traverse_hop_edge_predicate(
  value : PreparedGraphTraverse,
  index : Int32,
) -> Expression? {
  value.hops.get(index).bind(hop => hop.edge_predicate)
}

///|
pub fn graph_traverse_hop_node_predicate(
  value : PreparedGraphTraverse,
  index : Int32,
) -> Expression? {
  value.hops.get(index).bind(hop => hop.node_predicate)
}

///|
pub fn graph_traverse_hop_edge_fields(
  value : PreparedGraphTraverse,
  index : Int32,
) -> @carrier.Knowledge? {
  value.hops.get(index).map(hop => @graph.hop_edge_fields(hop.checked))
}

///|
pub fn graph_traverse_hop_node_fields(
  value : PreparedGraphTraverse,
  index : Int32,
) -> @carrier.Knowledge? {
  value.hops.get(index).map(hop => @graph.hop_node_fields(hop.checked))
}

///|
pub fn graph_traverse_hop_edge_property_position(
  value : PreparedGraphTraverse,
  index : Int32,
  definition : Int32,
  field : Int32,
) -> Int32? {
  value.hops
  .get(index)
  .bind(hop => @graph.hop_edge_property_position(hop.checked, definition, field))
}

///|
pub fn graph_traverse_hop_node_property_position(
  value : PreparedGraphTraverse,
  index : Int32,
  definition : Int32,
  field : Int32,
) -> Int32? {
  value.hops
  .get(index)
  .bind(hop => @graph.hop_node_property_position(hop.checked, definition, field))
}

///|
pub(all) enum GraphTraverseIssue {
  InvalidGraphTraverseLimits
  InvalidGraphTraverseWiring
  GraphTraversePreparationLimit
  MissingGraphTraverseParameter(String)
  InvalidGraphTraverseParameter(String)
  GraphTraverseExpression(ExpressionIssue)
}

///|
fn prepare_graph_traverse_node(
  owner : BoundPrepared,
  step_index : Int32,
  max_entries~ : Int32,
  max_name_bytes~ : Int32,
  expressions~ : ExpressionLimits,
) -> Result[
  (PreparedGraphTraverse, Int32, Int32, ExpressionLimits),
  GraphTraverseIssue,
] {
  if max_entries < 0 || max_name_bytes < 0 {
    return Err(InvalidGraphTraverseLimits)
  }
  guard owner.prepared.nodes.get(step_index) is Some(node) &&
    node.payload is GraphTraverseRows(checked) else {
    return Err(InvalidGraphTraverseWiring)
  }
  let start = @graph.traverse_start(checked)
  let mut expected_inputs = if @graph.selector_form(start)
    is @graph.RelationIds(..) {
    2
  } else {
    1
  }
  let target = @graph.traverse_shortest(checked).map(@graph.shortest_targets)
  if target is Some(selector) &&
    @graph.selector_form(selector) is @graph.RelationIds(..) {
    expected_inputs += 1
  }
  if node.inputs.length() != expected_inputs {
    return Err(InvalidGraphTraverseWiring)
  }
  let mut entries = @graph.selector_id_count(start)
  let mut name_bytes = 0
  if @graph.selector_form(start) is @graph.RelationIds(field~, ..) {
    entries += 1
    name_bytes += @utf8.encode(@schema.reference_name(field)).length()
  }
  if target is Some(selector) {
    entries += @graph.selector_id_count(selector)
    if @graph.selector_form(selector) is @graph.RelationIds(field~, ..) {
      entries += 1
      name_bytes += @utf8.encode(@schema.reference_name(field)).length()
    }
  }
  if entries > max_entries || name_bytes > max_name_bytes {
    return Err(GraphTraversePreparationLimit)
  }
  let hop_count = @graph.traverse_hop_count(checked)
  if hop_count > max_entries - entries {
    return Err(GraphTraversePreparationLimit)
  }
  entries += hop_count
  for index in 0..<hop_count {
    guard @graph.traverse_hop_at(checked, index) is Some(hop) else {
      return Err(InvalidGraphTraverseWiring)
    }
    let type_count = @graph.hop_type_count(hop).unwrap_or(0)
    if type_count > max_entries - entries {
      return Err(GraphTraversePreparationLimit)
    }
    entries += type_count
    for type_index in 0..<type_count {
      guard @graph.hop_type_at(hop, type_index) is Some(name) else {
        return Err(InvalidGraphTraverseWiring)
      }
      let bytes = @utf8.encode(name).length()
      if bytes > max_name_bytes - name_bytes {
        return Err(GraphTraversePreparationLimit)
      }
      name_bytes += bytes
    }
  }
  let hops : Array[PreparedGraphTraverseHop] = []
  let mut remaining = expressions
  let start_predicate = if @graph.selector_predicate(start) is Some(_) {
    let (expression, usage) = match
      lower_expression_measured(owner, step_index, hop_count * 2, remaining) {
      Ok(value) => value
      Err(issue) => return Err(GraphTraverseExpression(issue))
    }
    remaining = {
      ..remaining,
      max_nodes: remaining.max_nodes - usage.nodes,
      max_work: remaining.max_work - usage.work,
      max_literal_nodes: remaining.max_literal_nodes - usage.literal_nodes,
      max_literal_text_bytes: remaining.max_literal_text_bytes -
      usage.literal_bytes,
    }
    Some(expression)
  } else {
    None
  }
  let target_predicate = if target.bind(@graph.selector_predicate) is Some(_) {
    let (expression, usage) = match
      lower_expression_measured(owner, step_index, hop_count * 2 + 1, remaining) {
      Ok(value) => value
      Err(issue) => return Err(GraphTraverseExpression(issue))
    }
    remaining = {
      ..remaining,
      max_nodes: remaining.max_nodes - usage.nodes,
      max_work: remaining.max_work - usage.work,
      max_literal_nodes: remaining.max_literal_nodes - usage.literal_nodes,
      max_literal_text_bytes: remaining.max_literal_text_bytes -
      usage.literal_bytes,
    }
    Some(expression)
  } else {
    None
  }
  for index in 0..<hop_count {
    let hop = @graph.traverse_hop_at(checked, index).unwrap()
    let edge_predicate = if @graph.hop_edge_predicate(hop) is Some(_) {
      let (expression, usage) = match
        lower_expression_measured(owner, step_index, index * 2, remaining) {
        Ok(value) => value
        Err(issue) => return Err(GraphTraverseExpression(issue))
      }
      remaining = {
        ..remaining,
        max_nodes: remaining.max_nodes - usage.nodes,
        max_work: remaining.max_work - usage.work,
        max_literal_nodes: remaining.max_literal_nodes - usage.literal_nodes,
        max_literal_text_bytes: remaining.max_literal_text_bytes -
        usage.literal_bytes,
      }
      Some(expression)
    } else {
      None
    }
    let node_predicate = if @graph.hop_node_predicate(hop) is Some(_) {
      let (expression, usage) = match
        lower_expression_measured(owner, step_index, index * 2 + 1, remaining) {
        Ok(value) => value
        Err(issue) => return Err(GraphTraverseExpression(issue))
      }
      remaining = {
        ..remaining,
        max_nodes: remaining.max_nodes - usage.nodes,
        max_work: remaining.max_work - usage.work,
        max_literal_nodes: remaining.max_literal_nodes - usage.literal_nodes,
        max_literal_text_bytes: remaining.max_literal_text_bytes -
        usage.literal_bytes,
      }
      Some(expression)
    } else {
      None
    }
    hops.push({ checked: hop, edge_predicate, node_predicate, })
  }
  let output_guard = match @graph.traverse_output_guard(checked) {
    None => None
    Some(@graph.Literal(value)) => Some(value)
    Some(@graph.Parameter(name)) => {
      let bytes = @utf8.encode(name).length()
      if entries >= max_entries || bytes > max_name_bytes - name_bytes {
        return Err(GraphTraversePreparationLimit)
      }
      entries += 1
      name_bytes += bytes
      guard parameter_value(owner, name) is Some(value) else {
        return Err(MissingGraphTraverseParameter(name))
      }
      guard value.value is @value.Number(number) &&
        @scalar.read_safe_integer(number) is Some(integer) &&
        integer >= 1L else {
        return Err(InvalidGraphTraverseParameter(name))
      }
      Some(integer)
    }
  }
  Ok(
    (
      { node, checked, hops, output_guard, start_predicate, target_predicate, },
      entries,
      name_bytes,
      remaining,
    ),
  )
}

///|
fn emit_graph_types(
  hop : @graph.TraversalHop,
  out : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  if @graph.hop_type_count(hop) is Some(count) {
    @encode.key(out, "edge_types")
    @encode.begin_array(out)
    for index in 0..<count {
      @encode.string_value(out, @graph.hop_type_at(hop, index).unwrap())
    }
    @encode.end_array(out)
  }
}

///|
fn emit_graph_traverse_node(
  prepared : PreparedGraphTraverse,
  out : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(out)
  @encode.key(out, "id")
  @encode.string_value(out, prepared.node.id)
  @encode.key(out, "in")
  @encode.begin_array(out)
  for input in prepared.node.inputs {
    @encode.string_value(out, input)
  }
  @encode.end_array(out)
  @encode.key(out, "op")
  @encode.string_value(out, operation(prepared.node))
  @encode.key(out, "params")
  @encode.begin_object(out)
  if graph_traverse_shortest(prepared) is Some(shortest) {
    @encode.key(out, "source")
    let starts = @graph.shortest_starts(shortest)
    emit_graph_selector(starts, out, predicate=prepared.start_predicate)
    @encode.key(out, "target")
    emit_graph_selector(
      @graph.shortest_targets(shortest),
      out,
      predicate=prepared.target_predicate,
      input_port=if @graph.selector_form(starts) is @graph.RelationIds(..) {
        2
      } else {
        1
      },
    )
    @encode.key(out, "selection")
    @encode.string_value(
      out,
      match @graph.shortest_selection(shortest) {
        @graph.EachPair => "each_pair"
        @graph.NearestPerSource => "nearest_per_source"
        @graph.NearestPair => "nearest_pair"
      },
    )
    @encode.key(out, "direction")
    emit_graph_direction(@graph.shortest_direction(shortest), out)
    @encode.key(out, "max_hops")
    @encode.number_value(out, @graph.shortest_maximum_hops(shortest))
    emit_graph_types(prepared.hops[0].checked, out)
    if @graph.shortest_weight(shortest) is Some(weight) {
      @encode.key(out, "weight")
      @encode.string_value(out, weight)
    }
    if prepared.output_guard is Some(value) {
      @encode.key(out, "max_output_rows")
      @encode.number_value(out, value.to_double())
    }
    @encode.end_object(out)
    @encode.end_object(out)
    return
  }
  @encode.key(out, "start")
  emit_graph_selector(
    @graph.traverse_start(prepared.checked),
    out,
    predicate=prepared.start_predicate,
  )
  if graph_traverse_is_reach(prepared) {
    @encode.key(out, "direction")
    emit_graph_direction(@graph.hop_direction(prepared.hops[0].checked), out)
    @encode.key(out, "max_depth")
    @encode.number_value(out, @graph.traverse_bounds(prepared.checked).1)
    @encode.end_object(out)
    @encode.end_object(out)
    return
  }
  @encode.key(out, "path_mode")
  @encode.string_value(
    out,
    match graph_traverse_graph_path_mode(prepared) {
      @graph.Walk => "walk"
      @graph.Trail => "trail"
      @graph.Acyclic => "acyclic"
    },
  )
  if @graph.traverse_patterned(prepared.checked) {
    @encode.key(out, "hops")
    @encode.begin_array(out)
    for hop in prepared.hops {
      @encode.begin_object(out)
      @encode.key(out, "direction")
      emit_graph_direction(@graph.hop_direction(hop.checked), out)
      emit_graph_types(hop.checked, out)
      if hop.edge_predicate is Some(predicate) {
        @encode.key(out, "edge_where")
        emit_expression(predicate, out)
      }
      if hop.node_predicate is Some(predicate) {
        @encode.key(out, "node_where")
        emit_expression(predicate, out)
      }
      @encode.end_object(out)
    }
    @encode.end_array(out)
  } else {
    let hop = prepared.hops[0].checked
    @encode.key(out, "direction")
    emit_graph_direction(@graph.hop_direction(hop), out)
    emit_graph_types(hop, out)
    if prepared.hops[0].edge_predicate is Some(predicate) {
      @encode.key(out, "edge_where")
      emit_expression(predicate, out)
    }
    if prepared.hops[0].node_predicate is Some(predicate) {
      @encode.key(out, "node_where")
      emit_expression(predicate, out)
    }
    let (minimum, maximum) = @graph.traverse_bounds(prepared.checked)
    @encode.key(out, "min_hops")
    @encode.number_value(out, minimum)
    @encode.key(out, "max_hops")
    @encode.number_value(out, maximum)
  }
  @encode.key(out, "emit")
  @encode.string_value(
    out,
    if graph_traverse_emits_paths(prepared) {
      "paths"
    } else {
      "nodes"
    },
  )
  let endpoint_count = @graph.traverse_endpoint_property_count(prepared.checked)
  if endpoint_count > 0 {
    @encode.key(out, "endpoint_properties")
    @encode.begin_object(out)
    for (start, role) in [(true, "start"), (false, "end")] {
      let mut opened = false
      for index in 0..<endpoint_count {
        let (at_start, property, name) = @graph.traverse_endpoint_property_at(
          prepared.checked,
          index,
        ).unwrap()
        if at_start == start {
          if !opened {
            @encode.key(out, role)
            @encode.begin_array(out)
            opened = true
          }
          @encode.begin_object(out)
          @encode.key(out, "property")
          @encode.string_value(out, property)
          @encode.key(out, "as")
          @encode.string_value(out, name)
          @encode.end_object(out)
        }
      }
      if opened {
        @encode.end_array(out)
      }
    }
    @encode.end_object(out)
  }
  if prepared.output_guard is Some(value) {
    @encode.key(out, "max_output_rows")
    @encode.number_value(out, value.to_double())
  }
  @encode.end_object(out)
  @encode.end_object(out)
}
