///|
test "model lookup requires the original ordered slot, request and response for every key" {
  let attempt = (index : Int32, digit : String) => {
    let cid = "sha256:" + digit.repeat(64)
    "{\"batch_index\":" +
    index.to_string() +
    ",\"call_slot_cid\":\"" +
    cid +
    "\",\"network_attempt\":1,\"outcome\":\"captured\",\"page_index\":0,\"raw_response_artifact_cid\":\"" +
    cid +
    "\",\"semantic_request_cid\":\"" +
    cid +
    "\"}"
  }
  let first = attempt(0, "1")
  let second = attempt(1, "2")
  let table = rows => issued_seal_test_value("{\"attempts\":[" + rows + "]}")
  let original = table(first + "," + second)
  assert_true(
    completed_lookup_attempts_match(original, table(first + "," + second), 2),
  )
  assert_false(completed_lookup_attempts_match(original, original, 1))
  for
    changed in [
      first,
      second + "," + first,
      first + "," + first,
      first + "," + attempt(1, "3"),
      first +
      "," +
      second.replace_all(old="network_attempt\":1", new="network_attempt\":2"),
    ] {
    assert_false(completed_lookup_attempts_match(table(changed), original, 2))
    assert_false(completed_lookup_attempts_match(original, table(changed), 2))
  }
  for
    key in [
      "call_slot_cid", "semantic_request_cid", "raw_response_artifact_cid",
    ] {
    let other = first.replace_all(
      old=key + "\":\"sha256:1",
      new=key + "\":\"sha256:a",
    )
    assert_false(
      completed_lookup_attempts_match(table(other + "," + second), original, 2),
    )
  }
}
