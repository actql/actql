///|
#derive(Eq, Debug)
pub(all) enum Mode {
  DeclaredNodes
}

///|
#derive(Eq, Debug)
pub(all) struct Limits {
  max_input_rows : Int32
  max_nodes : Int32
  max_edges : Int32
  max_value_bytes : Int32
  max_total_value_bytes : Int32
  max_retained_value_bytes : Int32
  max_value_nodes : Int32
  max_value_depth : Int32
  max_contract_work : Int32
  max_work : Int32
  max_workspace_slots : Int32
}

///|
#derive(Eq, Debug)
pub(all) enum Issue {
  InvalidLimits
  WrongCarrier
  InvalidIdentity
  InvalidProperties
  InputRowLimit
  NodeLimit
  EdgeLimit
  ValueLimit
  RetainedValueLimit
  WorkLimit
  WorkspaceLimit
  DuplicateNodeKey
  DuplicateEdgeKey
  MissingEndpoint
  Closed
}

///|
priv struct Node {
  definition_index : Int32
  identity_order_key : String
  typed_key : Array[@value.CheckedValue]
  identity : @value.CheckedValue
  properties : Array[@value.CheckedValue]
}

///|
priv struct Edge {
  definition_index : Int32
  identity_order_key : String
  identity : @value.CheckedValue
  typed_key : Array[@value.CheckedValue]
  source : Int32
  target : Int32
  properties : Array[@value.CheckedValue]
}

///|
/// Private mutable construction state. No partial value escapes on failure.
struct Builder {
  graph : @carrier.Graph
  mode : Mode
  limits : Limits
  nodes : Array[Node]
  edges : Array[Edge]
  node_keys : Map[String, Int32]
  node_payloads : Map[String, String]
  edge_keys : Map[String, Int32]
  edge_payloads : Map[String, String]
  excluded_edge_keys : Array[(String, Int32)]
  mut input_rows : Int32
  mut value_bytes : Int32
  mut retained_value_bytes : Int32
  mut work : Int32
  mut workspace_slots : Int32
  mut open : Bool
  mut owns_private : Bool
}

///|
/// Immutable, typed graph material. Arrays are owned by the consumed builder
/// and are never exposed for mutation.
struct Storage {
  graph : @carrier.Graph
  mode : Mode
  limits : Limits
  nodes : Array[Node]
  edges : Array[Edge]
  node_keys : Map[String, Int32]
  edge_keys : Map[String, Int32]
  input_rows : Int32
  value_bytes : Int32
  retained_value_bytes : Int32
  work : Int32
  workspace_slots : Int32
  mut available : Bool
}

///|
fn valid_limits(limits : Limits) -> Bool {
  limits.max_input_rows >= 0 &&
  limits.max_nodes >= 0 &&
  limits.max_edges >= 0 &&
  limits.max_value_bytes >= 0 &&
  limits.max_total_value_bytes >= 0 &&
  limits.max_retained_value_bytes >= 0 &&
  limits.max_value_nodes >= 0 &&
  limits.max_value_depth >= 0 &&
  limits.max_contract_work >= 0 &&
  limits.max_work >= 0 &&
  limits.max_workspace_slots >= 0
}

///|
pub fn prepare(
  contract : @carrier.Carrier,
  mode : Mode,
  limits : Limits,
) -> Result[Builder, Issue] {
  if !valid_limits(limits) {
    return Err(InvalidLimits)
  }
  guard contract is @carrier.GraphValue(graph) else { return Err(WrongCarrier) }
  Ok({
    graph,
    mode,
    limits,
    nodes: [],
    edges: [],
    node_keys: Map([]),
    node_payloads: Map([]),
    edge_keys: Map([]),
    edge_payloads: Map([]),
    excluded_edge_keys: [],
    input_rows: 0,
    value_bytes: 0,
    retained_value_bytes: 0,
    work: 0,
    workspace_slots: 0,
    open: true,
    owns_private: true,
  })
}

///|
fn fail(builder : Builder, issue : Issue) -> Result[Unit, Issue] {
  builder.open = false
  Err(issue)
}

///|
fn contract_equal(
  builder : Builder,
  left : @contract.Contract,
  right : @contract.Contract,
) -> Bool {
  @contract.type_equal(left, right, builder.limits.max_contract_work) catch {
    _ => false
  }
}

///|
fn values_match(
  builder : Builder,
  knowledge : @carrier.Knowledge,
  values : Array[@value.CheckedValue],
) -> Bool {
  if values.length() != @carrier.field_count(knowledge) {
    return false
  }
  for index, value in values {
    guard @carrier.field_at(knowledge, index).unwrap().contract
      is Some(expected) else {
      return false
    }
    if !contract_equal(builder, expected, value.contract) {
      return false
    }
  }
  true
}

///|
fn encoded_values(
  builder : Builder,
  values : Array[@value.CheckedValue],
  pending_bytes : Int32,
  pending_work : Int32,
  identity_body~ : Bool = false,
) -> Result[(String, Int32, Int32), Issue] {
  let preparation = start_value_encoding(
    builder,
    values,
    pending_bytes,
    pending_work,
    identity_body~,
  )
  while true {
    match advance_value_encoding(preparation, 64) {
      ValueEncodingContinue(work~) => ignore(work)
      ValueEncodingComplete(text, bytes~, nodes~, work~) => {
        ignore(work)
        cleanup_value_encoding(preparation)
        return Ok((text, bytes, nodes))
      }
      ValueEncodingFailed(issue, work~) => {
        ignore(work)
        cleanup_value_encoding(preparation)
        return Err(issue)
      }
    }
  } nobreak {
    Err(Closed)
  }
}

///|

///|
fn reserve(
  builder : Builder,
  rows : Int32,
  nodes : Int32,
  edges : Int32,
  bytes : Int32,
  retained_bytes : Int32,
  work : Int32,
  slots : Int32,
) -> Issue? {
  if rows > builder.limits.max_input_rows - builder.input_rows {
    return Some(InputRowLimit)
  }
  if nodes > builder.limits.max_nodes - builder.nodes.length() {
    return Some(NodeLimit)
  }
  if edges > builder.limits.max_edges - builder.edges.length() {
    return Some(EdgeLimit)
  }
  if bytes > builder.limits.max_total_value_bytes - builder.value_bytes {
    return Some(ValueLimit)
  }
  if retained_bytes >
    builder.limits.max_retained_value_bytes - builder.retained_value_bytes {
    return Some(RetainedValueLimit)
  }
  if work > builder.limits.max_work - builder.work {
    return Some(WorkLimit)
  }
  if slots > builder.limits.max_workspace_slots - builder.workspace_slots {
    return Some(WorkspaceLimit)
  }
  None
}

///|
fn node_slots(properties : Int32) -> Int32 {
  // Node record, identity key, payload key, index entry, and retained values.
  4 + properties
}

///|
fn edge_slots(properties : Int32) -> Int32 {
  // Edge record, identity key, payload key, index entry, endpoints and values.
  6 + properties
}

///|
fn append_node_record(
  builder : Builder,
  identity : @value.CheckedValue,
  properties : Array[@value.CheckedValue],
  definition_index : Int32,
  typed_key : Array[@value.CheckedValue],
  initial_work : Int32,
) -> Result[Unit, Issue] {
  let (key, key_bytes, key_work) = match
    encoded_values(builder, [identity], 0, 1 + initial_work, identity_body=true) {
    Ok(value) => value
    Err(issue) => return fail(builder, issue)
  }
  let (payload, payload_bytes, payload_work) = match
    encoded_values(builder, properties, key_bytes, key_work + 1 + initial_work) {
    Ok(value) => value
    Err(issue) => return fail(builder, issue)
  }
  let bytes = key_bytes + payload_bytes
  if builder.node_keys.get(key) is Some(_) {
    return fail(builder, DuplicateNodeKey)
  }
  let slots = node_slots(properties.length()) + typed_key.length() + 1
  let work = key_work + payload_work + 1 + initial_work
  match reserve(builder, 1, 1, 0, bytes, bytes, work, slots) {
    Some(issue) => return fail(builder, issue)
    None => ()
  }
  let index = builder.nodes.length()
  builder.nodes.push({
    identity,
    properties: properties.copy(),
    definition_index,
    identity_order_key: key,
    typed_key: typed_key.copy(),
  })
  builder.node_keys[key] = index
  builder.node_payloads[key] = payload
  builder.input_rows += 1
  builder.value_bytes += bytes
  builder.retained_value_bytes += bytes
  builder.work += work
  builder.workspace_slots += slots
  Ok(())
}

///|

///|
pub fn finish(builder : Builder) -> Result[Storage, Issue] {
  if !builder.open || !builder.owns_private {
    return Err(Closed)
  }
  builder.open = false
  builder.owns_private = false
  for (key, bytes) in builder.excluded_edge_keys {
    builder.edge_keys.remove(key) |> ignore
    builder.retained_value_bytes -= bytes
    builder.workspace_slots -= 3
  }
  builder.excluded_edge_keys.clear()
  Ok({
    graph: builder.graph,
    mode: builder.mode,
    limits: builder.limits,
    nodes: builder.nodes,
    edges: builder.edges,
    node_keys: builder.node_keys,
    edge_keys: builder.edge_keys,
    input_rows: builder.input_rows,
    value_bytes: builder.value_bytes,
    retained_value_bytes: builder.retained_value_bytes,
    work: builder.work,
    workspace_slots: builder.workspace_slots,
    available: true,
  })
}

///|
/// A kernel borrows one pristine builder from its existing output owner. This
/// is an exact owned configuration, not content-CID or schema-only authority.
pub fn builder_accepts_output(
  builder : Builder,
  graph : @carrier.Graph,
  limits : Limits,
) -> Bool {
  builder.open &&
  builder.owns_private &&
  physical_equal(builder.graph, graph) &&
  builder.limits == limits &&
  builder.input_rows == 0 &&
  builder.work == 0 &&
  builder.nodes.is_empty() &&
  builder.edges.is_empty()
}

///|
/// Only finish can transfer these private arrays/indexes from this builder.
/// A second builder with equal contents is not the same output generation.
pub fn builder_owns_storage(builder : Builder, storage : Storage) -> Bool {
  !builder.open &&
  !builder.owns_private &&
  storage.available &&
  physical_equal(builder.graph, storage.graph) &&
  physical_equal(builder.nodes, storage.nodes) &&
  physical_equal(builder.edges, storage.edges) &&
  physical_equal(builder.node_keys, storage.node_keys) &&
  physical_equal(builder.edge_keys, storage.edge_keys)
}

///|
pub fn available(storage : Storage) -> Bool {
  storage.available
}

///|
pub fn cancel(builder : Builder) -> Bool {
  if !builder.owns_private {
    return false
  }
  builder.open = false
  builder.owns_private = false
  builder.nodes.clear()
  builder.edges.clear()
  builder.node_keys.clear()
  builder.node_payloads.clear()
  builder.edge_keys.clear()
  builder.edge_payloads.clear()
  builder.excluded_edge_keys.clear()
  builder.retained_value_bytes = 0
  builder.workspace_slots = 0
  true
}

///|
pub fn builder_node_count(builder : Builder) -> Int32 {
  builder.nodes.length()
}

///|
/// Query the existing private node index using a canonical typed identity token
/// obtained from admitted Graph input. This grants no append/read authority and
/// keeps endpoint-closure selection on the same Builder, without another table.
pub fn builder_contains_node_identity_order_key(
  builder : Builder,
  token : String,
) -> Bool? {
  if !builder.open {
    None
  } else {
    Some(builder.node_keys.contains(token))
  }
}

///|
pub fn builder_edge_count(builder : Builder) -> Int32 {
  builder.edges.length()
}

///|
pub fn builder_retained_value_bytes(builder : Builder) -> Int32 {
  builder.retained_value_bytes
}

///|
pub fn builder_workspace_slots(builder : Builder) -> Int32 {
  builder.workspace_slots
}

///|
pub fn builder_measured_input_value_bytes(builder : Builder) -> Int32 {
  builder.value_bytes
}

///|
pub fn builder_construction_work(builder : Builder) -> Int32 {
  builder.work
}

///|
pub fn mode(value : Storage) -> Mode {
  value.mode
}

///|
pub fn carrier(value : Storage) -> @carrier.Carrier {
  @carrier.graph_carrier(value.graph)
}

///|
pub fn node_count(value : Storage) -> Int32 {
  value.nodes.length()
}

///|
pub fn edge_count(value : Storage) -> Int32 {
  value.edges.length()
}

///|
pub fn input_row_count(value : Storage) -> Int32 {
  value.input_rows
}

///|
pub fn retained_value_bytes(value : Storage) -> Int32 {
  value.retained_value_bytes
}

///|
pub fn measured_input_value_bytes(value : Storage) -> Int32 {
  value.value_bytes
}

///|
pub fn construction_work(value : Storage) -> Int32 {
  value.work
}

///|
pub fn retained_workspace_slots(value : Storage) -> Int32 {
  value.workspace_slots
}

///|
/// Dispose private material whose completed generation was never handed off.
pub fn discard(value : Storage) -> Unit {
  value.available = false
  value.nodes.clear()
  value.edges.clear()
  value.node_keys.clear()
  value.edge_keys.clear()
}

///|
/// Resolve an admitted identity through the immutable construction index.
/// The index and its canonical keys were admitted while the graph was built;
/// lookup does not construct a second index or scan all nodes.
pub fn node_index(
  value : Storage,
  identity : @value.CheckedValue,
) -> Result[Int32?, Issue] {
  match property_lookup_scope(value, identity, edge=false) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let expected = @carrier.graph_identity(value.graph)
  let same = @contract.type_equal(
    expected,
    identity.contract,
    value.limits.max_contract_work,
  ) catch {
    _ => false
  }
  if !same {
    return Err(InvalidIdentity)
  }
  try {
    let out = @encode.writer(
      value.limits.max_value_bytes,
      value.limits.max_value_nodes,
      value.limits.max_value_depth,
    )
    @encode.begin_array(out)
    guard @value.json_payload(identity.value) is Some(payload) else {
      return Err(InvalidIdentity)
    }
    @value.emit_wire_value(payload, out)
    @encode.end_array(out)
    Ok(value.node_keys.get(@encode.finish(out)))
  } catch {
    _ => Err(ValueLimit)
  }
}

///|
pub fn node_identity(value : Storage, index : Int32) -> @value.CheckedValue? {
  value.nodes.get(index).map(node => node.identity)
}

///|
pub fn node_property(
  value : Storage,
  node : Int32,
  property : Int32,
) -> @value.CheckedValue? {
  value.nodes.get(node).bind(entry => entry.properties.get(property))
}

///|
pub fn edge_endpoints(value : Storage, index : Int32) -> (Int32, Int32)? {
  value.edges.get(index).map(edge => (edge.source, edge.target))
}

///|
pub fn edge_property(
  value : Storage,
  edge : Int32,
  property : Int32,
) -> @value.CheckedValue? {
  value.edges.get(edge).bind(entry => entry.properties.get(property))
}
