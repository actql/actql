///|
test "canonical Journal adoption distinguishes the same exclusive first file from retained evidence" {
  let account_original = initialization_fixture_account()
  let account = local_scope_test_account()
  let physical = initialization_fixture_physical()
  let settings_original = b"{\"files\":[],\"managed_root\":null,\"version\":\"actql-native-local-configuration-selection/0.1\"}"
  let settings = prepare_client_local_journal_settings_original([], None).unwrap()
  assert_eq(settings.manifest(), settings_original)
  let configuration_generation = (9UL, 10UL, 270L)
  let initialization = initialization_fixture_body()
  let prepared = prepare_client_local_journal_installation(
    account, account_original, settings_original, physical,
  ).unwrap()
  assert_eq(prepared.initialization_body(), initialization)
  assert_true(
    prepare_client_local_journal_installation(
      account,
      account_original,
      settings_original,
      physical,
      retained_initialization=Some(b"{}"),
    )
    is Err(ChangedOriginal),
  )
  let configuration = client_local_configuration_custody_body(
    initialization, configuration_generation,
  ).unwrap()
  let journal = client_local_journal_custody_body(
    initialization,
    configuration,
    (11UL, 12UL),
  ).unwrap()
  fn select(
    observed,
    row_size,
    source,
    journal_original,
    generation : (UInt64, UInt64),
  ) {
    select_client_local_journal_installation(
      account, account_original, settings_original, source, initialization,
    ).bind(installed => {
      select_client_local_journal_adoption(
        installed,
        source.root,
        configuration_generation,
        (generation.0, generation.1, row_size),
        configuration,
        journal_original,
        observed,
        first_settings=Some(settings),
      )
    })
  }
  let installed = select_client_local_journal_installation(
    account, account_original, settings_original, physical, initialization,
  ).unwrap()
  assert_eq(client_local_journal_installation_state(installed), (3UL, 4UL))
  let explicit = { ..physical, state_name: "selected-state", }
  let explicit_marker = client_local_initialization_body(
    account, account_original, settings_original, explicit,
  ).unwrap()
  assert_true(
    select_client_local_journal_installation(
      account, account_original, settings_original, explicit, explicit_marker,
    )
    is Err(ForeignState),
  )
  assert_true(
    select_client_local_journal_installation(
      account,
      account_original,
      settings_original,
      explicit,
      explicit_marker,
      selected_state_name="selected-state",
    )
    is Ok(_),
  )

  assert_true(
    select_client_local_journal_adoption(
      installed,
      (3UL, 5UL),
      configuration_generation,
      (11UL, 12UL, 0L),
      configuration,
      journal,
      FirstFile((11UL, 12UL)),
    )
    is Err(ForeignState),
  )
  let current = (11UL, 12UL)
  assert_true(
    select_client_local_journal_adoption(
      installed,
      physical.root,
      configuration_generation,
      (11UL, 12UL, 0L),
      configuration,
      journal,
      FirstFile(current),
    )
    is Err(ChangedOriginal),
  )
  let first = select(FirstFile(current), 0L, physical, journal, current).unwrap()
  guard first is InitializeOriginal(original) else {
    fail("expected first original")
  }
  let row = original.exact_row()
  assert_eq(row.namespace_name, "client_local_adoption")
  assert_eq(row.row.key, "adoption")
  assert_eq(row.row.revision, 0L)
  assert_eq(row.row.body, journal)
  assert_true(confirm_client_local_journal_adoption(first, Some(row.row)))

  let (genesis, installation) = prepare_client_local_journal_first_write(
    original,
    Bytes::make(32, 0),
  ).unwrap()
  assert_eq(genesis.length(), 7)
  assert_eq(installation.length(), 2)
  assert_eq(installation[0].target.namespace_name, "client_local_settings")
  assert_eq(installation[0].target.key, "manifest")
  assert_eq(installation[0].body, settings_original)
  assert_eq(installation[1].target.namespace_name, row.namespace_name)
  assert_eq(installation[1].target.key, row.row.key)
  assert_eq(installation[1].body, journal)
  assert_true(installation.iter().all(row => row.expected_revision is None))
  fn select_combined(observed, size, marker) {
    select_client_local_combined_store_adoption(
      installed,
      physical.root,
      configuration_generation,
      (11UL, 12UL, size),
      configuration,
      marker,
      observed,
      first_settings=Some(settings),
    )
  }

  let (combined, custody_cid) = select_combined(FirstFile(current), 0L, journal).unwrap()
  guard combined is InitializeOriginal(combined_original) else {
    fail("expected combined first original")
  }
  let exact = combined_original.exact_row()
  assert_eq(exact.namespace_name, row.namespace_name)
  assert_eq(exact.row.key, row.row.key)
  assert_eq(exact.row.revision, row.row.revision)
  assert_eq(
    custody_cid, "sha256:7ea6e70633f16c976c66cf544d70a9dad86a9ad0864d5ce78e99c6733db3ab54",
  )
  assert_eq(
    exact.row.body,
    b"{\"custody_cid\":\"sha256:7ea6e70633f16c976c66cf544d70a9dad86a9ad0864d5ce78e99c6733db3ab54\",\"device\":\"11\",\"inode\":\"12\",\"store_id\":\"sha256:a00eb9e65a316be101a7d018fb00ab0c8d386269347fcd728d974acb283dc4f5\",\"version\":\"actql-native-local-journal-custody/0.1\"}",
  )
  let (_, combined_installation) = prepare_client_local_journal_first_write(
    combined_original,
    Bytes::make(32, 0),
  ).unwrap()
  assert_eq(combined_installation.length(), installation.length())
  assert_eq(combined_installation[1].body, exact.row.body)
  assert_false(confirm_client_local_journal_adoption(combined, Some(row.row)))
  assert_true(confirm_client_local_journal_adoption(combined, Some(exact.row)))
  let (retained_combined, retained_custody_cid) = select_combined(
    RetainedMarker(journal),
    100L,
    journal,
  ).unwrap()
  assert_eq(retained_custody_cid, custody_cid)
  assert_true(
    confirm_client_local_journal_adoption(retained_combined, Some(exact.row)),
  )
  assert_true(
    select_combined(RetainedMarker(journal), 100L, b"another original")
    is Err(ChangedOriginal),
  )
  let store = Ref(())
  fn current_row(
    contents,
    generation,
  ) -> Result[ClientLocalAdoptionCurrentObservation[Ref[Unit]], Unit] {
    Ok(Observed(store, account, account_original, contents, generation))
  }

  let selected_store = (retained_combined, retained_custody_cid)
  let material = bind_client_local_combined_adopted_host_material(
    store,
    () => current_row(exact.row, current),
    selected_store,
    current,
  ).unwrap()
  assert_eq(material.adoption_cid, custody_cid)
  assert_true(client_local_adopted_current_account(material, store) is Ok(_))
  assert_true(
    bind_client_local_combined_adopted_host_material(
      store,
      () => current_row(row.row, current),
      selected_store,
      current,
    )
    is Err(InvalidOriginal),
  )
  assert_true(
    bind_client_local_combined_adopted_host_material(
      store,
      () => current_row(exact.row, (11UL, 13UL)),
      selected_store,
      current,
    )
    is Err(InvalidOriginal),
  )
  let foreign_file = select_client_local_journal_settings_file(
    "store.json",
    b"other",
    (15UL, 16UL, 5L),
    body => Ok("sha256:" + @sha.hex(body)),
    "invalid",
  ).unwrap()
  let foreign_settings = prepare_client_local_journal_settings_original(
    [foreign_file],
    None,
  ).unwrap()
  assert_true(
    select_client_local_journal_adoption(
      installed,
      physical.root,
      configuration_generation,
      (11UL, 12UL, 0L),
      configuration,
      journal,
      FirstFile(current),
      first_settings=Some(foreign_settings),
    )
    is Err(ChangedOriginal),
  )

  let retained = select(
    RetainedMarker(journal),
    8192L,
    physical,
    journal,
    current,
  ).unwrap()
  assert_true(retained is ObserveRetainedOriginal(_))
  assert_true(confirm_client_local_journal_adoption(retained, Some(row.row)))
  assert_false(confirm_client_local_journal_adoption(retained, None))
  assert_false(
    confirm_client_local_journal_adoption(
      retained,
      Some({ ..row.row, revision: 1L, }),
    ),
  )
  assert_false(
    confirm_client_local_journal_adoption(
      retained,
      Some({ ..row.row, body: b"wrong", }),
    ),
  )
  assert_true(
    select(RetainedMarker(journal), 0L, physical, journal, current)
    is Ok(ObserveRetainedOriginal(_)),
  )
  assert_true(
    select(RetainedMarker(journal), 8192L, physical, journal, (11UL, 13UL))
    is Err(ChangedOriginal),
  )
  assert_true(
    select(RetainedMarker(b"other"), 8192L, physical, journal, current)
    is Err(ChangedOriginal),
  )
  assert_true(
    select(FirstFile((11UL, 13UL)), 0L, physical, journal, current)
    is Err(ChangedOriginal),
  )
  assert_true(
    select(FirstFile(current), 1L, physical, journal, current)
    is Err(ChangedOriginal),
  )
  assert_true(
    select(FirstFile(current), 0L, physical, b"wrong", current)
    is Err(ChangedOriginal),
  )
  assert_true(
    select(CommitUnknown, 0L, physical, journal, current) is Err(CommitUnknown),
  )
  assert_true(
    select(
      FirstFile(current),
      0L,
      { ..physical, state_name: "host", },
      journal,
      current,
    )
    is Err(ForeignState),
  )
  assert_true(
    select(
      FirstFile(current),
      0L,
      { ..physical, root: (3UL, 5UL), },
      journal,
      current,
    )
    is Err(ChangedOriginal),
  )
}

///|
test "first Journal includes exact settings file body from the selected generation" {
  let account = local_scope_test_account()
  let account_body = initialization_fixture_account()
  let physical = initialization_fixture_physical()
  let selected = select_client_local_journal_settings_file(
    "store.json",
    b"original",
    (21UL, 22UL, 8L),
    body => Ok("sha256:" + @sha.hex(body)),
    "invalid",
  ).unwrap()
  let files = [selected]
  let settings = prepare_client_local_journal_settings_original(files, None).unwrap()
  // Mutating the caller's collection cannot alter the adopted file loan.
  files.clear()
  let initialization = client_local_initialization_body(
    account,
    account_body,
    settings.manifest(),
    physical,
  ).unwrap()
  let installed = select_client_local_journal_installation(
    account,
    account_body,
    settings.manifest(),
    physical,
    initialization,
  ).unwrap()
  let config_generation = (9UL, 10UL, account_body.length().to_int64())
  let config = client_local_configuration_custody_body(
    initialization, config_generation,
  ).unwrap()
  let database = (11UL, 12UL)
  let journal = client_local_journal_custody_body(
    initialization, config, database,
  ).unwrap()
  guard select_client_local_journal_adoption(
      installed,
      physical.root,
      config_generation,
      (11UL, 12UL, 0L),
      config,
      journal,
      FirstFile(database),
      first_settings=Some(settings),
    )
    is Ok(InitializeOriginal(first)) else {
    fail("expected first Journal")
  }
  let (_, rows) = prepare_client_local_journal_first_write(
    first,
    Bytes::make(32, 0),
  ).unwrap()
  assert_eq(rows.length(), 3)
  assert_eq(rows[1].target.namespace_name, "client_local_settings")
  assert_eq(rows[1].target.key, "file:store.json")
  assert_eq(rows[1].body, b"original")
  assert_eq(rows[1].expected_revision, None)
  assert_true(
    prepare_client_local_journal_first_write(first, Bytes::make(31, 0))
    is Err(Encoding),
  )
}

///|
test "funded adoption preserves a large manifest in both original Journal openings" {
  let account = local_scope_test_account()
  let account_body = initialization_fixture_account()
  let physical = initialization_fixture_physical()
  let files = Array::makei(136, index => {
    let name = "selected-" + (1000 + index).to_string() + ".json"
    select_client_local_journal_settings_file(
      name,
      b"original",
      (21UL, index.to_uint64(), 8L),
      body => Ok("sha256:" + @sha.hex(body)),
      "invalid",
    ).unwrap()
  })
  assert_true(
    prepare_client_local_journal_settings_original(files, None)
    is Err(ConfigurationLimit),
  )
  let measured = Ref(0)
  let settings = prepare_client_local_journal_settings_original(
    files,
    None,
    fund=Some((bytes, _, _, retain) => {
      if retain {
        measured.val = bytes
      }
      true
    }),
  ).unwrap()
  let body = settings.manifest()
  assert_true(body.length() > CLIENT_LOCAL_SETTINGS_MANIFEST_BYTES)
  assert_eq(measured.val, body.length())
  assert_true(
    prepare_client_local_journal_settings_original(
      files,
      None,
      fund=Some((bytes, _, _, _) => bytes < measured.val),
    )
    is Err(ConfigurationLimit),
  )
  assert_true(
    prepare_client_local_journal_installation(
      account, account_body, body, physical,
    )
    is Err(ChangedOriginal),
  )
  let first = prepare_client_local_journal_installation(
    account,
    account_body,
    body,
    physical,
    settings_manifest=Some(settings.manifest_original()),
  ).unwrap()
  assert_true(
    admit_client_local_settings_manifest(body) is Err(InvalidOriginal),
  )
  assert_true(
    admit_client_local_settings_manifest(
      body,
      fund=Some((bytes, _, _) => bytes < body.length()),
    )
    is Err(ConfigurationLimit),
  )
  let restored = admit_client_local_settings_manifest(
    body,
    fund=Some((bytes, _, _) => bytes == body.length()),
  ).unwrap()
  assert_eq(restored.files.length(), files.length())
  for index = 0; index < files.length(); index = index + 1 {
    let actual = restored.files[index]
    let expected = files[index].description()
    assert_eq(actual.name, expected.name)
    assert_eq(actual.content_cid, expected.content_cid)
    assert_eq(actual.device, expected.device)
    assert_eq(actual.inode, expected.inode)
    assert_eq(actual.size, expected.size)
  }
  let initialization = first.initialization_body()
  assert_true(
    select_client_local_journal_installation(
      account, account_body, body, physical, initialization,
    )
    is Err(ChangedOriginal),
  )
  assert_true(
    select_client_local_journal_installation(
      account,
      account_body,
      body,
      physical,
      initialization,
      settings_manifest=Some(restored),
    )
    is Ok(_),
  )
  let changed = prepare_client_local_journal_settings_original(
    files,
    Some({ device: 1UL, inode: 2UL, path: "/changed", }),
    fund=Some((_, _, _, _) => true),
  ).unwrap()
  assert_true(
    select_client_local_journal_installation(
      account,
      account_body,
      changed.manifest(),
      physical,
      initialization,
      settings_manifest=Some(changed.manifest_original()),
    )
    is Err(ChangedOriginal),
  )
}

///|
test "retained product settings are selected by the original manifest and adoption row" {
  let required = client_local_product_sdk_settings().file_names()
  let account_bytes = initialization_fixture_account()
  let account = local_scope_test_account()
  let physical = initialization_fixture_physical()
  let config_generation = (9UL, 10UL, account_bytes.length().to_int64())
  let db_generation = (11UL, 12UL, 8192L)

  let select = (
    names : Array[String],
    expected : ClientLocalRetainedProductSettings?,
  ) => {
    let names = names.copy()
    names.sort_by((left, right) => left.lexical_compare(right))
    let rows : Array[ClientLocalOriginalConfigurationFile] = names.mapi((
      index,
      name,
    ) => {
      name,
      content_cid: "sha256:" + "a".repeat(64),
      device: 3UL,
      inode: (20 + index).to_uint64(),
      size: 14L,
    })
    let body = client_local_configuration_selection_body(rows, None).unwrap()
    assert_eq(
      client_local_retained_product_manifest_files(body).unwrap(),
      rows.map(file => (file.name, file.content_cid)),
    )
    let init = client_local_initialization_body(
      account, account_bytes, body, physical,
    ).unwrap()
    let original = select_client_local_journal_installation(
      account, account_bytes, body, physical, init,
    ).unwrap()
    let configuration = client_local_configuration_custody_body(
      init, config_generation,
    ).unwrap()
    let journal = client_local_journal_custody_body(
      init,
      configuration,
      (11UL, 12UL),
    ).unwrap()
    let markers : ClientLocalRetainedJournalMarkers = {
      state_identity: physical.root,
      configuration_generation: config_generation,
      database_generation: db_generation,
      configuration,
      journal,
    }
    let adoption : ClientJournalPhysicalRow = {
      key: client_local_journal_adoption_point().key.key,
      revision: 0L,
      body: journal,
    }
    let manifest : ClientJournalPhysicalRow = {
      key: CLIENT_LOCAL_SETTINGS_MANIFEST_KEY,
      revision: 0L,
      body,
    }
    assert_eq(
      select_client_local_retained_product_settings(
        original,
        markers,
        Some(adoption),
        manifest,
      ).to_option(),
      expected,
    )
    assert_true(
      select_client_local_retained_product_settings(
        original,
        markers,
        None,
        manifest,
      )
      is Err(InvalidOriginal),
    )
    assert_true(
      select_client_local_retained_product_settings(
        original,
        markers,
        Some(adoption),
        { ..manifest, revision: 1L, },
      )
      is Err(InvalidOriginal),
    )
    assert_true(
      select_client_local_retained_product_settings(
        original,
        { ..markers, state_identity: (1UL, 1UL), },
        Some(adoption),
        manifest,
      )
      is Err(InvalidOriginal),
    )
    assert_true(
      select_client_local_retained_product_settings(
        original,
        markers,
        Some(adoption),
        { ..manifest, body: body + b"\n", },
      )
      is Err(InvalidOriginal),
    )
    let (selection, _) = select_client_local_combined_store_adoption(
      original,
      physical.root,
      config_generation,
      db_generation,
      configuration,
      journal,
      RetainedMarker(journal),
    ).unwrap()
    guard selection is ObserveRetainedOriginal(combined) else {
      fail("expected retained Store selection")
    }
    assert_eq(
      select_client_local_retained_product_settings_from_adoption(
        original,
        selection,
        Some(combined.row),
        manifest,
      ).to_option(),
      expected,
    )
    assert_true(
      select_client_local_retained_product_settings_from_adoption(
        original,
        selection,
        Some(adoption),
        manifest,
      )
      is Err(InvalidOriginal),
    )
  }
  required.sort_by((left, right) => left.lexical_compare(right))
  select(required, Some(SdkProduct(required)))
  let previous = client_local_product_sdk_settings().file_names(
    include_file_read=false,
  )
  previous.sort_by((left, right) => left.lexical_compare(right))
  select(previous, Some(SdkProduct(previous)))
  let approved = previous.copy()
  approved.push("host.json")
  approved.push("effect-host-attestation.json")
  approved.push("effect-reviewer.json")
  approved.sort_by((left, right) => left.lexical_compare(right))
  select(approved, Some(SdkEffectProduct(approved)))
  let operator = [
    "config.json", "environment.json", "runtime.json", "host.json",
  ]
  select(operator, Some(OperatorProduct("config.json")))
  let bindings = client_local_model_configuration_limit()
  let file_limit = client_local_model_configuration_file_limit(bindings)
  for i in 0..<file_limit {
    operator.push("model-original-" + i.to_string())
  }
  select(operator, Some(OperatorProduct("config.json")))
  let ambiguous = required.copy()
  ambiguous.push("config.json")
  select(ambiguous, None)
  select(["environment.json", "runtime.json"], None)
  select(["config.json", "environment.json"], None)
}

///|
test "interrupted installation requires the exact empty owned Journal and both custody markers" {
  let account_original = initialization_fixture_account()
  let account = @authorization.admit_account_configuration_json(
    @utf8.decode(account_original),
  ).unwrap()
  let physical = initialization_fixture_physical()
  let initialization = client_local_initialization_body(
    account, account_original, b"selected settings", physical,
  ).unwrap()
  let configuration_generation = (
    9UL,
    10UL,
    account_original.length().to_int64(),
  )
  let configuration = client_local_configuration_custody_body(
    initialization, configuration_generation,
  ).unwrap()
  let journal = client_local_journal_custody_body(
    initialization,
    configuration,
    (11UL, 12UL),
  ).unwrap()
  let markers : ClientLocalRetainedJournalMarkers = {
    state_identity: physical.root,
    configuration_generation,
    database_generation: (11UL, 12UL, 0L),
    configuration,
    journal,
  }
  let interrupted = (markers, marker) => {
    client_local_retained_journal_initialization_interrupted(
      account, account_original, physical, initialization, markers, marker,
    )
  }
  assert_true(interrupted(markers, journal))
  assert_false(
    interrupted({ ..markers, database_generation: (11UL, 12UL, 1L), }, journal),
  )
  assert_false(
    interrupted({ ..markers, database_generation: (11UL, 13UL, 0L), }, journal),
  )
  assert_false(
    interrupted(
      {
        ..markers,
        configuration_generation: (9UL, 11UL, configuration_generation.2),
      },
      journal,
    ),
  )
  assert_false(interrupted({ ..markers, state_identity: (1UL, 1UL), }, journal))
  assert_false(interrupted(markers, journal + b"\n"))
  let foreign = journal + b"\n"
  assert_false(interrupted({ ..markers, journal: foreign, }, foreign))
}
