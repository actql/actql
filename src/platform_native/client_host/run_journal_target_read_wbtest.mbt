///|
test "ordinary Run open and target lookup do not inspect unrelated history" {
  let database = epoch_test_database("journal-target-reads")
  initialize_native_client_run_journal(database).unwrap()
  let journal = open_native_client_run_journal(database, 8).unwrap()
  let (request, prepared, compiled, definition) = journal_test_run(
    "target-request", "target-run",
  )
  let expected = journal
    .bind_run(request, prepared, compiled, definition, true)
    .unwrap()
  // These are unrelated records, not the selected original's custody. An
  // explicit integrity inventory can still diagnose them independently.
  database.insert("client_runs", "unrelated", b"{}").unwrap() |> ignore
  database
  .insert("client_effect_custody", "unrelated", b"invalid historic effect")
  .unwrap()
  |> ignore
  let calls : Array[String] = []
  let reads = journal_test_read_access(database, calls)
  let reopened = open_native_client_run_journal_with_reads(
    database,
    8,
    reads=Some(reads),
  ).unwrap()
  assert_true(calls.contains("fenced"))
  assert_eq(calls.filter(value => value != "fenced"), [
    "run-definition-schema", "read:client_run_custody:issued",
  ])
  calls.clear()
  let actual = reopened
    .lookup_with_reads(request, true, reads=Some(reads))
    .unwrap()
  guard actual is Retained(actual) else { fail("missing selected Run") }
  assert_eq(actual.revision, expected.revision)
  // Cheap actual-handle lifetime checks are not durable-row admission. Count
  // each required row/transaction once without prescribing getter cadence.
  assert_true(calls.contains("fenced"))
  assert_eq(calls.filter(value => value != "fenced"), [
    "begin",
    "read:client_run_custody:issued",
    "read:client_runs:" + @host.client_request_scope_cid(request),
    "read-bounded:client_effect_custody:" +
    @host.client_request_scope_cid(request),
    "commit",
  ])
  assert_true(run_journal_custody(database, 8) is Err(CustodyLost))
  // Selected corruption still refuses, and the transaction rolls back.
  let key = @host.client_request_scope_cid(request)
  let row = database.read("client_runs", key).unwrap()
  database.compare_exchange("client_runs", key, row.revision, b"{}").unwrap()
  |> ignore
  calls.clear()
  assert_true(
    reopened.lookup_with_reads(request, true, reads=Some(reads))
    is Err(CustodyLost),
  )
  assert_eq(calls[calls.length() - 1], "rollback")
  database.close_checked().unwrap()
}

///|
test "ordinary target lookup preserves selected Effect witness and issuance rollback refusal" {
  let database = epoch_test_database("journal-target-witness")
  initialize_native_client_run_journal(database).unwrap()
  let journal = open_native_client_run_journal(database, 8).unwrap()
  let (request, prepared, compiled, definition) = journal_test_run(
    "witness-request", "witness-run",
  )
  journal.bind_run(request, prepared, compiled, definition, true).unwrap()
  |> ignore
  database
  .insert(
    "client_effect_custody",
    @host.client_request_scope_cid(request),
    b"foreign witness",
  )
  .unwrap()
  |> ignore
  assert_true(journal.lookup(request, true) is Err(CustodyLost))
  let issued = database.read("client_run_custody", "issued").unwrap()
  database
  .compare_exchange("client_run_custody", "issued", issued.revision, b"0")
  .unwrap()
  |> ignore
  assert_true(open_native_client_run_journal(database, 8) is Err(CustodyLost))
  database.close_checked().unwrap()
}

///|
test "same Journal snapshot reuses its admitted Run and invalidates on mutation and frame end" {
  let database = epoch_test_database("journal-snapshot-admission")
  initialize_native_client_run_journal(database).unwrap()
  let journal = open_native_client_run_journal(database, 8).unwrap()
  let (request, prepared, compiled, definition) = journal_test_run(
    "snapshot-request", "snapshot-run",
  )
  journal.bind_run(request, prepared, compiled, definition, true).unwrap()
  |> ignore
  let (first, again) = journal
    .transaction(() => {
      let first = journal.retained(request).unwrap().unwrap()
      let again = journal.retained(request).unwrap().unwrap()
      Ok((first, again))
    })
    .unwrap()
  assert_true(physical_equal(first, again))
  assert_true(journal.admitted_record is None)
  let later = journal.lookup(request, true).unwrap()
  guard later is Retained(later) else { fail("missing original") }
  assert_false(physical_equal(first, later))
  let failed : Result[Unit, NativeClientRunJournalIssue] = journal.transaction(() => {
    let original = journal.retained(request).unwrap().unwrap()
    database
    .compare_exchange(
      "client_runs",
      @host.client_request_scope_cid(request),
      original.revision,
      b"{}",
    )
    .unwrap()
    |> ignore
    match journal.retained(request) {
      Err(issue) => Err(issue)
      Ok(_) => Ok(())
    }
  })
  assert_true(failed is Err(CustodyLost))
  assert_true(journal.admitted_record is None)
  guard journal.lookup(request, true).unwrap() is Retained(restored) else {
    fail("rollback lost original")
  }
  assert_eq(restored.revision, first.revision)
  database.close_checked().unwrap()
}

///|
test "fresh Run binding uses its local issuance and physical uniqueness without inventory" {
  let database = epoch_test_database("journal-local-append")
  initialize_native_client_run_journal(database).unwrap()
  let journal = open_native_client_run_journal(database, 8).unwrap()
  // Valid SQLite JSON is deliberately not a valid typed Run original. NULL in
  // the index cannot substitute for selected row admission or a history audit.
  database.insert("client_runs", "unrelated", b"{}").unwrap() |> ignore
  database
  .insert("client_effect_custody", "unrelated", b"unrelated effect")
  .unwrap()
  |> ignore
  let (request, _, _, definition) = journal_test_run(
    "local-append", "local-append-run",
  )
  let calls : Array[String] = []
  let operations = journal_test_operation_access(database, calls)
  journal
  .transaction_with_reads(
    () => journal.bind_run_locked(request, definition, operations~),
    reads=Some(operations.reads),
  )
  .unwrap()
  |> ignore
  assert_false(calls.any(value => value.has_prefix("scan:")))
  assert_eq(
    calls.filter(value => value == "read:client_run_custody:issued").length(),
    1,
  )
  assert_eq(
    calls.filter(value => value.has_prefix("insert:client_runs:")).length(),
    1,
  )
  assert_eq(database.read("client_run_custody", "issued").unwrap().body, b"1")
  assert_true(run_journal_custody(database, 8) is Err(CustodyLost))
  database.close_checked().unwrap()
}

///|
test "actual duplicate definition rejection rolls back the Run issuance CAS" {
  let database = epoch_test_database("journal-duplicate-rollback")
  initialize_native_client_run_journal(database).unwrap()
  let journal = open_native_client_run_journal(database, 8).unwrap()
  let (request, prepared, compiled, definition) = journal_test_run(
    "duplicate-first", "duplicate-run",
  )
  journal.bind_run(request, prepared, compiled, definition, true).unwrap()
  |> ignore
  let (next, _, _, _) = journal_test_run("duplicate-next", "different-run")
  let calls : Array[String] = []
  let operations = journal_test_operation_access(database, calls)
  assert_true(
    journal.transaction_with_reads(
      () => journal.bind_run_locked(next, definition, operations~),
      reads=Some(operations.reads),
    )
    is Err(ForeignRun),
  )
  assert_true(calls.contains("compare_exchange:client_run_custody:issued"))
  assert_true(
    calls.contains("insert:client_runs:" + @host.client_request_scope_cid(next)),
  )
  assert_eq(calls[calls.length() - 1], "rollback")
  assert_eq(database.read("client_run_custody", "issued").unwrap().body, b"1")
  assert_true(
    database.read("client_runs", @host.client_request_scope_cid(next))
    is Err(@sqlite.NotFound),
  )
  guard journal.lookup(request, true).unwrap() is Retained(original) else {
    fail("original Run lost")
  }
  assert_eq(original.revision, 0L)
  database.close_checked().unwrap()
}

///|
test "selected definition replacement uses the same Run CAS and actual unique constraint" {
  let database = epoch_test_database("journal-definition-replacement")
  initialize_native_client_run_journal(database).unwrap()
  let journal = open_native_client_run_journal(database, 8).unwrap()
  let (request, prepared, compiled, definition) = journal_test_run(
    "definition-first", "first-definition",
  )
  let original = journal
    .bind_run(request, prepared, compiled, definition, true)
    .unwrap()
  let (other, prepared, compiled, other_definition) = journal_test_run(
    "definition-other", "other-definition",
  )
  journal.bind_run(other, prepared, compiled, other_definition, true).unwrap()
  |> ignore
  let calls : Array[String] = []
  let operations = journal_test_operation_access(database, calls)
  assert_true(
    journal.transaction_with_reads(
      () => {
        journal.save_with_operations(
          { ..original, definition: other_definition, },
          operations~,
        )
      },
      reads=Some(operations.reads),
    )
    is Err(Physical(@sqlite.Collision)),
  )
  assert_eq(
    calls
    .filter(value => {
      value ==
      "compare_exchange:client_runs:" + @host.client_request_scope_cid(request)
    })
    .length(),
    1,
  )
  assert_eq(calls[calls.length() - 1], "rollback")
  guard journal.lookup(request, true).unwrap() is Retained(restored) else {
    fail("original Run lost")
  }
  assert_eq(restored.revision, original.revision)
  assert_eq(
    @publication.publication_contract_identity(restored.definition),
    @publication.publication_contract_identity(definition),
  )
  let (_, _, _, replacement) = journal_test_run(
    "definition-first", "new-definition",
  )
  calls.clear()
  let next = journal
    .transaction_with_reads(
      () => {
        journal.save_with_operations(
          { ..restored, definition: replacement, },
          operations~,
        )
      },
      reads=Some(operations.reads),
    )
    .unwrap()
  assert_eq(next.revision, original.revision + 1L)
  assert_false(calls.any(value => value.has_prefix("scan:")))
  database.close_checked().unwrap()
}

///|
test "acknowledged control CAS retains the same typed Run originals within the operation" {
  let database = epoch_test_database("journal-control-original-reuse")
  initialize_native_client_run_journal(database).unwrap()
  let journal = open_native_client_run_journal(database, 8).unwrap()
  let (request, prepared, compiled, definition) = journal_test_run(
    "control-request", "control-run",
  )
  journal.operation_active = true
  journal.bind_run(request, prepared, compiled, definition, true).unwrap()
  |> ignore
  let original = journal.lookup(request, true).unwrap()
  guard original is Retained(original) else { fail("missing original") }
  assert_true(physical_equal(original.request, request))
  assert_true(physical_equal(original.definition, definition))
  let (next, observed) = journal
    .transaction(() => {
      let next = journal.save({ ..original, dispatch_reserved: true, }).unwrap()
      Ok((next, journal.retained(request).unwrap().unwrap()))
    })
    .unwrap()
  assert_true(physical_equal(next, observed))
  assert_true(physical_equal(next.request, original.request))
  assert_true(physical_equal(next.definition, original.definition))
  let (started, observed) = journal
    .transaction(() => {
      let started = journal
        .save({
          ..next,
          physical_start_claimed: true,
          source_progress: Some("[]"),
        })
        .unwrap()
      Ok((started, journal.retained(request).unwrap().unwrap()))
    })
    .unwrap()
  assert_true(physical_equal(started, observed))
  assert_eq(started.revision, original.revision + 2L)
  assert_true(started.physical_start_claimed)
  let row = database
    .read("client_runs", @host.client_request_scope_cid(request))
    .unwrap()
  assert_eq(row.body, run_record_body(started).unwrap())
  assert_eq(row.revision, started.revision)
  journal.operation_active = false
  journal.invalidate_operation_record()
  assert_true(journal.operation_run_identity is None)
  guard journal.lookup(request, true).unwrap() is Retained(fresh) else {
    fail("missing committed original")
  }
  assert_false(physical_equal(started, fresh))
  assert_true(fresh.physical_start_claimed)
  database.close_checked().unwrap()
}

///|
test "changed Run metadata and invalid control shape do not inherit a typed original" {
  let database = epoch_test_database("journal-control-changed-original")
  initialize_native_client_run_journal(database).unwrap()
  let journal = open_native_client_run_journal(database, 8).unwrap()
  let (request, prepared, compiled, definition) = journal_test_run(
    "changed", "changed-run",
  )
  let original = journal
    .bind_run(request, prepared, compiled, definition, true)
    .unwrap()
  let (_, _, _, replacement) = journal_test_run("changed", "replacement-run")
  assert_false(
    run_record_originals_unchanged(original, {
      ..original,
      definition: replacement,
    }),
  )
  assert_false(
    run_record_originals_unchanged(original, {
      ..original,
      publication_policy_originals: Some("{}"),
    }),
  )
  assert_false(
    run_record_originals_unchanged(original, {
      ..original,
      physical_start_claimed: true,
    }),
  )
  journal.operation_active = true
  let (next, admitted, no_original) = journal
    .transaction(() => {
      let next = journal.save({ ..original, definition: replacement, }).unwrap()
      let no_original = journal.admitted_record is None
      Ok((next, journal.retained(request).unwrap().unwrap(), no_original))
    })
    .unwrap()
  assert_true(no_original)
  assert_false(physical_equal(next, admitted))
  assert_true(physical_equal(next.request, admitted.request))
  assert_true(physical_equal(next.definition, admitted.definition))
  assert_eq(
    @publication.publication_contract_identity(admitted.definition),
    @publication.publication_contract_identity(replacement),
  )
  journal.operation_active = false
  journal.invalidate_operation_record()
  database.close_checked().unwrap()
}

///|
test "failed control transaction retires the emitted original before rollback recovery" {
  let database = epoch_test_database("journal-control-rollback")
  initialize_native_client_run_journal(database).unwrap()
  let journal = open_native_client_run_journal(database, 8).unwrap()
  let (request, prepared, compiled, definition) = journal_test_run(
    "rollback", "rollback-run",
  )
  journal.bind_run(request, prepared, compiled, definition, true).unwrap()
  |> ignore
  journal.operation_active = true
  let observed = Ref(false)
  let result : Result[Unit, NativeClientRunJournalIssue] = journal.transaction(() => {
    let original = journal.retained(request).unwrap().unwrap()
    journal.save({ ..original, dispatch_reserved: true, }).unwrap() |> ignore
    observed.val = journal.admitted_record is Some(_)
    Err(CustodyLost)
  })
  assert_true(observed.val)
  assert_true(result is Err(CustodyLost))
  assert_true(journal.admitted_record is None)
  assert_true(journal.operation_run_identity is None)
  guard journal.lookup(request, true).unwrap() is Retained(restored) else {
    fail("rollback lost original")
  }
  assert_false(restored.dispatch_reserved)
  assert_eq(restored.revision, 0L)
  journal.operation_active = false
  journal.invalidate_operation_record()
  database.close_checked().unwrap()
}

///|
#cfg(target="native")
test "lost control COMMIT retires emitted facts and cannot issue another start" {
  let (database, journal, request) = journal_start_operation_fixture(
    "control-commit-lost",
  )
  journal
  .reserve_dispatch_with_operations(
    request,
    true,
    operations=standalone_journal_access(journal.database),
  )
  .unwrap()
  |> ignore
  journal.operation_active = true
  let calls : Array[String] = []
  let ordinary = journal_test_read_access(database, calls)
  let reads : NativeClientJournalReadAccess = {
    ..ordinary,
    transaction: operation => {
      if operation is JournalCommit {
        client_test_fail_commit_reply(database, 1)
        operation.observe(database)
      } else {
        (ordinary.transaction)(operation)
      }
    },
  }
  let operations = { ..journal_test_operation_access(database, calls), reads, }
  assert_true(
    journal.claim_physical_start_with_operations(request, true, operations~)
    is Err(JournalStepFailed(step, None)) &&
    journal_test_original_commit_failure(step, true),
  )
  assert_true(journal.admitted_record is None)
  assert_true(journal.operation_run_identity is None)
  assert_true(journal.fenced)
  assert_true(database.transaction_fenced())
  assert_true(journal.claim_physical_start(request, true) is Err(Fenced))
  let row = database
    .read("client_runs", @host.client_request_scope_cid(request))
    .unwrap()
  assert_true(read_run_record(row).unwrap().physical_start_claimed)
  journal.operation_active = false
  database.close_checked().unwrap()
}

///|
test "fresh File Work observation reads the physical Run without readmitting unchanged bytes" {
  let database = epoch_test_database("journal-fresh-file-run")
  initialize_native_client_run_journal(database).unwrap()
  let journal = open_native_client_run_journal(database, 8).unwrap()
  let other = open_native_client_run_journal(database, 8).unwrap()
  let (request, prepared, compiled, definition) = journal_test_run(
    "fresh-file-request", "fresh-file-run",
  )
  journal.bind_run(request, prepared, compiled, definition, true).unwrap()
  |> ignore
  journal.operation_active = true
  let calls = []
  let reads = journal_test_read_access(database, calls)
  guard journal.lookup_with_reads(request, true, reads=Some(reads)).unwrap()
    is Retained(first) else {
    fail("missing original Run")
  }
  let key = @host.client_request_scope_cid(request)
  for _ in 0..<3 {
    calls.clear()
    guard journal
      .lookup_with_reads(
        request,
        true,
        reads=Some(reads),
        observe_fresh_run=true,
      )
      .unwrap()
      is Retained(again) else {
      fail("missing fresh Run")
    }
    assert_true(physical_equal(first, again))
    assert_eq(
      calls.filter(value => value == "read:client_runs:" + key).length(),
      1,
    )
  }
  let changed = other
    .transaction(() => other.save({ ..first, dispatch_reserved: true, }))
    .unwrap()
  guard journal
    .lookup_with_reads(request, true, reads=Some(reads), observe_fresh_run=true)
    .unwrap()
    is Retained(observed) else {
    fail("missing changed Run")
  }
  assert_eq(observed.revision, changed.revision)
  assert_true(observed.dispatch_reserved)
  assert_false(physical_equal(first, observed))
  database
  .compare_exchange("client_runs", key, observed.revision, b"{}")
  .unwrap()
  |> ignore
  assert_true(
    journal.lookup_with_reads(
      request,
      true,
      reads=Some(reads),
      observe_fresh_run=true,
    )
    is Err(CustodyLost),
  )
  assert_true(journal.operation_record is None)
  assert_true(journal.admitted_record is None)
  database.close_checked().unwrap()
}

///|
#cfg(target="js")
test "fresh File Work matches the admitted bytes through the same Journal Read" {
  let name = "journal-fresh-file-exact-run"
  let database = epoch_test_database(name)
  defer database.close_checked().unwrap()
  initialize_native_client_run_journal(database).unwrap()
  let peer_database = epoch_test_database(name)
  defer peer_database.close_checked().unwrap()
  let journal = open_native_client_run_journal(database, 8).unwrap()
  let peer = open_native_client_run_journal(peer_database, 8).unwrap()
  let (request, prepared, compiled, definition) = journal_test_run(
    "fresh-file-exact-request", "fresh-file-exact-run",
  )
  journal.bind_run(request, prepared, compiled, definition, true).unwrap()
  |> ignore
  journal.operation_active = true
  let calls = []
  let matches = Ref(0)
  let key = @host.client_request_scope_cid(request)
  let reads = {
    ..journal_test_read_access(database, calls),
    match_run_row: Some(row => {
      matches.val += 1
      guard row.key == key else { return Err(@sqlite.Collision) }
      database.match_local_journal_singleton(
        "client_runs",
        row.key,
        row.revision,
        row.body,
      )
    }),
  }
  guard journal.lookup_with_reads(request, true, reads=Some(reads)).unwrap()
    is Retained(first) else {
    fail("missing original Run")
  }
  let read = "read:client_runs:" + key
  assert_eq(calls.filter(value => value == read).length(), 1)
  calls.clear()
  for _ in 0..<3 {
    guard journal
      .lookup_with_reads(
        request,
        true,
        reads=Some(reads),
        observe_fresh_run=true,
      )
      .unwrap()
      is Retained(again) else {
      fail("missing exact Run")
    }
    assert_true(physical_equal(first, again))
  }
  assert_eq(matches.val, 3)
  assert_false(calls.contains(read))
  assert_true(
    journal.lookup_with_reads(
      request,
      false,
      reads=Some(reads),
      observe_fresh_run=true,
    )
    is Err(AuthorizationDenied),
  )
  assert_eq(matches.val, 3)
  let changed = peer
    .transaction(() => peer.save({ ..first, dispatch_reserved: true, }))
    .unwrap()
  guard journal
    .lookup_with_reads(request, true, reads=Some(reads), observe_fresh_run=true)
    .unwrap()
    is Retained(observed) else {
    fail("missing changed Run")
  }
  assert_eq(matches.val, 4)
  assert_eq(calls.filter(value => value == read).length(), 1)
  assert_eq(observed.revision, changed.revision)
  assert_true(observed.dispatch_reserved)
  assert_false(physical_equal(first, observed))
}

///|
test "Effect progress funds the live index once and each append before retention" {
  let charges = []
  let observe = Some((retained : Int64, execution : Int64, raw : Int64) => {
    charges.push((retained, execution, raw))
    Ok(())
  })
  prepare_native_effect_ledger_progress(observe, 0, 1000, 500, opening=true).unwrap()
  prepare_native_effect_ledger_progress(observe, 1000, 2, 0).unwrap()
  prepare_native_effect_ledger_progress(observe, 5000, 2, 0).unwrap()
  prepare_native_effect_ledger_progress(observe, 5002, 0, 1).unwrap()
  assert_eq(charges.length(), 4)
  assert_true(charges[0].0 > charges[1].0 && charges[3].0 > 0L)
  assert_true(charges[1].0 > 0L && charges[1].0 == charges[2].0)
  assert_true(charges.all(q => q.1 >= q.0 && q.2 >= 0L))
  let one_short = charges[2].1 - 1L
  assert_true(
    prepare_native_effect_ledger_progress(
      Some((_, peak, _) => {
        if peak > one_short {
          Err(CapacityExceeded)
        } else {
          Ok(())
        }
      }),
      5000,
      2,
      0,
    )
    is Err(CapacityExceeded),
  )
}
