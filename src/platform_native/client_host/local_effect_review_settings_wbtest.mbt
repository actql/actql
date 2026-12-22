///|
test "Adopted Effect Review readers require explicit operator settings" {
  let wire =
    #|{"version":"actql-config/0.1","account_config":"account.json","native":{"local":{"account_id":"operator","principal":"operator","connection":"local","state_parent":"/test/local","state_name":"host","managed_root":"/test/local","sqlite_library":"/test/libsqlite.dylib","signature_library":"/test/libcrypto.dylib","submission_ttl_ms":60000,"journal_record_limit":8,"journal_snapshot_bytes":8388608,"installation_files":[]}}}
  let parse = fn(wire : String) raise NativeLocalOperatorSettingsIssue {
    admit_native_local_operator_with_effect_review_readers(
      native_local_operator_settings_cursor(None, wire),
      "config.json",
      None,
    )
  }
  let configure = fn(readers : String) {
    wire.replace(
      old="\"installation_files\":[]",
      new="\"installation_files\":[],\"effect_review_readers\":" + readers,
    )
  }
  let (original, default_readers) = parse(wire)
  assert_eq(default_readers, [])
  let (_, empty) = parse(configure("[]"))
  assert_eq(empty, [])
  let (configured, readers) = parse(
    configure("[\"review-admin\",\"second-admin\"]"),
  )
  assert_eq(readers, ["review-admin", "second-admin"])
  assert_false(readers.contains(configured.principal))
  assert_false(readers.contains("Review-admin"))
  assert_eq(configured.installation_files, original.installation_files)
  for
    invalid in [
      "null", "\"operator\"", "[1]", "[\"\"]", "[\"\\u0000\"]", "[\"operator\",\"operator\"]",
    ] {
    let refused = try {
      ignore(parse(configure(invalid)))
      "accepted"
    } catch {
      NativeLocalOperatorSettingsIssue(issue) => issue
    }
    assert_eq(refused, "InvalidLocalEffectReviewReaders")
  }
}
