///|
test "ordered validation shares the exact row and cell allowance with the Take and fallback" {
  let limits : @duckdb_input.PhysicalResultLimits = {
    max_rows: 30,
    max_cells: 438,
    max_nodes: 1000,
    max_text_bytes: 4096,
  }
  assert_true(ordered_validation_remainder(limits, 30L, 15) is None)
  assert_true(ordered_validation_remainder(limits, 31L, 15) is None)
  let left = ordered_validation_remainder(limits, 29L, 15).unwrap()
  assert_eq(left.max_rows, 29)
  assert_eq(left.max_cells, 435)
  assert_true(
    ordered_validation_remainder({ ..limits, max_cells: 437, }, 29L, 15) is None,
  )
  assert_true(
    ordered_validation_remainder(limits, 9223372036854775807L, 15) is None,
  )
}
