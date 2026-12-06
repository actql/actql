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
