///|
test "control response wire limits account for encoding and envelopes" {
  assert_eq(@client_sdk.control_response_wire_limit(), 1048576)
  assert_eq(@client_sdk.resource_response_wire_limit(3), 158020)
  assert_eq(@client_sdk.review_response_wire_limit(1), 1028)
  assert_eq(@client_sdk.review_response_wire_limit(3), 1028)
  assert_eq(@client_sdk.review_response_wire_limit(4), 1032)
}

///|
test "control response counts each chunk and admits the exact wire limit" {
  assert_eq(@client_sdk.count_control_response_bytes(16.0, 0.0, 7.0), Some(7.0))
  assert_eq(
    @client_sdk.count_control_response_bytes(16.0, 7.0, 9.0),
    Some(16.0),
  )
  assert_eq(@client_sdk.count_control_response_bytes(16.0, 7.0, 10.0), None)
}
