///|
pub(all) enum HttpReadWaitBoundary {
  FollowUpReceived
  ChargedResponse(Double)
}

///|
/// Select a wait after accepting a response. Request admission stays with
/// the original job or statement.
pub fn http_read_poll_delay(
  boundary : HttpReadWaitBoundary,
  configured_ms : Int32,
) -> Int32? {
  if configured_ms == 0 {
    return None
  }
  match boundary {
    FollowUpReceived => Some(configured_ms)
    ChargedResponse(status) if status == 202.0 => Some(configured_ms)
    ChargedResponse(_) => None
  }
}
