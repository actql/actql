///|
test "registered Model package evidence preserves the authored timeout values" {
  let original : Json = {
    "connectMs": 1500,
    "headersMs": 30,
    "bodyMs": 60,
    "callMs": 4000,
  }
  assert_eq(registered_sdk_timeouts(original), Some((1500, 30, 60, 4000)))
  let fractional : Json = {
    "connectMs": 1500,
    "headersMs": 30.5,
    "bodyMs": 60,
    "callMs": 4000,
  }
  assert_eq(registered_sdk_timeouts(fractional), None)
}
