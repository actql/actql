///|
fn source_authority_operator_fixture(entries~ : String? = None) -> String {
  let wire =
    #|{"version":"actql-config/0.1","account_config":"account.json","native":{"local":{"account_id":"operator","principal":"operator","connection":"cli","state_parent":"/test/local","state_name":"state","managed_root":"/test/local","sqlite_library":"/test/libsqlite.dylib","signature_library":"/test/libcrypto.dylib","submission_ttl_ms":60000,"journal_record_limit":8,"journal_snapshot_bytes":8388608,"installation_files":["source.json"],"source_file":"source.json"}}}
  guard entries is Some(entries) else { return wire }
  wire.replace(
    old="\"source_file\":\"source.json\"",
    new="\"source_file\":\"source.json\",\"source_acquisition_answering_authorities\":[" +
      entries +
      "]",
  )
}

///|
test "Operator Host settings admit answering identities only for explicit Source selections" {
  let selection =
    #|{"source_ref":"connector://crm/main/r#v","answering_authorities":["second-policy","host-policy"]}
  let parse = fn(wire : String) raise NativeLocalOperatorSettingsIssue {
    admit_native_local_operator_settings(
      native_local_operator_settings_cursor(None, wire),
    )
  }
  let wire = source_authority_operator_fixture()
  let configured = entries => {
    source_authority_operator_fixture(entries=Some(entries))
  }
  assert_true(parse(wire).source_acquisition_answering_authorities.is_empty())
  assert_eq(
    parse(configured(selection)).source_acquisition_answering_authorities,
    [("connector://crm/main/r#v", ["host-policy", "second-policy"])],
  )
  for
    invalid in [
      selection + "," + selection,
      selection.replace(old="second-policy", new="host-policy"),
      selection.replace(old="\"second-policy\",\"host-policy\"", new=""),
    ] {
    assert_eq(
      try {
        parse(configured(invalid)) |> ignore
        ""
      } catch {
        NativeLocalOperatorSettingsIssue(issue) => issue
      },
      "InvalidLocalSourceAcquisitionAnsweringAuthority",
    )
  }
}

///|
test "Run and Result answering identities come only from the selected read declaration" {
  let source =
    #|{"source_ref":"connector://crm/main/r#v","answering_authorities":["source-reader"]}
  let original = source_authority_operator_fixture(entries=Some(source))
  let read = fn(value : String?) raise NativeLocalOperatorSettingsIssue {
    let wire = match value {
      None => original
      Some(identities) =>
        original.replace(
          old="\"principal\":\"operator\"",
          new="\"principal\":\"operator\",\"read_answering_authorities\":" +
            identities,
        )
    }
    admit_native_local_operator_settings(
      native_local_operator_settings_cursor(None, wire),
    ).read_answering_authorities
  }
  assert_eq(read(None), [])
  assert_eq(read(Some("[\"owner-b\",\"owner-a\"]")), ["owner-a", "owner-b"])
  for invalid in ["null", "[]", "[1]", "[\"\"]", "[\"x\",\"x\"]"] {
    assert_eq(
      try {
        read(Some(invalid)) |> ignore
        ""
      } catch {
        NativeLocalOperatorSettingsIssue(issue) => issue
      },
      "InvalidLocalReadAnsweringAuthority",
    )
  }
}
