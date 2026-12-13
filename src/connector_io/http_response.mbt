///|
pub(all) enum HttpCompletion {
  Complete
  Interrupted
  Expired
  Failed
}

///|
pub(all) enum HttpResponseIssue {
  CapacityExceeded
  Cancelled
  DeadlineExpired
  TransportFailed
  Rejected(Int32)
  InvalidUtf8
}

///|
pub fn http_response_fits_limit(received : Int64, limit : Int64) -> Bool {
  received <= limit
}

///|
/// Read at most one byte beyond the admitted prefix so a bounded stream can
/// observe overflow without silently discarding the byte that proves it.
pub fn http_response_next_read_size(
  received : Int64,
  limit : Int64,
  quantum : Int32,
) -> Int32 {
  if !http_response_fits_limit(received, limit) {
    return 0
  }
  let remaining = limit - received
  if remaining >= quantum.to_int64() {
    quantum
  } else {
    remaining.to_int() + 1
  }
}

///|
/// A request that admitted a range can receive a partial response. A refused
/// credential outcome never consults the response's status.
pub fn accepted_credential_http_status(
  accepted : Bool,
  status : () -> Double,
  requested_range : Bool,
) -> Bool {
  if !accepted {
    return false
  }
  let code = status()
  code == 200.0 || (requested_range && code == 206.0)
}

///|
pub fn classify_http_completion(
  completion : HttpCompletion,
  response_overflowed : Bool,
) -> Result[Unit, HttpResponseIssue] {
  if response_overflowed {
    return Err(CapacityExceeded)
  }
  match completion {
    Complete => Ok(())
    Interrupted => Err(Cancelled)
    Expired => Err(DeadlineExpired)
    Failed => Err(TransportFailed)
  }
}

///|
pub fn http_transfer_sizes_are_complete(
  status : Int32,
  received : Int64,
  uploaded : Int64,
  downloaded : Int64,
) -> Bool {
  200 <= status &&
  status <= 599 &&
  uploaded >= 0L &&
  downloaded >= 0L &&
  downloaded == received
}

///|
pub fn decode_http_200_body(
  status : Int32,
  body : () -> BytesView,
) -> Result[String, HttpResponseIssue] {
  if status != 200 {
    return Err(Rejected(status))
  }
  Ok(@utf8.decode(body())) catch {
    _ => Err(InvalidUtf8)
  }
}
