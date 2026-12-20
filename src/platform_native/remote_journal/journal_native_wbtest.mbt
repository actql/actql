///|
fn test_cid(fill : String) -> String {
  "sha256:" + fill
}

///|
#borrow(library, path, key, body)
extern "C" fn test_unclosed_coordinator(
  library : @sqlite.Library,
  path : Bytes,
  path_length : Int32,
  key : Bytes,
  key_length : Int32,
  body : Bytes,
  body_length : Int32,
  missing_schema : Bool,
) -> Bool = "actql_native_sqlite_test_unclosed_coordinator"

///|
#borrow(path)
extern "C" fn test_file_bytes(path : Bytes, length : Int32) -> Bytes = "actql_native_sqlite_test_file_bytes"

///|
#borrow(database)
extern "C" fn legacy_test_fail_inspection_close(
  database : @legacy_handle.LegacyDatabase,
  failures : Int32,
) -> Unit = "actql_native_sqlite_test_fail_close"

///|
fn test_fail_inspection_close(
  database : @sqlite.Database,
  failures : Int32,
) -> Unit {
  legacy_test_fail_inspection_close(
    database.legacy_sqlite_original().unwrap(),
    failures,
  )
}

///|
#borrow(database)
extern "C" fn legacy_test_checked_close_count(
  database : @legacy_handle.LegacyDatabase,
) -> Int32 = "actql_native_sqlite_test_checked_close_count"

///|
fn test_checked_close_count(database : @sqlite.Database) -> Int32 {
  legacy_test_checked_close_count(database.legacy_sqlite_original().unwrap())
}

///|
fn test_source_bytes(path : String) -> Array[Bytes] {
  ["", "-wal", "-shm", "-journal"].map(suffix => {
    let bytes = @utf8.encode(path + suffix)
    test_file_bytes(bytes, bytes.length())
  })
}

///|
fn test_historyless_body(request : @remote.DispatchRequest) -> Bytes {
  let admission = @remote.prepare_coordinator_dispatch_intent(
    @remote.create_coordinator_dispatch_journal("native-coordinator").unwrap(),
    request,
  ).unwrap()
  @utf8.encode(
    @remote.coordinator_dispatch_admission_durable_json(admission)
    .unwrap()
    .replace(
      old="actql-remote-coordinator-history-record/0.1",
      new="actql-remote-coordinator-record/0.1",
    )
    .replace(old="\"observation_history_json\":\"[]\",", new=""),
  )
}

///|
test "native shared inspection reads a closed private copy without source writes" {
  let library = @sqlite.load_library(
    @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY").unwrap(),
  ).unwrap()
  let path = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap() +
    "/shared-inspection-read.sqlite3"
  let original = library.open_database(path, 1048576L).unwrap()
  original.insert("fixture", "original", b"exact value").unwrap() |> ignore
  let before = test_source_bytes(path)
  let mut escaped : @sqlite.Database? = None
  let mut write_refused = false
  let bytes = inspect_sqlite_source(library, path, 1048576L, 1048576L, copy => {
    let copy = copy.unwrap()
    escaped = Some(copy)
    let value = copy.read("fixture", "original").unwrap().body
    write_refused = copy.insert("fixture", "injected", b"forbidden") is Err(_)
    Ok(value)
  }).unwrap()
  assert_eq(bytes, b"exact value")
  assert_true(write_refused)
  assert_true(
    escaped.unwrap().read("fixture", "original") is Err(@sqlite.DatabaseClosed),
  )
  assert_eq(test_source_bytes(path), before)
  original.close_checked().unwrap()
}

///|
test "native shared inspection absence does not create custody or run callbacks on invalid limits" {
  let library = @sqlite.load_library(
    @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY").unwrap(),
  ).unwrap()
  let path = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap() +
    "/shared-inspection-absent.sqlite3"
  let mut visits = 0
  assert_false(
    inspect_sqlite_source(library, path, 1048576L, 1048576L, copy => {
      visits = visits + 1
      Ok(copy is Some(_))
    }).unwrap(),
  )
  assert_eq(test_source_bytes(path), [b"", b"", b"", b""])
  assert_true(
    inspect_sqlite_source(library, path, -1L, 1048576L, _ => {
      visits = visits + 1
      Ok(())
    })
    is Err(Physical(@sqlite.InvalidLimit)),
  )
  assert_eq(visits, 1)
}

///|
test "native shared inspection retains callback refusal and one cleanup retry owner" {
  let library = @sqlite.load_library(
    @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY").unwrap(),
  ).unwrap()
  let path = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap() +
    "/shared-inspection-cleanup.sqlite3"
  let original = library.open_database(path, 1048576L).unwrap()
  let before = test_source_bytes(path)
  let mut copied : @sqlite.Database? = None
  let admission : Result[Unit, NativeRemoteJournalIssue] = inspect_sqlite_source(
    library,
    path,
    1048576L,
    1048576L,
    copy => {
      let database = copy.unwrap()
      copied = Some(database)
      test_fail_inspection_close(database, 1)
      Err(StateCollision)
    },
  )
  guard admission
    is Err(InitializationCleanupPending(Some(StateCollision), _, retained)) else {
    fail("shared inspection lost refusal or retry responsibility")
  }
  assert_true(retained.pending())
  assert_eq(test_checked_close_count(copied.unwrap()), 1)
  retained.retry().unwrap()
  assert_false(retained.pending())
  assert_eq(test_checked_close_count(copied.unwrap()), 2)
  retained.retry().unwrap()
  assert_eq(test_checked_close_count(copied.unwrap()), 2)
  assert_eq(test_source_bytes(path), before)
  original.close_checked().unwrap()
}

///|
test "native shared inspection refuses source generation changed during callback" {
  let library = @sqlite.load_library(
    @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY").unwrap(),
  ).unwrap()
  let path = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap() +
    "/shared-inspection-changed.sqlite3"
  let original = library.open_database(path, 1048576L).unwrap()
  original.insert("fixture", "first", b"original").unwrap() |> ignore
  let mut saw_original = false
  let admission : Result[Unit, NativeRemoteJournalIssue] = inspect_sqlite_source(
    library,
    path,
    1048576L,
    1048576L,
    copy => {
      saw_original = copy.unwrap().read("fixture", "first").unwrap().body ==
        b"original"
      original.insert("fixture", "second", b"concurrent").unwrap() |> ignore
      Ok(())
    },
  )
  assert_true(admission is Err(Physical(@sqlite.Physical(_))))
  assert_true(saw_original)
  assert_eq(original.read("fixture", "second").unwrap().body, b"concurrent")
  original.close_checked().unwrap()
}

///|
test "native shared inspection refuses snapshot capacity before copy or callback" {
  let library = @sqlite.load_library(
    @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY").unwrap(),
  ).unwrap()
  let path = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap() +
    "/shared-inspection-capacity.sqlite3"
  let original = library.open_database(path, 1048576L).unwrap()
  original.insert("fixture", "retained", b"unchanged").unwrap() |> ignore
  let before = test_source_bytes(path)
  let encoded = @utf8.encode(path)
  let physical = inspection_open_bounded(encoded, encoded.length(), 1L)
  assert_false(inspection_ready(physical))
  assert_true(inspection_limit_exceeded(physical))
  assert_eq(inspection_path(physical), b"")
  assert_true(inspection_close(physical))
  let mut visits = 0
  let admission : Result[Unit, NativeRemoteJournalIssue] = inspect_sqlite_source(
    library,
    path,
    1048576L,
    1L,
    _ => {
      visits = visits + 1
      Ok(())
    },
  )
  assert_true(admission is Err(Physical(@sqlite.CapacityExceeded)))
  assert_eq(visits, 0)
  assert_eq(test_source_bytes(path), before)
  original.close_checked().unwrap()
}

///|
test "native Coordinator refuses old and unknown WAL formats before source writes" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY")
    is Some(library_path) else {
    return
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT") is Some(root) else {
    return
  }
  let library = @sqlite.load_library(library_path).unwrap()
  for missing_schema in [false, true] {
    let request = test_request("format-refusal")
    let key = @utf8.encode(
      @remote.dispatch_request_attempt_identity(request).unwrap(),
    )
    let body = test_historyless_body(request)
    let path = root +
      "/coordinator-format-" +
      @env.now().to_string() +
      "-" +
      missing_schema.to_string() +
      ".sqlite3"
    let encoded = @utf8.encode(path)
    assert_true(
      test_unclosed_coordinator(
        library,
        encoded,
        encoded.length(),
        key,
        key.length(),
        body,
        body.length(),
        missing_schema,
      ),
    )
    let before = test_source_bytes(path)
    assert_true(before[0].length() > 0)
    assert_true(before[1].length() > 0)
    assert_eq(before[2].length(), 0)
    let refused = open_coordinator_journal(
      library,
      path,
      1048576L,
      @remote.create_coordinator_dispatch_journal("native-coordinator").unwrap(),
    )
    if missing_schema {
      assert_true(refused is Err(Physical(@sqlite.DatabaseOpen(_))))
    } else {
      assert_true(refused is Err(Protocol(@remote.ObservationHistoryRequired)))
    }
    assert_eq(test_source_bytes(path), before)
  }
}

///|
test "native Coordinator inspection retains primary and retry-only physical cleanup" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY")
    is Some(library_path) else {
    return
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT") is Some(root) else {
    return
  }
  let library = @sqlite.load_library(library_path).unwrap()
  let request = test_request("inspection-cleanup")
  let key = @utf8.encode(
    @remote.dispatch_request_attempt_identity(request).unwrap(),
  )
  let body = test_historyless_body(request)
  let path = root +
    "/coordinator-inspection-cleanup-" +
    @env.now().to_string() +
    ".sqlite3"
  let encoded = @utf8.encode(path)
  assert_true(
    test_unclosed_coordinator(
      library,
      encoded,
      encoded.length(),
      key,
      key.length(),
      body,
      body.length(),
      false,
    ),
  )
  let before = test_source_bytes(path)
  let cleanup = capture_sqlite_inspection(
    inspection_open(encoded, encoded.length()),
    1048576L,
  )
  let primary = inspect_coordinator_copy(
    library,
    cleanup,
    @remote.create_coordinator_dispatch_journal("native-coordinator").unwrap(),
  )
  assert_true(primary is Err(Protocol(@remote.ObservationHistoryRequired)))
  let database = cleanup.database.unwrap()
  test_fail_inspection_close(database, 1)
  guard finish_coordinator_inspection(cleanup, primary)
    is Err(
      InitializationCleanupPending(
        Some(Protocol(@remote.ObservationHistoryRequired)),
        Physical(@sqlite.Physical(_)),
        retained,
      ),
    ) else {
    fail("inspection lost its primary failure or cleanup owner")
  }
  assert_true(retained.pending())
  assert_eq(test_checked_close_count(database), 1)
  retained.retry().unwrap()
  assert_false(retained.pending())
  assert_true(retained.database is None)
  assert_eq(test_checked_close_count(database), 2)
  retained.retry().unwrap()
  assert_eq(test_checked_close_count(database), 2)
  assert_eq(test_source_bytes(path), before)
}

///|
fn test_site() -> @site.ExecutionSite {
  @site.create_site(
    "native-site",
    4,
    test_cid("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"),
    4,
    4,
    1048576L,
    1048576L,
  ).unwrap()
}

///|
fn test_control(site : @site.ExecutionSite) -> @remote.SiteDispatchJournal {
  @remote.create_site_dispatch_journal(site, "actql-remote-site/0.1").unwrap()
}

///|
fn test_request(dispatch_id : String) -> @remote.DispatchRequest {
  test_request_for(
    dispatch_id,
    7,
    4,
    test_cid("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"),
  )
}

///|
fn test_request_for(
  dispatch_id : String,
  task_attempt : Int32,
  site_generation : Int32,
  runtime_revision : String,
  input_binding_cid~ : String = test_cid(
    "1111111111111111111111111111111111111111111111111111111111111111",
  ),
) -> @remote.DispatchRequest {
  @remote.prepare_dispatch_request(
    "native-coordinator",
    test_cid("0000000000000000000000000000000000000000000000000000000000000000"),
    "task-a",
    task_attempt,
    dispatch_id,
    "native-site",
    site_generation,
    runtime_revision,
    "local",
    "local/1",
    "strategy/1",
    input_binding_cid,
    test_cid("2222222222222222222222222222222222222222222222222222222222222222"),
    test_cid("3333333333333333333333333333333333333333333333333333333333333333"),
    test_cid("bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"),
    test_cid("4444444444444444444444444444444444444444444444444444444444444444"),
  ).unwrap()
}

///|
fn test_capability(
  site : @site.ExecutionSite,
) -> @remote.RemoteExecutionCapability {
  @remote.register_remote_execution_capability(
    site,
    test_cid("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"),
    "local",
    "local/1",
    "strategy/1",
    test_cid("4444444444444444444444444444444444444444444444444444444444444444"),
  ).unwrap()
}

///|
fn test_managed_output(
  request : @remote.DispatchRequest,
  manifest_cid~ : String? = None,
  material_generation~ : String = "native-material",
) -> (
  @remote.RemoteExecutionEvidence,
  @remote.RemoteManagedOutputSubject,
  @remote.RemoteManagedOutputMeasurement,
) {
  let site = test_site()
  let journal = test_control(site)
  let (_, record) = @remote.commit_dispatch_acceptance(
    @remote.prepare_dispatch_acceptance(journal, request).unwrap(),
    true,
  ).unwrap()
  @remote.commit_dispatch_transition(
    @remote.prepare_begin_provisioning(record, test_capability(site)).unwrap(),
    true,
  ).unwrap()
  @remote.commit_dispatch_transition(
    @remote.prepare_begin_remote_execution(record).unwrap(),
    true,
  ).unwrap()
  @remote.commit_dispatch_transition(
    @remote.prepare_confirm_native_settled(record).unwrap(),
    true,
  ).unwrap()
  let holding = @remote.remote_output_holding_evidence_cid(
    request, material_generation, 1L,
  ).unwrap()
  @remote.commit_dispatch_transition(
    @remote.prepare_retain_remote_output(record, material_generation, holding).unwrap(),
    true,
  ).unwrap()
  let measurement = @remote.prepare_remote_managed_output_measurement(
    1,
    1,
    1,
    1,
    [1],
    [1],
    [1],
    [1],
    [0],
    [1],
  ).unwrap()
  let subject = @remote.prepare_remote_managed_output_subject(
    @remote.dispatch_request_identity(request),
    material_generation,
    holding,
    test_cid("dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd"),
    test_cid("eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee"),
    test_cid("ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff"),
    test_cid("1111111111111111111111111111111111111111111111111111111111111111"),
    manifest_cid.unwrap_or(
      test_cid(
        "2222222222222222222222222222222222222222222222222222222222222222",
      ),
    ),
    @remote.remote_managed_output_measurement_cid(measurement),
    1,
    1L,
  ).unwrap()
  let issuer = @remote.register_remote_evidence_issuer(
    site,
    test_cid("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"),
    "local",
    "local/1",
    "strategy/1",
    @remote.remote_managed_output_evidence_kind(),
    test_cid("bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"),
  ).unwrap()
  (
    @remote.issue_remote_managed_output_evidence(issuer, record, subject).unwrap(),
    subject,
    measurement,
  )
}

///|
test "native remote journal durably accepts reconciles and fences transitions" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY") is Some(path) else {
    return
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT") is Some(root) else {
    return
  }
  let library = @sqlite.load_library(path).unwrap()
  let database_path = root + "/remote-" + @env.now().to_string() + ".sqlite3"
  let first_site = test_site()
  let second_site = test_site()
  let first = open_journal(
    library,
    database_path,
    262144L,
    test_control(first_site),
  ).unwrap()
  let second = open_journal(
    library,
    database_path,
    262144L,
    test_control(second_site),
  ).unwrap()
  let request = test_request("dispatch-a")
  let (first_kind, first_record) = first.accept(request).unwrap()
  assert_eq(first_kind, @remote.NewDispatch)
  let (second_kind, second_record) = second.accept(request).unwrap()
  assert_eq(second_kind, @remote.ExistingDispatch)
  assert_true(second.accept(test_request("dispatch-b")) is Err(StateCollision))
  let first_provision = @remote.prepare_begin_provisioning(
    first_record,
    test_capability(first_site),
  ).unwrap()
  let second_provision = @remote.prepare_begin_provisioning(
    second_record,
    test_capability(second_site),
  ).unwrap()
  first.commit_transition(first_provision).unwrap()
  second.commit_transition(second_provision).unwrap()
  let running = @remote.prepare_begin_remote_execution(first_record).unwrap()
  let failed = @remote.prepare_confirm_execution_failed(second_record).unwrap()
  first.commit_transition(running).unwrap()
  assert_true(second.commit_transition(failed) is Err(StateCollision))
  assert_true(first.close())
  assert_true(second.close())
  let reopened_site = test_site()
  let reopened = open_journal(
    library,
    database_path,
    262144L,
    test_control(reopened_site),
  ).unwrap()
  let recovered = reopened.recover_after("").unwrap().unwrap()
  assert_eq(
    recovered.0,
    @remote.dispatch_request_attempt_identity(request).unwrap(),
  )
  assert_eq(@remote.dispatch_record_revision(recovered.1), 2)
  assert_true(reopened.recover_after(recovered.0).unwrap() is None)
  let (reopened_kind, reopened_record) = reopened.accept(request).unwrap()
  assert_eq(reopened_kind, @remote.ExistingDispatch)
  assert_eq(@remote.dispatch_record_revision(reopened_record), 2)
  assert_eq(@remote.dispatch_record_state_codes(reopened_record)[0], 2)
  assert_true(reopened.close())
  assert_false(reopened.close())
}

///|
fn test_completed_source_observation(
  request : @remote.DispatchRequest,
  subject : @remote.RemoteManagedOutputSubject,
  snapshot_ref : String,
) -> @remote.RemoteSourceObservation {
  let fields = @remote.remote_managed_output_subject_projection(subject)
  let metadata_cid = test_cid("b".repeat(64))
  let logical : Json = {
    "version": Json::string("actql-source-input-logical/0.1"),
    "logical_relation_cid": Json::string(fields[5]),
    "relation_schema_cid": Json::string(fields[4]),
    "source_contract_cid": Json::string(metadata_cid),
    "completeness": Json::string("complete"),
    "ordering_evidence": { "stable": Json::boolean(false), "keys": [] },
  }
  let input = @publication.seal_run_evidence_value(
    "source_input_logical",
    logical.stringify(),
    4096,
    128,
    16,
  ).unwrap()
  let completed = "2026-10-03T00:00:01.000Z"
  let source = @publication.seal_completed_source_observation({
    input,
    source_ref: "connector://local/main/records#v",
    source_contract_cid: metadata_cid,
    schema_evidence_cid: metadata_cid,
    capability_evidence_cid: metadata_cid,
    authority_scope_cid: test_cid("c".repeat(64)),
    source_data_policy_cid: metadata_cid,
    data_classification: "internal",
    source_view_contract_cid: metadata_cid,
    observed_at: completed,
    snapshot_ref,
  }).unwrap()
  @remote.prepare_remote_source_observation(
    request, 0, source, input, "2026-10-03T00:00:00.000Z", completed,
  ).unwrap()
}

///|
test "native Site journal atomically restores typed output evidence" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY") is Some(path) else {
    return
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT") is Some(root) else {
    return
  }
  let library = @sqlite.load_library(path).unwrap()
  let database_path = root +
    "/remote-observation-" +
    @env.now().to_string() +
    ".sqlite3"
  let site = test_site()
  let journal = open_journal(
    library,
    database_path,
    1048576L,
    test_control(site),
  ).unwrap()
  let input = @remote.prepare_remote_input_binding("{}", 16).unwrap()
  let request = test_request_for(
    "dispatch-observation",
    7,
    4,
    test_cid("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"),
    input_binding_cid=@remote.remote_input_binding_cid(input),
  )
  let material_generation = test_cid(
    "7777777777777777777777777777777777777777777777777777777777777777",
  )
  let (_, record) = journal.accept(request).unwrap()
  journal
  .commit_transition(
    @remote.prepare_begin_provisioning(record, test_capability(site)).unwrap(),
  )
  .unwrap()
  journal
  .commit_transition(@remote.prepare_begin_remote_execution(record).unwrap())
  .unwrap()
  journal
  .commit_transition(@remote.prepare_confirm_native_settled(record).unwrap())
  .unwrap()
  journal
  .commit_transition(
    @remote.prepare_retain_remote_output(
      record,
      material_generation,
      @remote.remote_output_holding_evidence_cid(
        request, material_generation, 1L,
      ).unwrap(),
    ).unwrap(),
  )
  .unwrap()
  let manifest = @manifest.admit(
    "actql-managed-physical-manifest/0.1",
    test_cid("eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee"),
    test_cid("ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff"),
    test_cid("1111111111111111111111111111111111111111111111111111111111111111"),
    1,
    [
      test_cid(
        "2222222222222222222222222222222222222222222222222222222222222222",
      ),
    ],
    [1L],
    [1],
    1,
    4096,
    1L,
  ).unwrap()
  let (evidence, subject, measurement) = test_managed_output(
    request,
    manifest_cid=Some(@manifest.manifest_cid(manifest)),
    material_generation~,
  )
  let source = test_completed_source_observation(
    request, subject, "original-capture",
  )
  let transition = @remote.prepare_durable_execution_evidence(record, evidence).unwrap()
  guard journal.commit_transition(transition)
    is Err(Protocol(@remote.InvalidTransition)) else {
    fail("CID-only evidence transition was accepted")
  }
  journal
  .commit_evidence_transition(
    transition,
    evidence,
    subject,
    measurement,
    source_observation=Some(source),
  )
  .unwrap()
  assert_true(journal.close())

  let reopened = open_journal(
    library,
    database_path,
    1048576L,
    test_control(test_site()),
  ).unwrap()
  let restored = reopened.observation(request).unwrap()
  guard recovered_site_dispatch_evidence(restored) is Some(restored_evidence) else {
    fail("durable execution evidence was not restored")
  }
  guard recovered_site_dispatch_subject(restored) is Some(restored_subject) else {
    fail("durable output subject was not restored")
  }
  guard recovered_site_dispatch_measurement(restored)
    is Some(restored_measurement) else {
    fail("durable output measurement was not restored")
  }
  assert_eq(
    @remote.remote_execution_evidence_cid(restored_evidence),
    @remote.remote_execution_evidence_cid(evidence),
  )
  assert_eq(
    @remote.remote_managed_output_subject_cid(restored_subject),
    @remote.remote_managed_output_subject_cid(subject),
  )
  assert_eq(
    @remote.remote_managed_output_measurement_cid(restored_measurement),
    @remote.remote_managed_output_measurement_cid(measurement),
  )
  let restored_source = recovered_site_dispatch_source_observation(restored)
  let source_wire = @remote.remote_source_observation_json(source)
  assert_eq(
    restored_source.map(@remote.remote_source_observation_json),
    Some(source_wire),
  )
  let status_body = @remote.remote_dispatch_status_json(
    recovered_site_dispatch_record(restored),
    Some(restored_evidence),
    Some(restored_subject),
    Some(restored_measurement),
    source_observation=restored_source,
  ).unwrap()
  let status = @remote.admit_remote_dispatch_response_json(
    status_body,
    request,
    @remote.StatusReply,
  ).unwrap()
  assert_true(@remote.remote_dispatch_response_evidence(status) is Some(_))
  let substituted_body = @remote.remote_dispatch_status_json(
    recovered_site_dispatch_record(restored),
    Some(restored_evidence),
    Some(restored_subject),
    Some(restored_measurement),
    source_observation=Some(
      test_completed_source_observation(request, subject, "substituted-capture"),
    ),
  ).unwrap()
  let substituted = @remote.admit_remote_dispatch_response_json(
    substituted_body,
    request,
    @remote.StatusReply,
  ).unwrap()
  assert_true(reopened.close())
  let open_coordinator = () => {
    let authority = @remote.dispatch_request_journal_key(request)[0]
    open_coordinator_journal(
      library,
      database_path + ".standalone",
      1048576L,
      @remote.create_coordinator_dispatch_journal(authority).unwrap(),
    ).unwrap()
  }
  let standalone = open_coordinator()
  let (_, admitted) = standalone.accept(request).unwrap()
  standalone.commit_response(admitted, status).unwrap()
  assert_true(standalone.close())
  let standalone = open_coordinator()
  let cold = standalone.recover_after("").unwrap().unwrap()
  assert_eq(
    recovered_coordinator_dispatch_source_observation(cold).map(
      @remote.remote_source_observation_json,
    ),
    Some(source_wire),
  )
  let accepted = recovered_coordinator_dispatch_record(cold)
  let revision = @remote.coordinator_dispatch_record_revision(accepted)
  standalone.commit_response(accepted, status).unwrap()
  assert_true(
    standalone.commit_response(accepted, substituted)
    is Err(Protocol(@remote.StateCollision)),
  )
  assert_eq(@remote.coordinator_dispatch_record_revision(accepted), revision)
  assert_true(standalone.close())
  check_borrowed_coordinator_response(
    library,
    database_path + ".coordinator",
    request,
    input,
    status,
    (restored_evidence, restored_subject, restored_measurement),
    manifest,
    material_generation,
  )
}

///|
fn test_original_output_plan(
  request : @remote.DispatchRequest,
  subject : @remote.RemoteManagedOutputSubject,
  manifest : @manifest.PhysicalManifest,
  result_definition : String,
  transfer_attempt : String,
  material_generation : String,
) -> (@remote.RemotePollOutput, String, @transfer.RemoteTransferRequest) {
  let grant = test_cid(
    "4444444444444444444444444444444444444444444444444444444444444444",
  )
  let projection : @remote.RemoteOutputIntentProjection = {
    store_authority_cid: grant,
    publication_attempt_cid: grant,
    result_definition_cid: result_definition,
    ordering_evidence_cid: grant,
    coordinator_authority: @remote.dispatch_request_journal_key(request)[0],
    transfer_attempt,
    transfer_route: @transfer.DirectStream,
    destination_site_key: "receiver-site",
    destination_site_generation: 1,
    transfer_max_bytes: 1L,
    transfer_expires_unix_ms: 2000000000000L,
    source_grant_cid: grant,
    destination_grant_cid: grant,
    route_capability_cid: grant,
    transfer_origin: "https://receiver.example.invalid/output",
  }
  let intent = @remote.prepare_remote_output_intent(request, projection).unwrap()
  let poll = @remote.admit_remote_poll_output_plan_json(
    @remote.remote_poll_output_plan_json(request, intent).unwrap(),
  ).unwrap()
  let payload = @payload.prepare_publication_payload_request(
    grant,
    grant,
    material_generation,
    result_definition,
    manifest.view_contract_cid,
    manifest.schema_contract_cid,
    grant,
    manifest.codec_contract_cid,
    1L,
    1L,
  ).unwrap()
  let transfer = @transfer.prepare_request(
    projection.coordinator_authority,
    transfer_attempt,
    @transfer.DirectStream,
    @remote.dispatch_request_execution_scope(request)[0],
    4,
    projection.destination_site_key,
    projection.destination_site_generation,
    material_generation,
    manifest,
    1L,
    projection.transfer_expires_unix_ms,
    grant,
    grant,
    grant,
  ).unwrap()
  let plan = @remote.prepare_remote_output_plan(
    poll, subject, payload, transfer,
  ).unwrap()
  (poll, @remote.remote_output_plan_json(plan).unwrap(), transfer)
}

///|
fn check_borrowed_coordinator_response(
  library : @sqlite.Library,
  database_path : String,
  request : @remote.DispatchRequest,
  input : @remote.RemoteInputBinding,
  status : @remote.RemoteDispatchResponse,
  output : (
    @remote.RemoteExecutionEvidence,
    @remote.RemoteManagedOutputSubject,
    @remote.RemoteManagedOutputMeasurement,
  ),
  manifest : @manifest.PhysicalManifest,
  material_generation : String,
) -> Unit raise {
  let authority = @remote.dispatch_request_journal_key(request)[0]
  let database = library.open_database(database_path, 1048576L).unwrap()
  let control = @remote.create_coordinator_dispatch_journal(authority).unwrap()
  let write = database.enter_store_operation(None).unwrap()
  let dispatch = @remote.prepare_coordinator_dispatch_intent(control, request).unwrap()
  let original = @remote.remote_poll_dispatch_json(request, input).unwrap()
  let binding = @remote.dispatch_request_execution_scope(request)
  let destination : @remote.RemoteRetainedInputDestination = {
    site_key: binding[0],
    site_generation: 4,
    runtime_bundle_cid: binding[2],
  }
  database.begin_journal_write().unwrap()
  insert_coordinator_dispatch_delivery_in_original_write(
    write, dispatch, original,
  ).unwrap()
  assert_eq(
    claim_coordinator_initial_delivery_in_original_write(
      write, control, request, authority, destination, true, false,
    ).unwrap(),
    Some(original),
  )
  database.commit_journal_write().unwrap()

  let (evidence, subject, measurement) = output
  let matches = record => {
    @remote.coordinator_managed_output_matches(
      record, request, evidence, subject, measurement,
    )
  }
  database.begin_journal_write().unwrap()
  let (pending, _) = stage_coordinator_dispatch_response_in_original_write(
    write, control, request, status,
  ).unwrap()
  assert_false(matches(pending))
  database.rollback_journal_write().unwrap()

  database.begin_journal_write().unwrap()
  let rolled_back = read_coordinator_dispatch_observation_in_original_read(
    write.read_access(),
    control,
    request,
  ).unwrap()
  assert_true(recovered_coordinator_dispatch_evidence(rolled_back) is None)
  assert_true(
    recovered_coordinator_dispatch_source_observation(rolled_back) is None,
  )
  assert_false(matches(recovered_coordinator_dispatch_record(rolled_back)))
  assert_false(
    matches(
      read_current_coordinator_dispatch_in_original_read(
        write.read_access(),
        control,
        request,
      ).unwrap(),
    ),
  )
  let (record, transition) = stage_coordinator_dispatch_response_in_original_write(
    write, control, request, status,
  ).unwrap()
  assert_false(matches(record))
  database.commit_journal_write().unwrap()
  @remote.commit_coordinator_dispatch_transition(transition, true).unwrap()
  assert_true(matches(record))
  assert_eq(@remote.coordinator_dispatch_record_revision(record), 2)
  let result_definition = test_cid(
    "3333333333333333333333333333333333333333333333333333333333333333",
  )
  let (poll, plan_wire, output_transfer) = test_original_output_plan(
    request, subject, manifest, result_definition, "original-transfer", material_generation,
  )
  let save_plan = (write, coordinator, poll, wire) => {
    claim_coordinator_output_plan_in_original_write(
      write, coordinator, poll, wire, result_definition, 1, 4096, 1L,
    )
  }
  database.begin_journal_write().unwrap()
  let (rolled_back_plan, rolled_back_offer) = save_plan(
    write, control, poll, plan_wire,
  ).unwrap()
  database.rollback_journal_write().unwrap()
  database.begin_journal_write().unwrap()
  assert_true(
    write
    .read_access()
    .read(
      "native_coordinator_output",
      @remote.coordinator_output_occurrence_key(poll),
    )
    is Err(@sqlite.NotFound),
  )
  assert_true(
    claim_coordinator_output_plan_in_original_write(
      write, control, poll, plan_wire, authority, 1, 4096, 1L,
    )
    is Err(Protocol(@remote.DispatchIdentityMismatch)),
  )
  let (saved_plan, first_offer) = save_plan(write, control, poll, plan_wire).unwrap()
  database.commit_journal_write().unwrap()
  assert_eq(
    first_offer,
    Some(
      @remote.remote_poll_output_json(
        request,
        @remote.remote_poll_output_intent(poll),
      ).unwrap(),
    ),
  )
  assert_eq(rolled_back_offer, first_offer)
  assert_eq(
    @remote.durable_coordinator_output_record_json(saved_plan),
    @remote.durable_coordinator_output_record_json(rolled_back_plan),
  )

  database.close_checked().unwrap()

  let reopened = library.open_database(database_path, 1048576L).unwrap()
  let cold = @remote.create_coordinator_dispatch_journal(authority).unwrap()
  let write = reopened.enter_store_operation(None).unwrap()
  reopened.begin_journal_write().unwrap()
  let (restored_plan, repeated_offer) = save_plan(write, cold, poll, plan_wire).unwrap()
  assert_true(repeated_offer is None)
  assert_eq(
    @remote.durable_coordinator_output_record_json(restored_plan),
    @remote.durable_coordinator_output_record_json(saved_plan),
  )
  assert_eq(
    @remote.durable_coordinator_output_record_revision(restored_plan),
    1,
  )
  let (other_poll, other_plan, _) = test_original_output_plan(
    request, subject, manifest, result_definition, "another-transfer", material_generation,
  )
  assert_true(
    save_plan(write, cold, other_poll, other_plan) is Err(StateCollision),
  )
  let restored = read_coordinator_dispatch_observation_in_original_read(
    write.read_access(),
    cold,
    request,
  ).unwrap()
  let original = recovered_coordinator_dispatch_record(restored)
  assert_true(matches(original))
  assert_true(recovered_coordinator_dispatch_evidence(restored) is Some(_))
  assert_true(recovered_coordinator_dispatch_subject(restored) is Some(_))
  assert_true(recovered_coordinator_dispatch_measurement(restored) is Some(_))
  assert_eq(
    recovered_coordinator_dispatch_source_observation(restored).map(
      @remote.remote_source_observation_json,
    ),
    @remote.remote_dispatch_response_source_observation(status).map(
      @remote.remote_source_observation_json,
    ),
  )
  let producer_receipt = recovered_coordinator_dispatch_source_observation(
    restored,
  ).unwrap()
  assert_true(
    @remote.remote_source_observation_matches_capture(
      producer_receipt, 0, "original-capture",
    ),
  )
  assert_false(
    @remote.remote_source_observation_matches_capture(
      producer_receipt, 1, "original-capture",
    ),
  )
  assert_false(
    @remote.remote_source_observation_matches_capture(
      producer_receipt, 0, "substituted-capture",
    ),
  )
  let (delivery, current) = read_coordinator_consumer_in_original_read(
    write.read_access(),
    cold,
    request,
  ).unwrap()
  assert_eq(
    @remote.remote_input_binding_cid(
      @remote.remote_poll_dispatch_input_binding(delivery),
    ),
    @remote.remote_input_binding_cid(input),
  )
  assert_true(matches(current))
  assert_true(
    matches(
      read_current_coordinator_dispatch_in_original_read(
        write.read_access(),
        cold,
        request,
      ).unwrap(),
    ),
  )
  let (record, replay) = stage_coordinator_dispatch_response_in_original_write(
    write, cold, request, status,
  ).unwrap()
  assert_true(@remote.coordinator_dispatch_transition_is_replay(replay))
  assert_true(
    claim_coordinator_initial_delivery_in_original_write(
      write, cold, request, authority, destination, true, false,
    )
    is Ok(None),
  )
  reopened.commit_journal_write().unwrap()
  @remote.commit_coordinator_dispatch_transition(replay, true).unwrap()
  assert_eq(@remote.coordinator_dispatch_record_revision(record), 2)
  check_original_output_report(
    reopened, write, cold, request, restored_plan, output_transfer,
  )
  reopened.close_checked().unwrap()
}

///|
fn check_original_output_report(
  database : @sqlite.Database,
  write : @sqlite.NativeStoreWrite,
  coordinator : @remote.CoordinatorDispatchJournal,
  request : @remote.DispatchRequest,
  original : @remote.DurableCoordinatorOutputRecord,
  transfer : @transfer.RemoteTransferRequest,
) -> Unit raise {
  let record = @transfer.open_record(transfer)
  @transfer.commit_transition(@transfer.prepare_start(record).unwrap(), true).unwrap()
  |> ignore
  @transfer.commit_transition(
    @transfer.prepare_source_settled(record, true, false).unwrap(),
    true,
  ).unwrap()
  |> ignore
  @transfer.commit_transition(
    @transfer.prepare_destination_commit(record).unwrap(),
    true,
  ).unwrap()
  |> ignore
  let digest = test_cid(
    "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
  )
  let wire = @remote.durable_coordinator_output_prepare_result_json(
    original,
    @transfer.remote_transfer_reply_json(record).unwrap(),
    digest,
  ).unwrap()
  let mut physical_confirms = 0
  let stage = (confirmed, body) => {
    stage_coordinator_output_report_in_original_write(
      write,
      coordinator,
      request,
      original,
      body,
      1,
      4096,
      1L,
      (payload, claimed_digest, claimed_transfer, claimed_reply) => {
        physical_confirms = physical_confirms + 1
        if confirmed &&
          @transfer.request_cid(claimed_transfer) ==
          @transfer.request_cid(transfer) &&
          @transfer.remote_transfer_reply_json(record) is Ok(actual_reply) &&
          claimed_reply == actual_reply &&
          claimed_digest == digest &&
          @payload.publication_payload_request_identity(payload) ==
          @payload.publication_payload_request_identity(
            @remote.durable_coordinator_output_payload_request(original),
          ) {
          Ok(())
        } else {
          Err(StateCollision)
        }
      },
      issue => issue,
    )
  }
  database.begin_journal_write().unwrap()
  assert_true(stage(false, wire) is Err(StateCollision))
  assert_eq(physical_confirms, 1)
  let ack = stage(true, wire).unwrap()
  database.commit_journal_write().unwrap()
  database.begin_journal_write().unwrap()
  assert_eq(physical_confirms, 2)
  assert_eq(stage(false, wire).unwrap(), ack)
  assert_eq(physical_confirms, 2)
  let key = @remote.durable_coordinator_output_occurrence_key(original)
  assert_eq(
    write.read_access().read("native_coordinator_output", key).unwrap().revision,
    2L,
  )
  assert_true(
    stage(
      false,
      wire.replace(
        old=digest,
        new=test_cid(
          "cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc",
        ),
      ),
    )
    is Err(_),
  )
  assert_eq(physical_confirms, 2)
  database.commit_journal_write().unwrap()
}

///|
test "native Site recovery rejects evidence without its typed observation" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY") is Some(path) else {
    return
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT") is Some(root) else {
    return
  }
  let library = @sqlite.load_library(path).unwrap()
  let database_path = root +
    "/remote-incomplete-observation-" +
    @env.now().to_string() +
    ".sqlite3"
  let site = test_site()
  let journal = open_journal(
    library,
    database_path,
    1048576L,
    test_control(site),
  ).unwrap()
  let request = test_request("dispatch-incomplete-observation")
  let (_, record) = journal.accept(request).unwrap()
  journal
  .commit_transition(
    @remote.prepare_begin_provisioning(record, test_capability(site)).unwrap(),
  )
  .unwrap()
  journal
  .commit_transition(@remote.prepare_begin_remote_execution(record).unwrap())
  .unwrap()
  journal
  .commit_transition(@remote.prepare_confirm_native_settled(record).unwrap())
  .unwrap()
  journal
  .commit_transition(
    @remote.prepare_retain_remote_output(
      record,
      "native-material",
      @remote.remote_output_holding_evidence_cid(request, "native-material", 1L).unwrap(),
    ).unwrap(),
  )
  .unwrap()
  let (evidence, _, _) = test_managed_output(request)
  let transition = @remote.prepare_durable_execution_evidence(record, evidence).unwrap()
  let key = @remote.dispatch_request_attempt_identity(request).unwrap()
  let physical = library.open_database(database_path, 1048576L).unwrap()
  ignore(
    physical
    .compare_exchange(
      "site_dispatch",
      key,
      @remote.dispatch_transition_expected_revision(transition).to_int64(),
      @utf8.encode(
        @remote.dispatch_transition_durable_json(transition).unwrap(),
      ),
    )
    .unwrap(),
  )
  physical.close()
  assert_true(journal.observation(request) is Err(_))
  assert_true(journal.recover_after("") is Err(_))
  assert_true(journal.close())
}

///|
test "native Site restart durably fences the old generation" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY") is Some(path) else {
    return
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT") is Some(root) else {
    return
  }
  let library = @sqlite.load_library(path).unwrap()
  let database_path = root +
    "/remote-restart-" +
    @env.now().to_string() +
    ".sqlite3"
  let old_site = test_site()
  let journal = open_journal(
    library,
    database_path,
    262144L,
    test_control(old_site),
  ).unwrap()
  let request = test_request("dispatch-restart")
  let (_, record) = journal.accept(request).unwrap()
  let stale = open_journal(
    library,
    database_path,
    262144L,
    test_control(test_site()),
  ).unwrap()
  let stale_record = stale.require(request).unwrap()
  let stale_progress = @remote.prepare_begin_provisioning(
    stale_record,
    test_capability(test_site()),
  ).unwrap()
  journal
  .commit_transition(
    @remote.prepare_begin_provisioning(record, test_capability(old_site)).unwrap(),
  )
  .unwrap()
  journal
  .commit_transition(@remote.prepare_begin_remote_execution(record).unwrap())
  .unwrap()
  let next_revision = test_cid(
    "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
  )
  let replacement = @site.create_site(
    "native-site", 5, next_revision, 4, 4, 1048576L, 1048576L,
  ).unwrap()
  assert_eq(journal.restart(replacement).unwrap(), 1)
  assert_eq(@remote.dispatch_record_state_codes(record), [6, 0, 3, 0, 0])
  assert_true(
    stale.accept(
      test_request_for(
        "stale-new",
        8,
        4,
        test_cid(
          "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
        ),
      ),
    )
    is Err(StaleSiteBinding),
  )
  assert_true(stale.commit_transition(stale_progress) is Err(StaleSiteBinding))
  assert_true(stale.require(request) is Ok(_))
  assert_true(stale.close())
  assert_true(journal.close())

  guard open_journal(library, database_path, 262144L, test_control(test_site()))
    is Err(StateCollision) else {
    fail("the old Site generation reopened after restart")
  }
  let reopened_site = @site.create_site(
    "native-site", 5, next_revision, 4, 4, 1048576L, 1048576L,
  ).unwrap()
  let reopened = open_journal(
    library,
    database_path,
    262144L,
    test_control(reopened_site),
  ).unwrap()
  let recovered = reopened.recover_after("").unwrap().unwrap()
  assert_eq(@remote.dispatch_record_state_codes(recovered.1), [6, 0, 3, 0, 0])
  guard reopened.accept(request) is Err(Protocol(@remote.StaleSiteGeneration)) else {
    fail("the old dispatch authority was revived")
  }
  assert_true(
    @remote.prepare_begin_remote_release(recovered.1)
    is Err(@remote.InvalidTransition),
  )
  // This journal fixture explicitly supplies a confirmed physical stop.
  // Restart alone never supplies that fact or permits release.
  let stopped = @remote.prepare_remote_runtime_cleanup(
    recovered.1,
    false,
    true,
    false,
  ).unwrap()
  assert_eq(@remote.remote_runtime_step_action_code(stopped), 2)
  reopened
  .commit_transition(@remote.remote_runtime_step_transition(stopped).unwrap())
  .unwrap()
  reopened
  .commit_transition(@remote.prepare_begin_remote_release(recovered.1).unwrap())
  .unwrap()
  reopened
  .commit_transition(
    @remote.prepare_confirm_remote_release(recovered.1).unwrap(),
  )
  .unwrap()
  assert_eq(@remote.dispatch_record_state_codes(recovered.1), [4, 0, 2, 0, 0])
  let (new_kind, _) = reopened
    .accept(test_request_for("new-generation", 8, 5, next_revision))
    .unwrap()
  assert_eq(new_kind, @remote.NewDispatch)
  assert_true(reopened.close())
}

///|
test "native force loss durably quarantines exact responsibility" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY") is Some(path) else {
    return
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT") is Some(root) else {
    return
  }
  let library = @sqlite.load_library(path).unwrap()
  let database_path = root +
    "/remote-force-loss-" +
    @env.now().to_string() +
    ".sqlite3"
  let site = test_site()
  let journal = open_journal(
    library,
    database_path,
    262144L,
    test_control(site),
  ).unwrap()
  let request = test_request("dispatch-force-loss")
  let (_, record) = journal.accept(request).unwrap()
  assert_true(
    journal.force_loss(record, false)
    is Err(Protocol(@remote.UnauthorizedForceLoss)),
  )
  journal.force_loss(record, true).unwrap()
  assert_eq(@remote.dispatch_record_state_codes(record), [6, 0, 4, 0, 1])
  assert_true(journal.close())

  let reopened = open_journal(
    library,
    database_path,
    262144L,
    test_control(test_site()),
  ).unwrap()
  let recovered = reopened.require(request).unwrap()
  assert_eq(@remote.dispatch_record_state_codes(recovered), [6, 0, 4, 0, 1])
  reopened
  .commit_transition(
    @remote.prepare_reconcile_cleanup_after_loss(recovered).unwrap(),
  )
  .unwrap()
  assert_eq(@remote.dispatch_record_state_codes(recovered), [6, 0, 5, 0, 0])
  assert_true(reopened.close())
}

///|
test "native remote recovery rejects a durable key alias" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY") is Some(path) else {
    return
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT") is Some(root) else {
    return
  }
  let library = @sqlite.load_library(path).unwrap()
  let database_path = root +
    "/remote-alias-" +
    @env.now().to_string() +
    ".sqlite3"
  let site = test_site()
  let journal = open_journal(
    library,
    database_path,
    262144L,
    test_control(site),
  ).unwrap()
  let request = test_request("dispatch-alias")
  let (_, record) = journal.accept(request).unwrap()
  let body = @utf8.encode(@remote.dispatch_record_durable_json(record).unwrap())
  let physical = library.open_database(database_path, 262144L).unwrap()
  ignore(physical.insert("site_dispatch", "alias", body).unwrap())
  physical.close()
  guard journal.recover_after("") is Err(StateCollision) else {
    fail("durable record under a foreign key was restored")
  }
  assert_true(journal.close())
}

///|
test "native Coordinator journal restores intent and uncertainty" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY") is Some(path) else {
    return
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT") is Some(root) else {
    return
  }
  let library = @sqlite.load_library(path).unwrap()
  let database_path = root +
    "/coordinator-" +
    @env.now().to_string() +
    ".sqlite3"
  let first = open_coordinator_journal(
    library,
    database_path,
    1048576L,
    @remote.create_coordinator_dispatch_journal("native-coordinator").unwrap(),
  ).unwrap()
  let request = test_request("coordinator-dispatch")
  let (kind, record) = first.accept(request).unwrap()
  assert_eq(kind, @remote.NewDispatch)
  assert_true(
    first.accept(test_request("competing-dispatch")) is Err(StateCollision),
  )
  first
  .commit_transition(
    @remote.prepare_coordinator_outcome_unknown(record).unwrap(),
  )
  .unwrap()
  assert_true(first.close())
  let reopened = open_coordinator_journal(
    library,
    database_path,
    1048576L,
    @remote.create_coordinator_dispatch_journal("native-coordinator").unwrap(),
  ).unwrap()
  let recovered = reopened.recover_after("").unwrap().unwrap()
  let recovered_record = recovered_coordinator_dispatch_record(recovered)
  assert_eq(@remote.coordinator_dispatch_record_revision(recovered_record), 1)
  assert_eq(
    @remote.coordinator_dispatch_record_state_codes(recovered_record)[1],
    "1",
  )
  assert_true(recovered_coordinator_dispatch_evidence(recovered) is None)
  assert_true(
    reopened
    .recover_after(recovered_coordinator_dispatch_key(recovered))
    .unwrap()
    is None,
  )
  let (retry_kind, retry_record) = reopened.accept(request).unwrap()
  assert_eq(retry_kind, @remote.ExistingDispatch)
  assert_eq(@remote.coordinator_dispatch_record_revision(retry_record), 1)
  assert_true(reopened.close())
}

///|
test "native Coordinator lends the original delivery and current revision from one reopened Journal" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY") is Some(path) else {
    return
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT") is Some(root) else {
    return
  }
  let library = @sqlite.load_library(path).unwrap()
  let path = root +
    "/coordinator-delivery-" +
    @env.now().to_string() +
    ".sqlite3"
  let open = () => {
    open_coordinator_journal(
      library,
      path,
      1048576L,
      @remote.create_coordinator_dispatch_journal("native-coordinator").unwrap(),
    ).unwrap()
  }
  let binding = @remote.prepare_remote_input_binding("{}", 16).unwrap()
  let request = test_request_for(
    "original-delivery",
    7,
    4,
    test_cid("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"),
    input_binding_cid=@remote.remote_input_binding_cid(binding),
  )
  let delivery = @remote.remote_poll_dispatch_json(request, binding).unwrap()
  let journal = open()
  assert_true(journal.read_dispatch_delivery(request) is Err(MissingDispatch))
  let (acceptance, record) = journal
    .accept(request, delivery=Some(delivery))
    .unwrap()
  assert_eq(acceptance, @remote.NewDispatch)
  journal
  .commit_transition(
    @remote.prepare_coordinator_outcome_unknown(record).unwrap(),
  )
  .unwrap()
  let legacy = test_request_for(
    "intent-without-delivery",
    8,
    4,
    test_cid("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"),
    input_binding_cid=@remote.remote_input_binding_cid(binding),
  )
  ignore(journal.accept(legacy).unwrap())
  assert_true(journal.close())
  let reopened = open()
  let (history, original) = reopened.read_dispatch_delivery(request).unwrap()
  assert_eq(original, delivery)
  let durable = @remote.admit_durable_coordinator_dispatch_record(
    @utf8.encode(history),
  ).unwrap()
  assert_eq(@remote.durable_coordinator_dispatch_record_revision(durable), 1)
  let (replay, _) = reopened.accept(request, delivery=Some(delivery)).unwrap()
  assert_eq(replay, @remote.ExistingDispatch)
  let changed_material = @remote.remote_poll_dispatch_materials_json(
    request, binding, "{}",
  ).unwrap()
  assert_true(
    reopened.accept(request, delivery=Some(changed_material))
    is Err(StateCollision),
  )
  assert_true(reopened.read_dispatch_delivery(legacy) is Err(MissingDispatch))
  let offered = @remote.remote_poll_dispatch_json(legacy, binding).unwrap()
  assert_true(
    reopened.accept(legacy, delivery=Some(offered)) is Err(MissingDispatch),
  )
  assert_true(
    reopened.accept(request, delivery=Some(offered)) is Err(Protocol(_)),
  )
  assert_eq(
    reopened.read_dispatch_delivery(request).unwrap(),
    (history, original),
  )
  assert_true(reopened.close())
}

///|
test "native Coordinator uses the caller's active Store Write and Read without taking their ownership" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY") is Some(path) else {
    return
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT") is Some(root) else {
    return
  }
  let library = @sqlite.load_library(path).unwrap()
  let database = library
    .open_database(
      root +
      "/coordinator-borrowed-delivery-" +
      @env.now().to_string() +
      ".sqlite3",
      1048576L,
    )
    .unwrap()
  let binding = @remote.prepare_remote_input_binding("{}", 16).unwrap()
  let request = test_request_for(
    "borrowed-delivery",
    7,
    4,
    test_cid("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"),
    input_binding_cid=@remote.remote_input_binding_cid(binding),
  )
  let original = @remote.remote_poll_dispatch_json(request, binding).unwrap()
  let control = @remote.create_coordinator_dispatch_journal(
    "native-coordinator",
  ).unwrap()
  let admission = @remote.prepare_coordinator_dispatch_intent(control, request).unwrap()
  let write = database.enter_store_operation(None).unwrap()
  let read = write.read_access()
  assert_true(
    insert_coordinator_dispatch_delivery_in_original_write(
      write, admission, original,
    )
    is Err(Physical(_)),
  )
  assert_true(
    read_coordinator_dispatch_delivery_in_original_read(read, control, request)
    is Err(Physical(_)),
  )
  database.begin_journal_write().unwrap()
  insert_coordinator_dispatch_delivery_in_original_write(
    write, admission, original,
  ).unwrap()
  assert_true(read.transaction_active().unwrap())
  database.rollback_journal_write().unwrap()

  database.begin_journal_write().unwrap()
  insert_coordinator_dispatch_delivery_in_original_write(
    write, admission, original,
  ).unwrap()
  database.commit_journal_write().unwrap()
  database.transaction_step(@sqlite.BeginDeferred).unwrap()
  let (history, delivery) = read_coordinator_dispatch_delivery_in_original_read(
    read, control, request,
  ).unwrap()
  assert_eq(
    history,
    @remote.coordinator_dispatch_admission_durable_json(admission).unwrap(),
  )
  assert_eq(delivery, original)
  let (consumer_delivery, record) = read_coordinator_consumer_in_original_read(
    read, control, request,
  ).unwrap()
  assert_true(
    @remote.coordinator_dispatch_intent_matches_request(record, request),
  )
  assert_eq(
    @remote.remote_input_binding_cid(
      @remote.remote_poll_dispatch_input_binding(consumer_delivery),
    ),
    @remote.remote_input_binding_cid(binding),
  )
  assert_eq(@remote.coordinator_dispatch_record_revision(record), 0)
  let foreign = @remote.create_coordinator_dispatch_journal(
    "foreign-coordinator",
  ).unwrap()
  assert_true(
    read_coordinator_dispatch_delivery_in_original_read(read, foreign, request)
    is Err(Protocol(@remote.ForeignCoordinator)),
  )
  assert_true(
    read_coordinator_consumer_in_original_read(read, foreign, request)
    is Err(Protocol(@remote.ForeignCoordinator)),
  )
  assert_true(
    read_current_coordinator_dispatch_in_original_read(read, foreign, request)
    is Err(Protocol(@remote.ForeignCoordinator)),
  )
  assert_true(read.transaction_active().unwrap())
  database.rollback_journal_write().unwrap()
  assert_true(
    read_coordinator_dispatch_delivery_in_original_read(read, control, request)
    is Err(Physical(_)),
  )
  assert_true(
    read_coordinator_consumer_in_original_read(read, control, request)
    is Err(Physical(_)),
  )
  assert_true(
    read_current_coordinator_dispatch_in_original_read(read, control, request)
    is Err(Physical(_)),
  )
  database.close_checked().unwrap()
}

///|
test "native Coordinator offers the original delivery once after its borrowed Write commits" {
  let library_path = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY").unwrap()
  let root = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap()
  let library = @sqlite.load_library(library_path).unwrap()
  let path = root +
    "/coordinator-initial-delivery-" +
    @env.now().to_string() +
    ".sqlite3"
  let database = library.open_database(path, 1048576L).unwrap()
  let binding = @remote.prepare_remote_input_binding("{}", 16).unwrap()
  let bundle = test_cid(
    "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  )
  let request = test_request_for(
    "borrowed-initial-delivery",
    7,
    4,
    bundle,
    input_binding_cid=@remote.remote_input_binding_cid(binding),
  )
  let scope = @remote.dispatch_request_execution_scope(request)
  let authority = @remote.dispatch_request_journal_key(request)[0]
  let destination : @remote.RemoteRetainedInputDestination = {
    site_key: scope[0],
    site_generation: 4,
    runtime_bundle_cid: bundle,
  }
  let control = @remote.create_coordinator_dispatch_journal(authority).unwrap()
  let write = database.enter_store_operation(None).unwrap()
  let admission = @remote.prepare_coordinator_dispatch_intent(control, request).unwrap()
  let original = @remote.remote_poll_dispatch_json(request, binding).unwrap()
  database.begin_journal_write().unwrap()
  insert_coordinator_dispatch_delivery_in_original_write(
    write, admission, original,
  ).unwrap()
  database.commit_journal_write().unwrap()

  let claim = (destination, current, cancelled) => {
    claim_coordinator_initial_delivery_in_original_write(
      write,
      control,
      request,
      authority,
      destination,
      current,
      cancelled,
      expected_delivery=Some(original),
    )
  }
  database.begin_journal_write().unwrap()
  let conflicting = @remote.remote_poll_dispatch_materials_json(
    request, binding, "{}",
  ).unwrap()
  assert_true(
    claim_coordinator_initial_delivery_in_original_write(
      write,
      control,
      request,
      authority,
      destination,
      true,
      false,
      expected_delivery=Some(conflicting),
    )
    is Err(StateCollision),
  )
  assert_true(
    claim({ ..destination, site_generation: 5, }, true, false)
    is Err(Protocol(@remote.StaleSiteGeneration)),
  )
  assert_true(
    claim(
      {
        ..destination,
        runtime_bundle_cid: test_cid(
          "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
        ),
      },
      true,
      false,
    )
    is Err(Protocol(@remote.ForeignSite)),
  )
  assert_true(claim(destination, false, false) is Ok(None))
  assert_true(claim(destination, true, true) is Ok(None))
  assert_true(
    claim(destination, true, false) is Ok(Some(body)) && body == original,
  )
  database.rollback_journal_write().unwrap()

  database.begin_journal_write().unwrap()
  assert_true(
    claim(destination, true, false) is Ok(Some(body)) && body == original,
  )
  database.commit_journal_write().unwrap()
  database.close_checked().unwrap()

  let reopened = library.open_database(path, 1048576L).unwrap()
  let fresh = @remote.create_coordinator_dispatch_journal(authority).unwrap()
  let write = reopened.enter_store_operation(None).unwrap()
  reopened.begin_journal_write().unwrap()
  let (history, saved) = read_coordinator_dispatch_delivery_in_original_read(
    write.read_access(),
    fresh,
    request,
  ).unwrap()
  assert_eq(saved, original)
  let durable = @remote.admit_durable_coordinator_dispatch_record(
    @utf8.encode(history),
  ).unwrap()
  assert_eq(@remote.durable_coordinator_dispatch_record_revision(durable), 1)
  assert_true(
    claim_coordinator_initial_delivery_in_original_write(
      write,
      fresh,
      request,
      authority,
      destination,
      true,
      false,
      expected_delivery=Some(original),
    )
    is Ok(None),
  )
  reopened.commit_journal_write().unwrap()
  reopened.close_checked().unwrap()
}

///|
test "native Coordinator rolls back the intent when the original delivery insert fails" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY") is Some(path) else {
    return
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT") is Some(root) else {
    return
  }
  let library = @sqlite.load_library(path).unwrap()
  let journal = open_coordinator_journal(
    library,
    root +
    "/coordinator-delivery-conflict-" +
    @env.now().to_string() +
    ".sqlite3",
    1048576L,
    @remote.create_coordinator_dispatch_journal("native-coordinator").unwrap(),
  ).unwrap()
  let binding = @remote.prepare_remote_input_binding("{}", 16).unwrap()
  let request = test_request_for(
    "blocked-delivery",
    7,
    4,
    test_cid("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"),
    input_binding_cid=@remote.remote_input_binding_cid(binding),
  )
  let delivery = @remote.remote_poll_dispatch_json(request, binding).unwrap()
  let key = @remote.dispatch_request_attempt_identity(request).unwrap()
  ignore(
    journal.database
    .insert("coordinator_dispatch_delivery", key, @utf8.encode(delivery))
    .unwrap(),
  )
  assert_true(
    journal.accept(request, delivery=Some(delivery))
    is Err(Physical(@sqlite.NotFound)),
  )
  assert_true(journal.read_dispatch_delivery(request) is Err(MissingDispatch))
  assert_true(journal.recover_after("") is Ok(None))
  assert_true(journal.close())
}

///|
test "native Coordinator journal retains exact observation receipts without revising replay" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY") is Some(path) else {
    return
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT") is Some(root) else {
    return
  }
  let library = @sqlite.load_library(path).unwrap()
  let database_path = root +
    "/coordinator-replay-" +
    @env.now().to_string() +
    ".sqlite3"
  let coordinator = open_coordinator_journal(
    library,
    database_path,
    1048576L,
    @remote.create_coordinator_dispatch_journal("native-coordinator").unwrap(),
  ).unwrap()
  let request = test_request("coordinator-replay")
  let (_, record) = coordinator.accept(request).unwrap()
  for revision in [1, 3] {
    coordinator
    .commit_transition(
      @remote.prepare_coordinator_site_observation(
        record,
        revision,
        2,
        0,
        0,
        false,
        false,
        None,
      ).unwrap(),
    )
    .unwrap()
  }
  let key = @remote.dispatch_request_attempt_identity(request).unwrap()
  let before = coordinator.database.read("coordinator_dispatch", key).unwrap()
  assert_eq(before.revision, 2L)
  assert_true(coordinator.close())
  let reopened = open_coordinator_journal(
    library,
    database_path,
    1048576L,
    @remote.create_coordinator_dispatch_journal("native-coordinator").unwrap(),
  ).unwrap()
  let restored = recovered_coordinator_dispatch_record(
    reopened.recover_after("").unwrap().unwrap(),
  )
  for revision in [3, 1] {
    let replay = @remote.prepare_coordinator_site_observation(
      restored,
      revision,
      2,
      0,
      0,
      false,
      false,
      None,
    ).unwrap()
    assert_true(@remote.coordinator_dispatch_transition_is_replay(replay))
    reopened.commit_transition(replay).unwrap()
    let after = reopened.database.read("coordinator_dispatch", key).unwrap()
    assert_eq(after.revision, before.revision)
    assert_eq(after.body, before.body)
    assert_eq(@remote.coordinator_dispatch_record_revision(restored), 2)
    assert_false(
      @remote.coordinator_exact_retransmission_eligible(restored, request),
    )
  }
  assert_true(
    @remote.prepare_coordinator_site_observation(
      restored,
      2,
      2,
      0,
      0,
      false,
      false,
      None,
    )
    is Err(@remote.StateCollision),
  )
  assert_true(
    @remote.prepare_coordinator_site_observation(
      restored,
      1,
      4,
      0,
      0,
      false,
      false,
      None,
    )
    is Err(@remote.StateCollision),
  )
  assert_true(reopened.close())
}

///|
test "native Coordinator journal restores typed completion evidence" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY") is Some(path) else {
    return
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT") is Some(root) else {
    return
  }
  let library = @sqlite.load_library(path).unwrap()
  let database_path = root +
    "/coordinator-evidence-" +
    @env.now().to_string() +
    ".sqlite3"
  let coordinator = open_coordinator_journal(
    library,
    database_path,
    1048576L,
    @remote.create_coordinator_dispatch_journal("native-coordinator").unwrap(),
  ).unwrap()
  let request = test_request("coordinator-evidence")
  let (_, record) = coordinator.accept(request).unwrap()
  let (evidence, subject, measurement) = test_managed_output(request)
  let transition = @remote.prepare_coordinator_managed_output_observation(
    record, 5, 3, 2, 0, true, false, evidence, subject, measurement,
  ).unwrap()
  coordinator
  .commit_transition(
    transition,
    evidence=Some(evidence),
    subject=Some(subject),
    measurement=Some(measurement),
  )
  .unwrap()
  assert_true(coordinator.close())
  let reopened = open_coordinator_journal(
    library,
    database_path,
    1048576L,
    @remote.create_coordinator_dispatch_journal("native-coordinator").unwrap(),
  ).unwrap()
  let recovered = reopened.recover_after("").unwrap().unwrap()
  assert_true(
    @remote.coordinator_completion_evidence_available(
      recovered_coordinator_dispatch_record(recovered),
    ),
  )
  assert_true(recovered_coordinator_dispatch_evidence(recovered) is Some(_))
  assert_true(recovered_coordinator_dispatch_subject(recovered) is Some(_))
  assert_true(recovered_coordinator_dispatch_measurement(recovered) is Some(_))
  assert_true(reopened.close())
}

///|
test "native start claim lets exactly one executor begin an attempt" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY") is Some(path) else {
    return
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT") is Some(root) else {
    return
  }
  let library = @sqlite.load_library(path).unwrap()
  let database_path = root +
    "/remote-start-claim-" +
    @env.now().to_string() +
    ".sqlite3"
  let first_site = test_site()
  let second_site = test_site()
  let first = open_journal(
    library,
    database_path,
    262144L,
    test_control(first_site),
  ).unwrap()
  let second = open_journal(
    library,
    database_path,
    262144L,
    test_control(second_site),
  ).unwrap()
  let request = test_request("dispatch-claim")
  let (_, first_record) = first.accept(request).unwrap()
  let (_, second_record) = second.accept(request).unwrap()
  let first_start = @remote.prepare_begin_provisioning(
    first_record,
    test_capability(first_site),
  ).unwrap()
  let second_start = @remote.prepare_begin_provisioning(
    second_record,
    test_capability(second_site),
  ).unwrap()
  // Both transitions have identical bodies; only the claim decides.
  assert_eq(first.start_claimant(request).unwrap(), None)
  assert_eq(first.claim_start(first_start, "executor-a").unwrap(), Won)
  assert_eq(first.start_claimant(request).unwrap(), Some("executor-a"))
  assert_eq(second.start_claimant(request).unwrap(), Some("executor-a"))
  assert_eq(
    second.claim_start(second_start, "executor-b").unwrap(),
    LostTo("executor-a"),
  )
  // A retry by the winner, as after a lost reply, is recognised.
  assert_eq(
    second.claim_start(second_start, "executor-a").unwrap(),
    AlreadyMine,
  )
  assert_eq(@remote.dispatch_record_state_codes(first_record)[0], 1)
  // Only the start transition can be claimed, by a well-formed claimant.
  assert_true(
    first.claim_start(
      @remote.prepare_begin_remote_execution(first_record).unwrap(),
      "executor-a",
    )
    is Err(Protocol(@remote.InvalidTransition)),
  )
  let other = test_request_for(
    "dispatch-claim-invalid",
    9,
    4,
    test_cid("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"),
  )
  let (_, other_record) = first.accept(other).unwrap()
  assert_true(
    first.claim_start(
      @remote.prepare_begin_provisioning(
        other_record,
        test_capability(first_site),
      ).unwrap(),
      "executor a",
    )
    is Err(Protocol(@remote.InvalidTransition)),
  )
  assert_true(first.close())
  assert_true(second.close())
}

///|
test "native claimant recovery rejects corrupt or foreign durable claims" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY") is Some(path) else {
    return
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT") is Some(root) else {
    return
  }
  let library = @sqlite.load_library(path).unwrap()
  let database_path = root +
    "/claimant-recovery-" +
    @env.now().to_string() +
    ".sqlite3"
  let site = test_site()
  let journal = open_journal(
    library,
    database_path,
    262144L,
    test_control(site),
  ).unwrap()
  let request = test_request("claimant-recovery")
  let (_, record) = journal.accept(request).unwrap()
  assert_eq(journal.start_claimant(request).unwrap(), None)
  journal
  .claim_start(
    @remote.prepare_begin_provisioning(record, test_capability(site)).unwrap(),
    "holder-original",
  )
  .unwrap()
  |> ignore
  assert_true(journal.close())
  assert_true(journal.start_claimant(request) is Err(Closed))
  let reopened = open_journal(
    library,
    database_path,
    262144L,
    test_control(test_site()),
  ).unwrap()
  assert_eq(reopened.start_claimant(request).unwrap(), Some("holder-original"))
  let key = @remote.dispatch_request_attempt_identity(request).unwrap()
  for
    body in [
      "{",
      start_claim_body(
        "holder-original",
        @remote.dispatch_request_identity(test_request("foreign")),
      ),
      start_claim_body(
        "invalid claimant",
        @remote.dispatch_request_identity(request),
      ),
    ] {
    let saved = reopened.database.read("site_start_claim", key).unwrap()
    reopened.database
    .compare_exchange(
      "site_start_claim",
      key,
      saved.revision,
      @utf8.encode(body),
    )
    .unwrap()
    |> ignore
    assert_true(reopened.start_claimant(request) is Err(StateCollision))
  }
  assert_true(reopened.close())
}

///|
test "native start claim and cancellation race on the Accepted state" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY") is Some(path) else {
    return
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT") is Some(root) else {
    return
  }
  let library = @sqlite.load_library(path).unwrap()
  let database_path = root +
    "/remote-start-cancel-" +
    @env.now().to_string() +
    ".sqlite3"
  let site = test_site()
  let journal = open_journal(
    library,
    database_path,
    262144L,
    test_control(site),
  ).unwrap()
  let canceller_site = test_site()
  let canceller = open_journal(
    library,
    database_path,
    262144L,
    test_control(canceller_site),
  ).unwrap()
  // Cancellation first: the claim loses and nothing starts.
  let cancelled_request = test_request("dispatch-cancel-first")
  let (_, record) = journal.accept(cancelled_request).unwrap()
  let (_, cancel_record) = canceller.accept(cancelled_request).unwrap()
  let resender = open_journal(
    library,
    database_path,
    262144L,
    test_control(test_site()),
  ).unwrap()
  let (_, resend_record) = resender.accept(cancelled_request).unwrap()
  let cancel = @remote.prepare_confirm_execution_cancelled(cancel_record).unwrap()
  let resent = @remote.prepare_confirm_execution_cancelled(resend_record).unwrap()
  canceller.commit_transition(cancel).unwrap()
  // The same cancellation sent again is idempotent.
  resender.commit_transition(resent).unwrap()
  assert_true(resender.close())
  assert_eq(
    journal
    .claim_start(
      @remote.prepare_begin_provisioning(record, test_capability(site)).unwrap(),
      "executor-a",
    )
    .unwrap(),
    Cancelled,
  )
  // Claim first: a later cancellation of Accepted cannot apply.
  let started_request = test_request_for(
    "dispatch-claim-first",
    8,
    4,
    test_cid("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"),
  )
  let (_, started) = journal.accept(started_request).unwrap()
  let (_, late) = canceller.accept(started_request).unwrap()
  assert_eq(
    journal
    .claim_start(
      @remote.prepare_begin_provisioning(started, test_capability(site)).unwrap(),
      "executor-a",
    )
    .unwrap(),
    Won,
  )
  assert_true(
    canceller.commit_transition(
      @remote.prepare_confirm_execution_cancelled(late).unwrap(),
    )
    is Err(StateCollision),
  )
  assert_true(journal.close())
  assert_true(canceller.close())
}

///|
test "native journal keeps one exact dispatch envelope per attempt" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY") is Some(path) else {
    return
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT") is Some(root) else {
    return
  }
  let library = @sqlite.load_library(path).unwrap()
  let database_path = root +
    "/remote-envelope-" +
    @env.now().to_string() +
    ".sqlite3"
  let journal = open_journal(
    library,
    database_path,
    262144L,
    test_control(test_site()),
  ).unwrap()
  let request = test_request("dispatch-envelope")
  let key = @remote.dispatch_request_attempt_identity(request).unwrap()
  assert_eq(journal.dispatch_envelope(key).unwrap(), None)
  journal.retain_dispatch_envelope(request, "{\"envelope\":1}").unwrap()
  journal.retain_dispatch_envelope(request, "{\"envelope\":1}").unwrap()
  assert_true(
    journal.retain_dispatch_envelope(request, "{\"envelope\":2}")
    is Err(StateCollision),
  )
  let reader = open_journal(
    library,
    database_path,
    262144L,
    test_control(test_site()),
  ).unwrap()
  assert_eq(reader.dispatch_envelope(key).unwrap(), Some("{\"envelope\":1}"))
  // An envelope past the journal's record bound is refused; nothing is kept.
  let other = test_request_for(
    "dispatch-envelope-large",
    8,
    4,
    test_cid("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"),
  )
  assert_true(
    journal.retain_dispatch_envelope(other, "x".repeat(262145))
    is Err(Physical(@sqlite.BodyTooLarge)),
  )
  assert_eq(
    journal
    .dispatch_envelope(
      @remote.dispatch_request_attempt_identity(other).unwrap(),
    )
    .unwrap(),
    None,
  )
  assert_true(journal.close())
  assert_true(reader.close())
}

///|
test "native journal keeps output intents until their cleanup is complete" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY") is Some(path) else {
    return
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT") is Some(root) else {
    return
  }
  let library = @sqlite.load_library(path).unwrap()
  let database_path = root +
    "/remote-output-intent-" +
    @env.now().to_string() +
    ".sqlite3"
  let journal = open_journal(
    library,
    database_path,
    262144L,
    test_control(test_site()),
  ).unwrap()
  assert_eq(journal.pending_output_intents().unwrap().length(), 0)
  journal.retain_output_intent("sha256:a", "{\"intent\":\"a\"}").unwrap()
  // A retry after a lost reply is idempotent; other bytes are refused.
  journal.retain_output_intent("sha256:a", "{\"intent\":\"a\"}").unwrap()
  assert_true(
    journal.retain_output_intent("sha256:a", "{\"intent\":\"x\"}")
    is Err(StateCollision),
  )
  journal.retain_output_intent("sha256:b", "{\"intent\":\"b\"}").unwrap()
  // Another process sees both, in key order.
  let reader = open_journal(
    library,
    database_path,
    262144L,
    test_control(test_site()),
  ).unwrap()
  assert_eq(reader.pending_output_intents().unwrap(), [
    ("sha256:a", "{\"intent\":\"a\"}"),
    ("sha256:b", "{\"intent\":\"b\"}"),
  ])
  // Completion is recorded once, repeats are idempotent, and only an
  // existing intent can be completed.
  reader.complete_output_intent("sha256:a").unwrap()
  reader.complete_output_intent("sha256:a").unwrap()
  assert_true(reader.complete_output_intent("sha256:c") is Err(MissingDispatch))
  assert_eq(journal.pending_output_intents().unwrap(), [
    ("sha256:b", "{\"intent\":\"b\"}"),
  ])
  // A completed intent is never reopened.
  assert_true(
    journal.retain_output_intent("sha256:a", "{\"intent\":\"a\"}")
    is Err(StateCollision),
  )
  assert_true(journal.close())
  assert_true(reader.close())
}

///|
test "native cancellation tombstone survives restart and delayed dispatch" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY") is Some(path) else {
    fail("SQLite library missing")
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT") is Some(root) else {
    fail("SQLite root missing")
  }
  let library = @sqlite.load_library(path).unwrap()
  let database_path = root +
    "/cancel-unseen-" +
    @env.now().to_string() +
    ".sqlite3"
  let request = test_request("cancel-unseen")
  let original = open_journal(
    library,
    database_path,
    262144L,
    test_control(test_site()),
  ).unwrap()
  let cancelled = original.request_cancellation(request).unwrap()
  assert_eq(@remote.dispatch_record_state_codes(cancelled), [5, 0, 2, 0, 0])
  assert_true(original.cancellation_requested(request).unwrap())
  assert_true(original.close())
  let reopened = open_journal(
    library,
    database_path,
    262144L,
    test_control(test_site()),
  ).unwrap()
  let repeated = reopened.request_cancellation(request).unwrap()
  let (kind, delayed) = reopened.accept(request).unwrap()
  assert_eq(kind, @remote.ExistingDispatch)
  assert_eq(@remote.dispatch_record_state_codes(delayed), [5, 0, 2, 0, 0])
  assert_eq(
    @remote.dispatch_record_revision(repeated),
    @remote.dispatch_record_revision(cancelled),
  )
  assert_eq(
    @remote.dispatch_record_revision(delayed),
    @remote.dispatch_record_revision(cancelled),
  )
  assert_true(
    reopened.accept(test_request("changed-dispatch")) is Err(StateCollision),
  )
  assert_true(reopened.close())
}

///|
test "native cancellation preserves a winning start and excludes a losing one" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY") is Some(path) else {
    fail("SQLite library missing")
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT") is Some(root) else {
    fail("SQLite root missing")
  }
  let library = @sqlite.load_library(path).unwrap()
  let database_path = root +
    "/cancel-race-" +
    @env.now().to_string() +
    ".sqlite3"
  let site = test_site()
  let starter = open_journal(
    library,
    database_path,
    262144L,
    test_control(site),
  ).unwrap()
  let canceller = open_journal(
    library,
    database_path,
    262144L,
    test_control(test_site()),
  ).unwrap()
  let request = test_request("cancel-first")
  let (_, before) = starter.accept(request).unwrap()
  let stale_start = @remote.prepare_begin_provisioning(
    before,
    test_capability(site),
  ).unwrap()
  let cancelled = canceller.request_cancellation(request).unwrap()
  assert_eq(@remote.dispatch_record_state_codes(cancelled), [5, 0, 0, 0, 0])
  assert_eq(starter.claim_start(stale_start, "executor-a").unwrap(), Cancelled)
  let started_request = test_request_for(
    "start-first",
    8,
    4,
    test_cid("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"),
  )
  let (_, started) = starter.accept(started_request).unwrap()
  assert_eq(
    starter
    .claim_start(
      @remote.prepare_begin_provisioning(started, test_capability(site)).unwrap(),
      "executor-b",
    )
    .unwrap(),
    Won,
  )
  let requested = canceller.request_cancellation(started_request).unwrap()
  assert_eq(@remote.dispatch_record_state_codes(requested), [1, 0, 0, 0, 0])
  assert_true(canceller.cancellation_requested(started_request).unwrap())
  assert_eq(
    @remote.dispatch_record_revision(
      canceller.request_cancellation(started_request).unwrap(),
    ),
    @remote.dispatch_record_revision(requested),
  )
  assert_true(canceller.close())
  assert_true(starter.close())
}

///|
test "native cancellation persistence failure rolls back the startable admission" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY") is Some(path) else {
    fail("SQLite library missing")
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT") is Some(root) else {
    fail("SQLite root missing")
  }
  let library = @sqlite.load_library(path).unwrap()
  let database_path = root +
    "/cancel-save-failure-" +
    @env.now().to_string() +
    ".sqlite3"
  let original = open_journal(
    library,
    database_path,
    262144L,
    test_control(test_site()),
  ).unwrap()
  let request = test_request("cancel-save-failure")
  // Occupy the exact attempt with corrupt cancellation bytes. This causes the
  // mutation to fail after BEGIN, before any terminal record can be committed.
  let key = @remote.dispatch_request_attempt_identity(request).unwrap()
  original.database
  .insert("site_cancel_request", key, @utf8.encode("invalid"))
  .unwrap()
  |> ignore
  assert_true(original.request_cancellation(request) is Err(StateCollision))
  assert_true(original.require(request) is Err(MissingDispatch))
  assert_true(original.close())
  let reopened = open_journal(
    library,
    database_path,
    262144L,
    test_control(test_site()),
  ).unwrap()
  assert_true(reopened.require(request) is Err(MissingDispatch))
  assert_true(reopened.request_cancellation(request) is Err(StateCollision))
  assert_true(reopened.close())
}

///|
#borrow(database)
extern "C" fn legacy_test_fail_cancel_commit(
  database : @legacy_handle.LegacyDatabase,
  failures : Int32,
) -> Unit = "actql_native_sqlite_test_fail_commit"

///|
fn test_fail_cancel_commit(
  database : @sqlite.Database,
  failures : Int32,
) -> Unit {
  legacy_test_fail_cancel_commit(
    database.legacy_sqlite_original().unwrap(),
    failures,
  )
}

///|
test "native cancellation commit failure keeps responsibility retryable" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY") is Some(path) else {
    fail("SQLite library missing")
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT") is Some(root) else {
    fail("SQLite root missing")
  }
  let library = @sqlite.load_library(path).unwrap()
  let database_path = root +
    "/cancel-commit-failure-" +
    @env.now().to_string() +
    ".sqlite3"
  let request = test_request("cancel-commit-failure")
  let original = open_journal(
    library,
    database_path,
    262144L,
    test_control(test_site()),
  ).unwrap()
  test_fail_cancel_commit(original.database, 1)
  guard original.request_cancellation(request)
    is Err(TransactionCommit(failure)) else {
    fail("expected a refused COMMIT with confirmed cleanup")
  }
  assert_true(failure.outcome is @sqlite.CommitNotApplied)
  assert_true(failure.primary.reply is @sqlite.SqlNotIssued)
  assert_true(failure.cleanup_failure is None)
  assert_true(original.require(request) is Err(MissingDispatch))
  assert_false(original.cancellation_requested(request).unwrap())
  assert_true(original.close())
  let retry = open_journal(
    library,
    database_path,
    262144L,
    test_control(test_site()),
  ).unwrap()
  let cancelled = retry.request_cancellation(request).unwrap()
  assert_eq(@remote.dispatch_record_state_codes(cancelled), [5, 0, 2, 0, 0])
  assert_eq(
    @remote.dispatch_record_revision(
      retry.request_cancellation(request).unwrap(),
    ),
    @remote.dispatch_record_revision(cancelled),
  )
  assert_true(retry.close())
}

///|
#borrow(database)
extern "C" fn legacy_test_fail_cancel_commit_reply(
  database : @legacy_handle.LegacyDatabase,
  failures : Int32,
) -> Unit = "actql_native_sqlite_test_fail_commit_reply"

///|
fn test_fail_cancel_commit_reply(
  database : @sqlite.Database,
  failures : Int32,
) -> Unit {
  legacy_test_fail_cancel_commit_reply(
    database.legacy_sqlite_original().unwrap(),
    failures,
  )
}

///|
test "native cancellation lost commit reply reuses its terminal record" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY") is Some(path) else {
    fail("SQLite library missing")
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT") is Some(root) else {
    fail("SQLite root missing")
  }
  let library = @sqlite.load_library(path).unwrap()
  let database_path = root +
    "/cancel-commit-reply-" +
    @env.now().to_string() +
    ".sqlite3"
  let request = test_request("cancel-commit-reply")
  let original = open_journal(
    library,
    database_path,
    262144L,
    test_control(test_site()),
  ).unwrap()
  test_fail_cancel_commit_reply(original.database, 1)
  guard original.request_cancellation(request)
    is Err(TransactionCommit(failure)) else {
    fail("expected the original uncertain COMMIT")
  }
  assert_true(failure.outcome is @sqlite.CommitUnknown)
  assert_true(failure.primary.reply is @sqlite.SqlReplyLost)
  assert_true(failure.cleanup_failure is None)
  assert_true(original.require(request) is Err(TransactionFenced))
  assert_true(
    original.cancellation_requested(request) is Err(TransactionFenced),
  )
  let key = @remote.dispatch_request_attempt_identity(request).unwrap()
  guard original.database.prepare_lookup_read()
    is Ok(@sqlite.ReadyLookupRead(child)) else {
    fail("expected one current snapshot from the original Database")
  }
  let cancelled = child
    .read_with_body_limit("site_cancel_request", key, 262144L)
    .unwrap()
  assert_eq(cancelled.revision, 0L)
  assert_eq(
    cancelled.body,
    @utf8.encode(@remote.dispatch_request_json(request).unwrap()),
  )
  child.finish().unwrap()
  assert_true(original.require(request) is Err(TransactionFenced))
  assert_true(original.close())
  let retry = open_journal(
    library,
    database_path,
    262144L,
    test_control(test_site()),
  ).unwrap()
  let saved = retry.require(request).unwrap()
  assert_eq(@remote.dispatch_record_state_codes(saved), [5, 0, 2, 0, 0])
  let repeated = retry.request_cancellation(request).unwrap()
  assert_eq(
    @remote.dispatch_record_revision(repeated),
    @remote.dispatch_record_revision(saved),
  )
  assert_true(retry.cancellation_requested(request).unwrap())
  assert_true(retry.close())
}

///|
test "native cancellation preserves completed execution and rejects stale binding" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY") is Some(path) else {
    fail("SQLite library missing")
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT") is Some(root) else {
    fail("SQLite root missing")
  }
  let library = @sqlite.load_library(path).unwrap()
  let database_path = root +
    "/cancel-settled-" +
    @env.now().to_string() +
    ".sqlite3"
  let site = test_site()
  let owner = open_journal(library, database_path, 262144L, test_control(site)).unwrap()
  let request = test_request("cancel-settled")
  let (_, record) = owner.accept(request).unwrap()
  assert_eq(
    owner
    .claim_start(
      @remote.prepare_begin_provisioning(record, test_capability(site)).unwrap(),
      "executor-c",
    )
    .unwrap(),
    Won,
  )
  owner
  .commit_transition(@remote.prepare_begin_remote_execution(record).unwrap())
  .unwrap()
  owner
  .commit_transition(@remote.prepare_confirm_native_settled(record).unwrap())
  .unwrap()
  let revision = @remote.dispatch_record_revision(record)
  let preserved = owner.request_cancellation(request).unwrap()
  assert_eq(@remote.dispatch_record_state_codes(preserved), [3, 0, 0, 0, 0])
  assert_eq(@remote.dispatch_record_revision(preserved), revision)
  let stale = test_request_for(
    "cancel-stale",
    13,
    3,
    test_cid("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"),
  )
  assert_true(
    owner.request_cancellation(stale)
    is Err(Protocol(@remote.StaleSiteGeneration)),
  )
  assert_true(owner.require(stale) is Err(MissingDispatch))
  assert_false(owner.cancellation_requested(stale).unwrap())
  assert_true(owner.close())
}

///|
#borrow(database)
extern "C" fn legacy_fail_original_site_rollback(
  database : @legacy_handle.LegacyDatabase,
  failures : Int32,
) -> Unit = "actql_native_sqlite_test_fail_rollback"

///|
fn fail_original_site_rollback(
  database : @sqlite.Database,
  failures : Int32,
) -> Unit {
  legacy_fail_original_site_rollback(
    database.legacy_sqlite_original().unwrap(),
    failures,
  )
}

///|
test "Native Site normal lookup and duplicate acceptance refuse a private uncertain row" {
  let library = @sqlite.load_library(
    @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY").unwrap(),
  ).unwrap()
  let root = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap()
  let path = root + "/site-private-admission.sqlite3"
  let site = test_site()
  let request = test_request("site-private-admission")
  let journal = open_journal(library, path, 262144L, test_control(site)).unwrap()
  let same_database : Journal = { ..journal, }
  let prior = test_request_for(
    "site-prior-accepted",
    6,
    4,
    test_cid("a".repeat(64)),
  )
  let (_, committed) = journal.accept(prior).unwrap()
  let start = @remote.prepare_begin_provisioning(
    committed,
    test_capability(site),
  ).unwrap()

  test_fail_cancel_commit(journal.database, 1)
  fail_original_site_rollback(journal.database, 1)
  let acceptance = journal.accept(request)
  let active = journal.database.transaction_state()
  let lookup = journal.require(request)
  let duplicate = same_database.accept(request)
  let claim = same_database.claim_start(start, "original-executor")
  let persisted_start = journal.commit_transition(start)
  let recovery = journal.recover_after("")
  assert_true(journal.close())
  let independent = open_journal(library, path, 262144L, test_control(site)).unwrap()
  let durable = independent.require(request)
  assert_true(independent.close())

  guard acceptance is Err(TransactionCommit(failure)) else {
    fail("expected the original uncertain COMMIT")
  }
  assert_true(failure.primary.reply is @sqlite.SqlNotIssued)
  assert_true(failure.outcome is @sqlite.CommitUnknown)
  guard failure.cleanup_failure is Some(cleanup) else {
    fail("expected to retain the rollback refusal")
  }
  guard cleanup.rollback is Some(Err(rollback)) else {
    fail("expected a refused rollback")
  }
  assert_true(rollback.step is @sqlite.Rollback)
  assert_true(rollback.reply is @sqlite.SqlNotIssued)
  assert_true(cleanup.state is Ok(@sqlite.ActiveSqliteTransaction))
  assert_true(active is Ok(@sqlite.ActiveSqliteTransaction))
  assert_true(durable is Err(MissingDispatch))
  assert_true(lookup is Err(TransactionFenced))
  assert_true(duplicate is Err(TransactionFenced))
  assert_true(claim is Err(TransactionFenced))
  assert_true(persisted_start is Err(TransactionFenced))
  assert_true(recovery is Err(TransactionFenced))
}

///|
extern "C" fn test_start_claim_barrier() -> Int32 = "getchar"

///|
test "native competing processes authorize one physical start for the same revision" {
  // The selected process runner supplies a private database and releases both
  // independent processes only after they prepared the same durable revision.
  guard @env.get_env_var("ACTQL_TEST_NATIVE_START_CLAIM_PHASE") is Some(phase) else {
    return
  }
  let root = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap()
  let library = @sqlite.load_library(
    @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY").unwrap(),
  ).unwrap()
  let site = test_site()
  let journal = open_journal(
    library,
    root + "/start-claim.sqlite3",
    262144L,
    test_control(site),
  ).unwrap()
  let request = test_request("concurrent-start-claim")
  if phase == "seed" {
    let (_, record) = journal.accept(request).unwrap()
    assert_eq(@remote.dispatch_record_revision(record), 0)
    assert_eq(journal.start_claimant(request).unwrap(), None)
  } else {
    assert_true(phase == "claim-a" || phase == "claim-b")
    let record = journal.require(request).unwrap()
    let prepared = @remote.prepare_begin_provisioning(
      record,
      test_capability(site),
    ).unwrap()
    assert_eq(@remote.dispatch_transition_expected_revision(prepared), 0)
    let barrier = @filesystem.open_private_root(root).unwrap()
    ignore(barrier.create_directory(phase + "-ready").unwrap())
    barrier.close().unwrap()
    assert_eq(test_start_claim_barrier(), 10)
    let expected_wire = @remote.dispatch_transition_durable_json(prepared).unwrap()
    match journal.claim_start(prepared, phase).unwrap() {
      Won => {
        // Only this result grants an actual executor entry in the Site.
        assert_eq(journal.start_claimant(request).unwrap(), Some(phase))
        println("NativeStartClaim: " + phase + " won")
      }
      LostTo(winner) => {
        assert_true(winner != phase)
        assert_eq(journal.start_claimant(request).unwrap(), Some(winner))
        println("NativeStartClaim: " + phase + " lost to " + winner)
      }
      _ => fail("unexpected start-claim outcome")
    }
    let durable = journal.require(request).unwrap()
    assert_eq(
      @remote.dispatch_record_request(durable)
      |> @remote.dispatch_request_identity,
      @remote.dispatch_request_identity(request),
    )
    assert_eq(@remote.dispatch_record_revision(durable), 1)
    assert_eq(
      @remote.dispatch_record_durable_json(durable).unwrap(),
      expected_wire,
    )
  }
  assert_true(journal.close())
}
