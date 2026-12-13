///|
pub fn control_response_wire_limit() -> Int32 {
  1024 * 1024
}

///|
/// The Resource payload is a JSON string. The envelope has at most 102
/// bounded names of 256 UTF-16 units each.
pub fn resource_response_wire_limit(payload_bytes : Int32) -> Int32 {
  6 * payload_bytes + 102 * (256 * 6 + 3) + 1024
}

///|
/// A Checkpoint Review carries base64 content inside its JSON envelope.
pub fn review_response_wire_limit(payload_bytes : Int32) -> Int32 {
  4 * ((payload_bytes + 2) / 3) + 1024
}

///|
/// Content-Length is only an early rejection hint. An unparseable hint leaves
/// admission to the measured body, which is always checked as it arrives.
pub fn count_control_response_bytes(
  limit : Double,
  previous : Double,
  incoming : Double,
) -> Double? {
  let total = previous + incoming
  if total > limit {
    None
  } else {
    Some(total)
  }
}
