///|
fn project_source_test_crypto() -> @crypto.Library {
  @crypto.load_library(
    @env.get_env_var("ACTQL_TEST_NATIVE_CRYPTO_LIBRARY").unwrap(),
    diagnostic_ceiling=Some(256),
  ).unwrap()
}

///|
test "explicit project source adoption selects new bytes in the same Store" {
  let name = "project-source-readoption"
  let host = policy_upgrade_host_fixture(
    name,
    crypto=project_source_test_crypto(),
  )
  let original_adoption = host.adoption_body
  let original_account = host.session.source_body
  let key = local_project_source_selection_key
  assert_true(
    host.database
    .reserve_capacity(
      "client_local_settings", "unrelated", 65536L, 8L, 65536L, 8L,
    )
    .unwrap(),
  )
  assert_true(
    host.database.read("client_local_settings", key) is Err(@sqlite.NotFound),
  )
  let account = "sha256:" + "a".repeat(64)
  let connections =
    #|{"version":"actql-connectors/0.1","connections":{}}
  let first = @utf8.decode(
    local_project_source_body(
      "/project",
      connections,
      standard_account=Some(account),
    ),
  ) catch {
    _ => fail("expected a UTF-8 project Source document")
  }
  let second = @utf8.decode(
    local_project_source_body(
      "/project/next",
      connections,
      standard_account=Some(account),
    ),
  ) catch {
    _ => fail("expected a UTF-8 project Source document")
  }
  let install = (owner : NativeLocalHostConnection, wire : String) => {
    owner
    .adopt_project_source_document(
      @utf8.encode(wire),
      standalone_journal_access(owner.database),
    )
    .unwrap()
  }
  install(host, first)
  let row = host.database.read("client_local_settings", key).unwrap()
  let first_original = local_project_source_original_data(host, row, None).unwrap()
  assert_eq(row.revision, 0L)
  let old_selection = local_project_source_selection(first, first_original, (
    _,
    _,
  ) => true).unwrap()
  assert_eq(old_selection.standard_account, Some(account))
  assert_eq(old_selection.connections.original_wire(), connections)
  install(host, first)
  assert_eq(
    host.database.read("client_local_settings", key).unwrap().revision,
    0L,
  )
  let scope = "sha256:" + "a".repeat(64)
  let epoch = host.epoch.issue_epoch(scope, true, 1000.0).unwrap()
  let reference = prepare_native_client_submission_reference(
    epoch, "uses-first-project-source",
  ).unwrap()
  let (intent, _, request, compiled, _) = submitted_run_test_input(
    reference, "old-project-source-run",
  )
  let (definition, policy) = local_policy_test_packet(
    reference,
    request,
    compiled,
    "old-project-source-run",
    project_source_selection=Some(first_original.document.cid),
  )
  host.journal
  .record_submitted_intent(host.epoch, reference, intent, scope, true, 1001.0)
  .unwrap()
  |> ignore
  let operations = standalone_journal_access(host.database)
  host.journal
  .accept_original_submitted_run(
    host.epoch,
    reference,
    @host.client_submitted_intent_cid(intent),
    request,
    definition,
    scope,
    true,
    local_run_policy_original=Some(policy),
    current_fence=Some(() => true),
    project_source_current=Some(cid => {
      host.project_source_selection_is_current(cid, operations.reads)
    }),
    operations~,
  )
  .unwrap()
  |> ignore
  let unused = @utf8.decode(
    local_project_source_body(
      "/project/unused",
      connections,
      standard_account=Some(account),
    ),
  ) catch {
    _ => fail("expected a UTF-8 project Source document")
  }
  install(host, unused)
  let unused_original = local_project_source_original_data(
    host,
    host.database.read("client_local_settings", key).unwrap(),
    None,
  ).unwrap()
  assert_true(
    host.adopt_project_source_document(
      @utf8.encode(second),
      operations,
      preserve_original=true,
    )
    is Err(SourceChanged),
  )
  let compare_exchange_failed = {
    ..operations,
    compare_exchange: (_, _, _, _) => Err(@sqlite.Collision),
  }
  assert_true(
    host.adopt_project_source_document(
      @utf8.encode(second),
      compare_exchange_failed,
    )
    is Err(Journal(Physical(@sqlite.Collision))),
  )
  assert_eq(
    local_project_source_original_data(
      host,
      host.database.read("client_local_settings", key).unwrap(),
      None,
    ).unwrap().document.cid,
    unused_original.document.cid,
  )
  assert_true(
    host.session.root.inspect_generation(first_original.document.path)
    is Ok(Some(_)),
  )
  assert_true(
    host.session.root.inspect_generation(unused_original.document.path)
    is Ok(Some(_)),
  )
  install(host, second)
  install(host, second)
  assert_true(
    host.session.root.inspect_generation(unused_original.document.path)
    is Ok(None),
  )
  let changed = host.database.read("client_local_settings", key).unwrap()
  assert_eq(changed.revision, 2L)
  assert_eq(
    host.database.read("client_local_installation_custody", "issued").unwrap().body,
    b"0",
  )
  assert_eq(host.adoption_body, original_adoption)
  assert_eq(host.session.source_body, original_account)
  host.close().unwrap()
  let reopened = policy_upgrade_host_fixture(
    name,
    existing=true,
    crypto=project_source_test_crypto(),
  )
  let usage = reopened.database.capacity_usage("client_local_settings").unwrap()
  assert_eq(usage.reserved_bytes, 65536L)
  assert_eq(usage.reserved_objects, 8L)
  let saved = reopened.database.read("client_local_settings", key).unwrap()
  let current = local_project_source_original_data(reopened, saved, None).unwrap()
  assert_eq(
    local_project_source_original_wire(reopened, current.document, _ => true).unwrap(),
    second,
  )
  assert_eq(
    local_project_source_original_wire(reopened, first_original.document, _ => {
      true
    }).unwrap(),
    first,
  )
  let run = reopened.journal.retained(request).unwrap().unwrap()
  assert_eq(
    run.read_project_source_selection().unwrap(),
    Some(first_original.document.cid),
  )
  assert_eq(current.signer.public_key, first_original.signer.public_key)
  assert_eq(current.signer.projection, first_original.signer.projection)
  assert_true(current.signer.restore(reopened.session) is Ok(_))
  assert_eq(reopened.adoption_body, original_adoption)
  assert_eq(reopened.session.source_body, original_account)
  reopened.close().unwrap()
}

///|
test "explicit project adoption retries an interrupted stage at the original input limit" {
  let name = "project-source-interrupted"
  let host = policy_upgrade_host_fixture(
    name,
    crypto=project_source_test_crypto(),
  )
  let wire = "\n".repeat(40000) +
    (
      #|{"version":"actql-connectors/0.1","connections":{}}
    )
  let connections = @host.admit_client_project_connections(wire).unwrap()
  let body = local_project_source_body("/project", connections.original_wire())
  assert_true(
    wire.length().to_int64() < local_project_source_connections_max_bytes,
  )
  assert_true(
    body.length().to_int64() > local_project_source_connections_max_bytes,
  )
  let cid = local_adoption_digest(host.epoch.crypto, body).unwrap()
  let stage = "project-source-" + cid[7:].to_owned() + ".json.stage"
  let writer = host.session.root
    .create_writer(stage, body.length().to_int64())
    .unwrap()
  writer.append(b"interrupted").unwrap()
  writer.close_retaining_files().unwrap()
  assert_true(host.session.root.inspect_generation(stage) is Ok(Some(_)))
  host.close().unwrap()
  let reopened = policy_upgrade_host_fixture(
    name,
    existing=true,
    crypto=project_source_test_crypto(),
  )
  let operations = standalone_journal_access(reopened.database)
  reopened.adopt_project_source_document(body, operations).unwrap()
  let row = reopened.database
    .read("client_local_settings", local_project_source_selection_key)
    .unwrap()
  let original = local_project_source_original_data(reopened, row, None).unwrap()
  let document = local_project_source_original_wire(
    reopened,
    original.document,
    _ => true,
  ).unwrap()
  assert_eq(@utf8.encode(document), body)
  let selected = local_project_source_selection(document, original, (_, _) => {
    true
  }).unwrap()
  assert_eq(selected.directory, "/project")
  assert_eq(selected.connections.original_wire(), wire)
  assert_eq(selected.selection_cid, cid)
  assert_true(reopened.session.root.inspect_generation(stage) is Ok(None))
  reopened.close().unwrap()
}

///|
test "explicit project adoption recovers a sealed key after the selection Write rolls back" {
  let name = "project-source-key-rollback"
  let host = policy_upgrade_host_fixture(
    name,
    crypto=project_source_test_crypto(),
  )
  let wire =
    #|{"version":"actql-connectors/0.1","connections":{}}
  let body = local_project_source_body("/project", wire)
  let cid = local_adoption_digest(host.epoch.crypto, body).unwrap()
  let document : NativeLocalProjectSourceDocument = {
    path: "project-source-" + cid[7:].to_owned() + ".json",
    cid,
    bytes: body.length().to_int64(),
  }
  let operations = standalone_journal_access(host.database)
  let result = host.journal.transaction_with_reads(
    () => {
      host.select_project_source_original_locked(
        document,
        (_, _) => Err(CustodyLost),
        () => {
          host.session
          .create_project_source_signer(host.epoch.crypto)
          .map_err(_ => CustodyLost)
        },
        operations,
      )
    },
    reads=Some(operations.reads),
  )
  assert_true(result is Err(CustodyLost))
  assert_true(
    host.database.read(
      "client_local_settings", local_project_source_selection_key,
    )
    is Err(@sqlite.NotFound),
  )
  assert_true(
    host.session.root.inspect_generation(local_project_source_signing_file)
    is Ok(Some(_)),
  )
  host.close().unwrap()

  let reopened = policy_upgrade_host_fixture(
    name,
    existing=true,
    crypto=project_source_test_crypto(),
  )
  reopened
  .adopt_project_source_document(
    body,
    standalone_journal_access(reopened.database),
  )
  .unwrap()
  let row = reopened.database
    .read("client_local_settings", local_project_source_selection_key)
    .unwrap()
  let selected = local_project_source_original_data(reopened, row, None).unwrap()
  assert_eq(row.revision, 0L)
  assert_eq(selected.document.cid, cid)
  assert_true(selected.signer.restore(reopened.session) is Ok(_))
  reopened.close().unwrap()
}
