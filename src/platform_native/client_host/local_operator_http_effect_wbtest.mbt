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
    issuer: None,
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
  let with_issuer = { ..expected, issuer: Some("runtime.json"), }
  assert_true(local_http_effect_files_selected(names, with_issuer))
  assert_true(
    local_adoption_configuration_count_supported(
      names,
      None,
      effect_http=Some(with_issuer),
    ),
  )
  for issuer in ["host.json", "unselected-issuer.json", expected.site] {
    assert_false(
      local_http_effect_files_selected(names, {
        ..expected,
        issuer: Some(issuer),
      }),
    )
  }
  assert_true(
    @host.client_local_configuration_selection_limits(0, 0, http_effect=true)
    is Some((8192, 146, 4)),
  )
}
