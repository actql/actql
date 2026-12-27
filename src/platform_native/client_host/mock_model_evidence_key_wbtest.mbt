///|
#cfg(target="native")
test "Native evidence reopens with the independent key of its adopted Store" {
  let host = policy_host_fixture("independent-content-key")
  let path = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap()
  let parent = @filesystem.open_private_root(path).unwrap()
  let foreign_parent = "foreign-independent-content-key"
  parent.create_directory(foreign_parent).unwrap() |> ignore
  parent.close().unwrap()
  let foreign = policy_host_fixture(
    foreign_parent,
    state_parent=Some(path + "/" + foreign_parent),
  )
  let foreign_key = native_content_evidence_key(
    foreign,
    journal_test_read_access(foreign.database, []),
  ).unwrap()
  let calls = []
  let reads = journal_test_read_access(host.database, calls)
  let key = native_content_evidence_key(host, reads).unwrap()
  let epoch = read_epoch_custody(host.database).unwrap().0
  assert_true(key != epoch)
  let session = host.session
  let authority = session.settings.manifest_cid
  let crypto = host.epoch.crypto
  let cid = "sha256:" + "a".repeat(64)
  let envelope = crypto
    .seal_private_evidence(key, "continuation_record", cid, b"waiting original")
    .unwrap()
  assert_true(
    open_native_content_evidence_key(
      session.root,
      foreign.session.journal_installation,
      authority,
      crypto,
      fresh=false,
    )
    is Err(ContentEvidenceKeyUnavailable),
  )
  host.close().unwrap()
  let reads_before_closed_key = calls.length()
  assert_true(
    native_content_evidence_key(host, reads)
    is Err(ContentEvidenceKeyUnavailable),
  )
  assert_eq(calls.length(), reads_before_closed_key)
  let reopened = policy_host_fixture("independent-content-key", existing=true)
  let reads = journal_test_read_access(reopened.database, [])
  let restored_key = native_content_evidence_key(reopened, reads).unwrap()
  assert_eq(
    crypto
    .open_private_evidence(restored_key, "continuation_record", cid, envelope)
    .unwrap(),
    b"waiting original",
  )
  let session = reopened.session
  let name = "private-evidence.key"
  let original = session.root.inspect_generation(name).unwrap().unwrap()
  session.root.reclaim_generation(name, original).unwrap()
  assert_true(
    open_native_content_evidence_key(
      session.root,
      session.journal_installation,
      authority,
      crypto,
      fresh=false,
    )
    is Err(ContentEvidenceKeyUnavailable),
  )
  assert_eq(session.root.inspect_generation(name).unwrap(), None)
  local_adoption_write(session.root, name, foreign_key).unwrap() |> ignore
  assert_true(
    open_native_content_evidence_key(
      session.root,
      session.journal_installation,
      authority,
      crypto,
      fresh=false,
    )
    is Err(ContentEvidenceKeyUnavailable),
  )
  foreign.close().unwrap()
  reopened.close().unwrap()
}

///|
#cfg(target="native")
test "Native interrupted key setup refuses reopening without replacing its binding" {
  let state = "interrupted-content-key"
  let (path, source, parent, _) = local_selected_source(state)
  let crypto = epoch_test_crypto()
  let session = begin_native_local_host_adoption(
    path, state, path, source, "operator", crypto,
  ).unwrap()
  let root = parent.open_child(state).unwrap()
  let key = "private-evidence.key"
  let binding = "private-evidence-binding"
  let original = root.inspect_generation(binding).unwrap().unwrap()
  assert_eq(original.size, 214L)
  root
  .reclaim_generation(key, root.inspect_generation(key).unwrap().unwrap())
  .unwrap()
  root.sync_directory().unwrap()
  assert_true(session.close())
  assert_true(
    begin_native_local_host_adoption(
      path, state, path, source, "operator", crypto,
    )
    is Err(ContentEvidenceKeyUnavailable),
  )
  assert_eq(root.inspect_generation(key).unwrap(), None)
  assert_eq(root.inspect_generation(binding).unwrap(), Some(original))
  root.close().unwrap()
  parent.close().unwrap()
}

///|
#cfg(target="native")
test "Native independent evidence key still refuses absent original epoch custody" {
  let host = policy_host_fixture("independent-evidence-missing-epoch")
  let calls : Array[String] = []
  let original = journal_test_read_access(host.database, calls)
  let requested : Array[(String, String)] = []
  let reads = {
    ..original,
    read: (table, key) => {
      requested.push((table, key))
      Err(@sqlite.NotFound)
    },
  }
  assert_true(
    native_content_evidence_key(host, reads) is Err(Epoch(CustodyLost)),
  )
  assert_eq(requested, [("client_submission_epoch", "authority")])
  assert_true(read_epoch_custody(host.database).unwrap().0.length() == 32)
  host.close().unwrap()
}
