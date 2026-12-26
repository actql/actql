///|
test "closed Values initial inventory charges no unselected family entries" {
  let quote = @local.local_module_container_inventory(1, 0).unwrap()
  assert_eq(
    (quote.record_headers, quote.reference_slots, quote.scalar_words),
    (13L, 16L, 11L),
  )
}
