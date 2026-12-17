///|
// These callbacks surround actual SQLite operations. They verify private call
// routing and transactions, not an installed pair, phase admission or funding.
fn journal_test_bootstrap_access(
  database : @sqlite.Database,
  calls : Array[String],
  fail_adoption~ : Bool = false,
  before_commit~ : (() -> Unit)? = None,
) -> NativeClientJournalBootstrapAccess {
  let reads = journal_test_read_access(database, calls)
  let reads = if before_commit is Some(inject) {
    {
      ..reads,
      transaction: operation => {
        if operation is JournalCommit {
          inject()
        }
        (reads.transaction)(operation)
      },
    }
  } else {
    reads
  }
  {
    reads,
    install_read_evidence_schema: max_rows => {
      calls.push("install read evidence schema")
      database.install_client_read_evidence_schema(max_rows)
    },
    install_run_definition_schema: max_rows => {
      calls.push("install run definition schema")
      database.install_client_run_definition_schema(max_rows)
    },
    insert: (table_name, key, body) => {
      calls.push("insert:" + table_name + ":" + key)
      if fail_adoption && table_name == "client_local_adoption" {
        Err(@sqlite.Physical("injected adoption insert failure"))
      } else {
        database.insert(table_name, key, body).map(_ => ())
      }
    },
    capacity: table_name => {
      calls.push("capacity:" + table_name)
      database.capacity_usage(table_name)
    },
    install_names: () => {
      calls.push("install names")
      database.install_legacy_submitted_name_schema()
    },
  }
}

///|
#cfg(target="native")
test "bootstrap routing retains one original epoch and transaction order" {
  let crypto = epoch_test_crypto()
  let session = local_journal_test_session("bootstrap-routed-original", crypto)
  let (database, first) = local_journal_test_open_first(session)
  let calls : Array[String] = []
  let access = journal_test_bootstrap_access(database, calls)
  initialize_native_local_client_custody(
    database,
    crypto,
    first,
    bootstrap=Some(access),
  ).unwrap()
  assert_eq(calls[0], "fenced")
  assert_eq(calls[1], "begin")
  assert_eq(calls[calls.length() - 1], "commit")
  assert_true(calls.contains("install names"))
  assert_true(calls.contains("capacity:client_local_read_evidence"))
  let original_epoch = database
    .read("client_submission_epoch", "authority")
    .unwrap()
  read_epoch_custody(database).unwrap() |> ignore
  assert_eq(
    database.read("client_local_adoption", "adoption").unwrap().body,
    first.exact_row().row.body,
  )
  calls.clear()
  assert_true(
    initialize_native_local_client_custody(
      database,
      crypto,
      first,
      bootstrap=Some(access),
    )
    is Err(CustodyLost),
  )
  assert_eq(calls[calls.length() - 1], "rollback")
  assert_eq(
    database.read("client_submission_epoch", "authority").unwrap().body,
    original_epoch.body,
  )
  database.close_checked().unwrap()
  assert_true(session.close())
  crypto.close_checked().unwrap()
}

///|
#cfg(target="native")
test "bootstrap routed late failure rolls back the same generated originals" {
  let crypto = epoch_test_crypto()
  let session = local_journal_test_session("bootstrap-routed-rollback", crypto)
  let (database, first) = local_journal_test_open_first(session)
  let calls : Array[String] = []
  let access = journal_test_bootstrap_access(
    database,
    calls,
    fail_adoption=true,
  )
  assert_true(
    initialize_native_local_client_custody(
      database,
      crypto,
      first,
      bootstrap=Some(access),
    )
    is Err(Physical(@sqlite.Physical("injected adoption insert failure"))),
  )
  assert_true(calls.contains("insert:client_submission_epoch:authority"))
  assert_true(calls.contains("install names"))
  assert_eq(calls[calls.length() - 1], "rollback")
  for
    table_name in [
      "client_submission_epoch", "client_run_custody", "client_local_adoption", "client_submission_name_custody",
    ] {
    assert_true(database.scan_after(table_name, "") is Err(@sqlite.NotFound))
  }
  assert_true(!database.transaction_fenced())
  database.close_checked().unwrap()
  assert_true(session.close())
  crypto.close_checked().unwrap()
}

///|
#cfg(target="native")
test "bootstrap name schema refusal rolls back its original genesis and catalogue" {
  let crypto = epoch_test_crypto()
  let session = local_journal_test_session(
    "bootstrap-name-schema-refusal", crypto,
  )
  let (database, first) = local_journal_test_open_first(session)
  let calls : Array[String] = []
  let access = journal_test_bootstrap_access(database, calls)
  let observed : Array[Bool] = []
  let access = {
    ..access,
    install_names: () => {
      observed.push(
        database.transaction_state() is Ok(@sqlite.ActiveSqliteTransaction),
      )
      for key in ["issued", "retained"] {
        observed.push(
          database.read("client_submission_name_custody", key) is Ok(row) &&
          row.revision == 0L &&
          row.body == b"0",
        )
      }
      // The original two counters allow CREATE. The foreign row makes the
      // physical installer reject the resulting catalogue in its final check.
      observed.push(
        database.insert("client_submission_name_custody", "foreign", b"0")
        is Ok(_),
      )
      let installed = (access.install_names)()
      observed.push(database.submitted_name_schema() == -1)
      installed
    },
  }
  assert_true(
    initialize_native_local_client_custody(
      database,
      crypto,
      first,
      bootstrap=Some(access),
    )
    is Err(Journal(CustodyLost)),
  )
  assert_eq(observed, [true, true, true, true, true])
  assert_eq(calls[calls.length() - 1], "rollback")
  assert_true(
    database.transaction_state() is Ok(@sqlite.NoActiveSqliteTransaction),
  )
  assert_eq(database.submitted_name_schema(), 0)
  for
    table_name in [
      "client_submission_epoch", "client_run_custody", "client_submitted_intent_custody",
      "client_submission_name_custody", "client_local_settings", "client_local_adoption",
    ] {
    assert_true(database.scan_after(table_name, "") is Err(@sqlite.NotFound))
  }
  database.close_checked().unwrap()
  assert_true(session.close())
  crypto.close_checked().unwrap()
}

///|
test "bootstrap foreign database refuses before original callbacks" {
  let database = epoch_test_database("bootstrap-original-db")
  let foreign = epoch_test_database("bootstrap-foreign-db")
  let calls : Array[String] = []
  let access = Some(journal_test_bootstrap_access(database, calls))
  assert_true(
    insert_bootstrap_journal_value(foreign, "fixture", "key", b"body", access)
    is Err(@sqlite.Collision),
  )
  assert_true(
    bootstrap_journal_capacity_usage(foreign, "fixture", access)
    is Err(@sqlite.Collision),
  )
  assert_true(!install_bootstrap_submission_name_schema(foreign, access))
  assert_eq(calls, [])
  assert_true(database.read("fixture", "key") is Err(@sqlite.NotFound))
  assert_true(foreign.read("fixture", "key") is Err(@sqlite.NotFound))
  database.close_checked().unwrap()
  foreign.close_checked().unwrap()
}

///|
#cfg(target="native")
test "bootstrap consumed COMMIT without reply remains fenced and never reissues" {
  let crypto = epoch_test_crypto()
  let session = local_journal_test_session("bootstrap-commit-unknown", crypto)
  let (database, first) = local_journal_test_open_first(session)
  let calls : Array[String] = []
  let access = journal_test_bootstrap_access(
    database,
    calls,
    before_commit=Some(() => client_test_fail_commit_reply(database, 1)),
  )
  guard initialize_native_local_client_custody(
      database,
      crypto,
      first,
      bootstrap=Some(access),
    )
    is Err(JournalStepFailed(SqlStep(@sqlite.Commit, observed), None)) &&
    observed.result is Err(failure) else {
    fail("expected the original initialization COMMIT observation")
  }
  assert_true(failure.reply is @sqlite.SqlReplyLost)
  assert_true(observed.state is Some(Ok(@sqlite.NoActiveSqliteTransaction)))
  assert_eq(calls[calls.length() - 1], "fence")
  assert_true(database.transaction_fenced())
  calls.clear()
  assert_true(
    initialize_native_local_client_custody(
      database,
      crypto,
      first,
      bootstrap=Some(access),
    )
    is Err(Fenced),
  )
  assert_eq(calls, ["fenced"])
  database.close_checked().unwrap()
  let retained = local_journal_test_library()
    .open_existing_database(
      session.state_path + "/" + session.journal_filename(),
      65536L,
    )
    .unwrap()
  let original = retained.read("client_local_adoption", "adoption").unwrap()
  assert_eq(original.revision, 0L)
  assert_eq(original.body, first.exact_row().row.body)
  retained.close_checked().unwrap()
  assert_true(session.close())
  crypto.close_checked().unwrap()
}
