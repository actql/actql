///|
test "configured HTTPS journal checks the combined database and WAL extent" {
  let limit = CONFIGURED_HTTPS_JOURNAL_STORAGE_BYTES
  assert_eq(limit, 67108864L)
  assert_true(configured_https_journal_extent_admitted(limit, 0L))
  assert_true(configured_https_journal_extent_admitted(limit - 4152L, 4152L))
  assert_false(configured_https_journal_extent_admitted(limit + 1L, 0L))
  assert_false(configured_https_journal_extent_admitted(limit - 4096L, 4152L))
  assert_false(
    configured_https_journal_extent_admitted(limit, 9223372036854775807L),
  )
}
