///|
fn gmail_fixture_document(wire : String) -> @decode.Cursor {
  let document = @source.parse_json_bytes(@utf8.encode(wire), {
    max_input_bytes: 4096,
    max_nodes: 512,
    max_depth: 16,
  }).unwrap()
  @decode.admit(document, {
    max_nodes: 512,
    max_depth: 16,
    max_string_bytes: 4096,
    max_total_string_bytes: 4096,
  }).unwrap()
}

///|
test "Gmail staged Site admits its list and metadata under the common bounds" {
  let profile_wire =
    #|{"version":"actql-installed-gmail-source/0.1","connectorId":"mailbox","mailbox":"support+box@example.test","resource":"threads","siteProfilePath":"/fixture/gmail-site.json","accountConfigurationWire":"{}","limits":{"maxResponseBytes":4096,"maxTotalResponseBytes":16384,"maxNodes":512,"maxDepth":16,"perPage":2,"maxPages":2,"maxRows":2,"maxRequests":4,"maxRouteComponentBytes":128,"maxTargetBytes":2048,"maxIdentityBytes":128,"maxCursorBytes":128,"maxValueNodes":32,"maxValueTextBytes":4096,"maxRowsWireBytes":4096,"maxRowsWireNodes":128,"maxRowsWireDepth":16,"maxDeclarationBytes":4096,"maxDeclarationNodes":1000,"maxSecretBytes":128,"maxCaBytes":16384}}
  let profile = gmail_fixture_document(profile_wire)
  let expected_limits : @local.InstalledJsonSourceReaderLimits = {
    response_bytes: 4096,
    total_response_bytes: 16384L,
    response_nodes: 512,
    response_depth: 16,
    page_rows: 1,
    max_rows: 2,
    quoted_responses: 4,
    page_size: 2,
    cursor_bytes: 128L,
    identity_bytes: 128,
    target_bytes: 2048,
    value_nodes: 32,
    value_text_bytes: 4096,
    wire_bytes: 4096,
    wire_nodes: 128,
    wire_depth: 16,
  }
  assert_true(
    @local.installed_json_followup_source_reader_capacity(
      expected_limits, 5, 128, 2, 0,
    )
    is Some(_),
    msg="Follow-up capacity",
  )
  guard admit_gmail_source_definition({
      profile: @local.installed_http_source_profile(profile),
      origin: "https://127.0.0.1:12345",
      site_fields: Map([]),
      files: Map([]),
      project_store_command: None,
      fund: (_, _) => true,
    })
    is Ok(definition) else {
    fail("Site limits")
  }
  assert_eq(definition.operations.length(), 2)
  assert_true(
    definition.operations[1].route
    is FixedPath(
      "/gmail/v1/users/support%2Bbox%40example.test/threads",
      ChildPath,
    ),
  )
}
