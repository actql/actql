///|
fn reply_fields() -> @policy.ReplyFields[WireValue] {
  {
    field: (item, key) => {
      let part = optional_wire_field(item, key)
      if wire_undefined(part) {
        None
      } else {
        Some(part)
      }
    },
    text: (item, key) => {
      let part = optional_wire_field(item, key)
      if wire_is_text(part) {
        Some(wire_string(part))
      } else {
        None
      }
    },
    number: (item, key) => {
      let n = wire_number(optional_wire_field(item, key))
      if n.is_finite() {
        Some(n)
      } else {
        None
      }
    },
  }
}

///|
fn cancellation_reader(
  valid_ref : (WireValue) -> Bool,
  valid_reply : (WireValue) -> Bool,
) -> @policy.CancellationReader[WireValue] {
  let read = reply_fields()
  {
    field: read.field,
    text: read.text,
    number: read.number,
    valid_reference: valid_ref,
    valid_outcome: valid_reply,
  }
}

///|
#export_name("wireCancellationOutcome")
pub fn wire_cancellation_outcome(
  value : WireValue,
  expected : WireValue,
  valid_ref : (WireValue) -> Bool,
  valid_reply : (WireValue) -> Bool,
) -> Bool {
  cancellation_reader(valid_ref, valid_reply).outcome(
    value,
    if wire_undefined(expected) {
      None
    } else {
      Some(expected)
    },
  )
}

///|
#export_name("wireCancellationLookup")
pub fn wire_cancellation_lookup(
  value : WireValue,
  expected : WireValue,
  valid_ref : (WireValue) -> Bool,
  valid_reply : (WireValue) -> Bool,
) -> Bool {
  cancellation_reader(valid_ref, valid_reply).lookup(value, expected)
}

///|
#export_name("wireCancellationAttempt")
pub fn wire_cancellation_attempt(
  value : WireValue,
  expected : WireValue,
  attempt : WireValue,
  valid_ref : (WireValue) -> Bool,
  valid_reply : (WireValue) -> Bool,
) -> Bool {
  cancellation_reader(valid_ref, valid_reply).attempt(value, expected, attempt)
}

///|
#export_name("wireCancellationTarget")
pub fn wire_cancellation_target(
  value : WireValue,
  expected : WireValue,
  valid_ref : (WireValue) -> Bool,
  valid_reply : (WireValue) -> Bool,
) -> Bool {
  cancellation_reader(valid_ref, valid_reply).same_target(value, expected)
}
