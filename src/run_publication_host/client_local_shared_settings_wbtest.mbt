///|
test "shared settings preflight never confirms roles without the full live inventory" {
  let account_body = initialization_fixture_account()
  let account = local_scope_test_account()
  let physical = initialization_fixture_physical()
  let names = shared_settings_files.copy()
  for name in ["config.json", "read.json", "run.json"] {
    names.push(name)
  }
  names.sort_by((left, right) => left.lexical_compare(right))
  let body = b"sample"
  let files : Array[ClientLocalOriginalConfigurationFile] = names.mapi((
    index,
    name,
  ) => {
    name,
    content_cid: "sha256:" + @sha.hex(body),
    device: physical.source_root.0,
    inode: (index + 10).to_uint64(),
    size: body.length().to_int64(),
  })
  let managed : ClientLocalOriginalManagedRoot = {
    device: 13UL,
    inode: 14UL,
    path: "/install/results",
  }
  assert_true(
    client_local_configuration_selection_body(files, Some(managed))
    is Err(ConfigurationLimit),
  )
  let settings = encode_client_local_configuration_selection(
    files,
    Some(managed),
    8192,
    128,
    4,
  ).unwrap()
  let initialization = client_local_initialization_body(
    account, account_body, settings, physical,
  ).unwrap()
  let configuration_generation = (9UL, 10UL, account_body.length().to_int64())
  let configuration = client_local_configuration_custody_body(
    initialization, configuration_generation,
  ).unwrap()
  let journal = client_local_journal_custody_body(
    initialization,
    configuration,
    (11UL, 12UL),
  ).unwrap()
  let custody : ClientLocalSharedSettingsCustody = {
    initialization,
    configuration,
    journal,
    configuration_generation,
    journal_generation: (11UL, 12UL, 8192L),
  }
  let adoption : ClientJournalPhysicalRow = {
    key: client_local_journal_adoption_point().key.key,
    revision: 0L,
    body: journal,
  }
  let manifest : ClientJournalPhysicalRow = {
    key: client_local_shared_settings_manifest_point().key.key,
    revision: 0L,
    body: settings,
  }
  assert_true(
    select_client_local_shared_settings_candidates(
      account,
      account_body,
      physical,
      custody,
      Some(adoption),
      Some({ ..manifest, revision: 1L, }),
    )
    is Err(ChangedOriginal),
  )
  let proposed = select_client_local_shared_settings_candidates(
    account,
    account_body,
    physical,
    custody,
    Some(adoption),
    Some(manifest),
  ).unwrap()
  assert_eq(client_local_shared_settings_candidate_files(proposed).length(), 12)
  let calls = Ref(0)
  let result : Result[Unit, ClientLocalSharedSettingsIssue[String]] = with_client_local_shared_settings_original(
    proposed,
    (),
    managed,
    {
      current: _ => Ok(()),
      count_rows: (_, namespace_name, sentinel) => {
        if namespace_name == CLIENT_LOCAL_SETTINGS_NAMESPACE {
          // The capped result includes the unexpected fourteenth row.
          Ok(sentinel)
        } else {
          Ok(1)
        }
      },
      match_exact: (_, _) => Ok(true),
      read_file: (_, _) => {
        calls.val += 1
        Err("unexpected file acquisition")
      },
      fund_rows: (_, _) => Ok(()),
      fund_contents: (_, _) => Ok(()),
    },
    _ => {
      calls.val += 1
      Err(SharedSettingsObservation("unexpected role admission"))
    },
  )
  assert_true(result is Err(ChangedSharedSettings))
  assert_eq(calls.val, 0)
}
