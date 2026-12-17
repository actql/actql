///|
// Actual SystemSQLite and retained Host/Store originals. This diagnoses the
// Journal callback boundary; it is not a selected business supplier fixture.
#cfg(target="native")
test "publisher current joins only the original publication transaction" {
  let (host, request, definition, store) = local_publisher_fixture(
    "publisher-current-snapshot", true,
  )
  let publisher = host
    .bind_run_publisher_with_operations(
      epoch_test_crypto(),
      "operator",
      "cli",
      request,
      definition,
      "publisher-current-snapshot.run.json",
      store,
      operations=standalone_journal_access(host.database),
    )
    .unwrap()
  let journal = host.journal
  let before = journal.lookup(request, publisher.current()).unwrap()
  let calls = Ref(0)
  let current = () => {
    calls.val += 1
    publisher.current_in_mode(true)
  }
  // An ordinary predicate owns one snapshot and returns it normally.
  assert_true(journal.publisher_current_snapshot(current))
  assert_eq(calls.val, 1)
  assert_false(journal.transaction_active)
  // The commit callback's explicit same-Journal fence joins that snapshot.
  let joined = journal
    .transaction(() => {
      journal.publication_read_locked = true
      let valid = journal.publisher_current_snapshot(current)
      journal.publication_read_locked = false
      Ok(valid)
    })
    .unwrap()
  assert_true(joined)
  assert_eq(calls.val, 2)
  // An unrelated active transaction is not permission to join or mutate.
  let unrelated = journal
    .transaction(() => Ok(journal.publisher_current_snapshot(current)))
    .unwrap()
  assert_false(unrelated)
  assert_eq(calls.val, 2)
  // A stale read flag alone cannot stand in for actual transaction custody.
  journal.publication_read_locked = true
  assert_false(journal.publisher_current_snapshot(current))
  journal.publication_read_locked = false
  assert_eq(calls.val, 2)
  guard before is Retained(before) &&
    journal.lookup(request, publisher.current()) is Ok(Retained(after)) else {
    abort("same retained Run")
  }
  assert_eq(before.revision, after.revision)
  host.close().unwrap()
  assert_false(journal.publisher_current_snapshot(current))
  assert_true(store.close().unwrap())
}

///|
// The operation flag supplies no permission or resource ACK. Current Host,
// Store location and target Run still come from the actual legacy fixture.
#cfg(target="native")
test "publisher pure command predicates reuse the operation without replacing CAS transaction custody" {
  let (host, request, definition, store) = local_publisher_fixture(
    "publisher-operation-snapshot", true,
  )
  let publisher = host
    .bind_run_publisher_with_operations(
      epoch_test_crypto(),
      "operator",
      "cli",
      request,
      definition,
      "publisher-operation-snapshot.run.json",
      store,
      operations=standalone_journal_access(host.database),
    )
    .unwrap()
  let journal = host.journal
  let calls : Array[String] = []
  let reads = journal_test_read_access(host.database, calls)
  let current = () => publisher.current_in_mode(true, reads=Some(reads))
  journal.operation_active = true
  for _ in 0..<4 {
    assert_true(journal.publisher_current_snapshot(current, reads=Some(reads)))
  }
  assert_false(
    calls.any(value => {
      value == "begin" || value == "commit" || value == "rollback"
    }),
  )
  // Active command metadata is not evidence that a CAS owns a transaction.
  assert_false(publisher.current_in_owned_transaction())
  journal.publication_read_locked = true
  assert_false(journal.publisher_current_snapshot(current, reads=Some(reads)))
  journal.publication_read_locked = false
  let (owned, unrelated) = journal
    .transaction_with_reads(
      () => {
        Ok(
          (
            publisher.current_in_owned_transaction(),
            journal.publisher_current_snapshot(current, reads=Some(reads)),
          ),
        )
      },
      reads=Some(reads),
    )
    .unwrap()
  assert_true(owned)
  assert_false(unrelated)
  assert_eq(calls.filter(value => value == "begin").length(), 1)
  assert_eq(calls.filter(value => value == "commit").length(), 1)
  journal.operation_active = false
  journal.invalidate_operation_record()
  calls.clear()
  assert_true(journal.publisher_current_snapshot(current, reads=Some(reads)))
  assert_eq(calls.filter(value => value == "begin").length(), 1)
  assert_eq(calls.filter(value => value == "commit").length(), 1)
  journal.fenced = true
  journal.operation_active = true
  assert_false(journal.publisher_current_snapshot(current, reads=Some(reads)))
  journal.operation_active = false
  journal.invalidate_operation_record()
  host.close().unwrap()
  assert_true(store.close().unwrap())
}

///|
test "fixed Journal publisher snapshot joins only the original publication fence" {
  let name = "publisher-snapshot-fixed"
  let (database, cleanup) = open_test_pinned_journal(name)
  defer cleanup()
  let (journal, request, _) = checkpoint_lookup_test_journal(
    name,
    waiting=false,
    database~,
  )
  let before = journal.retained(request).unwrap().unwrap()
  let key = @host.client_request_scope_cid(request)
  let original = database.read("client_runs", key).unwrap()
  let calls : Array[String] = []
  let reads = journal_test_read_access(database, calls)
  let predicates = Ref(0)
  let current = () => {
    predicates.val += 1
    journal.retained(request, reads=Some(reads)) is Ok(Some(run)) &&
    run.revision == before.revision
  }
  let observe = () => {
    journal.publisher_current_snapshot(current, reads=Some(reads))
  }
  let transactions = () => {
    calls.filter(call => {
      call == "begin" || call == "commit" || call == "rollback"
    })
  }

  assert_true(observe())
  assert_eq(transactions(), ["begin", "commit"])
  calls.clear()
  journal.operation_active = true
  assert_true(observe())
  assert_eq(transactions(), [])
  journal.operation_active = false
  journal.invalidate_operation_record()

  let (unrelated, joined) = journal
    .transaction_with_reads(
      () => {
        let unrelated = observe()
        journal.publication_read_locked = true
        let joined = observe()
        journal.publication_read_locked = false
        Ok((unrelated, joined))
      },
      reads=Some(reads),
    )
    .unwrap()
  assert_false(unrelated)
  assert_true(joined)
  assert_eq(transactions(), ["begin", "commit"])
  calls.clear()

  journal.publication_read_locked = true
  assert_false(observe())
  journal.publication_read_locked = false
  journal.operation_active = true
  journal.fenced = true
  assert_false(observe())
  assert_eq(transactions(), [])
  assert_eq(predicates.val, 3)
  let after = database.read("client_runs", key).unwrap()
  assert_eq(after.revision, original.revision)
  assert_eq(after.body, original.body)
  database.close_checked().unwrap()
}
