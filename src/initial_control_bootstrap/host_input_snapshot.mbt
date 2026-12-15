///|
/// Counts the finite own-data snapshot. The Node port still owns every input
/// reference, property descriptor, and copy.
struct HostInputSnapshot {
  property_limit : Double
  node_limit : Double
  depth_limit : Double
  text_limit : Double
  total_text_limit : Double
  array_limit : Double
  alias_limit : Double
  work_limit : Double
  mut properties : Double
  mut nodes : Double
  mut depth : Double
  mut string_code_units : Double
  mut array_items : Double
  mut opaque_aliases : Double
  mut work : Double
}

///|
fn valid_count(value : Double, minimum : Double) -> Bool {
  value >= minimum && value <= 9007199254740991.0
}

///|
#export_name("create_host_input_snapshot")
pub fn create_host_input_snapshot(
  read_limit : (String) -> Double,
  unavailable : () -> Unit,
) -> HostInputSnapshot {
  let required = (name, minimum) => {
    let value = read_limit(name)
    guard valid_count(value, minimum) else {
      unavailable()
      panic()
    }
    value
  }
  {
    property_limit: required("maxProperties", 0.0),
    node_limit: required("maxNodes", 1.0),
    depth_limit: required("maxDepth", 0.0),
    text_limit: required("maxStringCodeUnits", 0.0),
    total_text_limit: required("maxTotalStringCodeUnits", 0.0),
    array_limit: required("maxArrayItems", 0.0),
    alias_limit: required("maxOpaqueAliases", 0.0),
    work_limit: required("maxWork", 1.0),
    properties: 0.0,
    nodes: 0.0,
    depth: 0.0,
    string_code_units: 0.0,
    array_items: 0.0,
    opaque_aliases: 0.0,
    work: 0.0,
  }
}

///|
fn HostInputSnapshot::charge_work(
  self : HostInputSnapshot,
  amount : Double,
) -> Bool {
  guard amount <= self.work_limit - self.work else { return false }
  self.work += amount
  true
}

///|
#export_name("visit_host_input")
pub fn HostInputSnapshot::visit(
  self : HostInputSnapshot,
  depth : Double,
) -> Bool {
  guard self.charge_work(1.0) &&
    self.nodes < self.node_limit &&
    depth <= self.depth_limit else {
    return false
  }
  self.nodes += 1.0
  self.depth = if depth > self.depth { depth } else { self.depth }
  true
}

///|
#export_name("charge_host_input_text")
pub fn HostInputSnapshot::charge_text(
  self : HostInputSnapshot,
  length : Double,
) -> Bool {
  guard length <= self.text_limit &&
    length <= self.total_text_limit - self.string_code_units &&
    self.charge_work(length) else {
    return false
  }
  self.string_code_units += length
  true
}

///|
#export_name("charge_host_input_alias")
pub fn HostInputSnapshot::charge_alias(
  self : HostInputSnapshot,
  path_length : Double,
) -> Bool {
  guard self.opaque_aliases < self.alias_limit && self.charge_work(path_length) else {
    return false
  }
  self.opaque_aliases += 1.0
  true
}

///|
#export_name("charge_host_input_child")
pub fn HostInputSnapshot::charge_child(
  self : HostInputSnapshot,
  depth : Double,
  path_length : Double,
) -> Bool {
  depth < self.depth_limit && self.charge_work(path_length + 1.0)
}

///|
#export_name("charge_host_input_array")
pub fn HostInputSnapshot::charge_array(
  self : HostInputSnapshot,
  length : Double,
) -> Bool {
  guard valid_count(length, 0.0) &&
    length <= self.array_limit - self.array_items &&
    self.charge_work(length) else {
    return false
  }
  self.array_items += length
  true
}

///|
#export_name("charge_host_input_properties")
pub fn HostInputSnapshot::charge_properties(
  self : HostInputSnapshot,
  count : Double,
) -> Bool {
  guard count <= self.property_limit - self.properties &&
    self.charge_work(count) else {
    return false
  }
  self.properties += count
  true
}

///|
#export_name("read_host_input_usage")
pub fn HostInputSnapshot::read_usage(
  self : HostInputSnapshot,
  emit : (Double, Double, Double, Double, Double, Double, Double) -> Unit,
) -> Unit {
  emit(
    self.properties,
    self.nodes,
    self.depth,
    self.string_code_units,
    self.array_items,
    self.opaque_aliases,
    self.work,
  )
}

///|
#export_name("is_host_input_root")
pub fn is_host_input_root(
  is_object : Bool,
  is_array : () -> Bool,
  is_proxy : () -> Bool,
  has_plain_prototype : () -> Bool,
) -> Bool {
  is_object && !is_array() && !is_proxy() && has_plain_prototype()
}

///|
fn is_installation_owner(
  path_length : Double,
  path_matches : (Int32, String) -> Bool,
) -> Bool {
  guard path_length == 2.0 && path_matches(0, "installation") else {
    return false
  }
  path_matches(1, "authorization") ||
  path_matches(1, "connectorTable") ||
  path_matches(1, "modelInstallation") ||
  path_matches(1, "calendarArtifact") ||
  path_matches(1, "resultDataPolicy") ||
  path_matches(1, "inferEvidence") ||
  path_matches(1, "observation")
}

///|
#export_name("select_host_input_value")
pub fn select_host_input_value(
  kind : String,
  is_null : Bool,
  is_proxy : () -> Bool,
  path_length : Double,
  path_matches : (Int32, String) -> Bool,
  has_plain_prototype : () -> Bool,
  is_active : () -> Bool,
  has_copy : () -> Bool,
) -> String {
  match kind {
    "string" => "text"
    "bigint" | "symbol" => "alias"
    "object" | "function" if !is_null =>
      if is_proxy() {
        "refuse"
      } else if kind == "function" ||
        is_installation_owner(path_length, path_matches) ||
        !has_plain_prototype() {
        "alias"
      } else if is_active() {
        "refuse"
      } else if has_copy() {
        "existing_copy"
      } else {
        "copy"
      }
    _ => "primitive"
  }
}

///|
struct HostInputCursor {
  count : Double
  mut next : Double
}

///|
#export_name("create_host_input_cursor")
pub fn create_host_input_cursor(count : Double) -> HostInputCursor {
  { count, next: 0.0, }
}

///|
#export_name("next_host_input_key")
pub fn HostInputCursor::next_key(self : HostInputCursor) -> Double {
  if self.next == self.count {
    -1.0
  } else {
    let index = self.next
    self.next += 1.0
    index
  }
}
