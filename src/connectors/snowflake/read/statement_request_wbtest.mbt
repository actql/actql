///|
test "SQL API request UUID is stable on the same acquisition occurrence" {
  let invocation = "sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
  let other = "sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdee"
  let request_id = statement_request_id_for_invocation(invocation)
  assert_eq(request_id.wire, "61311787-67f5-8b73-b85b-8c5afa751387")
  assert_true(admit_statement_request_id(request_id.wire) is Ok(_))
  assert_eq(
    statement_request_id_for_invocation(invocation).wire,
    request_id.wire,
  )
  assert_eq(
    statement_request_id_for_invocation(other).wire,
    "e7de7141-9563-875c-a4fb-adff4cb26d48",
  )
}

///|
test "legacy request IDs keep UUID spelling and reject path syntax at admission" {
  let old_id = "17DFF45F-28E7-8C54-81E5-CC4DCDB3DC9A"
  assert_eq(admit_statement_request_id(old_id).unwrap().wire, old_id)
  assert_true(
    admit_statement_request_id("17DFF45F-28E7-8C54-81E5-CC4DCDB3DC9&")
    is Err(InvalidSettings),
  )
}
