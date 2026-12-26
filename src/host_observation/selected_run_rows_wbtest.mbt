///|
test "selected Run rows keep the original only for the same full Run reference" {
  let selected = selected_run_rows()
  let scope = "sha256:" + "a".repeat(64)
  let definition = "sha256:" + "b".repeat(64)
  let original = ("workspace", scope, definition)
  assert_true(selected.observation() is None)
  assert_true(selected.record(original, 0L))
  let empty_read = selected.observation().unwrap()
  assert_eq(empty_read.returned_rows, 0L)
  assert_eq(empty_read.original, Some(original))
  assert_true(selected.record(original, 2L))
  let same = selected.observation().unwrap()
  assert_eq(same.returned_rows, 2L)
  assert_eq(same.original, Some(original))
  let different_scope = "sha256:" + "c".repeat(64)
  assert_true(selected.record(("workspace", different_scope, definition), 1L))
  assert_true(selected.record(original, 1L))
  let mixed = selected.observation().unwrap()
  assert_eq(mixed.returned_rows, 4L)
  assert_eq(mixed.original, None)
}

///|
test "selected Run rows refuse invalid counts and cannot publish an overflowing sum" {
  let selected = selected_run_rows()
  let original = (
    "workspace",
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
  )
  assert_false(selected.record(original, -1L))
  assert_false(selected.record(("workspace", "foreign", original.2), 1L))
  assert_true(selected.observation() is None)
  let maximum = 9007199254740991L
  assert_true(selected.record(original, maximum))
  assert_eq(selected.observation().unwrap().returned_rows, maximum)
  assert_false(selected.record(original, 1L))
  assert_false(selected.record(original, 0L))
  assert_true(selected.observation() is None)
}
