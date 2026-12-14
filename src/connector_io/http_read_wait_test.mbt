///|
test "SQL API read waits follow the accepted response boundary" {
  assert_eq(@connector_io.http_read_poll_delay(FollowUpReceived, 0), None)
  assert_eq(@connector_io.http_read_poll_delay(FollowUpReceived, 37), Some(37))
  assert_eq(@connector_io.http_read_poll_delay(ChargedResponse(202.0), 0), None)
  assert_eq(
    @connector_io.http_read_poll_delay(ChargedResponse(202.0), 71),
    Some(71),
  )
  for status in [200.0, 201.0, 202.5, 408.0, 429.0, 503.0] {
    assert_eq(
      @connector_io.http_read_poll_delay(ChargedResponse(status), 71),
      None,
    )
  }
}
