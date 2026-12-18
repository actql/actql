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
}
