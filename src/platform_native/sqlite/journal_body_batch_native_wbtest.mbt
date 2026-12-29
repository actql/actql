///|
extern "C" fn batch_sql_counter(tag : Int32) -> Int64 = "actql_native_timing_counter_value"

///|
fn native_test_batch(
  database : Database,
  targets : Array[NativeJournalBatchTarget],
  guards : Array[NativeJournalBatchGuard],
  maximum : Int64,
) -> NativeJournalBatchResult raise {
  let measured = @env.get_env_var("ACTQL_NATIVE_TIMINGS") == Some("1")
  let before = batch_sql_counter(1)
  let before_exec = batch_sql_counter(3)
  let result = database
    .read_original_journal_batch(targets, guards, maximum, 16L, 32L)
    .unwrap()
  if measured {
    assert_true(before >= 0L && before_exec >= 0L)
    assert_eq(batch_sql_counter(1) - before, 1L)
    assert_eq(batch_sql_counter(3) - before_exec, 0L)
  }
  result
}

///|
test "native Journal batch uses one statement and caps before selected body copies" {
  let (library, _, root) = existing_database_fixture()
  let database = library
    .open_database(root + "/journal-batch.sqlite3", 256L)
    .unwrap()
  assert_eq(database.insert("rows", "B", b"BBB").unwrap(), 0L)
  assert_eq(database.insert("rows", "é", b"e").unwrap(), 0L)
  assert_eq(database.insert("guard", "current", b"original").unwrap(), 0L)
  let targets : Array[NativeJournalBatchTarget] = [
    { namespace_name: "rows", key: "B", max_body_bytes: 8L, },
    { namespace_name: "rows", key: "missing", max_body_bytes: 8L, },
    { namespace_name: "rows", key: "é", max_body_bytes: 8L, },
  ]
  let original : NativeJournalBatchGuard = {
    namespace_name: "guard",
    key: "current",
    revision: 0L,
    body: b"original",
  }
  guard native_test_batch(database, targets, [original], 119L)
    is NativeJournalBatchRows(rows) else {
    fail("original prefix missing")
  }
  assert_eq(rows.length(), 3)
  assert_true(rows[0] is Ok(Some({ revision: 0L, body: b"BBB", })))
  assert_true(rows[1] is Ok(None))
  assert_true(rows[2] is Ok(Some({ revision: 0L, body: b"e", })))
  assert_true(
    native_test_batch(database, targets, [original], 118L)
    is NativeJournalBatchResponseTooSmall(119L),
  )
  for
    foreign in [
      { ..original, body: b"physical", },
      { ..original, revision: 1L, },
      { ..original, key: "missing", },
    ] {
    assert_true(
      native_test_batch(database, targets, [foreign], 119L)
      is NativeJournalBatchExactRowsChanged,
    )
  }
  targets[1] = { namespace_name: "rows", key: "B", max_body_bytes: 2L, }
  guard native_test_batch(database, targets, [original], 84L)
    is NativeJournalBatchRows(prefix) else {
    fail("first error must keep the valid observed predecessor")
  }
  assert_eq(prefix.length(), 2)
  assert_true(prefix[0] is Ok(Some({ revision: 0L, body: b"BBB", })))
  assert_true(prefix[1] is Err(BodyTooLarge))
  assert_true(
    native_test_batch(database, targets, [original], 83L)
    is NativeJournalBatchResponseTooSmall(84L),
  )
  let exact : @host.ClientJournalPhysicalExactRow = {
    namespace_name: original.namespace_name,
    row: {
      key: original.key,
      revision: original.revision,
      body: original.body,
    },
  }
  assert_true(database.match_original_journal_rows([exact]).unwrap())
  for
    different in [
      { ..exact.row, body: b"physical", },
      { ..exact.row, revision: 1L, },
      { ..exact.row, key: "missing", },
    ] {
    assert_false(
      database
      .match_original_journal_rows([{ ..exact, row: different, }])
      .unwrap(),
    )
  }
  assert_eq(database.insert("rows", "empty", b"").unwrap(), 0L)
  let empty : NativeJournalBatchTarget = {
    namespace_name: "rows",
    key: "empty",
    max_body_bytes: 0L,
  }
  let empty_guard : NativeJournalBatchGuard = {
    namespace_name: "rows",
    key: "empty",
    revision: 0L,
    body: b"",
  }
  guard native_test_batch(database, [empty], [empty_guard], 53L)
    is NativeJournalBatchRows(empty_rows) else {
    fail("empty BLOB was not returned as a present original")
  }
  assert_true(empty_rows[0] is Ok(Some({ revision: 0L, body: b"", })))
  database.close_checked().unwrap()
  assert_eq(test_readback_close_count(database.legacy_handle()), 1)
}

///|
test "native Journal batch reads pending original rows within the caller's transaction" {
  let (library, _, root) = existing_database_fixture()
  let path = root + "/journal-batch-transaction.sqlite3"
  let database = library.open_database(path, 256L).unwrap()
  let independent = library.open_existing_database(path, 256L).unwrap()
  assert_eq(database.insert("rows", "original", b"old").unwrap(), 0L)
  database.begin_immediate().unwrap()
  assert_eq(
    database.compare_exchange("rows", "original", 0L, b"new").unwrap(),
    1L,
  )
  let targets : Array[NativeJournalBatchTarget] = [
    { namespace_name: "rows", key: "original", max_body_bytes: 3L, },
  ]
  let guard_row : NativeJournalBatchGuard = {
    namespace_name: "rows",
    key: "original",
    revision: 1L,
    body: b"new",
  }
  guard native_test_batch(database, targets, [guard_row], 59L)
    is NativeJournalBatchRows(rows) else {
    fail("original uncommitted snapshot missing")
  }
  assert_eq(rows.length(), 1)
  assert_true(rows[0] is Ok(Some({ revision: 1L, body: b"new", })))
  assert_true(database.transaction_state() is Ok(ActiveSqliteTransaction))
  assert_true(
    native_test_batch(independent, targets, [guard_row], 59L)
    is NativeJournalBatchExactRowsChanged,
  )
  database.rollback().unwrap()
  guard native_test_batch(database, targets, [], 59L)
    is NativeJournalBatchRows(restored) else {
    fail("original rollback row missing")
  }
  assert_true(restored[0] is Ok(Some({ revision: 0L, body: b"old", })))
  independent.close_checked().unwrap()
  database.close_checked().unwrap()
  assert_eq(test_readback_close_count(independent.legacy_handle()), 1)
  assert_eq(test_readback_close_count(database.legacy_handle()), 1)
}

///|
test "native Journal batch stops at malformed stored bodies before returning a suffix" {
  let (library, _, root) = existing_database_fixture()
  let database = library
    .open_database(root + "/journal-batch-corrupt.sqlite3", 256L)
    .unwrap()
  database.insert("rows", "bad", b"text").unwrap() |> ignore
  assert_true(observed_scan_body_text(database.legacy_handle()))
  database.insert("rows", "B", b"BBB").unwrap() |> ignore
  database.insert("rows", "é", b"e").unwrap() |> ignore
  let targets : Array[NativeJournalBatchTarget] = [
    { namespace_name: "rows", key: "B", max_body_bytes: 8L, },
    { namespace_name: "rows", key: "bad", max_body_bytes: 8L, },
    { namespace_name: "rows", key: "é", max_body_bytes: 8L, },
  ]
  guard native_test_batch(database, targets, [], 84L)
    is NativeJournalBatchRows(rows) else {
    fail("malformed body must retain the valid prefix")
  }
  assert_eq(rows.length(), 2)
  assert_true(rows[0] is Ok(Some({ revision: 0L, body: b"BBB", })))
  assert_true(rows[1] is Err(Physical("invalid stored journal record")))
  assert_true(
    native_test_batch(database, targets, [], 83L)
    is NativeJournalBatchResponseTooSmall(84L),
  )
  database.close_checked().unwrap()
}

///|
test "native Journal batch preserves original busy and closed refusals before SQL" {
  let (library, _, root) = existing_database_fixture()
  let database = library
    .open_database(root + "/journal-batch-refusal.sqlite3", 256L)
    .unwrap()
  let targets : Array[NativeJournalBatchTarget] = [
    { namespace_name: "rows", key: "selected", max_body_bytes: 8L, },
  ]
  database.insert("rows", "selected", b"original").unwrap() |> ignore
  assert_true(
    native_test_batch(database, targets, [], 64L)
    is NativeJournalBatchRows([Ok(Some({ revision: 0L, body: b"original", }))]),
  )
  assert_true(database.journal_batch_issue(261) is Busy)
  assert_true(database.journal_batch_issue(262) is Busy)
  assert_true(database.journal_batch_issue(10) is Physical(_))
  database.fence_transactions()
  let before = batch_sql_counter(1)
  assert_true(
    database.read_original_journal_batch(targets, [], 64L, 16L, 32L)
    is Err(Busy),
  )
  database.close_checked().unwrap()
  assert_true(
    database.read_original_journal_batch(targets, [], 64L, 16L, 32L)
    is Err(DatabaseClosed),
  )
  if @env.get_env_var("ACTQL_NATIVE_TIMINGS") == Some("1") {
    assert_eq(batch_sql_counter(1), before)
  }
}
