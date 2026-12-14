///|
pub(all) enum HttpSendKind {
  ReadOnly
  Write
}

///|
#derive(Eq, Debug)
pub(all) enum HttpRetryAction {
  ReturnObservation
  RetryAfter(Int64)
  ReconcileOriginal
}

///|
pub(all) struct HttpRetryAllowance {
  remaining_attempts : Int32
  remaining_ms : Int64
  observed_at_ms : Int64
  transient_delay_ms : Int64
  retryable_read_statuses : Array[Int32]
  retry_lost_read_reply : Bool
}

///|
fn retry_after_date(value : String) -> Int64? {
  guard value.length() == 29 &&
    value[3:5] == ", " &&
    value[7] == ' ' &&
    value[11] == ' ' &&
    value[16] == ' ' &&
    value[19] == ':' &&
    value[22] == ':' &&
    value[25:] == " GMT" else {
    return None
  }
  guard ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"].contains(
      value[0:3].to_owned(),
    ) &&
    [
      "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov",
      "Dec",
    ].search(value[8:11].to_owned())
    is Some(month) else {
    return None
  }
  let number = month + 1
  let month_text = if number <= 9 {
    "0" + number.to_string()
  } else {
    number.to_string()
  }
  let iso = value[12:16].to_owned() +
    "-" +
    month_text +
    "-" +
    value[5:7].to_owned() +
    "T" +
    value[17:25].to_owned() +
    ".000Z"
  @admitted.timestamp_epoch_milliseconds(iso)
}

///|
pub fn retry_after_delay_ms(
  headers : Array[CredentialObservedHeader],
  observed_at_ms : Int64,
) -> Int64? {
  let mut value = None
  for header in headers {
    if header.name.to_lower() == "retry-after" {
      guard value is None && header.occurrences == 1 else { return None }
      value = Some(header.value.trim().to_owned())
    }
  }
  guard value is Some(value) && !value.is_empty() else { return None }
  if value.iter().all(char => char >= '0' && char <= '9') {
    let mut seconds = 0L
    for digit in value {
      let decimal = (digit.to_int() - '0'.to_int()).to_int64()
      guard seconds <= (9223372036854775L - decimal) / 10L else { return None }
      seconds = seconds * 10L + decimal
    }
    Some(seconds * 1000L)
  } else {
    guard observed_at_ms >= 0L && retry_after_date(value) is Some(at) else {
      return None
    }
    Some(if at <= observed_at_ms { 0L } else { at - observed_at_ms })
  }
}

///|
/// Reconciliation takes precedence over retry allowances for an uncertain
/// write. Only the original physical exchange can establish DefinitelyNotSent.
pub fn choose_http_retry(
  kind : HttpSendKind,
  observed : CredentialHttpEvidence,
  allowance : HttpRetryAllowance,
  headers~ : Array[CredentialObservedHeader] = [],
) -> HttpRetryAction {
  if kind is Write && observed is PossiblySent {
    return ReconcileOriginal
  }
  guard allowance.remaining_attempts > 0 && allowance.remaining_ms > 0L else {
    return ReturnObservation
  }
  let delay = match (kind, observed) {
    (_, DefinitelyNotSent) => Some(allowance.transient_delay_ms)
    (ReadOnly, PossiblySent) if allowance.retry_lost_read_reply =>
      Some(allowance.transient_delay_ms)
    (ReadOnly, Received(429)) =>
      retry_after_delay_ms(headers, allowance.observed_at_ms)
    (ReadOnly, Received(status)) if allowance.retryable_read_statuses.contains(
        status,
      ) => Some(allowance.transient_delay_ms)
    _ => None
  }
  if delay is Some(delay) && delay >= 0L && delay < allowance.remaining_ms {
    RetryAfter(delay)
  } else {
    ReturnObservation
  }
}
