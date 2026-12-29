///|
// The Node issuer has always reserved a full seven days of safe integer
// headroom, even when the installed profile selects a shorter TTL.
const CLIENT_NODE_SUBMISSION_EPOCH_MAX_TTL : Int64 = 604800000L

///|
const CLIENT_NODE_SUBMISSION_EPOCH_MAX_CLOCK : Int64 = 9007199254740991L -
  CLIENT_NODE_SUBMISSION_EPOCH_MAX_TTL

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
