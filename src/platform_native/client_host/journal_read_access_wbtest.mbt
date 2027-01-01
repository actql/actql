///|
// Observe routing around real SQLite operations. This fixture supplies no
// installed pair, scope transition, normal profile or permission evidence.
fn journal_test_read_access(
  database : @sqlite.Database,
  calls : Array[String],
) -> NativeClientJournalReadAccess {
  {
    before_submitted_decode: None,
    run_read_ownership: Standalone,
    before_run_decode: None,
    before_metadata_construction: None,
    try_metadata_construction: None,
    database,
    fenced: () => {
      calls.push("fenced")
      database.transaction_fenced()
    },
    fence: () => {
      calls.push("fence")
      database.fence_transactions()
    },
    read: (table_name, key) => {
      calls.push("read:" + table_name + ":" + key)
      database.read(table_name, key)
    },
    read_bounded: (table_name, key, maximum) => {
      calls.push("read-bounded:" + table_name + ":" + key)
      database.read_with_body_limit(table_name, key, maximum)
    },
    match_run_row: None,
    observe_scan_body_extent: (table_name, cursor) => {
      calls.push("scan-extent:" + table_name + ":" + cursor)
      database.observe_scan_body_extent(table_name, cursor)
    },
    scan: (table_name, cursor) => {
      calls.push("scan:" + table_name + ":" + cursor)
      database.scan_after(table_name, cursor)
    },
    read_evidence_schema: () => {
      calls.push("read-evidence-schema")
      database.client_read_evidence_schema()
    },
    run_definition_schema: () => {
      calls.push("run-definition-schema")
      database.client_run_definition_schema()
    },
    run_definition_key: definition_cid => {
      calls.push("run-definition-key:" + definition_cid)
      database.client_run_definition_key(definition_cid)
    },
    schema: () => {
      calls.push("schema")
      database.submitted_name_schema()
    },
    read_effect_data_version: () => {
      calls.push("data-version")
      database.read_effect_data_version()
    },
    _observed_census: () => {
      calls.push("census")
      database.submitted_name_census()
    },
    transaction: operation => {
      calls.push(
        match operation {
          JournalReadBegin => "read begin"
          JournalBegin => "begin"
          JournalCommit
          | JournalCommitWithOriginalRollback
          | JournalCommitForDelivery(_) => "commit"
          JournalRollback => "rollback"
        },
      )
      operation.observe(database)
    },
  }
}

///|
#cfg(target="js")
test "pinned Journal exact guards borrow the row only when key revision and bytes match" {
  let database = epoch_test_database("journal-exact-current")
  defer database.close_checked().unwrap()
  initialize_native_client_run_journal(database).unwrap()
  let scope = "guard"
  let key = "run"
  let body = b"original"
  let revision = database.insert(scope, key, body).unwrap()
  let original : @host.ClientJournalPhysicalExactRow = {
    namespace_name: scope,
    row: { key, revision, body, },
  }
  assert_true(database.match_original_journal_rows([original]).unwrap())
  for
    different in [
      { ..original.row, body: b"physical", },
      { ..original.row, revision: revision + 1L, },
      { ..original.row, key: "missing", },
    ] {
    let guard_row = { ..original, row: different, }
    assert_false(database.match_original_journal_rows([guard_row]).unwrap())
    assert_false(
      database.match_original_journal_rows([original, guard_row]).unwrap(),
    )
  }
  assert_true(database.match_original_journal_rows([original]).unwrap())
}

///|
#cfg(target="js")
test "routed delivery commits one exact terminal successor to the pinned SQLite Journal" {
  let name = "journal-routed-delivery-terminal"
  let database = epoch_test_database(name)
  defer database.close_checked().unwrap()
  initialize_native_client_run_journal(database).unwrap()
  let journal = open_native_client_run_journal(database, 8).unwrap()
  let peer = epoch_test_database(name)
  defer peer.close_checked().unwrap()
  assert_true(database.uses_pinned_local_journal())
  let head : @host.ClientJournalPhysicalExactRow = {
    namespace_name: @publication.PUBLICATION_STORE_DELIVERY_HEAD_NAMESPACE,
    row: @host.ClientJournalPhysicalRow::{
      key: "attempt",
      revision: 0L,
      body: b"streaming",
    },
  }
  let contracts = @publication.PUBLICATION_STORE_CONTRACT_NAMESPACE
  let plan : @host.ClientJournalPhysicalWritePlan = {
    guards: [head],
    mutations: [
      {
        target: { namespace_name: contracts, key: "receipt", },
        expected_revision: None,
        body: b"receipt",
      },
      {
        target: { namespace_name: contracts, key: "terminal", },
        expected_revision: None,
        body: b"succeeded",
      },
      {
        target: { namespace_name: head.namespace_name, key: head.row.key, },
        expected_revision: Some(0L),
        body: b"succeeded",
      },
    ],
    exact_replacement: None,
  }
  database.begin_immediate().unwrap()
  assert_eq(
    database.insert(head.namespace_name, head.row.key, head.row.body).unwrap(),
    0L,
  )
  database.commit().unwrap()
  let snapshot = (source : @sqlite.Database) => {
    plan.mutations.map(change => {
      let row = source
        .read(change.target.namespace_name, change.target.key)
        .unwrap()
      (row.revision, row.body)
    })
  }
  let calls : Array[String] = []
  let original = journal_test_read_access(database, calls)
  let observations = []
  let reads = {
    ..original,
    transaction: step => {
      if step is JournalCommitForDelivery(issued) {
        let before = peer.read(head.namespace_name, head.row.key).unwrap()
        observations.push(
          (
            physical_equal(issued, plan),
            (before.revision, before.body),
            peer.read(contracts, "receipt") is Err(NotFound),
            peer.read(contracts, "terminal") is Err(NotFound),
            snapshot(database),
          ),
        )
      }
      (original.transaction)(step)
    },
  }
  journal
  .transaction_with_commit_policy(
    () => {
      for change in plan.mutations {
        let { namespace_name, key, } = change.target
        let revision = match change.expected_revision {
          None => database.insert(namespace_name, key, change.body)
          Some(previous) =>
            database.compare_exchange(
              namespace_name,
              key,
              previous,
              change.body,
            )
        }
        revision.unwrap() |> ignore
      }
      Ok(())
    },
    reads=Some(reads),
    return_refused_write=false,
    commit_successor=() => Some(plan),
  )
  .unwrap()
  assert_eq(calls, ["fenced", "begin", "commit"])
  let committed = snapshot(peer)
  assert_eq(committed, [
    (0L, b"receipt"),
    (0L, b"succeeded"),
    (1L, b"succeeded"),
  ])
  assert_eq(observations, [
    (true, (head.row.revision, head.row.body), true, true, committed),
  ])
}

///|
test "original epoch routing preserves query order and the same canonical custody refusal" {
  let database = epoch_test_database("journal-routed-epoch")
  let crypto = epoch_test_crypto()
  initialize_native_client_epoch_authority(database, crypto).unwrap()
  let expected = read_epoch_custody(database).unwrap()
  let calls : Array[String] = []
  let reads = journal_test_read_access(database, calls)
  assert_eq(read_epoch_custody(database, reads=Some(reads)).unwrap(), expected)
  assert_eq(calls, [
    "scan:client_submission_epoch:", "scan:client_submission_epoch:authority", "read:client_submission_epoch:authority",
  ])
  database.insert("client_submission_epoch", "foreign", b"unexpected").unwrap()
  |> ignore
  calls.clear()
  assert_true(
    read_epoch_custody(database, reads=Some(reads)) is Err(CustodyLost),
  )
  assert_eq(calls, [
    "scan:client_submission_epoch:", "scan:client_submission_epoch:authority",
  ])
  assert_eq(
    database.read("client_submission_epoch", "foreign").unwrap().body,
    b"unexpected",
  )
  database.close_checked().unwrap()
  crypto.close_checked().unwrap()
}

///|
test "original routed custody retains the same accepted Run and intent and rejects missing census rows" {
  let (database, journal, authority, reference) = submitted_test_setup(
    "journal-routed-custody",
  )
  let (intent, preparation, request, compiled, definition) = submitted_run_test_input(
    reference, "routed-original-run",
  )
  let scope = "sha256:" + "a".repeat(64)
  journal
  .record_submitted_intent(authority, reference, intent, scope, true, 1001.0)
  .unwrap()
  |> ignore
  journal
  .accept_submitted_run(
    authority, reference, preparation, request, compiled, definition, scope, true,
    1002.0,
  )
  .unwrap()
  |> ignore
  let calls : Array[String] = []
  let reads = journal_test_read_access(database, calls)
  assert_true(
    inspect_native_client_custody_rows(database, 8, reads=Some(reads))
    is Ok(Retained),
  )
  assert_true(
    calls.any(value => {
      value == "read:client_runs:" + @host.client_request_scope_cid(request)
    }),
  )
  assert_true(calls.any(value => value == "scan:client_submitted_intents:"))
  assert_eq(run_journal_custody(database, 8, reads=Some(reads)).unwrap().0, 1)
  assert_eq(journal.submitted_intent_custody(reads=Some(reads)).unwrap().0, 1)
  let marker = database.read("client_run_custody", "issued").unwrap()
  database
  .compare_exchange("client_run_custody", "issued", marker.revision, b"2")
  .unwrap()
  |> ignore
  assert_true(
    inspect_native_client_custody_rows(database, 8, reads=Some(reads))
    is Err(Run(CustodyLost)),
  )
  assert_eq(database.read("client_run_custody", "issued").unwrap().body, b"2")
  database.close_checked().unwrap()
  authority.crypto.close_checked().unwrap()
}

///|
test "original query routing refuses a different physical DB before invoking callbacks" {
  let (first, clean_first) = open_test_backend_journal("journal-query-owner")
  defer clean_first()
  let (foreign, clean_foreign) = open_test_backend_journal(
    "journal-query-foreign",
  )
  defer clean_foreign()
  let calls : Array[String] = []
  let reads = journal_test_read_access(first, calls)
  assert_true(
    read_client_journal_value(foreign, "fixture", "original", Some(reads))
    is Err(@sqlite.Collision),
  )
  assert_true(
    scan_client_journal_value(foreign, "fixture", "", Some(reads))
    is Err(@sqlite.Collision),
  )
  assert_true(
    client_journal_transaction_operation(foreign, JournalBegin, Some(reads))
    is Err(ForeignDatabase(@sqlite.BeginImmediate)),
  )
  assert_eq(read_client_submission_name_schema(foreign, Some(reads)), -1)
  assert_eq(read_client_submission_name_census(foreign, Some(reads)), -1L)
  assert_eq(calls, [])
  first.close_checked().unwrap()
  foreign.close_checked().unwrap()
}

///|
test "original named startup routes its transaction census and HMAC through the same DB" {
  let (database, journal, authority, reference) = named_test_setup(
    "journal-routed-names",
  )
  let intent = submitted_test_intent("SELECT 1 AS n")
  assert_true(
    journal.resolve_named_test_submission(
      authority,
      "workspace",
      "actor",
      "name",
      intent,
      Some(reference),
      "sha256:" + "a".repeat(64),
      1001.0,
    )
    is Ok(NamedSubmission(true, _)),
  )
  let calls : Array[String] = []
  let reads = journal_test_read_access(database, calls)
  journal
  .transaction_with_reads(
    () => journal.inspect_submitted_name_startup(authority, reads=Some(reads)),
    reads=Some(reads),
  )
  .unwrap()
  assert_eq(calls[0], "fenced")
  assert_eq(calls[1], "begin")
  assert_eq(calls[calls.length() - 1], "commit")
  assert_true(calls.any(value => value == "schema"))
  assert_true(calls.any(value => value == "census"))
  assert_true(calls.any(value => value == "scan:client_submission_names:"))
  assert_true(
    calls.any(value => value == "read:client_submission_epoch:authority"),
  )
  assert_true(!database.transaction_fenced())
  database.close_checked().unwrap()
  authority.crypto.close_checked().unwrap()
}

///|
#cfg(target="native")
test "phased inspection refusal retains its same pending copy and lock through cleanup" {
  let session = journal_open_original("journal-phased-copy-cleanup")
  let library = local_journal_test_library()
  let borrowed = @filesystem.open_private_root(
    @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap(),
  ).unwrap()
  let inspection = @journal.prepare_sqlite_source_inspection(
    session.state_path + "/client.sqlite3",
    131072L,
    8388608L,
  ).unwrap()
  let database = inspection.open_database(library).unwrap().unwrap()
  local_test_fail_close(database, 2)
  let cleanup_issue = match inspection.close_database() {
    Err(issue) => issue
    Ok(_) => abort("original close fault unexpectedly succeeded")
  }
  // Test-only admission refusal, alongside the actual physical close failure.
  // It is an error payload, never a fabricated resource or custody admission.
  let failure = session.retain_journal_open_failure(
    InspectionPending(
      Some(CustodyLost),
      InspectionCleanup(cleanup_issue),
      inspection,
    ),
  )
  assert_true(failure.retry_cleanup() is Err(_))
  assert_true(inspection.pending())
  match borrowed.acquire_lock_with_custody("local-adoption.lock") {
    Err(original) => original.retry_cleanup().unwrap()
    Ok(lock) => {
      lock.close_checked().unwrap()
      fail("pending inspection copy released the original lock")
    }
  }
  session.parent.private_ownership().unwrap() |> ignore
  failure.retry_cleanup().unwrap()
  assert_false(inspection.pending())
  assert_true(session.parent.private_ownership() is Err(_))
  assert_true(
    failure.issue()
    is InspectionPending(Some(CustodyLost), InspectionCleanup(_), original) &&
    physical_equal(original, inspection),
  )
  failure.retry_cleanup().unwrap()
  let lock = borrowed.acquire_lock_with_custody("local-adoption.lock").unwrap()
  lock.close_checked().unwrap()
  borrowed.close().unwrap()
}

///|
test "original journal open observes the same routed physical fence before custody" {
  let database = epoch_test_database("journal-routed-fence-open")
  let crypto = epoch_test_crypto()
  initialize_native_client_epoch_authority(database, crypto).unwrap()
  initialize_native_client_run_journal(database).unwrap()
  let calls : Array[String] = []
  let reads = journal_test_read_access(database, calls)
  open_native_client_epoch_authority_with_reads(
    database,
    crypto,
    100.0,
    reads=Some(reads),
  ).unwrap()
  |> ignore
  assert_eq(calls[0], "fenced")
  calls.clear()
  open_native_client_run_journal_with_reads(database, 8, reads=Some(reads)).unwrap()
  |> ignore
  assert_eq(calls[0], "fenced")
  database.fence_transactions()
  calls.clear()
  assert_true(
    open_native_client_epoch_authority_with_reads(
      database,
      crypto,
      100.0,
      reads=Some(reads),
    )
    is Err(Fenced),
  )
  assert_eq(calls, ["fenced"])
  calls.clear()
  assert_true(
    open_native_client_run_journal_with_reads(database, 8, reads=Some(reads))
    is Err(Fenced),
  )
  assert_eq(calls, ["fenced"])
  database.close_checked().unwrap()
  crypto.close_checked().unwrap()
}

///|
#cfg(target="native")
test "routed transaction uncertainty fences the same physical DB without resetting it" {
  for reply_lost in [false, true] {
    let database = epoch_test_database(
      "journal-routed-fence-commit-" + reply_lost.to_string(),
    )
    initialize_native_client_run_journal(database).unwrap()
    let journal = open_native_client_run_journal(database, 8).unwrap()
    let calls : Array[String] = []
    let reads = journal_test_read_access(database, calls)
    if reply_lost {
      client_test_fail_commit_reply(database, 1)
    } else {
      client_test_fail_commit(database, 1)
    }
    assert_true(
      journal.transaction_with_reads(() => Ok(()), reads=Some(reads))
      is Err(JournalStepFailed(step, None)) &&
      journal_test_original_commit_failure(step, reply_lost),
    )
    assert_eq(calls[0], "fenced")
    assert_eq(calls[calls.length() - 1], "fence")
    assert_true(database.transaction_fenced())
    calls.clear()
    assert_true(
      open_native_client_run_journal_with_reads(database, 8, reads=Some(reads))
      is Err(Fenced),
    )
    assert_eq(calls, ["fenced"])
    if !reply_lost {
      database.rollback().unwrap()
    }
    assert_true(database.transaction_fenced())
    database.close_checked().unwrap()
  }
}

///|
test "routed fence rejects foreign physical DB before either scalar callback" {
  let (database, clean_database) = open_test_backend_journal(
    "journal-routed-fence-owner",
  )
  defer clean_database()
  let (foreign, clean_foreign) = open_test_backend_journal(
    "journal-routed-fence-foreign",
  )
  defer clean_foreign()
  let calls : Array[String] = []
  let reads = journal_test_read_access(database, calls)
  assert_true(client_journal_transaction_fenced(foreign, Some(reads)))
  fence_client_journal_transactions(foreign, Some(reads))
  assert_eq(calls, [])
  assert_true(!database.transaction_fenced())
  assert_true(!foreign.transaction_fenced())
  database.close_checked().unwrap()
  foreign.close_checked().unwrap()
}

///|
fn read_client_submission_name_census(
  database : @sqlite.Database,
  reads : NativeClientJournalReadAccess?,
) -> Int64 {
  match reads {
    None => database.submitted_name_census()
    Some(original) =>
      if physical_equal(database, original.database) {
        (original._observed_census)()
      } else {
        -1L
      }
  }
}

///|
#cfg(target="native")
fn journal_test_original_commit_failure(
  failure : NativeClientJournalStepFailure,
  reply_lost : Bool,
) -> Bool {
  guard failure is SqlStep(@sqlite.Commit, observation) &&
    observation.result is Err(original) else {
    return false
  }
  let selected = native_journal_physical_step_observation(Ok(observation))
  guard selected.result is Err(reported) && reported.cause is PhysicalSqlite(_) else {
    return false
  }
  if reply_lost {
    original.reply is @sqlite.SqlReplyLost &&
    observation.state is Some(Ok(@sqlite.NoActiveSqliteTransaction)) &&
    reported.reply is @host.StepReplyLost &&
    selected.state is Some(Ok(@host.NoActiveTransaction))
  } else {
    original.reply is @sqlite.SqlNotIssued &&
    observation.state is Some(Ok(@sqlite.ActiveSqliteTransaction)) &&
    reported.reply is @host.StepNotIssued &&
    selected.state is Some(Ok(@host.ActiveTransaction))
  }
}

///|
fn journal_test_routed_commit_issue() -> NativeClientRunJournalIssue {
  JournalStepFailed(
    ScopeStep(@sqlite.Commit, OriginalResourceScopePending, None),
    None,
  )
}

///|
test "Native Journal clock and entropy use signed samples and the selected library" {
  let crypto = epoch_test_crypto()
  let unix = native_journal_physical_clock(@host.UnixMilliseconds).unwrap()
  let first = native_journal_physical_clock(@host.MonotonicMilliseconds).unwrap()
  assert_true(unix > 0L && first >= 0L)
  assert_true(
    native_journal_physical_random(crypto, 0)
    is Err(PhysicalEntropy(@crypto.InvalidInput)),
  )
  assert_eq(native_journal_physical_random(crypto, 32).unwrap().length(), 32)
  let last = native_journal_physical_clock(@host.MonotonicMilliseconds).unwrap()
  assert_true(last >= first)
  crypto.close_checked().unwrap()
}
