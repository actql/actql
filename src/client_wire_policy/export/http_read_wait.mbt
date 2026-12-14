///|
extern "js" fn no_http_read_wait() -> WireValue = "() => null"

///|
fn wait_after_http_read(
  boundary : @http.HttpReadWaitBoundary,
  configured_ms : Int32,
  wait : (Int32) -> WireValue,
) -> WireValue {
  match @http.http_read_poll_delay(boundary, configured_ms) {
    Some(duration) => wait(duration)
    None => no_http_read_wait()
  }
}

///|
#export_name("waitAfterHttpReadFollowUp")
pub fn wait_after_http_read_follow_up(
  configured_ms : Int32,
  wait : (Int32) -> WireValue,
) -> WireValue {
  wait_after_http_read(FollowUpReceived, configured_ms, wait)
}

///|
#export_name("waitAfterHttpReadResponse")
pub fn wait_after_http_read_response(
  status : Double,
  configured_ms : Int32,
  wait : (Int32) -> WireValue,
) -> WireValue {
  wait_after_http_read(ChargedResponse(status), configured_ms, wait)
}
