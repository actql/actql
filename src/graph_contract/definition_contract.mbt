///|
pub fn law_cid() -> String {
  "sha256:6a6da6032f71b2b5e629ece1155c98e9dc92fd16e7b204a5f4925e2d74453e34"
}

///|
fn properties(
  rows : @carrier.Knowledge,
  out : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(out)
  for index in 0..<@carrier.field_count(rows) {
    let field = @carrier.field_at(rows, index).unwrap()
    @encode.key(out, @row.reference_name(field.name))
    @value.emit_checked(field.contract.unwrap(), out)
  }
  @encode.end_object(out)
}

///|
fn emit_definition(
  definition : @carrier.GraphNodeDefinition,
  endpoints : (String, String)?,
  out : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(out)
  @encode.key(out, graph_columns_field)
  @encode.begin_array(out)
  for index in 0..<@carrier.graph_element_definition_key_count(definition) {
    match @carrier.graph_element_definition_key_column_at(definition, index) {
      Some(name) => @encode.string_value(out, name)
      None => @encode.null_value(out)
    }
  }
  @encode.end_array(out)
  @encode.key(out, graph_keys_field)
  @encode.begin_array(out)
  for contract in @carrier.graph_element_definition_keys(definition) {
    @value.emit_checked(contract, out)
  }
  @encode.end_array(out)
  @encode.key(out, graph_labels_field)
  @encode.begin_object(out)
  for
    (label, selected) in @carrier.graph_element_definition_label_properties(
      definition,
    ) {
    @encode.key(out, label)
    @encode.begin_array(out)
    for index in 0..<@carrier.field_count(selected) {
      @encode.string_value(
        out,
        @row.reference_name(@carrier.field_at(selected, index).unwrap().name),
      )
    }
    @encode.end_array(out)
  }
  @encode.end_object(out)
  @encode.key(out, graph_name_field)
  @encode.string_value(out, @carrier.graph_element_definition_name(definition))
  @encode.key(out, graph_properties_field)
  properties(@carrier.graph_element_definition_properties(definition), out)
  if endpoints is Some((source, _)) {
    @encode.key(out, graph_source_field)
    @encode.string_value(out, source)
  }
  if endpoints is Some((_, target)) {
    @encode.key(out, graph_target_field)
    @encode.string_value(out, target)
  }
  @encode.end_object(out)
}

///|
fn emit_graph(
  graph : @carrier.Graph,
  out : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  let profile = @carrier.graph_definition(graph)
  let nodes = @carrier.graph_node_definitions(profile)
  let edges = @carrier.graph_edge_definitions(profile)
  nodes.sort_by((a, b) => {
    @unicode.compare_utf16(
      @carrier.graph_element_definition_name(a),
      @carrier.graph_element_definition_name(b),
    )
  })
  edges.sort_by((a, b) => {
    @unicode.compare_utf16(
      @carrier.graph_element_definition_name(@carrier.graph_edge_element(a)),
      @carrier.graph_element_definition_name(@carrier.graph_edge_element(b)),
    )
  })
  @encode.begin_object(out)
  @encode.key(out, "domain")
  @encode.string_value(out, @carrier.graph_domain(profile))
  @encode.key(out, graph_edges_field)
  @encode.begin_array(out)
  for edge in edges {
    emit_definition(
      @carrier.graph_edge_element(edge),
      Some(@carrier.graph_edge_endpoints(edge)),
      out,
    )
  }
  @encode.end_array(out)
  @encode.key(out, "identity_law_cid")
  @encode.string_value(out, law_cid())
  @encode.key(out, graph_nodes_field)
  @encode.begin_array(out)
  for node in nodes {
    emit_definition(node, None, out)
  }
  @encode.end_array(out)
  @encode.key(out, "value_law_cid")
  @encode.string_value(out, law_cid())
  @encode.key(out, "version")
  @encode.string_value(out, "actql-graph-contract/0.1")
  @encode.end_object(out)
}

///|
/// Schema admission does not issue definition provenance or execute rows.
pub fn admit(
  input : @carrier.Carrier,
  limits : Limits,
) -> Result[CheckedContract, Issue] {
  let graph = match graph_contract_original(input, limits) {
    Ok(graph) => graph
    Err(issue) => return Err(issue)
  }
  try {
    let out = @encode.hashing_writer(
      limits.max_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    emit_graph(graph, out)
    let (hex, bytes, nodes) = @encode.finish_hash_usage(out)
    Ok({ graph, cid: "sha256:" + hex, bytes, nodes, })
  } catch {
    _ => Err(BudgetExceeded)
  }
}

///|
fn graph_contract_original(
  input : @carrier.Carrier,
  limits : Limits,
) -> Result[@carrier.Graph, Issue] {
  if limits.max_bytes < 0 || limits.max_nodes < 0 || limits.max_depth < 0 {
    return Err(InvalidLimits)
  }
  guard input is @carrier.GraphValue(graph) else { return Err(IncompleteGraph) }
  let profile = @carrier.graph_definition(graph)
  let count = @carrier.graph_node_count(profile)
  if count > limits.max_nodes ||
    @carrier.graph_edge_count(profile) > limits.max_nodes - count {
    return Err(BudgetExceeded)
  }
  Ok(graph)
}

///|
/// Measure the existing keyed Graph contract from its same original typed
/// definition, with the real codec and bounds, without issuing wire or CID.
/// This is construction DATA, not a checked contract or physical grant.
pub fn measure(
  input : @carrier.Carrier,
  limits : Limits,
) -> Result[(Int32, Int32, Int32), Issue] {
  let graph = match graph_contract_original(input, limits) {
    Ok(graph) => graph
    Err(issue) => return Err(issue)
  }
  try {
    let out = @encode.measuring_writer(
      limits.max_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    emit_graph(graph, out)
    Ok(@encode.finish_measurement_usage(out))
  } catch {
    _ => Err(BudgetExceeded)
  }
}

///|
pub fn graph(value : CheckedContract) -> @carrier.Graph {
  value.graph
}

///|
/// Reuse the admitted profile codec when composing an enclosing contract.
pub fn emit_checked_graph(
  value : CheckedContract,
  out : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  emit_graph(value.graph, out)
}

///|
pub fn stringify(
  value : CheckedContract,
  limits : Limits,
) -> String raise @encode.EncodeFailure {
  let out = @encode.writer(limits.max_bytes, limits.max_nodes, limits.max_depth)
  emit_graph(value.graph, out)
  @encode.finish(out)
}

///|
fn read_property_text(
  cursor : @decode.Cursor,
  budget : ReadBudget,
) -> String raise ReadStop {
  charge_nodes(budget, 1)
  text_value(cursor, budget)
}

///|
fn read_definition(
  cursor : @decode.Cursor,
  edge : Bool,
  budget : ReadBudget,
  limits : Limits,
  validation_work : Ref[Int32],
) -> (@carrier.GraphNodeDefinition, (String, String)?) raise ReadStop {
  charge_nodes(budget, 1)
  let names = [
    graph_name_field, graph_columns_field, graph_keys_field, graph_properties_field,
    graph_labels_field,
  ]
  if edge {
    names.push(graph_source_field)
    names.push(graph_target_field)
  }
  if @decode.object_length(cursor) != Some(names.length()) {
    stop(InvalidBody)
  }
  let object = match @decode.closed_object(cursor, names) {
    Ok(value) => value
    Err(_) => stop(InvalidBody)
  }
  let name = read_property_text(required(object, graph_name_field), budget)
  let keys_at = required(object, graph_keys_field)
  charge_nodes(budget, 1)
  let count = match @decode.array_length(keys_at) {
    Some(value) => value
    None => stop(InvalidBody)
  }
  if count > budget.nodes {
    stop(BudgetExceeded)
  }
  let keys = []
  for index in 0..<count {
    let key = read_type(@decode.element_at(keys_at, index).unwrap(), budget)
    // Constructor inputs may be nullable, but an emitted element identity
    // contract is non-null. Reading it must not silently change the body.
    if @value.contract_nullable(key) {
      stop(InvalidStructure)
    }
    keys.push(key)
  }
  let columns_at = required(object, graph_columns_field)
  charge_nodes(budget, 1)
  if @decode.array_length(columns_at) != Some(keys.length()) {
    stop(InvalidStructure)
  }
  let columns = []
  let mut unnamed = 0
  for index in 0..<keys.length() {
    let at = @decode.element_at(columns_at, index).unwrap()
    if @decode.view(at) is @decode.NullValue {
      charge_nodes(budget, 1)
      unnamed += 1
    } else {
      columns.push(read_property_text(at, budget))
    }
  }
  if unnamed != 0 && unnamed != keys.length() {
    stop(InvalidStructure)
  }
  let props = read_properties(
    required(object, graph_properties_field),
    budget,
    limits,
  )
  let labels_at = required(object, graph_labels_field)
  charge_nodes(budget, 1)
  let count = match @decode.object_length(labels_at) {
    Some(value) => value
    None => stop(InvalidBody)
  }
  if count > budget.nodes {
    stop(BudgetExceeded)
  }
  let labels = []
  let exposed = []
  for index in 0..<count {
    let (label, fields_at) = @decode.field_at(labels_at, index).unwrap()
    charge_text(budget, label)
    labels.push(label)
    charge_nodes(budget, 1)
    let fields = match @decode.array_length(fields_at) {
      Some(value) => value
      None => stop(InvalidBody)
    }
    if fields > budget.nodes {
      stop(BudgetExceeded)
    }
    let selected = []
    for field in 0..<fields {
      let name = read_property_text(
        @decode.element_at(fields_at, field).unwrap(),
        budget,
      )
      let mut found = None
      // Exact display names are canonical schema references, not values.
      for property in 0..<@carrier.field_count(props) {
        if validation_work.val == 0 {
          stop(BudgetExceeded)
        }
        validation_work.val -= 1
        let candidate = @carrier.field_at(props, property).unwrap()
        if @row.reference_name(candidate.name) == name {
          found = Some(candidate)
          break
        }
      }
      guard found is Some(found) else { stop(InvalidStructure) }
      selected.push((found.name, found.contract))
    }
    let knowledge = match
      @carrier.rows(
        selected,
        field_set=Closed,
        max_fields=limits.max_nodes,
        max_name_bytes=limits.max_bytes,
      ) {
      Ok(value) => value
      Err(_) => stop(InvalidStructure)
    }
    exposed.push((label, knowledge))
  }
  let definition = match
    @carrier.graph_node_definition_usage(
      name,
      keys,
      props,
      labels,
      label_properties=exposed,
      key_columns=columns,
      max_fields=limits.max_nodes,
      max_name_bytes=limits.max_bytes,
      max_contract_work=validation_work.val,
    ) {
    Ok((value, used)) => {
      validation_work.val -= used
      value
    }
    Err(LimitExceeded) => stop(BudgetExceeded)
    Err(_) => stop(InvalidStructure)
  }
  let endpoints = if edge {
    Some(
      (
        read_property_text(required(object, graph_source_field), budget),
        read_property_text(required(object, graph_target_field), budget),
      ),
    )
  } else {
    None
  }
  (definition, endpoints)
}

///|
pub fn read_cursor(
  root : @decode.Cursor,
  limits : Limits,
) -> Result[CheckedContract, ReadIssue] {
  read_cursor_usage(root, limits, max_contract_work=limits.max_nodes).map(pair => {
    pair.0
  })
}

///|
/// Structural nodes and repeated type/label comparisons are separate bounds.
/// The enclosing admission owner charges the returned comparison work once.
pub fn read_cursor_usage(
  root : @decode.Cursor,
  limits : Limits,
  max_contract_work~ : Int32,
) -> Result[(CheckedContract, Int32), ReadIssue] {
  let (result, used) = observe_read_cursor_usage(
    root,
    limits,
    max_contract_work~,
  )
  result.map(value => (value, used))
}

///|
/// Observe the SAME reader's charged comparison-work cell on refusal as well.
/// This does not add validation work, re-read the input or issue a partial Graph.
pub fn observe_read_cursor_usage(
  root : @decode.Cursor,
  limits : Limits,
  max_contract_work~ : Int32,
) -> (Result[CheckedContract, ReadIssue], Int32) {
  let validation_work = Ref(max_contract_work)
  let result = read_cursor_metered(
    root, limits, max_contract_work, validation_work,
  )
  (result, max_contract_work - validation_work.val)
}

///|
fn read_cursor_metered(
  root : @decode.Cursor,
  limits : Limits,
  max_contract_work : Int32,
  validation_work : Ref[Int32],
) -> Result[CheckedContract, ReadIssue] {
  if limits.max_bytes < 0 ||
    limits.max_nodes < 0 ||
    limits.max_depth < 0 ||
    max_contract_work < 0 {
    return Err(InvalidLimits)
  }
  try {
    let budget = {
      nodes: limits.max_nodes,
      text: limits.max_bytes,
      depth: limits.max_depth,
    }
    charge_nodes(budget, 1)
    if @decode.object_length(root) != Some(6) {
      stop(InvalidBody)
    }
    let object = match
      @decode.closed_object(root, [
        "domain", graph_edges_field, "identity_law_cid", graph_nodes_field, "value_law_cid",
        "version",
      ]) {
      Ok(value) => value
      Err(_) => stop(InvalidBody)
    }
    if read_property_text(required(object, "version"), budget) !=
      "actql-graph-contract/0.1" {
      stop(InvalidBody)
    }
    for name in ["identity_law_cid", "value_law_cid"] {
      if read_property_text(required(object, name), budget) != law_cid() {
        stop(LawMismatch)
      }
    }
    let domain = read_property_text(required(object, "domain"), budget)
    let nodes = []
    let edges = []
    for (name, edge) in [(graph_nodes_field, false), (graph_edges_field, true)] {
      let at = required(object, name)
      charge_nodes(budget, 1)
      let count = match @decode.array_length(at) {
        Some(value) => value
        None => stop(InvalidBody)
      }
      if count > budget.nodes {
        stop(BudgetExceeded)
      }
      for index in 0..<count {
        let (definition, endpoints) = read_definition(
          @decode.element_at(at, index).unwrap(),
          edge,
          budget,
          limits,
          validation_work,
        )
        match endpoints {
          None => nodes.push(definition)
          Some((source, target)) =>
            match @carrier.graph_edge_definition(definition, source, target) {
              Ok(value) => edges.push(value)
              Err(_) => stop(InvalidStructure)
            }
        }
      }
    }
    let input = match
      @carrier.graph_usage(
        domain,
        nodes,
        edges,
        max_definitions=limits.max_nodes,
        max_contract_work=validation_work.val,
      ) {
      Ok((value, used)) => {
        validation_work.val -= used
        value
      }
      Err(LimitExceeded) => stop(BudgetExceeded)
      Err(_) => stop(InvalidStructure)
    }
    match admit(input, limits) {
      Ok(value) => Ok(value)
      Err(_) => stop(BudgetExceeded)
    }
  } catch {
    ReadStop(issue) => Err(issue)
  }
}
