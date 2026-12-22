///|
#cfg(target="js")
extern "js" fn new_pager_fixture() -> String =
  #| () => {
  #|   const fs = process.getBuiltinModule('node:fs');
  #|   const path = process.getBuiltinModule('node:path');
  #|   const directory = fs.mkdtempSync(path.join(process.getBuiltinModule('node:os').tmpdir(), 'actql-journal-pager-'));
  #|   fs.closeSync(fs.openSync(path.join(directory, 'journal.sqlite3'), 'wx', 0o600));
  #|   return directory;
  #| }

///|
#cfg(target="js")
extern "js" fn close_pager_fixture(path : String) -> Unit =
  #| path => process.getBuiltinModule('node:fs').rmSync(path, {recursive: true})

///|
#cfg(target="js")
test "the fixed journal connection refuses growth beyond its Pager ceiling" {
  let root = new_pager_fixture()
  defer close_pager_fixture(root)
  let path = root + "/journal.sqlite3"
  let journal = LocalJournalSqlite::open_with_storage_limit(
    path,
    true,
    100,
    max_database_bytes=16384L,
  ).unwrap()
  defer journal.close()
  assert_eq(journal.pragma_integer("PRAGMA main.page_size").unwrap(), 4096L)
  assert_eq(journal.pragma_integer("PRAGMA main.max_page_count").unwrap(), 4L)
  assert_true(journal.database.exec("CREATE TABLE rows (body BLOB)"))
  assert_true(journal.database.exec("INSERT INTO rows VALUES (zeroblob(1))"))
  assert_false(
    journal.database.exec("INSERT INTO rows VALUES (zeroblob(32768))"),
  )
  assert_eq(journal.database.errcode(), 13)
  assert_eq(journal.pragma_integer("SELECT count(*) FROM rows").unwrap(), 1L)
}

///|
#cfg(target="js")
test "an existing database larger than the Pager ceiling is refused and released" {
  let root = new_pager_fixture()
  defer close_pager_fixture(root)
  let path = root + "/journal.sqlite3"
  let original = LocalJournalSqlite::open(path, true, 100).unwrap()
  assert_true(original.database.exec("CREATE TABLE rows (body BLOB)"))
  assert_true(
    original.database.exec("INSERT INTO rows VALUES (zeroblob(32768))"),
  )
  original.close()
  assert_true(
    LocalJournalSqlite::open_with_storage_limit(
      path,
      false,
      100,
      max_database_bytes=16384L,
    )
    is Err(CapacityExceeded),
  )
  let reopened = LocalJournalSqlite::open(path, false, 100).unwrap()
  defer reopened.close()
  assert_eq(reopened.pragma_integer("SELECT count(*) FROM rows").unwrap(), 1L)
}

///|
#cfg(target="js")
extern "js" fn empty_journal_response_bytes() -> Bytes =
  #| () => new Uint8Array(new ArrayBuffer(0))

///|
#cfg(target="js")
test "the Local Journal binds an empty response as a BLOB" {
  let root = new_pager_fixture()
  defer close_pager_fixture(root)
  let journal = LocalJournalSqlite::open(root + "/journal.sqlite3", true, 100).unwrap()
  defer journal.close()
  assert_true(
    journal.database.exec("CREATE TABLE responses (body BLOB NOT NULL) STRICT"),
  )
  let body = empty_journal_response_bytes()
  assert_true(
    journal
    .with_statement("INSERT INTO responses VALUES (?1)", [@sqlite.Blob(body)], statement => {
      Ok(statement.execute())
    })
    .unwrap(),
  )
  assert_eq(
    journal
    .pragma_integer(
      "SELECT count(*) FROM responses WHERE typeof(body) = 'blob' AND length(body) = 0",
    )
    .unwrap(),
    1L,
  )
  assert_true(
    journal
    .with_statement(
      "SELECT 1 FROM responses WHERE body = ?1",
      [@sqlite.Blob(body)],
      statement => journal.step_row(statement),
    )
    .unwrap(),
  )
}
