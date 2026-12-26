///|
let profile_wire : String =
  #| {"version":"actql-installed-hubspot-source/0.1","connectorId":"workspace","portalId":"7","siteProfilePath":"/adopted/hubspot-site.json","metadataPath":"/adopted/hubspot-original.json","resources":[{"resource":"company_records","objectType":"company+records"},{"resource":"contact_records","objectType":"contacts"}],"metadataResources":{"hubspot:account:details":"account-details","hubspot:properties:read":"object-properties"},"accountConfigurationWire":"{}","queryAliases":[],"limits":{"maxResponseBytes":4096,"maxTotalResponseBytes":20480,"maxNodes":1000,"maxDepth":20,"maxProperties":10,"maxNameUnits":100,"maxPages":2,"maxRows":2,"maxRequests":5,"perPage":2,"maxColumns":3,"maxCursorBytes":192,"maxIdentityBytes":4096,"maxTargetBytes":4096,"maxRouteComponentBytes":256,"maxValueNodes":100,"maxValueTextBytes":4096,"maxRowsWireBytes":4096,"maxRowsWireNodes":100,"maxRowsWireDepth":10,"maxObjects":2,"maxDeclarationBytes":4096,"maxDeclarationNodes":1000,"maxSecretBytes":128}}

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
    profile: @local.installed_http_source_profile(
      hubspot_fixture_cursor(profile_wire),
    ),
    origin: "https://hubspot.invalid",
    site_fields: Map([]),
    files: Map([
      (
        "/adopted/hubspot-original.json",
        { wire: original, cursor: hubspot_fixture_cursor(original), },
      ),
    ]),
    project_store_command: None,
    fund,
  }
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
test "HubSpot builds a linked UPDATE Mapping from the adopted original" {
  let account = @base64.encode(b"{\"portalId\":7}".exact_view())
  let writable = b"{\"results\":[{\"name\":\"name\",\"type\":\"string\",\"fieldType\":\"text\",\"calculated\":false,\"modificationMetadata\":{\"readOnlyValue\":false}},{\"name\":\"marker\",\"type\":\"string\",\"fieldType\":\"text\",\"calculated\":false,\"modificationMetadata\":{\"readOnlyValue\":false}}]}"
  let metadata = hubspot_fixture_metadata(account).replace(
    old=@base64.encode(contact_properties.exact_view()),
    new=@base64.encode(writable.exact_view()),
  )
  let origin = "https://hubspot.invalid"
  let profile = hubspot_fixture_cursor(profile_wire)
  let original = hubspot_fixture_cursor(metadata)
  let effect_wire : String =
    #|{"version":"actql-installed-hubspot-effect/0.1","connectorId":"workspace","sourceProfilePath":"/adopted/hubspot-source.json","writes":[{"resource":"contact_records","fields":["name"],"markerProperty":"marker"}]}
  let effect = hubspot_fixture_cursor(effect_wire)
  let (catalog, bodies) = installed_hubspot_update_declaration(
      effect,
      profile,
      original,
      origin,
      resource => resource == "contact_records",
      (_, _) => true,
    )
    .unwrap()
    .unwrap()
  assert_eq(catalog.connector_id, "workspace")
  assert_eq(catalog.views.length(), 2)
  guard bodies is [body] else {
    fail("the selected UPDATE must declare one Mapping")
  }
  assert_true(
    body.contains("\"target_ref\":\"connector://workspace/contact_records\""),
  )
  assert_true(body.contains("\"effect_kind\":\"update\""))
  assert_true(body.contains("\"writable_fields\":[\"name\"]"))
  assert_true(
    body.contains(
      "\"connector_manifest_cid\":\"" + catalog.manifest_entry_cid + "\"",
    ),
  )
  assert_true(
    installed_hubspot_update_declaration(
      effect,
      profile,
      original,
      origin,
      _ => false,
      (_, _) => true,
    )
    is Ok(None),
  )
  assert_true(
    installed_hubspot_update_declaration(
      effect,
      profile,
      original,
      "https://foreign.invalid",
      _ => true,
      (_, _) => true,
    )
    is Err(InvalidConfiguration),
  )
  assert_true(
    installed_hubspot_update_declaration(
      effect,
      profile,
      original,
      origin,
      _ => true,
      (_, _) => false,
    )
    is Err(ConfigurationCapacity),
  )
  let mapping = @decode.open_object(hubspot_fixture_cursor(body)).unwrap()
  let open = () => {
    installed_hubspot_update_delivery_codec(
      effect,
      profile,
      original,
      origin,
      {
        resource: "contact_records",
        mapping_ref: @decode.nonempty_text_field(mapping, "mapping_ref").unwrap(),
        mapping_cid: @decode.nonempty_text_field(
          mapping, "mapping_contract_cid",
        ).unwrap(),
      },
      4096,
      (_, _) => true,
    ).unwrap()
  }
  let codec = open()
  let candidate = codec
    .prepare_candidate("{\"name\":\"new\"}", "\"9007199254740993\"", (_, _) => {
      true
    })
    .unwrap()
  assert_eq(candidate.footprint, {
    "kind": "opaque",
    "provider_boundary_cid": "sha256:f450cbdd0a010438e59e1a0d0b7e1020511a3b398e14ebfceb2da37cfd5de64d",
    "provider_namespace": "hubspot",
    "resource_kind": "object",
    "resource_identity_scheme_cid": "sha256:c1a21e6f1a5a2965a700ea6fe67733bd4c0ea4fc0937a9420b5f2ab50b058124",
    "provider_object_identity_cids": [],
  })
  let (account, schema, target, final_schema) = match candidate.checks {
    [account, schema, target, final_schema] =>
      (account, schema, target, final_schema)
    _ => fail("HubSpot must preserve the four original target-read occurrences")
  }
  assert_eq(account.resource, "account-details")
  for metadata in [account, schema, final_schema] {
    assert_true(metadata.request.verb is Get)
    assert_eq(metadata.request.body.length(), 0)
    assert_eq(metadata.request.max_request_bytes, 0)
  }
  assert_true(target.request.verb is Post)
  assert_true(target.request.body.length() > 0)
  assert_true(target.request.body.length() <= target.request.max_request_bytes)
  assert_eq(schema.request.path, "/crm/v3/properties/contacts")
  assert_eq(final_schema.request.path, schema.request.path)
  assert_eq(target.request.path, "/crm/v3/objects/contacts/batch/read")
  let reply = (body : Bytes) => @http.Receipt::{
    use_cid: "fixture-receipt",
    response: { accepted: true, status: 200, headers: [], body, },
  }
  assert_true((account.project)(reply(b"{\"portalId\":7}")) is Some(Verified))
  assert_true((account.project)(reply(b"{\"portalId\":8}")) is None)
  assert_true((schema.project)(reply(writable)) is Some(Verified))
  assert_true((final_schema.project)(reply(contact_properties)) is None)
  let target_body : String =
    #|{"status":"COMPLETE","results":[{"id":"9007199254740993","archived":false,"updatedAt":"2025-01-02T03:04:05.000Z","properties":{"name":"original"}}]}
  guard (target.project)(reply(@utf8.encode(target_body)))
    is Some(Before(before, version, None)) else {
    fail("the correlated target must return its checked Before and version")
  }
  assert_eq(before, "{\"name\":\"original\"}")
  let newer = target_body.replace(old="2025-01-02", new="2025-01-03")
  guard (target.project)(reply(@utf8.encode(newer)))
    is Some(Before(_, changed, None)) else {
    fail("the changed record must return its own guard")
  }
  assert_true(version != changed)
  let foreign = target_body.replace(
    old="9007199254740993",
    new="9007199254740992",
  )
  assert_true((target.project)(reply(@utf8.encode(foreign))) is None)
  let row : @installed_effect.InstalledEffectApprovedRow = {
    value_wire: "{\"name\":\"new\"}",
    selector_wire: "\"9007199254740993\"",
    dispatch_key_cid: "sha256:" + "b".repeat(64),
    target_recovery_wire: None,
    saved_request_wire: None,
  }
  let prepared = codec
    .prepare_delivery(codec.binding, row, (_, _) => true)
    .unwrap()
  let cold = open()
  let recovered = cold
    .prepare_delivery(
      codec.binding,
      { ..row, saved_request_wire: Some(prepared.recovery_wire), },
      (_, _) => true,
    )
    .unwrap()
  assert_eq(recovered.original.request_cid, prepared.original.request_cid)
  assert_eq(recovered.request.body, prepared.request.body)
  assert_true(
    cold.prepare_delivery(
      codec.binding,
      {
        ..row,
        value_wire: "{\"name\":\"other\"}",
        saved_request_wire: Some(prepared.recovery_wire),
      },
      (_, _) => true,
    )
    is Err(InvalidConfiguration),
  )
}

///|
test "HubSpot declares exact fields and preserves the original text conversions" {
  let profile = read_hubspot_source_profile(
    @local.installed_http_source_profile(hubspot_fixture_cursor(profile_wire)),
  ).unwrap()
  let catalog = @catalog.project_properties(
    b"{\"results\":[{\"name\":\"amount\",\"type\":\"number\",\"fieldType\":\"number\"},{\"name\":\"tags\",\"type\":\"enumeration\",\"fieldType\":\"checkbox\",\"options\":[{\"value\":\"a\"},{\"value\":\"b\"}]},{\"name\":\"active\",\"type\":\"bool\",\"fieldType\":\"booleancheckbox\"}]}",
    "company+records",
    profile.metadata_limits,
  ).unwrap()
  let prepared = installed_hubspot_read_preparation(
    profile,
    catalog,
    ["tags", "amount", "active"],
    "company%2Brecords",
  ).unwrap()
  assert_eq(prepared.observations[0].request.path, "/account-info/v3/details")
  assert_eq(prepared.request.path, "/crm/v3/properties/company%2Brecords")
  guard prepared.binding is AdoptedColumns(list, _) &&
    prepared.verification is Some(AfterFinalPage(verify)) else {
    fail("expected the original declared list and verification")
  }
  assert_true(
    @local.installed_projected_list_column_capacity(list.columns) is Some(_),
  )
  assert_eq(verify.request.path, prepared.request.path)
  assert_eq(@list.request_query(list.request, 1, Some("opaque /+é")), [
    ("archived", "false"),
    ("properties", "tags,amount,active"),
    ("limit", "1"),
    ("after", "opaque /+é"),
  ])
  let limits : @list.DecodeLimits = {
    max_bytes: 4096,
    max_nodes: 1000,
    max_depth: 20,
    max_rows: 2,
    max_cursor_bytes: 192,
    max_value_nodes: 100,
    max_value_text_bytes: 4096,
  }
  let body =
    #|{"results":[{"id":"01","archived":false,"properties":{"amount":"9007199254740993.01","tags":"a;b","active":"false","id":"replacement"}}]}
  let page = @list.read_response(list, (), @utf8.encode(body), limits).unwrap()
  assert_eq(@list.page_keys(page).to_owned(), ["01"])
  let expected =
    #|[{"id":"01","tags":["a","b"],"amount":"9007199254740993.0100000000","active":false}]
  let projected = ["id", "tags", "amount", "active"]
  let wire_bytes = @utf8.encode(expected).length()
  assert_eq(
    @list.rows_wire(page, projected[:], wire_bytes, 100, 10),
    Ok(expected),
  )
  assert_eq(
    @list.rows_wire(page, projected[:], wire_bytes - 1, 100, 10),
    Err(BudgetExceeded),
  )
  for
    malformed in [
      body.replace(old="a;b", new="a;;b"),
      body.replace(old="false", new="true"),
    ] {
    assert_true(
      @list.read_response(list, (), @utf8.encode(malformed), limits) is Err(_),
    )
  }
  assert_true(
    installed_hubspot_read_preparation(
      profile,
      catalog,
      ["other"],
      "company%2Brecords",
    )
    is Err(InvalidResponse),
  )
}

///|
test "HubSpot checks typed account and property observations against the adopted originals" {
  let profile = read_hubspot_source_profile(
    @local.installed_http_source_profile(hubspot_fixture_cursor(profile_wire)),
  ).unwrap()
  let catalog = @catalog.project_properties(
    company_properties,
    "company+records",
    profile.metadata_limits,
  ).unwrap()
  let prepared = installed_hubspot_read_preparation(
    profile,
    catalog,
    ["id"],
    "company%2Brecords",
  ).unwrap()
  let observe_account = prepared.observations[0].observe
  let page = body => @list.admit_response(body, 4096, 1000, 20).unwrap()
  assert_true(observe_account(page(b"{\"portalId\":7}")) is Ok(_))
  assert_true(
    observe_account(page(b"{\"portalId\":8}")) is Err(InvalidResponse),
  )
  assert_true(
    observe_account(page(b"{\"portalId\":7.00000000000000001}"))
    is Err(InvalidResponse),
  )
  guard prepared.binding is AdoptedColumns(_, prepare) &&
    prepared.verification is Some(AfterFinalPage(verification)) else {
    fail("expected preparation and verification on the original Properties")
  }
  assert_true(prepare(page(company_properties)) is Ok(_))
  assert_true((verification.observe)(page(company_properties)) is Ok(_))
  assert_true(
    (verification.observe)(page(contact_properties)) is Err(InvalidResponse),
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
  let routes = prepare_hubspot_read_routes(adoption.profile, originals).unwrap()
  assert_eq(routes.views.map(view => view.resource), [
    "company_records", "contact_records",
  ])
  guard routes.operations is [account, properties, objects] &&
    account.route is FixedPath("/account-info/v3/details", ExactPath) &&
    properties.route is SelectedExactPath(properties_paths) &&
    objects.route is SelectedExactPath(object_paths) else {
    fail("HubSpot declaration did not bind exact adopted routes")
  }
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
}

///|
test "HubSpot refuses the retired cursor limit at Source admission" {
  let adoption = hubspot_fixture_adoption(
    hubspot_fixture_metadata(@base64.encode(b"{\"portalId\":7}".exact_view())),
    (_, _) => true,
  )
  let legacy = profile_wire.replace(old="maxCursorBytes", new="maxCursorUnits")
  let adoption = {
    ..adoption,
    profile: @local.installed_http_source_profile(
      hubspot_fixture_cursor(legacy),
    ),
  }
  assert_true(admit_hubspot_source_definition(adoption) is Err(Limits))
}

///|
test "HubSpot admits both selected views into the common Source definition" {
  let account_body = b"{\"portalId\":7}"
  let metadata = hubspot_fixture_metadata(
    @base64.encode(account_body.exact_view()),
  )
  let adoption = hubspot_fixture_adoption(metadata, (_, _) => true)
  let definition = admit_hubspot_source_definition(adoption).unwrap()
  assert_eq(definition.connector_id, "workspace")
  assert_eq(definition.declaration.views.length(), 2)
  assert_eq(definition.operations.length(), 3)
  assert_true(definition.capacity.retained_bytes > 0L)
  let before_limits = profile_wire.rev_find(",\"limits\":").unwrap()
  let defaults = profile_wire[:before_limits].to_owned() + "}"
  let adopted_defaults = {
    ..adoption,
    profile: @local.installed_http_source_profile(
      hubspot_fixture_cursor(defaults),
      origin_units=adoption.origin.length(),
    ),
  }
  let selected = admit_hubspot_source_definition(adopted_defaults).unwrap()
  assert_eq(
    selected.declaration.catalog_cid,
    definition.declaration.catalog_cid,
  )
}
