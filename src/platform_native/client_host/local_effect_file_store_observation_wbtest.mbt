///|
test "Native File STORE ACK matches the current canonical local status envelope" {
  let path = "result/元\nleaf.txt"
  let extent = native_file_store_response_extent(path, 65536).unwrap()
  let credential = "sha256:" + "1".repeat(64)
  let request = "sha256:" + "2".repeat(64)
  let generation : @filesystem.NativeFileGeneration = {
    device: 42UL,
    inode: 43UL,
    size: 3L,
  }
  let response = file_store_observed_status_response(
    extent.acknowledgment,
    path,
    generation,
    credential,
    request,
  ).unwrap()
  assert_eq(response.credential_use_cid, credential)
  assert_eq(response.status_code, 200)
  assert_eq(
    @utf8.decode(response.body[:]),
    "{\"action\":\"stored\",\"bytes\":3,\"path\":\"result/元\\nleaf.txt\",\"request_cid\":\"" +
    request +
    "\"}",
  )
  let limit = extent.acknowledgment.max_wire_bytes.to_int64()
  let metadata = @journal.effect_response_record_metadata(response, limit).unwrap()
  assert_eq(
    @journal.effect_response_record_fields(metadata, response.body, limit),
    Some((credential, 200)),
  )
}
