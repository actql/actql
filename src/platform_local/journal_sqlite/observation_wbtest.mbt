///|
#cfg(target="js")
test "observation custody uses the original Write and preserves signed 64-bit totals" {
  let root = new_pager_fixture()
  defer close_pager_fixture(root)
  let path = root + "/journal.sqlite3"
  let journal = LocalJournalSqlite::open(path, true, 100).unwrap()
  defer journal.close()
  let key : @host_sqlite.NativeJournalObservationKey = {
    namespace_id: "original",
    authority_scope_cid: "sha256:" + "a".repeat(64),
    definition_cid: "sha256:" + "b".repeat(64),
  }
  let budget : @host_sqlite.NativeJournalObservationBudget = {
    request_id: "request",
    scope: "local",
    revision: "revision",
    context: None,
    records: 0L,
    bytes: 0L,
    owner_fact: None,
  }
  assert_true(
    journal.insert_observation_budget(key, budget, 1) is Err(WriteUnavailable),
  )
  assert_true(journal.transaction_step(@host.BeginImmediate).result is Ok(_))
  journal.initialize_combined_catalog().unwrap()
  assert_true(journal.insert_observation_budget(key, budget, 1).unwrap())
  assert_false(journal.insert_observation_budget(key, budget, 1).unwrap())
  assert_false(
    journal
    .insert_observation_budget(
      { ..key, definition_cid: "sha256:" + "c".repeat(64), },
      budget,
      1,
    )
    .unwrap(),
  )
  assert_true(journal.transaction_step(@host.Commit).result is Ok(_))
  assert_true(
    journal.charge_observation_budget(key, 1L, None) is Err(WriteUnavailable),
  )
  assert_true(journal.transaction_step(@host.BeginImmediate).result is Ok(_))
  assert_true(journal.charge_observation_budget(key, 37L, None).unwrap())
  assert_true(journal.transaction_step(@host.Rollback).result is Ok(_))
  assert_true(journal.transaction_step(@host.BeginImmediate).result is Ok(_))
  assert_eq(journal.read_observation_budget(key).unwrap().unwrap().bytes, 0L)
  assert_true(
    journal
    .charge_observation_budget(key, 2147483665L, Some("succeeded;1;0;1"))
    .unwrap(),
  )
  assert_true(journal.transaction_step(@host.Commit).result is Ok(_))
  journal.close()
  let reopened = LocalJournalSqlite::open(path, false, 100).unwrap()
  defer reopened.close()
  assert_true(reopened.transaction_step(@host.BeginImmediate).result is Ok(_))
  let saved = reopened.read_observation_budget(key).unwrap().unwrap()
  assert_eq(saved.records, 1L)
  assert_eq(saved.bytes, 2147483665L)
  assert_eq(saved.owner_fact, Some("succeeded;1;0;1"))
  assert_true(reopened.transaction_step(@host.Rollback).result is Ok(_))
}
