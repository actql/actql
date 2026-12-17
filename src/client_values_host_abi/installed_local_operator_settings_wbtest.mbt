///|
let retained_operator_settings_fixture : String =
  #|{"version":"actql-config/0.1","account_config":"account.json","state_dir":"/private/example/state","native":{"local":{"account_id":"mock-account","principal":"operator","connection":"project-mock","state_parent":"/private/example","state_name":"state","managed_root":"/private/example/results","sqlite_library":"/private/runtime/libsqlite3","signature_library":"/private/runtime/libcrypto","submission_ttl_ms":60000,"journal_record_limit":128,"journal_snapshot_bytes":8388608,"installation_files":["reviewer.json","run.json","read.json","profile.json"],"run_file":"run.json","read_file":"read.json","reviewer_file":"reviewer.json","run_policy_profile_file":"profile.json"}}}

///|
test "retained Operator settings use the selected roles and bounded funded decoder" {
  let count = Ref(0)
  let funding = Some((retained, execution) => {
    count.val += 1
    retained >= 0L && execution >= retained
  })
  let cursor = @installed_host.native_local_operator_settings_cursor(
    funding,
    retained_operator_settings_fixture,
    max_input_bytes=65536,
    max_nodes=8192,
  )
  let selected = @installed_host.admit_native_local_operator_settings(
    cursor,
    funding~,
  )
  assert_true(count.val > 1)
  assert_eq(selected.principal, "operator")
  assert_eq(selected.connection, "project-mock")
  assert_eq(selected.account_id, "mock-account")
  assert_eq(selected.run_file, Some("run.json"))
  assert_eq(selected.read_file, Some("read.json"))
  assert_eq(selected.reviewer_file, Some("reviewer.json"))
  assert_eq(selected.run_policy_profile_file, Some("profile.json"))
  assert_eq(selected.record_limit, 128)
  assert_eq(selected.snapshot_bytes, 8388608L)
}

///|
test "operator adoption retains the selected Local state and Account originals" {
  let cursor = @installed_host.native_local_operator_settings_cursor(
    None,
    retained_operator_settings_fixture,
  )
  let original = @installed_host.admit_native_local_operator_settings(cursor)
  let settings = { ..original, managed_root: original.state_parent, }
  let source = "/private/example/source"
  let (environment, evidence) = @installed_host.native_local_check_environment_selection(
    (
      #|{"version":"actql-config/0.1","native":{"check_environment":{"file":"environment.json","evidence_bundle_cid":"evidence"}}}
    ),
  )
  assert_eq(evidence, "evidence")
  let files = settings.selected_configuration_names("config.json", environment)
  let input = settings
    .retained_adoption_input("/private/example", source, files)
    .unwrap()
  assert_eq(input.parent_path, "/private/example")
  assert_eq(input.state_name, "state")
  assert_eq(input.source_path, source)
  assert_eq(input.source_name, "account.json")
  assert_eq(input.account_id, "mock-account")
  assert_eq(input.configuration_files, [
    "config.json", "environment.json", "reviewer.json", "run.json", "read.json",
    "profile.json",
  ])
  assert_eq(input.managed_root_path, Some("/private/example/results"))
  assert_true(
    settings.retained_adoption_input("/private/other", source, files)
    is Err(CustodyLost),
  )
  assert_true(
    original.retained_adoption_input("/private/example", source, files)
    is Err(CustodyLost),
  )
  let unexpected = { ..settings, installation_files: [settings.account_file], }
  let issue = try {
    unexpected.selected_configuration_names("config.json", environment)
    |> ignore
    None
  } catch {
    @installed_host.NativeLocalOperatorSettingsIssue(issue) => Some(issue)
  }
  assert_eq(issue, Some("InvalidLocalInstallationSelection"))
}

///|
test "retained Operator settings stop when their original Read refuses funding" {
  let count = Ref(0)
  let funding = Some((_, _) => {
    count.val += 1
    false
  })
  let issue = try {
    @installed_host.native_local_operator_settings_cursor(
      funding, retained_operator_settings_fixture,
    )
    |> ignore
    None
  } catch {
    @installed_host.NativeLocalOperatorSettingsIssue(issue) => Some(issue)
  }
  assert_eq(issue, Some("LocalCommandPreparationLayoutUnavailable"))
  assert_eq(count.val, 1)
}
