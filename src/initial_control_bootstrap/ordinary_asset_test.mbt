///|
test "ordinary assets bound each read and reject a byte beyond the full extent" {
  let file_limit = 8.0 * 1024.0 * 1024.0
  let bytes = Ref(0.0)
  let read = (beyond_limit : Double) => {
    bytes.val = 0.0
    @initial_control_bootstrap.read_ordinary_asset(
      true,
      file_limit,
      requested => {
        if bytes.val == file_limit {
          guard requested == 1.0 else { panic() }
          beyond_limit
        } else {
          guard requested == 65536.0 else { panic() }
          requested
        }
      },
      count => bytes.val += count,
    )
  }
  assert_eq(read(0.0), file_limit)
  assert_eq(read(1.0), -1.0)
  assert_eq(bytes.val, file_limit)
  assert_eq(
    @initial_control_bootstrap.read_ordinary_asset(
      true,
      file_limit + 1.0,
      _ => panic(),
      _ => panic(),
    ),
    -1.0,
  )
}

///|
test "ordinary asset counts and text remain bounded per Host" {
  assert_true(@initial_control_bootstrap.admit_ordinary_asset_entry(63.0))
  assert_false(@initial_control_bootstrap.admit_ordinary_asset_entry(64.0))
  let first = @initial_control_bootstrap.create_ordinary_asset_budget()
  let second = @initial_control_bootstrap.create_ordinary_asset_budget()
  let text_limit = 32.0 * 1024.0 * 1024.0
  assert_true(first.retain_text(text_limit))
  assert_false(first.retain_text(1.0))
  assert_true(second.retain_text(text_limit))
}
