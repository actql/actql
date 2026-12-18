///|
test "journal Pager geometry preserves the requested physical ceiling" {
  assert_eq(local_sqlite_pager_max_pages(4096L, 67108864.0), Some(16384L))
  assert_eq(local_sqlite_pager_max_pages(4096L, 8191.5), Some(1L))
  assert_true(local_sqlite_pager_max_pages(4096L, 4095.5) is None)
  assert_true(local_sqlite_pager_max_pages(3072L, 67108864.0) is None)
  assert_eq(
    local_sqlite_pager_max_pages(65536L, 281474976579584.0),
    Some(4294967294L),
  )
  assert_true(local_sqlite_pager_max_pages(65536L, 281474976645120.0) is None)
  assert_true(local_sqlite_pager_limit_applied(16384.0, 16384.0))
  assert_false(local_sqlite_pager_limit_applied(16385.0, 16384.0))
  assert_false(local_sqlite_pager_limit_applied(0.0, 16384.0))
}
