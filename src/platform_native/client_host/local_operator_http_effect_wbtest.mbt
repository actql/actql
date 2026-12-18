///|
test "Operator HTTP Effect originals only use exact selected file paths" {
  let selected = ["effect.json", "site.json", "published.json"]
  let source = "/test/installed/source"
  assert_eq(
    local_operator_http_effect_file(selected, source, source + "/site.json"),
    Some("site.json"),
  )
  for
    path in [
      "/other/source/site.json", "/test/installed/source/../source/site.json", "/test/installed/source/unselected.json",
      "site.json",
    ] {
    assert_eq(local_operator_http_effect_file(selected, source, path), None)
  }
}

///|
test "Operator HTTP Effect references keep the exact adopted Account" {
  let profile =
    #|{"version":"actql-installed-salesforce-effect/0.1","connectorId":"salesforce","siteProfilePath":"/test/installed/source/site.json","publicationPath":"/test/installed/source/published.json","accountConfigurationWire":"{\"account\":\"original\"}","writes":[]}
  let cursor = native_local_operator_settings_cursor(
    None,
    profile,
    max_input_bytes=65536,
    max_nodes=8192,
  )
  assert_eq(
    local_operator_http_effect_file_references(
      cursor, b"{\"account\":\"original\"}",
    ),
    Some(
      (
        "/test/installed/source/site.json", "/test/installed/source/published.json",
      ),
    ),
  )
  assert_eq(
    local_operator_http_effect_file_references(
      cursor, b"{\"account\":\"other\"}",
    ),
    None,
  )
  assert_eq(
    local_operator_http_effect_file_references(
      cursor, b"{\"account\": \"original\"}",
    ),
    None,
  )
}

///|
test "existing Operator adoption applies the same bound before reading HTTP originals" {
  let crypto = epoch_test_crypto()
  let required = [
    "config.json", "environment.json", "runtime.json", "profile.json", "run.json",
    "read.json", "retention.json", "store.json",
  ]
  let input : NativeLocalExistingAdoptionInput = {
    parent_path: "/test/installed",
    state_name: @host.client_local_journal_state_directory(),
    source_path: "/test/installed/source",
    source_name: "account.json",
    account_id: "local-cli",
    configuration_files: required,
    managed_root_path: Some("/test/installed/results"),
  }
  assert_true(
    prepare_native_local_existing_adoption_capture_in_current_read_context(
      input, crypto, 256,
    )
    is Ok(_),
  )
  let expanded = required + ["effect.json", "site.json", "published.json"]
  assert_true(
    prepare_native_local_existing_adoption_capture_in_current_read_context(
      { ..input, configuration_files: expanded, },
      crypto,
      256,
    )
    is Err(ConfigurationLimit),
  )
  crypto.close_checked().unwrap()
}

///|
test "only the configured Operator HTTP group contributes three original slots" {
  let expected : NativeLocalHttpEffectFiles = {
    profile: "effect.json",
    site: "site.json",
    publication: "published.json",
  }
  let usual = [
    "config.json", "environment.json", "runtime.json", "profile.json", "run.json",
    "read.json", "retention.json", "store.json", "material-read.json", "file-read.json",
  ]
  let names = usual + [expected.profile, expected.site, expected.publication]
  assert_true(local_adoption_configuration_count_supported(usual, None))
  assert_false(local_adoption_configuration_count_supported(names, None))
  assert_true(
    local_adoption_configuration_count_supported(
      names,
      None,
      effect_http=Some(expected),
    ),
  )
  assert_false(
    local_adoption_configuration_count_supported(
      names,
      None,
      effect_http=Some({ ..expected, site: "unselected-site.json", }),
    ),
  )
  assert_false(
    local_adoption_configuration_count_supported(
      names,
      None,
      effect_http=Some({ ..expected, site: expected.profile, }),
    ),
  )
  assert_true(
    @host.client_local_configuration_selection_limits(0, 0, http_effect=true)
    is Some((8192, 146, 4)),
  )
}
