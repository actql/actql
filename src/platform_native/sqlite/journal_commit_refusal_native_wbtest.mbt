///|
#cfg(target="native")
test "real refused journal COMMIT stays Unknown after successful rollback" {
  let (library, root, path) = existing_database_fixture()
  let selected = path + "/journal-commit-refusal.sqlite3"
  let database = library.open_database_with_custody(selected, 1024L).unwrap()
  database.insert("original", "saved", b"prior").unwrap() |> ignore
  database.begin_journal_write().unwrap()
  database.insert("original", "candidate", b"uncommitted").unwrap() |> ignore
  assert_eq(state_test_stage_deferred_constraint(database.legacy_handle()), 0)

  guard database.commit_journal_write() is Err(refusal) else {
    fail("the deferred constraint must refuse the original COMMIT")
  }
  assert_true(refusal.primary.step == Commit)
  assert_true(
    refusal.primary.reply == SqlRejected({ primary: 19, extended: 787, }),
  )
  assert_true(refusal.outcome == CommitUnknown)
  assert_true(refusal.cleanup_failure is None)
  assert_true(database.transaction_state() is Ok(NoActiveSqliteTransaction))
  assert_true(database.transaction_fenced())
  assert_true(database.begin_journal_write() is Err(_))

  guard database.prepare_lookup_read().unwrap() is ReadyLookupRead(lookup) else {
    fail("the same connection must admit reconciliation after rollback")
  }
  assert_true(
    lookup.read_with_body_limit("original", "candidate", 1024L) is Err(NotFound),
  )
  assert_eq(
    lookup.read_with_body_limit("original", "saved", 1024L).unwrap().body,
    b"prior",
  )
  lookup.finish().unwrap()
  database.close_checked().unwrap()
  root.close().unwrap()
}
