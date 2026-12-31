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
      original,
    ),
    Some("service.example:8443/original-book"),
  )
  assert_eq(
    adopted_http_source_connection_subject(
      SiteField("book"),
      site,
      fields,
      "other-connector",
      original,
    ),
    Some("original-book"),
  )
  let profile_wire =
    #|{"project":"original-project","bucket":"original-bucket"}
  let profile = native_local_operator_settings_cursor(None, profile_wire)
  assert_eq(
    adopted_http_source_connection_subject(
      ProfilePair("project", "bucket"),
      site,
      fields,
      "other-connector",
      profile,
    ),
    Some("original-project/original-bucket"),
  )
  assert_true(
    adopted_http_source_connection_subject(
      HttpsAuthorityAndSiteFields(["missing"]),
      site,
      fields,
      "other-connector",
      original,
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
    reader: Pages(_ => Err(InvalidResponse)),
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

///|
test "HTTP Source loans File Listing capacity only to the original listing view" {
  let declaration = relation_snapshot_fixture_declaration()
  let provider = @execution.execution_capacity(13L, 17L).unwrap()
  let report = @execution.execution_capacity(5L, 7L).unwrap()
  let profile : NativeLocalSiteProfile = {
    connection: "original-connection",
    account: None,
    declaration,
    provider: Some(provider),
    standard_account: None,
    installation: None,
    http_reader: None,
    file_geometry: None,
    listing_report: Some(report),
    input_limits: @local.installed_row_input_policy(3, 4096, 256, 16, 3),
    transfer_bytes: 4096L,
    execution_bytes: 4096L,
  }
  let files = native_http_source_profile_for_resource(
    profile,
    Some("files"),
    "files",
  )
  let objects = native_http_source_profile_for_resource(
    profile,
    Some("files"),
    "objects",
  )
  assert_true(physical_equal(files.declaration, declaration))
  assert_eq(files.connection, objects.connection)
  assert_true(physical_equal(files.provider.unwrap(), provider))
  assert_true(physical_equal(files.listing_report.unwrap(), report))
  assert_true(objects.listing_report is None)
  let bound = files.query_capacity().unwrap().unwrap()
  assert_eq(@execution.execution_capacity_retained_bytes(bound), 18L)
  assert_eq(@execution.execution_capacity_execution_bytes(bound), 24L)
  assert_eq(
    @execution.execution_capacity_retained_bytes(objects.provider.unwrap()),
    13L,
  )
}

///|
test "HTTP Source Query capacity overflow keeps the adoption Limits refusal" {
  let provider = @execution.execution_capacity(1L, 9223372036854775807L).unwrap()
  let report = @execution.execution_capacity(1L, 1L).unwrap()
  let profile : NativeLocalSiteProfile = {
    connection: "original-connection",
    account: None,
    declaration: relation_snapshot_fixture_declaration(),
    provider: Some(provider),
    standard_account: None,
    installation: None,
    http_reader: None,
    file_geometry: None,
    listing_report: Some(report),
    input_limits: @local.installed_row_input_policy(3, 4096, 256, 16, 3),
    transfer_bytes: 4096L,
    execution_bytes: 4096L,
  }
  assert_true(profile.query_capacity() is Err(HttpSourceConfiguration(Limits)))
  let provider_only = { ..profile, listing_report: None, }
  assert_true(
    physical_equal(provider_only.query_capacity().unwrap().unwrap(), provider),
  )
  let report_only = { ..profile, provider: None, }
  assert_true(
    physical_equal(report_only.query_capacity().unwrap().unwrap(), report),
  )
  let unconfigured = { ..provider_only, provider: None, }
  assert_true(unconfigured.query_capacity() is Ok(None))
}

///|
test "HTTP Source Site retires before a pending physical return" {
  let cleanup = NativeLocalHttpSourceCleanup::new()
  let confirmed = Ref(false)
  let observed_closing = Ref(false)
  cleanup.retain(() => {
    observed_closing.val = cleanup.closing
    confirmed.val
  })
  assert_false(cleanup.closing)
  assert_false(cleanup.close())
  assert_true(observed_closing.val)
  assert_false(cleanup.returned())
  confirmed.val = true
  assert_true(cleanup.close())
  assert_true(cleanup.returned())
}
