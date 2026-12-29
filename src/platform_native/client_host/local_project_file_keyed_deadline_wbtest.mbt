///|
test "Project File reads use the same Run expiry and retain the duration limit of one body" {
  let lookup_started = 5_000L
  let run_remaining = 80_000L
  // The only 30-second window belongs to one file body.
  assert_true(project_file_body_window_current(5_000L, 35_000L))
  assert_false(project_file_body_window_current(5_000L, 35_001L))
  // A later body has its own allowance, but cannot extend the same Run.
  assert_true(project_file_body_window_current(75_000L, 85_000L))
  assert_true(
    project_file_run_window_current(lookup_started, run_remaining, 84_999L),
  )
  assert_false(
    project_file_run_window_current(lookup_started, run_remaining, 85_000L),
  )
  assert_false(
    project_file_run_window_current(lookup_started, 0L, lookup_started),
  )
  assert_false(
    project_file_run_window_current(lookup_started, run_remaining, 4_999L),
  )
}
