///|
test "Effect response metadata keeps the stored framing and binds the payload" {
  let credential = "sha256:" + "1".repeat(64)
  let body = b"row\x00"
  let digest = "a7a981bc6ad9bb6deb1952e74bbb8d3d512a1e4bcaaa3964cbe1439053450ade"
  let metadata = @utf8.encode(credential + "\n201\n" + digest)
  assert_eq(
    effect_response_record_metadata(credential, 201, body, 4L),
    Some(metadata),
  )
  assert_eq(
    effect_response_record_fields(metadata, body, 4L),
    Some((credential, 201)),
  )
  assert_eq(effect_response_record_fields(metadata, b"row\x01", 4L), None)
  assert_eq(effect_response_record_fields(metadata, body, 3L), None)
  let invalid_status = @utf8.encode(credential + "\n099\n" + digest)
  assert_eq(effect_response_record_fields(invalid_status, body, 4L), None)
}
