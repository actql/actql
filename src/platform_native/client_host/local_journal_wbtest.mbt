///|
#cfg(target="native")
fn local_journal_test_library() -> @sqlite.Library {
  @sqlite.load_library(
    @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY").unwrap(),
  ).unwrap()
}

///|
#cfg(target="native")
fn local_journal_test_connection(name : String) -> NativeLocalHostConnection {
  let crypto = epoch_test_crypto()
  local_journal_test_session(name, crypto)
  .open_journal(local_journal_test_library(), crypto, 100.0, 8, 8388608L)
  .unwrap()
}

///|
#cfg(target="native")
fn local_journal_test_session(
  name : String,
  crypto : @crypto.Library,
) -> NativeLocalAdoptionSession {
  let (path, source_name, _, _) = local_selected_source(name)
  begin_native_local_host_adoption(
    path,
    name + ".host",
    path,
    source_name,
    "operator",
    crypto,
  ).unwrap()
}

///|
#cfg(target="native")
fn local_journal_test_first_adoption(
  session : NativeLocalAdoptionSession,
) -> (NativeLocalJournalFileOriginal, @host.ClientLocalJournalFirstAdoption) {
  let file = session.prepare_journal_file_original().unwrap()
  let marker = session
    .observe_journal_marker(file.ownership, file.journal_custody)
    .unwrap()
  guard session.select_journal_adoption(file, marker).unwrap()
    is @host.InitializeOriginal(first) else {
    abort("expected a newly selected Journal")
  }
  (file, first)
}

///|
#cfg(target="native")
fn local_journal_test_open_first(
  session : NativeLocalAdoptionSession,
) -> (@sqlite.Database, @host.ClientLocalJournalFirstAdoption) {
  let (file, first) = local_journal_test_first_adoption(session)
  let database = local_journal_test_library()
    .initialize_owned_database(
      session.state_path + "/" + session.journal_filename(),
      file.ownership,
      131072L,
    )
    .unwrap()
  (database, first)
}

///|
#cfg(target="native")
test "Native Local final adoption restores the original epoch and Run custody without new authority" {
  let connected = local_journal_test_connection("local-final-reopen")
  let adoption = connected.adoption_cid()
  let epoch = connected
    .epoch_authority()
    .unwrap()
    .issue_epoch("sha256:" + "a".repeat(64), true, 1000.0)
    .unwrap()
  let epoch_body = connected.database
    .read("client_submission_epoch", "authority")
    .unwrap()
  let (request, prepared, compiled, definition) = journal_test_run(
    "original-request", "original-run",
  )
  connected
  .run_journal()
  .unwrap()
  .bind_run(request, prepared, compiled, definition, true)
  .unwrap()
  |> ignore
  let run_custody = connected.database
    .read("client_run_custody", "issued")
    .unwrap()
  let submission_custody = connected.database
    .read("client_submitted_intent_custody", "issued")
    .unwrap()
  let path = connected.session.state_path
  let parent_path = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap()
  connected.close().unwrap()
  assert_true(connected.configuration() is Err(Closed))
  let restored = begin_native_local_host_adoption(
      parent_path,
      "local-final-reopen.host",
      parent_path,
      "local-final-reopen.account.json",
      "operator",
      epoch_test_crypto(),
    )
    .unwrap()
    .open_journal(
      local_journal_test_library(),
      epoch_test_crypto(),
      100.0,
      8,
      8388608L,
    )
    .unwrap()
  assert_eq(restored.session.state_path, path)
  assert_eq(restored.adoption_cid(), adoption)
  assert_eq(
    restored.database.read("client_submission_epoch", "authority").unwrap().body,
    epoch_body.body,
  )
  assert_eq(
    restored.database.read("client_run_custody", "issued").unwrap().body,
    run_custody.body,
  )
  assert_eq(
    restored.database.read("client_submitted_intent_custody", "issued").unwrap().body,
    submission_custody.body,
  )
  assert_eq(
    restored
    .epoch_authority()
    .unwrap()
    .verify_epoch_with_operations(
      epoch,
      "sha256:" + "a".repeat(64),
      true,
      1001.0,
      operations=standalone_journal_access(restored.database),
    )
    .unwrap(),
    @scope.Admissible,
  )
  guard restored.run_journal().unwrap().lookup(request, true)
    is Ok(Retained(record)) else {
    fail("original Run lost")
  }
  assert_eq(
    @publication.run_definition_run_id(record.definition).unwrap(),
    "original-run",
  )
  assert_eq(restored.configuration().unwrap().entry_count(), 0)
  restored.close().unwrap()
  restored.close().unwrap()
}

///|
#cfg(target="native")
test "Native Local atomic adoption refuses preexisting custody before generating an epoch" {
  for
    index, record_namespace in [
      "client_runs", "client_cancel_originals", "client_submitted_intents", "client_effect_response_bytes",
      "client_local_adoption", "client_local_read_custody", "client_local_read_evidence",
      "client_local_grant_custody", "client_local_grant_originals", "client_local_preparation_target_originals",
    ] {
    let crypto = epoch_test_crypto()
    let session = local_journal_test_session(
      "local-final-foreign-" + index.to_string(),
      crypto,
    )
    let (database, first) = local_journal_test_open_first(session)
    database.insert(record_namespace, "foreign", b"original").unwrap() |> ignore
    assert_true(
      initialize_native_local_client_custody(database, crypto, first)
      is Err(CustodyLost),
    )
    assert_true(
      database.read("client_submission_epoch", "authority")
      is Err(@sqlite.NotFound),
    )
    assert_eq(
      database.read(record_namespace, "foreign").unwrap().body,
      b"original",
    )
    database.close_checked().unwrap()
    assert_true(session.close())
  }
}

///|
#cfg(target="native")
test "Native Local commit response loss preserves all original custody in one transaction" {
  for reply_lost in [false, true] {
    let name = "local-final-commit-" + reply_lost.to_string()
    let crypto = epoch_test_crypto()
    let session = local_journal_test_session(name, crypto)
    let (database, first) = local_journal_test_open_first(session)
    if reply_lost {
      client_test_fail_commit_reply(database, 1)
    } else {
      client_test_fail_commit(database, 1)
    }
    assert_true(
      initialize_native_local_client_custody(database, crypto, first)
      is Err(JournalStepFailed(step, None)) &&
      journal_test_original_commit_failure(step, reply_lost),
    )
    assert_true(database.transaction_fenced())
    assert_true(
      initialize_native_local_client_custody(database, crypto, first)
      is Err(Fenced),
    )
    if !reply_lost {
      database.rollback().unwrap()
    }
    database.close_checked().unwrap()
    let restored = local_journal_test_library()
      .open_existing_database(
        session.state_path + "/" + session.journal_filename(),
        65536L,
      )
      .unwrap()
    for
      (record_namespace, key) in [
        ("client_local_adoption", "adoption"),
        ("client_submission_epoch", "authority"),
        ("client_run_custody", "issued"),
        ("client_cancel_custody", "issued"),
        ("client_submitted_intent_custody", "issued"),
      ] {
      if reply_lost {
        assert_true(restored.read(record_namespace, key) is Ok(_))
      } else {
        assert_true(
          restored.read(record_namespace, key) is Err(@sqlite.NotFound),
        )
      }
    }
    if reply_lost {
      assert_eq(
        restored.read("client_local_adoption", "adoption").unwrap().body,
        first.exact_row().row.body,
      )
      assert_true(
        initialize_native_local_client_custody(restored, crypto, first)
        is Err(CustodyLost),
      )
    }
    restored.close_checked().unwrap()
    assert_true(session.close())
  }
}

///|
#cfg(target="native")
test "Native Local retained journal never recreates a lost final adoption" {
  let connected = local_journal_test_connection("local-final-lost")
  let original_epoch = connected.database
    .read("client_submission_epoch", "authority")
    .unwrap()
  let record_namespace = @utf8.encode("client_local_adoption")
  let record_key = @utf8.encode("adoption")
  assert_true(
    submitted_test_remove_record(
      connected.database,
      record_namespace,
      record_namespace.length(),
      record_key,
      record_key.length(),
    ),
  )
  assert_true(connected.check_binding() is Err(CustodyLost))
  connected.close().unwrap()
  let path = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap()
  let session = begin_native_local_host_adoption(
    path,
    "local-final-lost.host",
    path,
    "local-final-lost.account.json",
    "operator",
    epoch_test_crypto(),
  ).unwrap()
  guard session.open_journal(
      local_journal_test_library(),
      epoch_test_crypto(),
      100.0,
      8,
      8388608L,
    )
    is Err(DatabasePending(database, CustodyLost)) else {
    fail("missing final adoption was repaired")
  }
  assert_eq(
    database.read("client_submission_epoch", "authority").unwrap().body,
    original_epoch.body,
  )
  assert_true(
    database.read("client_local_adoption", "adoption") is Err(@sqlite.NotFound),
  )
  database.close_checked().unwrap()
  assert_true(session.close())
}

///|
#cfg(target="native")
test "Native Local configuration loss after journal adoption never restores removed grants" {
  let connected = local_journal_test_connection("local-final-config-lost")
  let root = connected.session.root
  for name in ["account.json", "configuration-custody.json"] {
    root
    .reclaim_generation(name, root.inspect_generation(name).unwrap().unwrap())
    .unwrap()
  }
  assert_true(connected.configuration() is Err(CustodyLost))
  assert_eq(root.inspect_generation("account.json").unwrap(), None)
  assert_eq(
    root.inspect_generation("configuration-custody.json").unwrap(),
    None,
  )
  connected.close().unwrap()
}

///|
#cfg(target="native")
#borrow(database)
extern "C" fn legacy_local_test_fail_close(
  database : @legacy_handle.LegacyDatabase,
  failures : Int32,
) -> Unit = "actql_native_sqlite_test_fail_close"

///|
#cfg(target="native")
fn local_test_fail_close(database : @sqlite.Database, failures : Int32) -> Unit {
  legacy_local_test_fail_close(
    database.legacy_sqlite_original().unwrap(),
    failures,
  )
}

///|
#cfg(target="native")
test "Native Local close failure fences access and retains the same lock until cleanup succeeds" {
  let connected = local_journal_test_connection("local-final-close")
  local_test_fail_close(connected.database, 1)
  assert_true(connected.close() is Err(Physical(_)))
  assert_true(connected.configuration() is Err(Closed))
  assert_false(connected.database_closed)
  assert_false(connected.session_closed)
  let path = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap()
  assert_true(
    begin_native_local_host_adoption(
      path,
      "local-final-close.host",
      path,
      "local-final-close.account.json",
      "operator",
      epoch_test_crypto(),
    )
    is Err(Filesystem(@filesystem.AdvisoryLockHeld)),
  )
  connected.close().unwrap()
  assert_true(connected.database_closed)
  assert_true(connected.session_closed)
  connected.close().unwrap()
}
