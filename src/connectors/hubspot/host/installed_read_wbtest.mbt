///|
let profile_wire : String =
  #| {"version":"actql-installed-hubspot-source/0.1","connectorId":"workspace","portalId":"7","siteProfilePath":"/adopted/hubspot-site.json","metadataPath":"/adopted/hubspot-original.json","resources":[{"resource":"company_records","objectType":"company+records"},{"resource":"contact_records","objectType":"contacts"}],"metadataResources":{"account":"account-details","properties":"object-properties"},"accountConfigurationWire":"{}","queryAliases":[],"limits":{"maxResponseBytes":4096,"maxNodes":1000,"maxDepth":20,"maxProperties":10,"maxNameUnits":100,"maxPages":2,"maxRows":2,"maxRequests":5,"perPage":2,"maxColumns":3,"maxCursorUnits":64,"maxValueNodes":100,"maxValueTextBytes":4096,"maxRowsWireBytes":4096,"maxRowsWireNodes":100,"maxRowsWireDepth":10,"maxObjects":2,"maxDeclarationBytes":4096,"maxDeclarationNodes":1000,"maxSecretBytes":128}}

///|
let company_properties : Bytes = @utf8.encode(
  (
    #| {"results":[{"name":"amount","type":"number","fieldType":"number"},{"name":"tags","type":"enumeration","fieldType":"checkbox","options":[{"value":"a"},{"value":"b"}]}]}
  ),
)

///|
let contact_properties : Bytes = @utf8.encode(
  (
    #| {"results":[{"name":"name","type":"string","fieldType":"text"}]}
  ),
)

///|
fn hubspot_fixture_cursor(wire : String) -> @decode.Cursor {
  let parsed = @source.parse_json_bytes(@utf8.encode(wire), {
    max_input_bytes: 8192,
    max_nodes: 256,
    max_depth: 20,
  }).unwrap()
  @decode.admit(parsed, {
    max_nodes: 256,
    max_depth: 20,
    max_string_bytes: 8192,
    max_total_string_bytes: 8192,
  }).unwrap()
}

///|
fn hubspot_fixture_metadata(account : String) -> String {
  let companies = @base64.encode(company_properties.exact_view())
  let contacts = @base64.encode(contact_properties.exact_view())
  (
    $| {"version":"actql-hubspot-read-metadata/0.1","connectorId":"workspace","portalId":"7","apiOrigin":"https://hubspot.invalid","accountBody":"\{account}","objects":[{"resource":"contact_records","objectType":"contacts","propertiesBody":"\{contacts}"},{"resource":"company_records","objectType":"company+records","propertiesBody":"\{companies}"}]}
  )
}

///|
fn hubspot_fixture_adoption(
  original : String,
  fund : (Int64, Int64) -> Bool,
) -> @local.InstalledHttpSourceAdoption {
  {
    profile: hubspot_fixture_cursor(profile_wire),
    site: hubspot_fixture_cursor("{}"),
    files: Map([
      (
        "/adopted/hubspot-original.json",
        { wire: original, cursor: hubspot_fixture_cursor(original), },
      ),
    ]),
    fund,
  }
}

///|
fn hubspot_fixture_response(
  body : Bytes,
  status~ : Int32 = 200,
) -> @http.Response {
  { accepted: status == 200, status, headers: [], body, }
}

///|
test "HubSpot binds adopted account and exact object metadata before projection" {
  let accounted : Array[(Int64, Int64)] = []
  let account = @base64.encode(b"{\"portalId\":7}".exact_view())
  let adoption = hubspot_fixture_adoption(hubspot_fixture_metadata(account), (
    retained,
    execution,
  ) => {
    accounted.push((retained, execution))
    true
  })
  let profile = read_hubspot_source_profile(adoption.profile).unwrap()
  assert_eq(hubspot_source_selected_files(adoption.profile).unwrap(), [
    "/adopted/hubspot-original.json",
  ])
  assert_eq(profile.account_resource, "account-details")
  assert_eq(profile.properties_resource, "object-properties")
  let objects = load_hubspot_source_original(
    profile, adoption, "https://hubspot.invalid",
  ).unwrap()
  assert_eq(objects.length(), 2)
  assert_eq(objects.map(object => object.resource), [
    "company_records", "contact_records",
  ])
  assert_eq(@catalog.property_names(objects[0].catalog), ["amount", "tags"])
  assert_eq(@catalog.property_names(objects[1].catalog), ["name"])
  assert_eq(accounted.length(), 3)
  assert_true(accounted.iter().all(quote => quote.0 > 0L && quote.1 >= quote.0))
  assert_true(
    load_hubspot_source_original(profile, adoption, "https://foreign.invalid")
    is Err(Profile),
  )
  let foreign_account = @base64.encode(b"{\"portalId\":8}".exact_view())
  let foreign = hubspot_fixture_adoption(
    hubspot_fixture_metadata(foreign_account),
    (_, _) => true,
  )
  assert_true(
    load_hubspot_source_original(profile, foreign, "https://hubspot.invalid")
    is Err(Profile),
  )
  let unfunded = { ..adoption, fund: (_, _) => false, }
  assert_true(
    load_hubspot_source_original(profile, unfunded, "https://hubspot.invalid")
    is Err(Limits),
  )
}

///|
test "HubSpot page codec keeps exact paths, remaining rows, source keys and values" {
  let profile = read_hubspot_source_profile(
    hubspot_fixture_cursor(profile_wire),
  ).unwrap()
  let catalog = @catalog.project_properties(
    company_properties,
    "company+records",
    profile.metadata_limits,
  ).unwrap()
  let read = prepare_hubspot_source_read(
    profile,
    catalog,
    ["id", "amount", "tags"],
    1024,
  ).unwrap()
  assert_eq(read.account_request().unwrap().path, "/account-info/v3/details")
  assert_eq(
    read.properties_request().unwrap().path,
    "/crm/v3/properties/company%2Brecords",
  )
  assert_eq(
    read.page_request(Some("a/+%東京"), 1L).unwrap().path,
    "/crm/v3/objects/company%2Brecords?archived=false&limit=1&properties=amount%2Ctags&after=a%2F%2B%25%E6%9D%B1%E4%BA%AC",
  )
  assert_true(read.page_request(None, 0L) is Err(ResponseCapacity))
  assert_true(
    prepare_hubspot_source_read(profile, catalog, ["other"], 1024)
    is Err(InvalidResponse),
  )
  let body : Bytes = @utf8.encode(
    (
      #| {"results":[{"id":"9007199254740993","archived":false,"properties":{"amount":"9007199254740993.01","tags":"a;b"}}],"paging":{"next":{"after":"opaque","link":"https://foreign.invalid/"}}}
    ),
  )
  let page = read.observe_page(hubspot_fixture_response(body), 1L).unwrap()
  assert_eq(page.next_after, Some("opaque"))
  assert_eq(page.row_keys, ["9007199254740993"])
  assert_eq(
    page.rows_wire,
    (
      #|[{"id":"9007199254740993","amount":"9007199254740993.0100000000","tags":["a","b"]}]
    ),
  )
  assert_true(
    read.observe_page(hubspot_fixture_response(body, status=403), 1L)
    is Err(HttpStatus(403)),
  )
}

///|
test "HubSpot rejects changed account and property observations" {
  let profile = read_hubspot_source_profile(
    hubspot_fixture_cursor(profile_wire),
  ).unwrap()
  let catalog = @catalog.project_properties(
    company_properties,
    "company+records",
    profile.metadata_limits,
  ).unwrap()
  let read = prepare_hubspot_source_read(profile, catalog, ["id"], 1024).unwrap()
  assert_true(
    read.observe_account(hubspot_fixture_response(b"{\"portalId\":7}")) is Ok(_),
  )
  assert_true(
    read.observe_account(hubspot_fixture_response(b"{\"portalId\":8}"))
    is Err(InvalidResponse),
  )
  assert_true(
    read.observe_properties(hubspot_fixture_response(company_properties))
    is Ok(_),
  )
  assert_true(
    read.observe_properties(hubspot_fixture_response(contact_properties))
    is Err(InvalidResponse),
  )
}

///|
test "HubSpot sends the same properties verification after its last row" {
  let body = b"{\"portalId\":7}"
  let metadata = hubspot_fixture_metadata(@base64.encode(body.exact_view()))
  let adoption = hubspot_fixture_adoption(metadata, (_, _) => true)
  let profile = read_hubspot_source_profile(adoption.profile).unwrap()
  let originals = load_hubspot_source_original(
    profile, adoption, "https://hubspot.invalid",
  ).unwrap()
  let routes = prepare_hubspot_read_routes(
    profile, "https://hubspot.invalid", originals,
  ).unwrap()
  let codec = prepare_hubspot_source_read(
      profile,
      originals[0].catalog,
      ["id"],
      routes.target_bytes,
    )
    .unwrap()
    .codec(hubspot_reader_sizing(profile, routes))
    .unwrap()
  let price = codec.response_capacity.unwrap()
  let account = (codec.request)(None, 2L).unwrap()
  assert_eq(account.path, "/account-info/v3/details")
  let response = hubspot_fixture_response(body)
  ignore(price(account, response).unwrap())
  assert_true((codec.consume)(account, response, 2L) is Ok(Observation))
  let properties = (codec.request)(None, 2L).unwrap()
  let response = hubspot_fixture_response(company_properties)
  ignore(price(properties, response).unwrap())
  assert_true((codec.consume)(properties, response, 2L) is Ok(Observation))
  let page = (codec.request)(None, 2L).unwrap()
  let body = b"{\"results\":[{\"id\":\"2\",\"archived\":false,\"properties\":{}},{\"id\":\"1\",\"archived\":false,\"properties\":{}}]}"
  let response = hubspot_fixture_response(body)
  ignore(price(page, response).unwrap())
  guard (codec.consume)(page, response, 2L) is Ok(Rows(rows)) &&
    rows.position is Verify(verification, FinishAfterVerification) else {
    fail("final rows did not request verification")
  }
  assert_eq(rows.row_count, 2)
  assert_eq(rows.row_keys, ["2", "1"])
  assert_eq(verification.path, properties.path)
  let response = hubspot_fixture_response(contact_properties)
  ignore(price(verification, response).unwrap())
  assert_true(
    (codec.consume)(verification, response, 0L) is Err(InvalidResponse),
  )
}

///|
test "HubSpot declares only the selected exact route and the original metadata resources" {
  let account = @base64.encode(b"{\"portalId\":7}".exact_view())
  let adoption = hubspot_fixture_adoption(hubspot_fixture_metadata(account), (
    _,
    _,
  ) => true)
  let profile = read_hubspot_source_profile(adoption.profile).unwrap()
  let originals = load_hubspot_source_original(
    profile, adoption, "https://hubspot.invalid",
  ).unwrap()
  let routes = prepare_hubspot_read_routes(
    profile, "https://hubspot.invalid", originals,
  ).unwrap()
  assert_eq(routes.views.map(view => view.resource), [
    "company_records", "contact_records",
  ])
  assert_eq(routes.columns, 3)
  assert_eq(routes.transfer_bytes, 20480L)
  guard routes.operations is [account, properties, objects] &&
    account.route is FixedPath("/account-info/v3/details", ExactPath) &&
    properties.route is SelectedExactPath(properties_paths) &&
    objects.route is SelectedExactPath(object_paths) else {
    fail("HubSpot declaration did not bind exact adopted routes")
  }
  assert_eq(account.metadata_resource, Some("account-details"))
  assert_eq(properties.metadata_resource, Some("object-properties"))
  assert_eq(objects.metadata_resource, None)
  assert_eq(
    properties_paths.get("contact_records"),
    Some("/crm/v3/properties/contacts"),
  )
  assert_eq(
    properties_paths.get("company_records"),
    Some("/crm/v3/properties/company%2Brecords"),
  )
  assert_eq(
    object_paths.get("contact_records"),
    Some("/crm/v3/objects/contacts"),
  )
  assert_eq(
    object_paths.get("company_records"),
    Some("/crm/v3/objects/company%2Brecords"),
  )
  assert_eq(object_paths.get("companies"), None)
  assert_eq(routes.operations.map(operation => operation.max_responses), [
    1, 2, 2,
  ])
}

///|
fn hubspot_fixture_site(secret_fields : String) -> @decode.Cursor {
  hubspot_fixture_cursor(
    (
      $|{"version":"actql-installed-hubspot-site/0.1","apiOrigin":"https://hubspot.invalid","credentialAuthorityId":"fixture","credentialKeyId":"key","credentialPrivateKeyPath":"/adopted/key","environment":"test","journalRoot":"/adopted/journal","namespaceId":"hubspot-read","siteKey":"hubspot-fixture","siteGeneration":1\{secret_fields}}
    ),
  )
}

///|
test "HubSpot lends the original token environment or the standard secret selection" {
  let metadata = hubspot_fixture_metadata(
    @base64.encode(b"{\"portalId\":7}".exact_view()),
  )
  let configuration = hubspot_fixture_adoption(metadata, (_, _) => true)
  let admit = fields => {
    admit_hubspot_source_definition({
      ..configuration,
      site: hubspot_fixture_site(fields),
    })
  }
  assert_true(
    admit(",\"tokenEnvironment\":\"HUBSPOT_TEST_TOKEN_1\"").unwrap().secret
    is Environment("HUBSPOT_TEST_TOKEN_1"),
  )
  assert_true(
    admit(",\"credentialSecretPath\":\"/adopted/secret\"").unwrap().secret
    is File("/adopted/secret"),
  )
  assert_true(admit("").unwrap().secret is Resolver)
  assert_true(
    admit(",\"tokenEnvironment\":\"not-an-environment-name\"") is Err(Site),
  )
  assert_true(admit(",\"tokenEnvironment\":null") is Err(Site))
}

///|
test "HubSpot admits two funded views and quotes the charged original properties body" {
  let account_body = b"{\"portalId\":7}"
  let metadata = hubspot_fixture_metadata(
    @base64.encode(account_body.exact_view()),
  )
  let configuration = hubspot_fixture_adoption(metadata, (_, _) => true)
  let adoption = {
    ..configuration,
    site: hubspot_fixture_site(",\"credentialSecretPath\":\"/adopted/secret\""),
  }
  let definition = admit_hubspot_source_definition(adoption).unwrap()
  let resources = definition.declaration.views.map(view => view.resource)
  resources.sort()
  assert_eq(resources, ["company_records", "contact_records"])
  assert_eq(definition.bounds.max_pages, 2)
  assert_eq(definition.bounds.max_responses, 5)
  assert_eq(definition.bounds.transfer_bytes, 20480L)
  let profile = read_hubspot_source_profile(adoption.profile).unwrap()
  let originals = load_hubspot_source_original(
    profile,
    adoption,
    definition.origin,
  ).unwrap()
  let routes = prepare_hubspot_read_routes(
    profile,
    definition.origin,
    originals,
  ).unwrap()
  let sizing = hubspot_reader_sizing(profile, routes)
  let codec = prepare_hubspot_source_read(
      profile,
      originals[0].catalog,
      ["id", "amount"],
      routes.target_bytes,
    )
    .unwrap()
    .codec(sizing)
    .unwrap()
  let price = codec.response_capacity.unwrap()
  let account = (codec.request)(None, 2L).unwrap()
  let response = hubspot_fixture_response(account_body)
  let first = price(account, response).unwrap()
  assert_true(first.retained_bytes > definition.capacity.retained_bytes)
  assert_true((codec.consume)(account, response, 2L) is Ok(Observation))
  let properties = (codec.request)(None, 2L).unwrap()
  let response = hubspot_fixture_response(company_properties)
  let funded = price(properties, response).unwrap()
  assert_true(funded.retained_bytes > first.retained_bytes)
  assert_true((codec.consume)(properties, response, 2L) is Ok(Observation))
  let page = (codec.request)(None, 2L).unwrap()
  assert_eq(
    page.path,
    "/crm/v3/objects/company%2Brecords?archived=false&limit=2&properties=amount",
  )
}

///|
test "HubSpot keeps the legacy 102-column quote on each original response" {
  let original = read_hubspot_source_profile(
    hubspot_fixture_cursor(profile_wire),
  ).unwrap()
  let profile : HubSpotInstalledProfile = {
    ..original,
    metadata_limits: {
      ..original.metadata_limits,
      max_bytes: 8192,
      max_properties: 128,
      max_name_units: 2048,
    },
    page_limits: {
      ..original.page_limits,
      max_bytes: 8192,
      max_rows: 1,
      max_columns: 128,
      max_value_nodes: 104,
    },
    wire_nodes: 106,
    declaration_bytes: 32768,
    declaration_nodes: 2000,
  }
  let amount =
    #|{"name":"amount","type":"number","fieldType":"number"}
  let tags =
    #|{"name":"tags","type":"enumeration","fieldType":"checkbox","options":[{"value":"a"},{"value":"b"}]}
  let properties = [amount, tags]
  let row_fields = ["\"amount\":\"9007199254740993.01\"", "\"tags\":\"a;b\""]
  for index in 0..<99 {
    let field =
      $|{"name":"field_\{index}","type":"string","fieldType":"text"}
    properties.push(field)
    row_fields.push("\"field_\{index}\":null")
  }
  let property_body = @utf8.encode(
    "{\"results\":[" + properties.join(",") + "]}",
  )
  let data_body = @utf8.encode(
    "{\"results\":[{\"id\":\"9007199254740993\",\"archived\":false,\"properties\":{" +
    row_fields.join(",") +
    "}}]}",
  )
  let catalog = @catalog.project_properties(
    property_body,
    "companies",
    profile.metadata_limits,
  ).unwrap()
  let names = @catalog.property_names(catalog)
  let schema_wire = @catalog.object_schema_wire(
    catalog, names, 128, 2048, 32768, 2000, 20,
  ).unwrap()
  let wide_object : HubSpotInstalledObject = {
    resource: "companies",
    schema_wire,
    catalog,
    columns: names.length() + 1,
    field_units: names
    .iter()
    .fold(init=2L, (total, name) => total + name.length().to_int64()),
  }
  let routes = prepare_hubspot_read_routes(profile, "https://127.0.0.1:12345", [
    wide_object,
  ]).unwrap()
  assert_eq(routes.target_bytes, 5986)
  assert_eq(routes.columns, 102)
  let sizing = hubspot_reader_sizing(profile, routes)
  assert_eq(sizing.initial_capacity().unwrap().retained_bytes, 148922L)
  let columns = ["id"] + names
  let codec = prepare_hubspot_source_read(
      profile,
      catalog,
      columns,
      routes.target_bytes,
    )
    .unwrap()
    .codec(sizing)
    .unwrap()
  let price = codec.response_capacity.unwrap()
  let account = hubspot_fixture_response(
    b"{\"portalId\":7,\"accountType\":\"STANDARD\"}",
  )
  let properties = hubspot_fixture_response(property_body)
  let data = hubspot_fixture_response(data_body)
  let request = (codec.request)(None, 2L).unwrap()
  assert_eq(price(request, account).unwrap().retained_bytes, 279280L)
  assert_true((codec.consume)(request, account, 2L) is Ok(Observation))
  let request = (codec.request)(None, 2L).unwrap()
  assert_eq(price(request, properties).unwrap().retained_bytes, 1582021L)
  assert_true((codec.consume)(request, properties, 2L) is Ok(Observation))
  let request = (codec.request)(None, 2L).unwrap()
  assert_eq(price(request, data).unwrap().retained_bytes, 4261749L)
  guard (codec.consume)(request, data, 2L) is Ok(Rows(page)) &&
    page.position is Verify(verification, FinishAfterVerification) else {
    fail("the quoted wide row did not reach final verification")
  }
  assert_eq(page.row_count, 1)
  assert_eq(page.row_keys, ["9007199254740993"])
  let final_cost = price(verification, properties).unwrap()
  assert_eq(final_cost.retained_bytes, 7603112L)
  assert_eq(final_cost.execution_bytes, 7691772L)
  assert_true((codec.consume)(verification, properties, 1L) is Ok(Verified))
}
