///|
// The Node issuer has always reserved a full seven days of safe integer
// headroom, even when the installed profile selects a shorter TTL.
const CLIENT_NODE_SUBMISSION_EPOCH_MAX_TTL : Int64 = 604800000L

///|
const CLIENT_NODE_SUBMISSION_EPOCH_MAX_CLOCK : Int64 = 9007199254740991L -
  CLIENT_NODE_SUBMISSION_EPOCH_MAX_TTL

///|
/// Before entering the issuing Write, the Host must supply its current scope.
pub fn client_node_submission_epoch_scope_issue(
  scope : String?,
  current : Bool,
) -> String? {
  if !current {
    Some("ClientSubmissionEpochUnauthorized")
  } else if scope is Some(scope) && @publication.valid_contract_cid(scope) {
    None
  } else {
    Some("InvalidClientSubmissionEpochOperation")
  }
}

///|
/// Validate the raw clock result before the Host obtains a fresh nonce.
pub fn client_node_submission_epoch_clock_accepts(now : Double) -> Bool {
  now >= 0.0 &&
  now <= CLIENT_NODE_SUBMISSION_EPOCH_MAX_CLOCK.to_double() &&
  now == now.floor()
}

///|
pub fn client_node_submission_epoch_ttl_accepts(ttl : Int64) -> Bool {
  ttl >= 1L && ttl <= CLIENT_NODE_SUBMISSION_EPOCH_MAX_TTL
}

///|
/// Plan issuance from the scoped authority loan, with the original Node
/// floor and versioned epoch wire. Host RNG, HMAC and durable ACK are separate.
pub fn prepare_client_node_submission_epoch_issue(
  custody : ClientSubmissionEpochCustody,
  scope : String,
  nonce : String,
  now : Int64,
  ttl : Int64,
  revision : Int64,
) -> Result[(String, Double, Double, Bytes?), SubmissionIdentityIssue] {
  if custody.observed_at > CLIENT_NODE_SUBMISSION_EPOCH_MAX_CLOCK ||
    revision < 0L {
    return Err(Encoding)
  }
  if now < 0L || now > CLIENT_NODE_SUBMISSION_EPOCH_MAX_CLOCK {
    return Err(InvalidClock)
  }
  if !client_node_submission_epoch_ttl_accepts(ttl) {
    return Err(InvalidInterval)
  }
  let floor = Int64::max(now, custody.observed_at)
  let not_before = floor.to_double()
  let expires_at = (floor + ttl).to_double()
  let epoch = match
    prepare_submission_epoch(scope, nonce, not_before, expires_at) {
    Ok(epoch) => epoch
    Err(issue) => return Err(issue)
  }
  let successor = if floor == custody.observed_at {
    None
  } else {
    if revision == 9223372036854775807L {
      return Err(Encoding)
    }
    match
      encode_client_submission_epoch_custody(custody.authentication_key, floor) {
      Ok(body) => Some(body)
      Err(_) => return Err(Encoding)
    }
  }
  Ok((submission_epoch_wire(epoch), not_before, expires_at, successor))
}
