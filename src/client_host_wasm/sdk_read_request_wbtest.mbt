///|
test "private read request decodes UTF-8 fields and exact signed milliseconds" {
  let packet = b"RDR1\x01\x00\x00\x00\x00\x00\x00\x00\x03\x00\x00\x00\x05\x00\x00\x00\x01\x00\x00\x00\xe7\xb5\x90jsonla"
  let decoded = decode_sdk_read_request(packet).unwrap()
  assert_eq(decoded.result_name, "結")
  assert_eq(decoded.format, "jsonl")
  assert_eq(decoded.attempt_id, "a")
  assert_eq(decoded.observed_at_ms, 1L)
  assert_true(
    decode_sdk_read_request(packet[:packet.length() - 1].to_owned()) is None,
  )
  assert_true(decode_sdk_read_request(b"{\"result_name\":\"answer\"}") is None)
  let invalid = b"RDR1\x01\x00\x00\x00\x00\x00\x00\x00\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\xff"
  assert_true(decode_sdk_read_request(invalid) is None)
}
