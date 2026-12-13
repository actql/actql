///|
test "HTTP trace correlation admits the two identifiers and projects the sampled bit" {
  let trace_id = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  let span_id = "bbbbbbbbbbbbbbbb"
  assert_eq(
    @client_sdk.host_http_traceparent(trace_id, span_id, 255.0),
    Some("00-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa-bbbbbbbbbbbbbbbb-01"),
  )
  assert_eq(
    @client_sdk.host_http_traceparent(trace_id, span_id, 254.0),
    Some("00-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa-bbbbbbbbbbbbbbbb-00"),
  )
  for flags in [-1.0, 1.5, 256.0] {
    assert_eq(@client_sdk.host_http_traceparent(trace_id, span_id, flags), None)
  }
  for
    invalid in [
      "00000000000000000000000000000000", "Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", "aaa",
    ] {
    assert_eq(@client_sdk.host_http_traceparent(invalid, span_id, 1.0), None)
  }
  assert_eq(
    @client_sdk.host_http_traceparent(trace_id, "0000000000000000", 1.0),
    None,
  )
}
