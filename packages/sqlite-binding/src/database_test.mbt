///|
test "the SQLite binding preserves rows and reports the originating error" {
  let db = @sqlite_binding.open(":memory:").unwrap()
  assert_true(db.exec("CREATE TABLE records (key TEXT UNIQUE, body BLOB)"))
  let insert = db.prepare("INSERT INTO records VALUES ('one', ?)").unwrap()
  let body = b"one\x00two"
  assert_true(insert.bind_all([Blob(body)]))
  assert_true(insert.execute())
  insert.finalize()

  let select = db.prepare("SELECT body FROM records WHERE key = 'one'").unwrap()
  assert_true(select.step())
  match select.column(0) {
    Blob(result) => assert_eq(result, body)
    _ => abort("Expected a BLOB")
  }
  assert_false(select.step())
  select.finalize()

  assert_false(db.exec("INSERT INTO records VALUES ('one', x'00')"))
  assert_eq(db.errcode(), 19)
  assert_eq(db.extended_errcode(), 2067)

  let expected_source = @env.get_env_var("ACTQL_SQLITE_TEST_SOURCE_ID").unwrap_or(
    "",
  )
  if expected_source != "" {
    let sql =
      #|SELECT sqlite_source_id(), sqlite_compileoption_used('OMIT_LOAD_EXTENSION'),
      #|       sqlite_compileoption_used('THREADSAFE=1')
    let linked = db.prepare(sql).unwrap()
    assert_true(linked.step())
    assert_eq(@utf8.decode_lossy(linked.column_text(0)[:]), expected_source)
    assert_eq(linked.column_int(1), 1)
    assert_eq(linked.column_int(2), 1)
    linked.finalize()
  }
  db.close()
}

///|
test "the SQLite binding round-trips integers beyond JavaScript Number precision" {
  let db = @sqlite_binding.open(":memory:").unwrap()
  defer db.close()
  assert_true(
    db.exec("CREATE TABLE records (value INTEGER PRIMARY KEY) STRICT"),
  )
  let insert = db.prepare("INSERT INTO records VALUES (?)").unwrap()
  defer insert.finalize()
  let select = db.prepare("SELECT value FROM records WHERE value = ?").unwrap()
  defer select.finalize()
  for value in [9007199254740993L, -9007199254740993L] {
    assert_true(insert.bind_all([Int64(value)]))
    assert_true(insert.execute())
    insert.reset()
    assert_true(select.bind_all([Int64(value)]))
    assert_true(select.step())
    match select.column(0) {
      Int64(actual) => assert_eq(actual, value)
      _ => abort("Expected an exact SQLite INTEGER")
    }
    assert_false(select.step())
    select.reset()
  }
}

///|
test "the SQLite binding delivers each row before evaluating a later failing row" {
  let db = @sqlite_binding.open(":memory:").unwrap()
  defer db.close()
  // UNION ALL can emit the first two arms before evaluating the integer overflow.
  let select = db
    .prepare(
      "SELECT 11 UNION ALL SELECT 22 UNION ALL SELECT abs(-9223372036854775808)",
    )
    .unwrap()
  defer select.finalize()
  for value in [11, 22] {
    assert_true(select.step())
    assert_eq(select.column_int(0), value)
  }
  assert_false(select.step())
  assert_eq(db.errcode(), 1)
}

///|
test "Local opens only the selected Journal and reopens committed data" {
  let path = @env.get_env_var("ACTQL_SQLITE_TEST_JOURNAL_PATH").unwrap()
  assert_true(@sqlite_binding.open_local_journal(path + ".missing") is None)
  let initialized = @sqlite_binding.open(path).unwrap()
  assert_true(initialized.exec("CREATE TABLE records (value INTEGER) STRICT"))
  initialized.close()

  let original = @sqlite_binding.open_local_journal(path).unwrap()
  assert_true(original.begin_immediate())
  assert_true(original.exec("INSERT INTO records VALUES (42)"))
  assert_true(original.commit())
  assert_true(original.begin_immediate())
  assert_true(original.exec("INSERT INTO records VALUES (43)"))
  assert_true(original.rollback())
  original.close()

  let reopened = @sqlite_binding.open_local_journal(path).unwrap()
  defer reopened.close()
  let selected = reopened.prepare("SELECT value FROM records").unwrap()
  defer selected.finalize()
  assert_true(selected.step())
  assert_eq(selected.column_int(0), 42)
  assert_false(selected.step())
}
