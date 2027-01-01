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
      () => Err(AuthorizationDenied),
      NoPendingSourceInventory,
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
      Ok(())
    },
    NoPendingSourceInventory,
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
test "First start retains its committed revision across a later Run write" {
  let name = "work-original-start-revision"
  let (database, journal, request) = journal_start_operation_fixture(name)
  defer database.close_checked().unwrap()
  let independent = epoch_test_database(name)
  defer independent.close_checked().unwrap()
  let key = @host.client_request_scope_cid(request)
  let before = database.read("client_runs", key).unwrap()
  let callbacks = Ref(0)
  let start = claim_native_client_retained_work_first_start(journal, request, () => {
    callbacks.val += 1
    if callbacks.val == 3 {
      let row = independent.read("client_runs", key).unwrap()
      guard read_run_record(row).unwrap().physical_start_claimed else {
        abort("Expected the original physical start")
      }
      independent.begin_immediate().unwrap()
      independent
      .compare_exchange("client_runs", key, row.revision, row.body)
      .unwrap()
      |> ignore
      independent.commit().unwrap()
    }
    true
  }).unwrap()
  let after = independent.read("client_runs", key).unwrap()
  assert_eq(start.first_physical_start_revision(), Some(before.revision + 2L))
  assert_eq(start.observed_revision, after.revision)
  assert_eq(after.revision, before.revision + 3L)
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
      Ok(())
    },
    NoPendingSourceInventory,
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
test "Native first start retains a committed Debug park after reservation and reopen" {
  let name = "start-after-debug-park"
  let parked = {
    let (database, journal, request) = journal_start_operation_fixture(name)
    defer database.close_checked().unwrap()
    let independent = epoch_test_database(name)
    defer independent.close_checked().unwrap()
    let key = @host.client_request_scope_cid(request)
    let starts = Ref(0)
    journal.authorization_observer = Some((_, _, _) => starts.val += 1)
    let rechecks = Ref(0)
    let retained = Ref(None)
    let result = claim_native_client_retained_work_first_start(
      journal,
      request,
      () => {
        rechecks.val += 1
        if rechecks.val == 2 {
          let before = independent.read("client_runs", key).unwrap()
          let run = read_run_record(before).unwrap()
          guard run.dispatch_reserved &&
            !run.physical_start_claimed &&
            run.debug_park is None else {
            abort("Expected the original dispatch reservation")
          }
          // Supply the canonical Run row of an entry park at the physical
          // boundary. This case exercises consumption of an existing park.
          let park =
            #|{"expires_at":"2026-10-10T00:01:00.000Z","logical_map_cid":null,"paused_at":"2026-10-10T00:00:01.000Z","step_id":null}
          let wire = @utf8.decode(before.body) catch {
            _ => abort("Expected the canonical Run row")
          }
          let body = @utf8.encode(
            wire.replace(
              old="\"dispatch_reserved\":true",
              new="\"debug_park\":" + park + ",\"dispatch_reserved\":true",
            ),
          )
          let revision = independent
            .compare_exchange("client_runs", key, before.revision, body)
            .unwrap()
          let row = independent.read("client_runs", key).unwrap()
          guard row.revision == revision &&
            row.body == body &&
            read_run_record(row) is Ok({ debug_park: Some(_), .. }) else {
            abort("Expected a committed canonical Debug park")
          }
          retained.val = Some(row)
        }
        true
      },
    )
    assert_true(result is Err(NeedsOriginalReconciliation))
    assert_eq(starts.val, 0)
    assert_eq(rechecks.val, 2)
    let original = retained.val.unwrap()
    let after = database.read("client_runs", key).unwrap()
    assert_eq(after.revision, original.revision)
    assert_eq(after.body, original.body)
    (request, key, original)
  }
  let (request, key, original) = parked
  let reopened = epoch_test_database(name)
  defer reopened.close_checked().unwrap()
  let journal = open_native_client_run_journal(reopened, 8).unwrap()
  assert_false(journal.claim_physical_start(request, true).unwrap())
  let after = reopened.read("client_runs", key).unwrap()
  assert_eq(after.revision, original.revision)
  assert_eq(after.body, original.body)
  let run = read_run_record(after).unwrap()
  assert_true(run.debug_park is Some(_))
  assert_true(run.dispatch_reserved)
  assert_false(run.physical_start_claimed)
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

///|
test "Debug receipt and release of an unstarted park commit together before one physical claim" {
  let name = "debug-entry-receipt"
  let (database, journal, request) = journal_start_operation_fixture(name)
  defer database.close_checked().unwrap()
  let operations = journal_test_operation_access(database, [])
  journal.reserve_dispatch_with_operations(request, true, operations~).unwrap()
  |> ignore
  let key = @host.client_request_scope_cid(request)
  let before = database.read("client_runs", key).unwrap()
  let park =
    #|{"expires_at":"2026-10-10T00:01:00.000Z","logical_map_cid":"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","paused_at":"2026-10-10T00:00:01.000Z","step_id":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}
  let body = @utf8.encode(
    @utf8.decode(before.body).replace(
      old="\"dispatch_reserved\":true",
      new="\"debug_park\":" + park + ",\"dispatch_reserved\":true",
    ),
  )
  let revision = database
    .compare_exchange("client_runs", key, before.revision, body)
    .unwrap()
  let other = epoch_test_database(name)
  defer other.close_checked().unwrap()
  let run = read_run_record(other.read("client_runs", key).unwrap()).unwrap()
  let intent = @host.prepare_client_submitted_intent(
    (
      #|{"executionProfile":"debug","input":{"text":"SELECT 1"},"kind":"aql","parameters":null}
    ),
    4096,
    64,
    8,
  ).unwrap()
  let namespace_name = @publication.run_definition_namespace(run.definition).unwrap()
  let scope = @host.client_request_authority_scope_cid(request)
  let definition = @publication.publication_contract_identity(run.definition)
  let command = @publication.seal_run_evidence_value(
    "control_command",
    (
      $|{"version":"actql-control-command/0.1","operation":"resume","operation_id":"first-step","run_ref":{"namespaceId":"\{namespace_name}","authorityScopeCid":"\{scope}","runDefinitionCid":"\{definition}"},"expected_control_revision":\{revision},"interval":{"until":"step","guards":null}}
    ),
    4096,
    64,
    8,
  ).unwrap()
  let table = "client_run_control_receipts"
  let receipt_key = key + "/" + revision.to_string()
  fn consume(access, current) {
    journal.transaction_with_reads(
      () => {
        journal.consume_debug_entry(
          run, intent, command, "2026-10-10T00:00:02.000Z", current, access,
        )
      },
      reads=Some(operations.reads),
    )
  }
  let revoked = Ref(false)
  let revoke_after_insert = {
    ..operations,
    insert: (table, key, body) => {
      let written = (operations.insert)(table, key, body)
      revoked.val = true
      written
    },
  }
  assert_true(
    consume(revoke_after_insert, () => !revoked.val) is Err(AuthorizationDenied),
  )
  assert_true(revoked.val)
  assert_eq(other.read("client_runs", key).unwrap().body, body)
  assert_true(other.read(table, receipt_key) is Err(NotFound))
  let released = consume(operations, () => true).unwrap()
  let accepted = read_run_record(other.read("client_runs", key).unwrap()).unwrap()
  assert_eq(released.revision, accepted.revision)
  assert_true(released.debug_park is None)
  assert_eq(accepted.revision, revision + 1L)
  assert_true(accepted.debug_park is None)
  assert_false(accepted.physical_start_claimed)
  let receipt = other.read(table, receipt_key).unwrap()
  assert_true(consume(operations, () => true) is Err(_))
  assert_true(journal.claim_physical_start(request, true).unwrap())
  assert_false(journal.claim_physical_start(request, true).unwrap())
  assert_eq(other.read(table, receipt_key).unwrap().body, receipt.body)
}

///|
fn journal_test_two_source_decisions(
  prepared : @host.PreparedClientProgram,
) -> @strategy_view.BoundSourceDecisions {
  let direct = @host.select_client_direct_acquisition_occurrences(
    prepared, 4096,
  ).unwrap()
  let graph = @host.prepared_client_graph(prepared)
  let plans = Array::makei(2, index => {
    let source = @host.prepare_client_source_acquisition(prepared, 0, index).unwrap()
    let owner = @strategy_view.graph_task_owner(graph, 0).unwrap()
    let assessment = @planning.assess_checked_source_pushdown(
      @sourceviews.WholeInputRoute(source),
      owner,
      None,
      {
        work: 4096,
        bindings: 32,
        name_bytes: 1024,
        expression: {
          max_work: 4096,
          max_nodes: 128,
          max_depth: 16,
          max_literal_nodes: 64,
          max_literal_text_bytes: 1024,
        },
      },
    ).unwrap()
    @strategy_view.OriginalRead(source, assessment)
  })
  let bound = @host.plan_client_source_decisions(direct, plans[:], 4096)
    .unwrap()
    .bind()
    .unwrap()
  bound.bound_source_decisions().unwrap()
}

///|
test "first Source start saves the exact checked occurrence inventory in the Run claim" {
  let database = epoch_test_database("work-source-inventory")
  initialize_native_client_run_journal(database).unwrap()
  let journal = open_native_client_run_journal(database, 8).unwrap()
  let checked = whole_publication_task_fixture(true)
  let (request, prepared, compiled, definition) = journal_test_prepared_run(
    checked, "source-inventory-request", "source-inventory-run",
  )
  let _ = journal
    .bind_run(request, prepared, compiled, definition, true)
    .unwrap()
  let decisions = journal_test_two_source_decisions(prepared)
  let scope = @host.client_request_scope_cid(request)
  assert_true(
    journal.lookup(request, true).unwrap()
    is Retained({ source_progress: None, .. }),
  )
  let access = journal_test_operation_access(database, [])
  let (_, _, _, other_definition) = journal_test_run(
    "foreign-source-request", "foreign-source-run",
  )
  assert_true(
    claim_native_client_retained_work_first_start_with_operations(
      journal,
      request,
      () => Ok(()),
      FirstStartSourceInventory(request, other_definition, decisions),
      operations=access,
    )
    is Err(Journal(ForeignRun)),
  )
  assert_true(
    journal.lookup(request, true).unwrap()
    is Retained({ physical_start_claimed: false, source_progress: None, .. }),
  )
  let sources = FirstStartSourceInventory(request, definition, decisions)
  let start = claim_native_client_retained_work_first_start_with_operations(
    journal,
    request,
    () => Ok(()),
    sources,
    operations=access,
  ).unwrap()
  guard journal.lookup(request, true).unwrap() is Retained(record) &&
    record.source_progress is Some(progress) else {
    fail("missing acquired occurrence inventory")
  }
  assert_eq(record.revision, start.first_physical_start_revision().unwrap())
  assert_eq(progress, "[[0,0,null,\"not_started\"],[0,1,null,\"not_started\"]]")
  let original = database.read("client_runs", scope).unwrap()
  assert_true(
    claim_native_client_retained_work_first_start_with_operations(
      journal,
      request,
      () => Ok(()),
      sources,
      operations=access,
    )
    is Err(NeedsOriginalReconciliation),
  )
  let after = database.read("client_runs", scope).unwrap()
  assert_eq((after.revision, after.body), (original.revision, original.body))
  let (late_slot, late_decision) = decisions.direct_entry(1).unwrap()
  let (first_slot, first_decision) = decisions.direct_entry(0).unwrap()
  let late = late_decision.occurrence_address()
  let first = first_decision.occurrence_address()
  assert_true(
    journal.enter_bound_source_acquisition(
      FirstValuesStart({ ..start, origin: ObservedModelTerminal, }),
      decisions,
      late_slot,
      NoSourceReadGrant,
      access,
      () => Ok(()),
    )
    is Err(ForeignRun),
  )
  assert_true(
    journal.enter_bound_source_acquisition(
      FirstValuesStart({
        ..start,
        definition_cid: @publication.publication_contract_identity(
          other_definition,
        ),
      }),
      decisions,
      late_slot,
      NoSourceReadGrant,
      access,
      () => Ok(()),
    )
    is Err(ForeignRun),
  )
  assert_true(
    journal.enter_bound_source_acquisition(
      FirstValuesStart(start),
      decisions,
      late_slot,
      NoSourceReadGrant,
      access,
      () => Err(AuthorizationDenied),
    )
    is Err(AuthorizationDenied),
  )
  let unchanged = database.read("client_runs", scope).unwrap()
  assert_eq(
    (unchanged.revision, unchanged.body),
    (original.revision, original.body),
  )
  let entry = journal
    .enter_bound_source_acquisition(
      FirstValuesStart(start),
      decisions,
      late_slot,
      NoSourceReadGrant,
      access,
      () => Ok(()),
    )
    .unwrap()
  assert_eq(entry.revision, original.revision + 1L)
  assert_eq(entry.address, late)
  assert_eq(entry.ordinal, late_slot)
  assert_eq(
    entry.run_definition_cid,
    @publication.publication_contract_identity(definition),
  )
  let entered = database.read("client_runs", scope).unwrap()
  assert_true(
    journal.enter_bound_source_acquisition(
      FirstValuesStart(start),
      decisions,
      first_slot,
      NoSourceReadGrant,
      access,
      () => Ok(()),
    )
    is Err(ForeignRun),
  )
  start.observed_revision = entry.revision
  assert_true(
    journal.enter_bound_source_acquisition(
      FirstValuesStart(start),
      decisions,
      late_slot,
      NoSourceReadGrant,
      access,
      () => Ok(()),
    )
    is Err(CustodyLost),
  )
  let replayed = database.read("client_runs", scope).unwrap()
  assert_eq(
    (replayed.revision, replayed.body),
    (entered.revision, entered.body),
  )
  guard open_native_client_run_journal(database, 8)
    .unwrap()
    .lookup(request, true)
    .unwrap()
    is Retained(saved) &&
    saved.source_progress is Some(wire) else {
    fail("the reopened Run must retain the one started occurrence")
  }
  let positions = @host.read_client_run_source_progress(
    wire,
    decisions,
    @host.CLIENT_RUN_JOURNAL_BODY_BYTES,
    64,
    (_, _, _) => true,
  ).unwrap()
  assert_true(positions.observe(first) is Ok(NotStarted))
  assert_true(
    positions.observe(late) == Ok(@host.StartedUnconfirmed(entry.revision)),
  )
  let legacy = @utf8.encode(
    @utf8.decode(replayed.body).replace(
      old=",\"source_progress\":" + Json::string(wire).stringify(),
      new="",
    ),
  )
  assert_false(legacy == replayed.body)
  let legacy_revision = database
    .compare_exchange("client_runs", scope, replayed.revision, legacy)
    .unwrap()
  let reopened_database = epoch_test_database("work-source-inventory")
  defer reopened_database.close_checked().unwrap()
  let reopened = open_native_client_run_journal(reopened_database, 8).unwrap()
  assert_true(reopened.lookup(request, true) is Err(CustodyLost))
  let operations = journal_test_operation_access(reopened_database, [])
  assert_true(
    claim_native_client_retained_work_first_start_with_operations(
      reopened,
      request,
      () => Ok(()),
      sources,
      operations~,
    )
    is Err(Journal(CustodyLost)),
  )
  let unchanged = reopened_database.read("client_runs", scope).unwrap()
  assert_eq((unchanged.revision, unchanged.body), (legacy_revision, legacy))
}
