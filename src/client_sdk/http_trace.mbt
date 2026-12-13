///|
fn valid_http_trace_id(id : String, length : Int32) -> Bool {
  if id.length() != length {
    return false
  }
  let mut nonzero = false
  for character in id {
    if !(character >= '0' && character <= '9') &&
      !(character >= 'a' && character <= 'f') {
      return false
    }
    nonzero = nonzero || character != '0'
  }
  nonzero
}

///|
/// Forward only the sampled bit of an admitted correlation context.
pub fn host_http_traceparent(
  trace_id : String,
  span_id : String,
  trace_flags : Double,
) -> String? {
  let flags = trace_flags.to_int()
  guard flags.to_double() == trace_flags &&
    flags >= 0 &&
    flags <= 255 &&
    valid_http_trace_id(trace_id, 32) &&
    valid_http_trace_id(span_id, 16) else {
    return None
  }
  let sampled = if flags % 2 == 0 { "00" } else { "01" }
  Some("00-\{trace_id}-\{span_id}-\{sampled}")
}
