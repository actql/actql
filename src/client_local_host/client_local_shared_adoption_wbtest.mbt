///|
// Synthetic library descriptors paired with the existing packaged DATA. This
// fixture does not open a Runtime, SQLite connection or physical Store.
fn shared_adoption_runtime_fixture(
  assets : @publication_host.ClientLocalProductAssets,
) -> @publication_host.ClientNativeLocalRuntime {
  let library = role => {
    Json::object(
      Map([
        ("role", Json::string(role)),
        ("path", Json::string("lib/" + role + ".bin")),
        ("bytes", Json::number(64)),
        ("sha256", Json::string("0".repeat(64))),
        ("license", Json::string("licenses/fixture.txt")),
        (
          "dependencies",
          Json::array([Json::string("/usr/lib/libSystem.B.dylib")]),
        ),
        ("abi", Json::object(Map([("minimumMacOS", Json::string("14.0"))]))),
      ]),
    )
  }
  let entries = [
    ("environment", assets.environment),
    ("registry", assets.registry),
    ("values", assets.values),
    ("fragment", assets.fragment),
    ("result-policy", assets.result_policy),
  ]
  if assets.ordered is Some(ordered) {
    entries.push(("ordered", ordered))
  }
  let source = "a".repeat(40)
  let wire = Json::object(
    Map([
      ("sourceSha", Json::string(source)),
      ("platform", Json::string("darwin-arm64")),
      ("libraries", Json::array([library("sqlite"), library("crypto")])),
      (
        "assets",
        Json::array(
          entries.map(entry => {
            let bytes = @utf8.encode(entry.1)
            Json::object(
              Map([
                ("role", Json::string(entry.0)),
                ("path", Json::string("data/" + entry.0 + ".json")),
                ("bytes", Json::number(bytes.length().to_double())),
                ("sha256", Json::string(@sha.hex(bytes))),
              ]),
            )
          }),
        ),
      ),
      (
        "licenses",
        Json::array([
          Json::object(
            Map([
              ("path", Json::string("licenses/fixture.txt")),
              ("bytes", Json::number(1)),
              ("sha256", Json::string("0".repeat(64))),
            ]),
          ),
        ]),
      ),
    ]),
  ).stringify()
  @publication_host.admit_client_native_local_runtime(
    wire,
    source,
    "darwin-arm64",
    @sha.hex(@utf8.encode(wire)),
  ).unwrap()
}

///|
test "shared adoption joins first files before applying the original 21 rows once" {
  let parent = "/private/shared"
  let source = parent + "/source"
  let assets = @publication_host.client_local_product_assets()
  let runtime = shared_adoption_runtime_fixture(assets)
  let originals = @publication_host.client_local_product_shared_native_originals(
    parent, "/private/lib/sqlite.dylib", "/private/lib/crypto.dylib", "2026-10-12T00:00:00.000Z",
    assets, runtime,
  ).unwrap()
  assert_eq(originals.length(), 9)
  let (_, account_bytes) = originals
    .iter()
    .find_first(entry => entry.0 == "account.json")
    .unwrap()
  let selected = originals.filter(entry => entry.0 != "account.json")
  assert_true(
    @publication_host.client_local_product_shared_native_originals(
      "/private/shared/..", "/private/lib/sqlite.dylib", "/private/lib/crypto.dylib",
      "2026-10-12T00:00:00.000Z", assets, runtime,
    )
    is Err(_),
  )
  let account = @authorization.admit_account_configuration_json(
    @utf8.decode(account_bytes),
  ).unwrap()
  let state = (1UL, 3UL)
  let journal = (1UL, 4UL)
  let physical : @publication_host.ClientLocalInitializationPhysical = {
    nonce: "aa".repeat(32),
    parent: (1UL, 2UL),
    root: state,
    source_root: (1UL, 5UL),
    source_file: "account.json",
    source_path: source,
    source_generation: (1UL, 7UL, account_bytes.length().to_int64()),
    state_name: "state",
  }
  let managed : @publication_host.ClientLocalOriginalManagedRoot = {
    device: 1UL,
    inode: 8UL,
    path: parent + "/results",
  }
  let observed : (UInt64, (String, Bytes)) -> @publication_host.ClientLocalSharedSettingsFile = (
    inode,
    file,
  ) => {
    source_root: physical.source_root,
    original: {
      content_cid: "sha256:" + @sha.hex(file.1),
      device: 1UL,
      inode,
      name: file.0,
      size: file.1.length().to_int64(),
    },
    body: file.1,
  }
  let selected_files : Array[@publication_host.ClientLocalSharedSettingsFile] = selected.mapi((
      index,
      file,
    ) => observed((10 + index).to_uint64(), file),
  )
  let foreign_runtime = selected_files.map(file => {
    if file.original.name == "runtime.json" {
      observed(file.original.inode, ("runtime.json", b"foreign runtime"))
    } else {
      file
    }
  })
  assert_true(
    prepare_client_local_shared_adoption(
      "config.json",
      foreign_runtime,
      account,
      account_bytes,
      physical,
      managed,
      runtime,
      None,
    )
    is Err(ForeignSharedAdoptionRuntime),
  )
  let prepared = prepare_client_local_shared_adoption(
    "config.json",
    selected_files,
    account,
    account_bytes,
    physical,
    managed,
    runtime,
    None,
  ).unwrap()
  let generated = client_local_shared_adoption_fresh_files(prepared)
  assert_eq(generated.length(), 4)
  let files = selected_files.copy()
  files.append(
    generated.mapi((index, file) => observed((18 + index).to_uint64(), file)),
  )
  let replaced = files.copy()
  let original_file = files[0]
  replaced[0] = { ..original_file, source_root: (1UL, 9UL), }
  assert_true(
    seal_client_local_shared_adoption(prepared, replaced)
    is Err(ChangedSharedAdoptionFile),
  )
  replaced[0] = {
    ..original_file,
    original: { ..original_file.original, inode: 101UL, },
  }
  assert_true(
    seal_client_local_shared_adoption(prepared, replaced)
    is Err(ChangedSharedAdoptionFile),
  )
  let admitted = seal_client_local_shared_adoption(prepared, files).unwrap()
  assert_true(
    seal_client_local_shared_adoption(prepared, files)
    is Err(SharedAdoptionOriginalAlreadySelected),
  )
  let (settings, initialization) = client_local_shared_adoption_originals(
    admitted,
  )
  let configuration_generation = (1UL, 9UL, account_bytes.length().to_int64())
  let configuration = @publication_host.client_local_configuration_custody_body(
    initialization, configuration_generation,
  ).unwrap()
  let adoption = @publication_host.client_local_journal_custody_body(
    initialization, configuration, journal,
  ).unwrap()
  let custody : @publication_host.ClientLocalSharedSettingsCustody = {
    initialization,
    configuration,
    journal: adoption,
    configuration_generation,
    journal_generation: (journal.0, journal.1, 0L),
  }
  assert_true(
    select_client_local_shared_adoption_first_file(
      admitted,
      state,
      custody,
      @publication_host.RetainedMarker(adoption),
    )
    is Err(ForeignSharedAdoptionWrite),
  )
  let first = select_client_local_shared_adoption_first_file(
    admitted,
    state,
    custody,
    @publication_host.FirstFile(journal),
  ).unwrap()
  assert_true(
    select_client_local_shared_adoption_first_file(
      admitted,
      state,
      custody,
      @publication_host.FirstFile(journal),
    )
    is Err(SharedAdoptionOriginalAlreadySelected),
  )
  let publication : @publication_host.ClientLocalPublicationStorePhysical = {
    installation_root: physical.parent,
    managed_root: (managed.device, managed.inode),
    database: (1UL, 30UL),
  }
  let observations = Ref(0)
  let inserts = Ref(0)
  let offered : Ref[Array[@publication_host.ClientJournalPhysicalMutation]?] = Ref(
    None,
  )
  let port : ClientLocalSharedAdoptionWritePort[(UInt64, UInt64), String] = {
    observe: database => {
      observations.val += 1
      Ok((state, database))
    },
    insert: (_, rows) => {
      inserts.val += 1
      offered.val = Some(rows)
      Ok(())
    },
  }
  let key = Bytes::make(32, 0x11)
  assert_true(
    stage_client_local_shared_adoption_rows(
      first,
      publication,
      PublicationCatalogNotReturned,
      journal,
      port,
      key,
    )
    is Err(SharedAdoptionRefused(SharedAdoptionPublicationNotReturned)),
  )
  let committed = PublicationCatalogCommittedAndReturned(
    publication,
    settings.run.store_authority_cid,
  )
  assert_true(
    stage_client_local_shared_adoption_rows(
      first,
      { ..publication, database: (1UL, 31UL), },
      committed,
      journal,
      port,
      key,
    )
    is Err(SharedAdoptionRefused(ForeignSharedAdoptionPublication)),
  )
  assert_eq(observations.val, 0)
  assert_true(
    stage_client_local_shared_adoption_rows(
      first,
      publication,
      committed,
      (1UL, 31UL),
      port,
      key,
    )
    is Err(SharedAdoptionRefused(ForeignSharedAdoptionWrite)),
  )
  assert_eq(inserts.val, 0)
  assert_true(
    stage_client_local_shared_adoption_rows(
      first,
      publication,
      committed,
      journal,
      port,
      Bytes::make(31, 0),
    )
    is Err(SharedAdoptionRefused(InvalidSharedAdoptionEpoch)),
  )
  assert_eq(inserts.val, 0)
  assert_true(
    stage_client_local_shared_adoption_rows(
      first, publication, committed, journal, port, key,
    )
    is Ok(_),
  )
  let rows = offered.val.unwrap()
  assert_eq(rows.length(), 21)
  assert_true(rows.all(row => row.expected_revision is None))
  assert_eq(rows[7].body, adoption)
  assert_eq(rows[8].body, settings.manifest)
  assert_eq(
    client_local_shared_adoption_initial_rows(first).unwrap().length(),
    21,
  )
  assert_true(
    stage_client_local_shared_adoption_rows(
      first, publication, committed, journal, port, key,
    )
    is Err(SharedAdoptionRefused(SharedAdoptionWriteAlreadyStaged)),
  )
  assert_eq(inserts.val, 1)
}
