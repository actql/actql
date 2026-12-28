///|
#cfg(target="js")
test "an automatic SQLite rollback preserves the body refusal and returns the same Journal Write" {
  let root = new_pager_fixture()
  defer close_pager_fixture(root)
  let path = root + "/journal.sqlite3"
  let journal = LocalJournalSqlite::open(path, true, 100).unwrap()
  defer journal.close()
  assert_true(journal.database.exec("CREATE TABLE rows (value INTEGER) STRICT"))
  assert_true(
    journal.database.exec(
      "CREATE TRIGGER reject_row BEFORE INSERT ON rows WHEN NEW.value < 0 " +
      "BEGIN SELECT RAISE(ROLLBACK, 'original Journal body refusal'); END",
    ),
  )
  assert_true(journal.transaction_step(@host.BeginImmediate).result is Ok(_))
  assert_true(journal.write_active() is Ok(true))
  assert_true(journal.database.exec("INSERT INTO rows VALUES (1)"))
  assert_false(journal.database.exec("INSERT INTO rows VALUES (-1)"))
  guard journal.statement_issue() is StatementRejected(code, message) else {
    fail("expected the original SQLite body refusal")
  }
  assert_eq(code, 1811)
  assert_eq(message, b"original Journal body refusal")
  assert_true(journal.transaction_active() is Ok(false))
  assert_true(journal.write_active() is Ok(false))
  assert_eq(journal.pragma_integer("SELECT count(*) FROM rows").unwrap(), 0L)
  assert_true(journal.transaction_step(@host.BeginImmediate).result is Ok(_))
  assert_true(journal.database.exec("INSERT INTO rows VALUES (7)"))
  assert_true(journal.transaction_step(@host.Commit).result is Ok(_))
  journal.close_checked().unwrap()
  let reopened = LocalJournalSqlite::open(path, false, 100).unwrap()
  defer reopened.close()
  assert_eq(reopened.pragma_integer("SELECT value FROM rows").unwrap(), 7L)
}
