///|
test "alternative, ordered and overlapping results have different peaks" {
  let first = execution_capacity(12L, 100L).unwrap()
  let second = execution_capacity(14L, 22L).unwrap()
  let last = execution_capacity(2L, 48L).unwrap()
  let choice = preparation_branch_capacity([first, second]).unwrap()
  assert_eq(choice.retained_bytes, 14L)
  assert_eq(choice.execution_bytes, 100L)
  let sequential = preparation_sequence_capacity([first, second, last]).unwrap()
  assert_eq(sequential.retained_bytes, 28L)
  assert_eq(sequential.execution_bytes, 100L)
  let reversed = preparation_sequence_capacity([last, second, first]).unwrap()
  assert_eq(reversed.retained_bytes, 28L)
  assert_eq(reversed.execution_bytes, 116L)
  let shared = preparation_shared_output_capacity(first, second).unwrap()
  assert_eq(shared.retained_bytes, 26L)
  assert_eq(shared.execution_bytes, 114L)
  assert_eq(
    add_execution_capacity(first, second).unwrap().execution_bytes,
    122L,
  )
  let returned = preparation_branch_capacity([first], outputs=Some([last])).unwrap()
  assert_eq(returned.retained_bytes, 2L)
  assert_eq(returned.execution_bytes, 100L)
  let too_large = execution_capacity(101L, 101L).unwrap()
  assert_true(
    preparation_branch_capacity([first], outputs=Some([too_large])) is None,
  )
}

///|
test "capacity projections keep only the specified portion" {
  let q = execution_capacity(8L, 23L).unwrap()
  let kept = project_preparation_capacity(q, RetainedOnly)
  assert_eq(kept.retained_bytes, 8L)
  assert_eq(kept.execution_bytes, 8L)
  let scratch = project_preparation_capacity(q, WorkspaceOnly)
  assert_eq(scratch.retained_bytes, 0L)
  assert_eq(scratch.execution_bytes, 15L)
  let held = project_preparation_capacity(q, PeakAsRetained)
  assert_eq(held.retained_bytes, 23L)
  assert_eq(held.execution_bytes, 23L)
  let ended = project_preparation_capacity(q, PeakAsWorkspace)
  assert_eq(ended.retained_bytes, 0L)
  assert_eq(ended.execution_bytes, 23L)
}

///|
test "memory left by a fixed phase covers only an exact or smaller workspace" {
  let zero = empty_preparation_units()
  let item = execution_capacity(5L, 19L).unwrap()
  let fixed = execution_capacity(6L, 27L).unwrap()
  let exact = { ..zero, owned_wire_bytes: 7L, }
  assert_eq(
    preparation_cofunded_capacity(fixed, exact, item).execution_bytes,
    5L,
  )
  for count in [8L, -1L, 9223372036854775807L] {
    let prefix = { ..zero, owned_wire_bytes: count, }
    let intact = preparation_cofunded_capacity(fixed, prefix, item)
    assert_eq(intact.retained_bytes, 5L)
    assert_eq(intact.execution_bytes, 19L)
  }
}

///|
test "completed phases do not hide invalid counts or simultaneous-envelope overflow" {
  let zero = empty_preparation_units()
  let small = { ..zero, owned_wire_bytes: 1L, }
  let big = { ..zero, owned_wire_bytes: 15L, }
  let invalid = { ..zero, owned_wire_bytes: -1L, }
  let q = preparation_phase_capacity(small, [[big], [small]], completed=1).unwrap()
  assert_eq(q.retained_bytes, 1L)
  assert_eq(q.execution_bytes, 2L)
  assert_true(
    preparation_phase_capacity(small, [[invalid], [small]], completed=1) is None,
  )
  assert_true(preparation_phase_capacity(zero, [[small]], completed=2) is None)
  assert_true(preparation_phase_capacity(zero, [[small]], completed=-1) is None)
  assert_true(preparation_closed_capacity([small], [big]) is None)
  let max = execution_capacity(0L, 9223372036854775807L).unwrap()
  let one = execution_capacity(1L, 1L).unwrap()
  let scratch = execution_capacity(0L, 1L).unwrap()
  assert_true(preparation_sequence_capacity([one, max]) is None)
  assert_eq(
    preparation_sequence_capacity([max, one]).unwrap().execution_bytes,
    9223372036854775807L,
  )
  assert_true(preparation_shared_output_capacity(max, scratch) is None)
}

///|
test "fixed retained bytes and encoded text share the original full envelope" {
  let zero = empty_preparation_units()
  let peak = { ..zero, owned_wire_bytes: 520L, }
  let text = { ..zero, owned_utf16_units: 4L, }
  let exact = preparation_closed_capacity([peak], [text], retained_bytes=512L).unwrap()
  assert_eq(exact.retained_bytes, 520L)
  assert_eq(exact.execution_bytes, 520L)
  for extra in [-1L, 513L, 9223372036854775807L] {
    assert_true(
      preparation_closed_capacity([peak], [text], retained_bytes=extra) is None,
    )
  }
}
