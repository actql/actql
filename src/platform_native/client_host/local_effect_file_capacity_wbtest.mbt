///|
test "Native serial capture retains every row and one original constructor workspace" {
  let empty = @execution.execution_capacity(0L, 0L).unwrap()
  let fixed = @execution.execution_capacity(100L, 120L).unwrap()
  let row = @execution.execution_capacity(10L, 50L).unwrap()
  let physical = @execution.execution_capacity(11L, 17L).unwrap()
  let original = [fixed, row, empty, physical, empty, empty]
  let serial = native_file_effect_serial_capture_recipe(original).unwrap()
  // Two retained rows still cost120. The selected Native serial decoder uses
  // one40-byte workspace, including the original20-byte fixed scratch.
  assert_eq(
    @execution.execution_capacity_retained_bytes(serial[0]) +
    2L * @execution.execution_capacity_retained_bytes(serial[1]),
    120L,
  )
  assert_eq(
    @execution.execution_capacity_execution_bytes(serial[0]) +
    2L * @execution.execution_capacity_execution_bytes(serial[1]),
    160L,
  )
  assert_true(physical_equal(serial[3], physical))
  // No mutation of the separate original cold-recovery recipe or IO roles.
  assert_true(physical_equal(original[0], fixed))
  assert_true(physical_equal(original[1], row))
  assert_true(native_file_effect_serial_capture_recipe([]) is None)
}

///|
test "direct Source evidence funds the checked census before narrowing copy counts" {
  // A single input holds two per-Source bodies and both final bodies.
  // The representation includes H47/R180/W40 and the bounded protocol slots.
  assert_eq(file_effect_source_evidence_bytes(1), Some(1182160L))
  // Each additional input retains two bodies, H4/R32/W4. This quote
  // alone does not admit the graph, observation wire or Ledger capacity.
  assert_eq(file_effect_source_evidence_bytes(2), Some(1706800L))
  assert_eq(
    file_effect_source_evidence_bytes(1025),
    Some(1182160L + 1024L * 524640L),
  )
  for count in [-1, 0, 1073741823, 2147483647] {
    assert_true(file_effect_source_evidence_bytes(count) is None)
  }
}
