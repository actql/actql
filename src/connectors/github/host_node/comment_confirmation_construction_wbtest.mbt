///|
test "confirmation request native quantity bounds both escaped original node and exported JSON" {
  let node = "\u{1}".repeat(256)
  let inner = @catalog.comment_confirmation_request(node).unwrap()
  let outer = github_comment_confirmation_request_json(node)
  let (_, old_outer) = @catalog.github_comment_request_wire_bounds(true)
  let delta = Int64::max(
    0L,
    @catalog.comment_confirmation_query.length().to_int64() -
    @catalog.comment_subject_query.length().to_int64(),
  )
  assert_true(outer.length().to_int64() <= old_outer + delta)
  let inventory = @catalog.github_comment_confirmation_request_inventory().unwrap()
  assert_true(
    inventory.owned_utf16_units >=
    2L * inner.length().to_int64() + 2L * outer.length().to_int64(),
  )
  let (_, _, shape) = installed_standard_create_confirmed_construction_profile().unwrap()[4]
  assert_true(@utf8.encode(outer).length() <= shape.unwrap().max_input_bytes)
}
