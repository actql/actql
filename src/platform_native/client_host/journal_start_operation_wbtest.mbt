///|
// Actual Journal transactions with observed routing. No installed physical
// scope, business capacity or authority is supplied by this diagnostic.
fn journal_start_operation_fixture(
  name : String,
) -> (@sqlite.Database, NativeClientRunJournal, @host.ClientRequestIdentity) {
  let database = epoch_test_database(name)
  initialize_native_client_run_journal(database).unwrap()
  let journal = open_native_client_run_journal(database, 8).unwrap()
  let (request, prepared, compiled, definition) = journal_test_run(
    name + "-request",
    name + "-run",
  )
  journal.bind_run(request, prepared, compiled, definition, true).unwrap()
  |> ignore
  (database, journal, request)
}

///|
test "Work original routing retains first-start order and does not replace the physical claim" {
  let (database, journal, request) = journal_start_operation_fixture(
    "work-original-route",
  )
  let calls : Array[String] = []
  let operations = journal_test_operation_access(database, calls)
  let callbacks = Ref(0)
  let starts : Array[(String, String, String)] = []
  journal.authorization_observer = Some((namespace_id, scope, definition) => {
    starts.push((namespace_id, scope, definition))
  })
  assert_true(
    claim_native_client_retained_work_first_start_with_operations(
      journal,
      request,
      () => false,
      operations~,
    )
    is Err(AuthorizationDenied),
  )
  assert_true(starts.is_empty())
  let start = claim_native_client_retained_work_first_start_with_operations(
    journal,
    request,
    () => {
      callbacks.val += 1
      true
    },
    operations~,
  ).unwrap()
  assert_eq(callbacks.val, 3)
  let expected = [
    (
      "local-test",
      @host.client_request_authority_scope_cid(request),
      start.definition_cid,
    ),
  ]
  assert_eq(starts, expected)
  assert_eq(calls.filter(value => value == "begin"), ["begin", "begin", "begin"])
  assert_eq(calls.filter(value => value == "commit"), [
    "commit", "commit", "commit",
  ])
  let key = @host.client_request_scope_cid(request)
  assert_eq(
    calls.filter(value => value == "compare_exchange:client_runs:" + key),
    [
      "compare_exchange:client_runs:" + key,
      "compare_exchange:client_runs:" + key,
    ],
  )
  let original = database.read("client_runs", key).unwrap()
  calls.clear()
  assert_false(
    journal
    .claim_physical_start_with_operations(request, true, operations~)
    .unwrap(),
  )
  assert_false(calls.contains("compare_exchange:client_runs:" + key))
  let after = database.read("client_runs", key).unwrap()
  assert_eq(after.body, original.body)
  assert_eq(after.revision, original.revision)
  assert_eq(starts, expected)
  start.require_current(journal, request, () => true).unwrap()
  database.close_checked().unwrap()
}

///|
test "First start reads an independent cancellation committed after dispatch reservation" {
  let name = "cancel-after-dispatch-reservation"
  let (database, journal, request) = journal_start_operation_fixture(name)
  defer database.close_checked().unwrap()
  let cancelling_database = epoch_test_database(name)
  defer cancelling_database.close_checked().unwrap()
  let cancelling = open_native_client_run_journal(cancelling_database, 8).unwrap()
  let calls : Array[String] = []
  let operations = journal_test_operation_access(database, calls)
  let rechecks = Ref(0)
  journal.operation_active = true
  let first = claim_native_client_retained_work_first_start_with_operations(
    journal,
    request,
    () => {
      rechecks.val += 1
      if rechecks.val == 2 {
        guard cancelling.lookup(request, true) is Ok(Retained(original)) else {
          abort("missing reserved Run")
        }
        guard original.dispatch_reserved && !original.physical_start_claimed else {
          abort("the producer must only have reserved dispatch")
        }
        let outcome = cancelling
          .cancellation_test_operation(
            request,
            "local-test",
            "cancel-before-compute",
            original.revision.to_int(),
            () => true,
            () => false,
          )
          .unwrap()
        guard outcome.action is @host.AcceptCancellation else {
          abort("the independent cancellation was not accepted")
        }
      }
      true
    },
    operations~,
  )
  assert_true(first is Err(CancelledBeforeStart))
  guard cancelling.lookup(request, true) is Ok(Retained(original)) else {
    fail("missing cancelled Run")
  }
  assert_true(original.cancellation_requested())
  assert_false(original.physical_start_claimed)
  let key = @host.client_request_scope_cid(request)
  assert_eq(
    calls.filter(call => call == "compare_exchange:client_runs:" + key).length(),
    1,
  )
  journal.operation_active = false
}

///|
test "Work original routing rolls back an observed start CAS when its original operation refuses" {
  let (database, journal, request) = journal_start_operation_fixture(
    "work-original-rollback",
  )
  let key = @host.client_request_scope_cid(request)
  let before = database.read("client_runs", key).unwrap()
  let calls : Array[String] = []
  let observed = Ref(false)
  let access : NativeClientJournalOperationAccess = {
    ..journal_test_operation_access(database, calls),
    compare_exchange: (table, key, revision, body) => {
      database.compare_exchange(table, key, revision, body).unwrap() |> ignore
      observed.val = true
      Err(@sqlite.Busy)
    },
  }
  assert_true(
    journal.reserve_dispatch_with_operations(request, true, operations=access)
    is Err(Physical(@sqlite.Busy)),
  )
  assert_true(observed.val)
  assert_eq(calls[calls.length() - 1], "rollback")
  let after = database.read("client_runs", key).unwrap()
  assert_eq(after.body, before.body)
  assert_eq(after.revision, before.revision)
  assert_true(
    journal.lookup_with_reads(request, true, reads=Some(access.reads))
    is Ok(Retained(_)),
  )
  database.close_checked().unwrap()
}

///|
#cfg(target="native")
test "Work original routing retains a committed lost start reply as Unknown without a replacement claim" {
  let (database, journal, request) = journal_start_operation_fixture(
    "work-original-unknown",
  )
  journal
  .reserve_dispatch_with_operations(
    request,
    true,
    operations=standalone_journal_access(journal.database),
  )
  .unwrap()
  |> ignore
  let calls : Array[String] = []
  let ordinary = journal_test_read_access(database, calls)
  let reads : NativeClientJournalReadAccess = {
    ..ordinary,
    transaction: operation => {
      if operation is JournalCommit {
        calls.push("commit-lost")
        client_test_fail_commit_reply(database, 1)
        operation.observe(database)
      } else {
        (ordinary.transaction)(operation)
      }
    },
  }
  let access = { ..journal_test_operation_access(database, calls), reads, }
  assert_true(
    journal.claim_physical_start_with_operations(
      request,
      true,
      operations=access,
    )
    is Err(JournalStepFailed(step, None)) &&
    journal_test_original_commit_failure(step, true),
  )
  assert_true(journal.fenced)
  assert_true(database.transaction_fenced())
  let original = database
    .read("client_runs", @host.client_request_scope_cid(request))
    .unwrap()
  assert_true(read_run_record(original).unwrap().physical_start_claimed)
  calls.clear()
  assert_true(
    journal.claim_physical_start_with_operations(
      request,
      true,
      operations=access,
    )
    is Err(Fenced),
  )
  assert_eq(calls, [])
  let after = database
    .read("client_runs", @host.client_request_scope_cid(request))
    .unwrap()
  assert_eq(after.body, original.body)
  assert_eq(after.revision, original.revision)
  database.close_checked().unwrap()
}
