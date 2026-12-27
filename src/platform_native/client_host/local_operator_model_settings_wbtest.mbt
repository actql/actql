///|
test "Operator Model authorization selects only an installed original" {
  let wire =
    #|{"version":"actql-config/0.1","account_config":"account.json","native":{"local":{"account_id":"operator","principal":"operator","connection":"local","state_parent":"/test/local","state_name":"host","managed_root":"/test/local","sqlite_library":"/test/libsqlite.dylib","signature_library":"/test/libcrypto.dylib","submission_ttl_ms":60000,"journal_record_limit":8,"journal_snapshot_bytes":8388608,"installation_files":["model-authorization.json"],"model_authorization_file":"model-authorization.json"}}}
  let selected = admit_native_local_operator_settings(
    native_local_operator_settings_cursor(None, wire),
  )
  assert_eq(selected.model_authorization_file, Some("model-authorization.json"))
  let missing = wire.replace(old="[\"model-authorization.json\"]", new="[]")
  assert_eq(
    try {
      admit_native_local_operator_settings(
        native_local_operator_settings_cursor(None, missing),
      )
      |> ignore
      ""
    } catch {
      NativeLocalOperatorSettingsIssue(issue) => issue
    },
    "LocalModelAuthorizationOriginalNotSelected",
  )
  assert_true(selected.upstream_model_outputs is None)
  let configured = wire.replace(
    old="\"model_authorization_file\":",
    new="\"upstream_model_outputs\":",
  )
  let output = admit_native_local_operator_settings(
    native_local_operator_settings_cursor(None, configured),
  )
  assert_eq(output.upstream_model_outputs, Some("model-authorization.json"))
  let missing_output = configured.replace(
    old="[\"model-authorization.json\"]",
    new="[]",
  )
  assert_eq(
    try {
      admit_native_local_operator_settings(
        native_local_operator_settings_cursor(None, missing_output),
      )
      |> ignore
      ""
    } catch {
      NativeLocalOperatorSettingsIssue(issue) => issue
    },
    "LocalModelOutputPolicyOriginalNotSelected",
  )
}

///|
test "Operator adoption keeps registered Task policy originals separate from portable installations" {
  let item =
    #|{"transport":"registered_sdk","task_id":"model-task:registered.v1","provider_id":"models/registered","response_profile":"model-profile.json","response_profile_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","execution_file":"model-execution.json","run_policy_file":"model-policy.json"}
  let portable =
    #|{"task_id":"model-task:portable.v1","provider_id":"models/portable","credential_installation":"portable-key.json","installation_revision":"portable-revision.json","configuration_contract":"portable-contract.json","response_profile":"portable-profile.json","response_profile_cid":"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"}
  let files =
    #|["model-profile.json","model-execution.json","model-policy.json","portable-key.json","portable-revision.json","portable-contract.json","portable-profile.json"]
  let wire =
    #|{"version":"actql-config/0.1","account_config":"account.json","native":{"local":{"account_id":"operator","principal":"operator","connection":"local","state_parent":"/test/local","state_name":"host","managed_root":"/test/local","sqlite_library":"/test/libsqlite.dylib","signature_library":"/test/libcrypto.dylib","submission_ttl_ms":60000,"journal_record_limit":8,"journal_snapshot_bytes":8388608,"installation_files":["placeholder.json"]}}}
  let parse = fn(wire : String) raise NativeLocalOperatorSettingsIssue {
    admit_native_local_operator_settings(
      native_local_operator_settings_cursor(None, wire),
    )
  }
  let configured = fn(items) {
    wire.replace_all(
      old="[\"placeholder.json\"]",
      new=files + ",\"model_http_installations\":[" + items + "]",
    )
  }
  let registered = parse(configured(item))
  assert_true(registered.model_http_installations is None)
  let settings = parse(configured(item + "," + portable))
  assert_eq(settings.selected_model_installation_count(), 2)
  let original = settings.model_registered_sdk_installations.unwrap()[0]
  assert_eq(
    (original.task_id, original.provider_id, original.policy_file),
    ("model-task:registered.v1", "models/registered", "model-policy.json"),
  )
  let limits = @host.client_local_model_task_limits().bodies
  let selection = settings.selected_model_configurations(limits).unwrap()
  assert_true(selection[0].files is PortableModelFiles(_))
  assert_false(selection[0].system_ca_supported)
  assert_true(
    selection[1].files
    is RegisteredModelFiles("model-profile.json", "model-task:registered.v1"),
  )
  assert_eq(selection[1].execution, Some("model-execution.json"))
  let workerd = settings
    .selected_model_configurations(limits, system_ca_supported=true)
    .unwrap()
  assert_true(workerd[0].system_ca_supported)
  assert_false(workerd[1].system_ca_supported)
  assert_eq(selection[1].policy, Some("model-policy.json"))

  for
    (wire, expected) in [
      (
        configured(
          item.replace(old="\"model-policy.json\"", new="\"unselected.json\""),
        ),
        "LocalModelHttpOriginalNotSelected",
      ),
      (
        configured(
          item.replace(
            old="\"model-policy.json\"",
            new="\"model-execution.json\"",
          ),
        ),
        "LocalModelHttpOriginalNotSelected",
      ),
      (
        configured(
          item.replace(old=",\"run_policy_file\":\"model-policy.json\"", new=""),
        ),
        "LocalModelHttpOriginalNotSelected",
      ),
      (
        configured(
          item.replace(
            old="\"transport\":",
            new="\"credential_installation\":\"portable-key.json\",\"transport\":",
          ),
        ),
        "InvalidLocalModelHttpInstallation",
      ),
      (
        configured(
          item +
          "," +
          portable.replace(
            old="model-task:portable.v1",
            new="model-task:registered.v1",
          ),
        ),
        "InvalidLocalModelHttpInstallation",
      ),
    ] {
    let refused = try {
      ignore(parse(wire))
      "accepted"
    } catch {
      NativeLocalOperatorSettingsIssue(issue) => issue
    }
    assert_eq(refused, expected)
  }
}
