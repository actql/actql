///|
test "HTTP Source has one adopted budget independent of the protocol" {
  let wire =
    #| {"limits":{"maxResponseBytes":8192,"maxNodes":2000,"maxDepth":20,"maxRows":3,"maxPages":2,"maxRequests":300000,"perPage":4,"maxTotalResponseBytes":2457600000,"maxRequestBytes":4096,"maxValueNodes":1000,"maxValueTextBytes":0,"maxDeclarationBytes":200000,"maxDeclarationNodes":20000}}
  let original = native_local_operator_settings_cursor(None, wire)
  let profile = @local.installed_http_source_profile(original)
  let budget = native_local_http_source_budget(profile.dimensions.unwrap(), 102)
  assert_eq(budget.bounds.max_rows, 3)
  assert_eq(budget.bounds.max_pages, 2)
  assert_eq(budget.bounds.max_responses, 300000)
  assert_eq(budget.bounds.page.max_rows, 3)
  assert_eq(budget.bounds.transfer_bytes, 2457600000L)
  assert_eq(budget.bounds.execution_bytes, 8192L)
  assert_eq(budget.input.wire.max_columns, 102)
  assert_eq(budget.input.page.max_bytes, 8192)
  assert_eq(budget.input.page.max_nodes, 2000)
  assert_eq(budget.input.page.max_depth, 20)
  assert_eq(budget.input.page.max_rows, 3)
  let policy = @local.client_local_resource_policy()
  let memory = @local.client_local_preparation_initial_limits(policy).unwrap().retained_bytes
  assert_eq(budget.input.wire.max_bytes.to_int64(), memory)
  assert_eq(budget.input.wire.max_nodes.to_int64(), memory)
  assert_true(budget.input.retention.max_nodes > 100000)
  assert_true(budget.input.retention.max_text_bytes > 500000)
  assert_eq(budget.max_request_bytes, 4096)
  let fields = profile.limits([]).unwrap()
  for name in ["maxPages", "maxRows", "maxRequests", "maxTotalResponseBytes"] {
    assert_true(@decode.lookup(fields, name) is None)
  }
}

///|
test "HTTP Source connection uses the registered shape and the same adopted Site" {
  let original = native_local_operator_settings_cursor(
    None,
    (
      #|{"version":"test-site/0.1","apiOrigin":"https://service.example:8443","credentialAuthorityId":"authority","credentialKeyId":"key","credentialPrivateKeyPath":"/original/key","environment":"test","journalRoot":"/original/journal","namespaceId":"ns","siteKey":"site","siteGeneration":1,"book":"original-book"}
    ),
  )
  let site = @local.admit_installed_http_source_site_with_fields(
    original,
    "test-site/0.1",
    ["book"],
  ).unwrap()
  let fields = Map([
    ("book", @decode.lookup_original_field(original, "book").unwrap()),
  ])
  assert_eq(
    adopted_http_source_connection_subject(
      HttpsAuthorityAndSiteFields(["book"]),
      site,
      fields,
      "other-connector",
    ),
    Some("service.example:8443/original-book"),
  )
  assert_eq(
    adopted_http_source_connection_subject(
      SiteField("book"),
      site,
      fields,
      "other-connector",
    ),
    Some("original-book"),
  )
  assert_true(
    adopted_http_source_connection_subject(
      HttpsAuthorityAndSiteFields(["missing"]),
      site,
      fields,
      "other-connector",
    )
    is None,
  )
}

///|
test "HTTP Source metadata operations require their own adopted resources" {
  let declaration = relation_snapshot_fixture_declaration()
  let operation = (name, metadata) => @local.InstalledHttpSourceOperation::{
    name,
    route: FixedPath("/read", ExactPath),
    verb: Get,
    metadata,
    request_headers: [],
    response_headers: [],
  }
  let definition : @local.InstalledHttpSourceDefinition = {
    connector_id: declaration.connector_id,
    authentication: @connector_io.rest_bearer_auth(),
    declaration,
    capacity: @execution.execution_capacity(0L, 0L).unwrap(),
    operations: [
      operation("account", ConfiguredMetadataResource),
      operation("schema", ConfiguredMetadataResource),
      operation("rows", NoMetadataAuthorization),
      operation("selected", SelectedMetadataResource),
    ],
    codec: _ => Err(InvalidResponse),
  }
  let accepted = native_local_operator_settings_cursor(
    None,
    "{\"metadataResources\":{\"account\":\"identity\",\"schema\":\"columns\"}}",
  )
  let mapped = native_local_http_source_metadata_resources(accepted, definition).unwrap()
  assert_eq(mapped.get("account"), Some("identity"))
  assert_eq(mapped.get("schema"), Some("columns"))
  assert_true(mapped.get("rows") is None)
  assert_true(mapped.get("selected") is None)
  let view = declaration.views[0].resource
  for
    wire in [
      "{}",
      "{\"metadataResources\":{\"account\":\"identity\"}}",
      "{\"metadataResources\":{\"account\":\"identity\",\"schema\":\"identity\"}}",
      "{\"metadataResources\":{\"account\":\"identity\",\"schema\":\"columns\",\"rows\":\"other\"}}",
      "{\"metadataResources\":{\"account\":\"identity\",\"schema\":\"columns\",\"selected\":\"other\"}}",
      "{\"metadataResources\":{\"account\":\"identity\",\"schema\":\"" +
      view +
      "\"}}",
    ] {
    let original = native_local_operator_settings_cursor(None, wire)
    assert_true(
      native_local_http_source_metadata_resources(original, definition) is None,
    )
  }
}
