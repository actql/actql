///|
test "retained consumer keeps the original entry and Site byte reservation" {
  let limits = retained_consumer_input_limits()
  assert_eq(limits.max_rows, 1000)
  assert_eq(limits.max_wire_bytes, 1000)
  assert_eq(limits.max_entries, 100)
  let capacity = @output.native_remote_standard_transfer_source_capacity(limits).unwrap()
  assert_eq(capacity.retained_bytes, 7750400L)
  assert_true(capacity.retained_bytes < 16777216L)
}
