///|
let notion_profile_fixture : String =
  #| {"version":"actql-installed-notion-source/0.1","connectorId":"workspace","siteProfilePath":"/fixture/notion-site.json","accountConfigurationWire":"{}","limits":{"maxResponseBytes":8192,"maxTotalResponseBytes":24576,"maxNodes":512,"maxDepth":16,"maxRows":3,"maxPages":4,"maxRequests":4,"perPage":2,"maxCursorBytes":128,"maxIdentityBytes":128,"maxTargetBytes":1024,"maxValueNodes":100,"maxValueTextBytes":4096,"maxRowsWireBytes":8192,"maxRowsWireNodes":200,"maxRowsWireDepth":8,"maxDeclarationBytes":4096,"maxDeclarationNodes":1000,"maxSecretBytes":128,"maxCaBytes":16384}}

///|
fn notion_read_fixture(wire : String) -> @decode.Cursor {
  let document = @source.parse_json_bytes(@utf8.encode(wire), {
    max_input_bytes: 8192,
    max_nodes: 128,
    max_depth: 16,
  }).unwrap()
  @decode.admit(document, {
    max_nodes: 128,
    max_depth: 16,
    max_string_bytes: 8192,
    max_total_string_bytes: 8192,
  }).unwrap()
}

///|
test "Notion admits bounded installed users and issues the original version and cursor" {
  let input = notion_read_fixture(notion_profile_fixture)
  let definition = notion_users_rest_list()
  assert_eq(definition.origin, "https://api.notion.com")
  let original = @local.admit_installed_rest_list(
    {
      profile: @local.installed_http_source_profile(input),
      origin: "https://127.0.0.1:12345",
      site_fields: Map([]),
      files: Map([]),
      project_store_command: None,
      fund: (_, _) => true,
    },
    definition,
  ).unwrap()
  assert_eq(original.operations.length(), 1)
  assert_eq(original.operations[0].name, "notion:users:list")
  assert_true(original.operations[0].route is FixedPath("/v1/users", ExactPath))
  assert_eq(original.operations[0].response_headers, [])
  assert_eq(original.operations[0].request_headers, [
    ("accept", "application/json"),
    ("notion-version", "2026-03-11"),
  ])
  let excessive = notion_read_fixture(
    notion_profile_fixture.replace(old="\"perPage\":2", new="\"perPage\":101"),
  )
  guard @local.admit_installed_rest_list(
      {
        profile: @local.installed_http_source_profile(excessive),
        origin: "https://127.0.0.1:12345",
        site_fields: Map([]),
        files: Map([]),
        project_store_command: None,
        fund: (_, _) => true,
      },
      definition,
    )
    is Err(Limits) else {
    fail("The original provider page limit was not applied at admission")
  }
}
