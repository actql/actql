///|
extern "js" fn wire_undefined(value : WireValue) -> Bool = "value => value === undefined"

///|
extern "js" fn wire_equal(left : WireValue, right : WireValue) -> Bool = "(left, right) => left === right"

///|
extern "js" fn optional_wire_field(
  value : WireValue,
  key : String,
) -> WireValue = "(value, key) => value?.[key]"

///|
extern "js" fn wire_text(
  value : WireValue,
  read : (String) -> WireValue,
  invalid : () -> WireValue,
) -> WireValue = "(value, read, invalid) => typeof value === 'string' ? read(value) : invalid()"

///|
#export_name("validInspectHostInput")
pub fn valid_inspect_host_input(
  valid_ref : Bool,
  valid_limits : () -> Bool,
) -> Bool {
  valid_ref && valid_limits()
}

///|
#export_name("readBoundedInspectWire")
pub fn read_bounded_inspect_wire(
  wire : WireValue,
  max_bytes : Double,
  measure : (String) -> Double,
  parse : (String) -> WireValue,
) -> WireValue {
  wire_text(
    wire,
    text => {
      if measure(text) > max_bytes {
        missing_attachment()
      } else {
        parse(text)
      }
    },
    missing_attachment,
  )
}

///|
#export_name("validRunInspectView")
pub fn valid_run_reference_view(
  view : WireValue,
  expected : WireValue,
  shape : (WireValue) -> Bool,
) -> Bool {
  shape(view) && matches_run_reference(view, expected)
}

///|
#export_name("validRunSampleReferenceView")
pub fn valid_run_sample_reference_view(
  view : WireValue,
  expected : WireValue,
  shape : (WireValue) -> Bool,
) -> Bool {
  shape(view) &&
  (
    wire_string(wire_field(view, "state")) != "available" ||
    matches_run_reference(wire_field(view, "source"), expected)
  )
}

///|
fn matches_run_reference(view : WireValue, expected : WireValue) -> Bool {
  !wire_undefined(expected) &&
  run_reference_facts(wire_field(view, "run_ref")) ==
  run_reference_facts(expected)
}

///|
#export_name("validInspectLegacyState")
pub fn valid_inspect_legacy_state(view : WireValue) -> Bool {
  let state = wire_field(view, "run_state")
  let legacy = wire_field(state, "legacy_state")
  if wire_undefined(legacy) {
    return true
  }
  wire_equal(wire_field(legacy, "run_id"), wire_field(state, "run_id")) &&
  wire_equal(wire_field(legacy, "status"), wire_field(state, "status")) &&
  wire_equal(wire_field(legacy, "updated_at"), wire_field(state, "updated_at")) &&
  wire_equal(
    optional_wire_field(wire_field(legacy, "control"), "revision"),
    wire_field(state, "control_revision"),
  )
}

///|
#export_name("inspectHasPark")
pub fn inspect_has_park(pause : WireValue) -> Bool {
  !wire_undefined(pause) && !wire_undefined(wire_field(pause, "logicalMapCid"))
}
