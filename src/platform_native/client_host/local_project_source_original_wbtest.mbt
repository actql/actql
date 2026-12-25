///|
test "explicit project source adoption selects new bytes in the same Store" {
  let name = "project-source-readoption"
  let host = policy_upgrade_host_fixture(name)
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
  let first =
    #|{"directory":"/project","connections":"first"}
  let second =
    #|{"directory":"/project","connections":"second"}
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
  install(host, first)
  assert_eq(
    host.database.read("client_local_settings", key).unwrap().revision,
    0L,
  )
  install(host, second)
  let changed = host.database.read("client_local_settings", key).unwrap()
  assert_eq(changed.revision, 1L)
  assert_eq(
    host.database.read("client_local_installation_custody", "issued").unwrap().body,
    b"0",
  )
  assert_eq(host.adoption_body, original_adoption)
  assert_eq(host.session.source_body, original_account)
  host.close().unwrap()
  let reopened = policy_upgrade_host_fixture(name, existing=true)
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
  let host = policy_upgrade_host_fixture(name)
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
  let reopened = policy_upgrade_host_fixture(name, existing=true)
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
