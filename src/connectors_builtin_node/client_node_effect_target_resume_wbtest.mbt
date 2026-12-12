///|
test "Target resume rejects changed bytes in an otherwise readable continuation" {
  let original = b"{\"pending_target\":0}"
  let cid = "sha256:" + @sha.hex(original)
  assert_true(
    decode_node_target_continuation(original, cid)
    is Ok("{\"pending_target\":0}"),
  )
  assert_true(
    decode_node_target_continuation(b"{\"pending_target\":1}", cid)
    is Err(Changed),
  )
}
