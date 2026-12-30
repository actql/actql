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
/// Count the actual bytes supplied by the original reader against its limit.
pub fn count_response_bytes(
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

///|
pub fn result_read_limit(requested : Double, maximum : Double) -> Double? {
  if requested > 0.0 &&
    requested <= maximum &&
    requested <= 9007199254740991.0 &&
    requested == requested.floor() {
    Some(requested)
  } else {
    None
  }
}

///|
/// Charge the original decoded row before it reaches application validation.
/// A collection cannot use that validation to shrink its original charge.
pub fn result_row_retained_refusal(
  size : Double,
  row_limit : Double,
  rows : Double,
  bytes : Double,
  collection : (Double, Double)?,
) -> String? {
  if size > row_limit {
    return Some("ResultRowRetainedLimit")
  }
  if collection is Some((max_rows, max_bytes)) &&
    (rows >= max_rows || count_response_bytes(max_bytes, bytes, size) is None) {
    return Some("ResultRetainedLimit")
  }
  None
}
