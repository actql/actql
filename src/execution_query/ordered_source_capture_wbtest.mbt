///|
test "ordered Source slices use an independent full match count" {
  assert_true(ordered_source_count_matches(4L, 4L, 2L, 1L, 2L))
  assert_true(ordered_source_count_matches(4L, 4L, 2L, 4L, 0L))
  assert_true(ordered_source_count_matches(4L, 4L, 2L, 99L, 0L))
  assert_true(ordered_source_count_matches(0L, 0L, 2L, 1L, 0L))
  assert_false(ordered_source_count_matches(4L, 2L, 2L, 1L, 2L))
  assert_false(ordered_source_count_matches(4L, 4L, 2L, 1L, 1L))
  assert_false(ordered_source_count_matches(4L, 4L, 2L, 4L, 1L))
}
