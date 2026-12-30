///|
#export_name("wireResourceListing")
pub fn wire_resource_listing(value : WireValue, expected : WireValue) -> Bool {
  let items = wire_array(wire_field(value, "resources"))
  response_same(value, expected, "resourceConnection") &&
  items.length().to_double() <= wire_number(wire_field(expected, "limit")) &&
  response_unique(items, "name")
}

///|
fn resource_matches(value : WireValue, expected : WireValue) -> Bool {
  response_same(value, expected, "resourceConnection") &&
  response_same(value, expected, "resource")
}

///|
fn read_resource_text(
  text : WireValue,
  expected : WireValue,
  size : (String) -> Double,
  parse : (String) -> WireValue,
) -> WireValue {
  guard wire_is_text(text) &&
    size(wire_string(text)) <= wire_number(wire_field(expected, "maxBytes")) else {
    return missing_attachment()
  }
  parse(wire_string(text))
}

///|
#export_name("wireResourceInspection")
pub fn wire_resource_inspection(
  value : WireValue,
  expected : WireValue,
  size : (String) -> Double,
  parse : (String) -> WireValue,
) -> Bool {
  guard resource_matches(value, expected) else { return false }
  let summary = wire_field(value, "summaryJson")
  let reason = wire_field(value, "reason")
  if wire_string(wire_field(value, "status")) == "ready" {
    wire_undefined(reason) &&
    request_object(read_resource_text(summary, expected, size, parse))
  } else {
    wire_undefined(summary) && !wire_undefined(reason)
  }
}

///|
extern "js" fn wire_boolean(value : WireValue) -> Bool = "value => typeof value === 'boolean'"

///|
#export_name("wireResourcePeek")
pub fn wire_resource_peek(
  value : WireValue,
  expected : WireValue,
  size : (String) -> Double,
  parse : (String) -> WireValue,
) -> Bool {
  guard resource_matches(value, expected) &&
    wire_is_array(wire_field(expected, "fields")) else {
    return false
  }
  let fields = wire_array(wire_field(value, "fields"))
  let requested = wire_array(wire_field(expected, "fields"))
  guard fields.length() == requested.length() else { return false }
  for i in 0..<fields.length() {
    if !wire_equal(fields[i], requested[i]) {
      return false
    }
  }
  let decoded = read_resource_text(
    wire_field(value, "rowsJson"),
    expected,
    size,
    parse,
  )
  guard wire_is_array(decoded) else { return false }
  let rows = wire_array(decoded)
  let bound = wire_number(wire_field(expected, "maxRows"))
  let count = rows.length().to_double()
  guard count <= bound &&
    (wire_true(wire_field(value, "limited")) || count < bound) else {
    return false
  }
  for row in rows {
    guard request_object(row) &&
      wire_object_keys(row).length() == fields.length() else {
      return false
    }
    for field in fields {
      let key = wire_string(field)
      guard wire_has(row, key) else { return false }
      let item = wire_field(row, key)
      guard wire_null(item) ||
        wire_boolean(item) ||
        wire_is_text(item) ||
        wire_number(item).is_finite() else {
        return false
      }
    }
  }
  true
}
