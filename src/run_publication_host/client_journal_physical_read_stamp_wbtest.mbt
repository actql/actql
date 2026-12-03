///|
test "physical change stamp distinguishes matching marks on a reopened database" {
  let original = { device: 9007199254740993UL, inode: 18446744073709551615UL, }
  let connection = bind_client_journal_physical_connection(original)
  let mark = connection.observe_read_stamp(original, 7U).unwrap()
  let same = connection.observe_read_stamp(original, 7U).unwrap()
  let changed = connection.observe_read_stamp(original, 8U).unwrap()
  let reopened = bind_client_journal_physical_connection(original)
    .observe_read_stamp(original, 7U)
    .unwrap()
  assert_true(mark.same_physical_mark(same))
  assert_false(mark.same_physical_mark(changed))
  assert_false(mark.same_physical_mark(reopened))
  assert_eq(mark.data_version(), 7U)
  assert_true(
    connection.observe_read_stamp(
      { ..original, device: 9007199254740992UL, },
      7U,
    )
    is None,
  )
  assert_true(
    connection.observe_read_stamp(
      { ..original, inode: 18446744073709551614UL, },
      7U,
    )
    is None,
  )
}

///|
test "SQLite signed data_version preserves all 32 physical bits" {
  let cases : Array[(Int64, UInt32)] = [
    (0L, 0U),
    (2147483647L, 2147483647U),
    (-2147483648L, 2147483648U),
    (-1L, 4294967295U),
  ]
  let database = { device: 1UL, inode: 2UL, }
  let connection = bind_client_journal_physical_connection(database)
  for (raw, expected) in cases {
    assert_eq(client_journal_physical_data_version(raw), Some(expected))
    let stamp = connection.observe_read_stamp(database, expected).unwrap()
    assert_eq(stamp.data_version(), expected)
  }
  assert_true(client_journal_physical_data_version(-2147483649L) is None)
  assert_true(client_journal_physical_data_version(2147483648L) is None)
}
