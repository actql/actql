///|
/// Timing policy for the original HTTP call at the instant of invocation.
/// An exact tie belongs to the operation timeout.
pub(all) struct OriginalHttpDeadline {
  remaining : Double
  keyed : Bool
}

///|
pub fn original_http_deadline(
  now : Double,
  expires_at : Double,
  operation_timeout : Double,
  keyed : Bool,
) -> OriginalHttpDeadline {
  let absolute = expires_at - now
  let remaining = if absolute.is_nan() || absolute < operation_timeout {
    absolute
  } else {
    operation_timeout
  }
  { remaining, keyed: keyed && absolute < operation_timeout, }
}
