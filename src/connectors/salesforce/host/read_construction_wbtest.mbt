///|
test "named read metadata uses bounded original copies without another declaration" {
  let limits : @catalog.DescribeLimits = {
    max_bytes: 128,
    max_nodes: 32,
    max_depth: 8,
    max_fields: 2,
    max_name_units: 64,
  }
  let inventory = sf_read_observation_construction_inventory(
    limits, 4096, 10, 4,
  ).unwrap()
  // Independent authored vector for F=2 and R=min(32,2*2)=4:
  // metadata collection 78H/271R/182W=4872B; carrier collection
  // 79H/333R/137W=5024B; String headers84H=1344B; owned text4320U=8640B.
  // Observation text ceiling:1024+6*(10+4)=1108U; original base64:172U.
  assert_eq(
    @execution.preparation_representation_cost(inventory.retained).unwrap(),
    19880L,
  )
  assert_eq(inventory.retained.owned_utf16_units, 4320L)
  assert_eq(inventory.retained.owned_wire_bytes, 0L)
  assert_eq(inventory.workspace_nodes, 0L)
  assert_eq(inventory.retained_nodes, 0L)
  let total = @execution.preparation_execution_capacity(inventory).unwrap()
  assert_true(
    @execution.execution_capacity_execution_bytes(total) >
    @execution.execution_capacity_retained_bytes(total),
  )
  let smaller = sf_read_observation_construction_inventory(
    { ..limits, max_fields: 1, },
    4096,
    10,
    4,
  ).unwrap()
  assert_true(
    @execution.preparation_representation_cost(smaller.retained).unwrap() <
    19880L,
  )
}

///|
test "named read metadata retains the same literal output bound through writer refusal" {
  let limits : @catalog.DescribeLimits = {
    max_bytes: 128,
    max_nodes: 32,
    max_depth: 8,
    max_fields: 2,
    max_name_units: 64,
  }
  let inventory = sf_read_observation_construction_inventory(limits, 256, 10, 4).unwrap()
  // The original writer can refuse at256B before a complete observation.
  // Its workspace and all metadata/copy/raw evidence duties still exist.
  assert_eq(inventory.retained.owned_utf16_units, 1764L)
  assert_eq(
    @execution.preparation_representation_cost(inventory.retained).unwrap(),
    14768L,
  )
  assert_true(inventory.workspace.owned_wire_bytes >= 128L + 256L)
}

///|
test "named read metadata rejects invalid constructor bounds without parsing" {
  let limits : @catalog.DescribeLimits = {
    max_bytes: 128,
    max_nodes: 32,
    max_depth: 8,
    max_fields: 2,
    max_name_units: 64,
  }
  for
    invalid in [
      { ..limits, max_bytes: 0, },
      { ..limits, max_nodes: 0, },
      { ..limits, max_depth: 0, },
      { ..limits, max_fields: 0, },
      { ..limits, max_name_units: 0, },
    ] {
    assert_true(
      sf_read_observation_construction_inventory(invalid, 4096, 10, 4) is None,
    )
  }
  assert_true(
    sf_read_observation_construction_inventory(limits, 0, 10, 4) is None,
  )
  assert_true(
    sf_read_observation_construction_inventory(limits, 4096, -1, 4) is None,
  )
  assert_true(
    sf_read_observation_construction_inventory(limits, 4096, 10, 0) is None,
  )
  // Extreme Int bounds are DATA only: quote without an allocation or parser.
  let large = sf_read_observation_construction_inventory(
    {
      max_bytes: 2147483647,
      max_nodes: 2147483647,
      max_depth: 2147483647,
      max_fields: 2147483647,
      max_name_units: 2147483647,
    },
    2147483647,
    2147483647,
    2147483647,
  ).unwrap()
  assert_true(
    @execution.execution_capacity_execution_bytes(
      @execution.preparation_execution_capacity(large).unwrap(),
    ) >
    2147483647L,
  )
}

///|
test "native query inventory keeps the full failed page before total-row refusal" {
  let limits : @catalog.QueryPageLimits = {
    max_bytes: 128,
    max_nodes: 32,
    max_depth: 8,
    max_rows: 2,
    max_locator_units: 64,
  }
  // Existing v0.1 endpoint, not another provider acceptance rule. The pricing
  // prototype is private DATA; real query values keep their original contracts.
  assert_true(@contract.decimal_contract(38, 0, nullable=false) is Some(_))
  assert_true(@contract.decimal_contract(39, 0, nullable=false) is None)
  assert_eq(@catalog.address_component_role_bounds(), (10, 15))
  let current = sf_read_query_construction_inventory(limits, 2, 2, 5, 64).unwrap()
  let larger = sf_read_query_construction_inventory(
    { ..limits, max_rows: 3, },
    2,
    2,
    5,
    64,
  ).unwrap()
  // Independent one-row conversion envelope:13H/67R/10W=824B for width2.
  // The Value node ceiling and returned prefix remain identical. No smaller
  // successful capture row bound enters the current-page constructor quote.
  assert_true(current.retained == larger.retained)
  assert_eq(
    @execution.preparation_representation_cost(larger.workspace).unwrap() -
    @execution.preparation_representation_cost(current.workspace).unwrap(),
    824L,
  )
  assert_true(
    sf_read_query_construction_inventory(
      { ..limits, max_rows: 2147483647, },
      2147483647,
      2,
      5,
      64,
    )
    is None,
  )
}

///|
test "native read capacity composes returned originals and serial constructor peaks" {
  let describe : @catalog.DescribeLimits = {
    max_bytes: 128,
    max_nodes: 32,
    max_depth: 8,
    max_fields: 2,
    max_name_units: 64,
  }
  let query : @catalog.QueryPageLimits = {
    max_bytes: 128,
    max_nodes: 32,
    max_depth: 8,
    max_rows: 2,
    max_locator_units: 64,
  }
  let combined = native_read_construction_capacity(
    describe, query, 4096, 10, 4, 2, 2, 5, 64,
  ).unwrap()
  let metadata = sf_read_observation_construction_inventory(
    describe, 4096, 10, 4,
  ).unwrap()
  let reading = sf_read_query_construction_inventory(query, 2, 2, 5, 64).unwrap()
  let retained = @execution.preparation_representation_cost(metadata.retained).unwrap() +
    @execution.preparation_representation_cost(reading.retained).unwrap()
  let metadata_workspace = @execution.preparation_representation_cost(
    metadata.workspace,
  ).unwrap()
  let query_workspace = @execution.preparation_representation_cost(
    reading.workspace,
  ).unwrap()
  assert_eq(@execution.execution_capacity_retained_bytes(combined), retained)
  assert_eq(
    @execution.execution_capacity_execution_bytes(combined),
    retained + Int64::max(metadata_workspace, query_workspace),
  )
  assert_true(
    native_read_construction_capacity(
      describe,
      { ..query, max_nodes: 2147483647, },
      4096,
      10,
      4,
      2,
      2,
      5,
      64,
    )
    is None,
  )
}

///|
fn salesforce_checked_integer_fixture(predicate : String) -> @lower.Expression {
  let pipeline_source =
    #|[{"values":{"schema":{"Score__c":{"type":"number","nullable":false},"Gate__c":{"type":"number","nullable":false}},"rows":[]},"as":"accounts"},{"filter":
  let pipeline_source = pipeline_source + predicate + "}]"
  let tree = @decode.admit(
    @source.parse_json(pipeline_source, {
      max_input_bytes: 1024,
      max_nodes: 100,
      max_depth: 20,
    }).unwrap(),
    {
      max_nodes: 100,
      max_depth: 20,
      max_string_bytes: 1024,
      max_total_string_bytes: 1024,
    },
  ).unwrap()
  let checked = @pipeline.check(tree, [], None, None, {
    max_steps: 10,
    max_work: 1000,
    max_text_bytes: 1024,
    max_nodes: 100,
    max_tokens: 100,
    max_depth: 20,
  }).unwrap()
  let prepared = @lower.prepare(checked, {
    max_nodes: 100,
    max_references: 100,
    max_work: 1000,
    max_identifier_bytes: 1024,
  }).unwrap()
  let bound = @lower.bind_parameters(
    prepared,
    None,
    max_parameters=0,
    max_name_bytes=0,
  ).unwrap()
  @lower.lower_expression(bound, 1, 0, {
    max_nodes: 100,
    max_work: 1000,
    max_depth: 20,
    max_literal_nodes: 100,
    max_literal_text_bytes: 1024,
  }).unwrap()
}

///|
fn salesforce_projected_read_adoption_fixture(
  origin : String,
) -> @local.InstalledHttpSourceAdoption {
  let input =
    #|{"limits":{"maxResponseBytes":1024,"maxNodes":128,"maxDepth":16,"maxTotalResponseBytes":3072,"maxRows":2,"maxPages":2,"maxRequests":3,"perPage":2,"maxRequestBytes":256,"maxValueNodes":32,"maxValueTextBytes":512,"maxDeclarationBytes":8192,"maxDeclarationNodes":256,"maxCursorBytes":128,"maxIdentityBytes":32,"maxTargetBytes":256,"maxRowsWireBytes":512,"maxRowsWireNodes":64,"maxRowsWireDepth":16}}
  let profile = @decode.admit(
    @source.parse_json(input, {
      max_input_bytes: 1024,
      max_nodes: 128,
      max_depth: 16,
    }).unwrap(),
    {
      max_nodes: 128,
      max_depth: 16,
      max_string_bytes: 1024,
      max_total_string_bytes: 1024,
    },
  ).unwrap()
  {
    profile: @local.installed_http_source_profile(profile),
    origin,
    site_fields: Map([]),
    files: Map([]),
    project_store_command: None,
    fund: (_, _) => false,
  }
}

///|
test "one live Salesforce Describe must match the adopted fields before SOQL" {
  let resource = "Account"
  let describe = @utf8.encode(
    (
      #|{"name":"Account","queryable":true,"fields":[{"name":"Score__c","type":"int","nillable":false,"filterable":true},{"name":"Gate__c","type":"int","nillable":false,"filterable":false},{"name":"Id","type":"id","nillable":false}]}
    ),
  )
  let sync = @catalog.begin_named_catalog_sync([resource]).unwrap()
  let describe_limits : @catalog.DescribeLimits = {
    max_bytes: 1000,
    max_nodes: 100,
    max_depth: 10,
    max_fields: 10,
    max_name_units: 100,
  }
  @catalog.catalog_sync_describe(sync, resource, describe, describe_limits).unwrap()
  @catalog.finish_catalog_sync(sync).unwrap()
  let binding : @catalog.CatalogObservationBinding = {
    namespace_id: "namespace-a",
    principal: "principal-a",
    environment: "test",
    connection_revision: "connection-a",
    org_id: "00D000000000001EAA",
    site_key: "site-a",
    site_generation: 1,
    connector_registration: "salesforce",
    connector_revision: "salesforce/0.1",
    resource_origin: "https://example.invalid",
    run_invocation_cid: "sha256:" + "a".repeat(64),
    dispatch_request_cid: "sha256:" + "b".repeat(64),
    sync_occurrence: "sync-a",
  }
  let observation = @catalog.prepare_catalog_observation(
    sync,
    binding,
    "",
    [Some("sha256:" + "d".repeat(64))],
    [Some(@catalog.catalog_response_sha256(describe))],
    4096,
  ).unwrap()
  let declared = @catalog.generate_static_declaration(
    observation,
    binding,
    @catalog.salesforce_implementation("salesforce/0.1").unwrap(),
    "crm/main",
    [resource],
    { max_bytes: 200000, max_nodes: 20000, max_depth: 32, },
  ).unwrap()
  let live = @utf8.encode(
    (
      #|{"name":"Account","queryable":true,"fields":[{"name":"Gate__c","type":"int","nillable":false,"filterable":false},{"name":"Id","type":"id","nillable":false},{"name":"Score__c","type":"int","nillable":false,"filterable":true}]}
    ),
  )
  let broad = @catalog.prepare_adopted_read_projection(
    declared,
    resource,
    ["Score__c", "Gate__c"],
    live,
    describe_limits,
    128,
  ).unwrap()
  let candidate = salesforce_checked_integer_fixture(
    (
      #|{"gt":[{"field":"Score__c"},{"literal":4}]}
    ),
  )
  assert_true(integer_comparison(candidate) is Some(("Score__c", Greater, 4)))
  assert_true(
    @catalog.with_exact_int_comparison(broad, "Score__c", Greater, 4) is Some(_),
  )
  let plan = salesforce_provider_projection(broad, None, candidate)
  assert_true(physical_equal(plan, broad))
  assert_eq(
    @catalog.read_projection_soql(plan),
    "SELECT Score__c,Gate__c FROM Account",
  )
  assert_false(@catalog.read_projection_has_prefilter(plan))
  let site = installed_salesforce_site(
    binding.namespace_id,
    binding.principal,
    binding.environment,
    binding.connection_revision,
    binding.org_id,
    binding.site_key,
    binding.site_generation,
    binding.resource_origin,
  ).unwrap()
  let original : InstalledSalesforceDeclaration = {
    site,
    declaration: declared,
  }
  let routes = installed_salesforce_query_routes(original, "v62.0").unwrap()
  let adopted_rows = installed_salesforce_row_declaration(original).unwrap()
  let definition = @local.admit_installed_prepared_http_list(
    salesforce_projected_read_adoption_fixture(binding.resource_origin),
    {
      catalog: AdoptedDeclaration(adopted_rows),
      authentication: @http.rest_bearer_auth(),
      operations: routes.operations,
      quota_refusal: None,
      max_page_size: Some(2),
    },
    selection => {
      installed_salesforce_query_preparation(
        original, routes, selection, "v62.0", describe_limits, 128,
      )
    },
  ).unwrap()
  assert_eq(definition.connector_id, declared.connector_id)
  assert_eq(definition.declaration.catalog_cid, declared.catalog_cid)
  assert_eq(definition.declaration.catalog, declared.catalog)
  assert_eq(definition.declaration.view_bodies, declared.view_bodies)
  assert_eq(definition.declaration.manifest_entry, declared.manifest_entry)
  assert_true(definition.declaration.views[0].fields.contains("Id"))
  assert_true(routes.operations[0].metadata is SelectedMetadataResource)
  assert_true(routes.operations[0].route is SelectedExactPath(_))
  assert_eq(
    routes.describe_paths.get(resource),
    Some("/services/data/v62.0/sobjects/Account/describe"),
  )
  assert_true(routes.operations[1].metadata is NoMetadataAuthorization)
  assert_true(
    routes.operations[1].route
    is FixedPath("/services/data/v62.0/query", ExactOrChildPath),
  )
  let mismatch = @local.installed_http_source_read_selection(
    SourceOccurrenceMismatch,
    declared.views[0].source_ref,
    binding.run_invocation_cid,
  )
  assert_true(routes.describe_request(mismatch) is Err(UndeclaredSource))
  assert_true(
    installed_salesforce_query_preparation(
      original, routes, mismatch, "v62.0", describe_limits, 128,
    )
    is Err(InvalidResponse),
  )
  assert_true(
    project_installed_salesforce_describe_body(
      original, mismatch, live, describe_limits, 128,
    )
    is Err(UndeclaredSource),
  )
  let number = @contract.primitive(NumberType, nullable=false)
  let schema = @schema.from_object(
    @contract.object_contract(
      [("Score__c", number), ("Gate__c", number)],
      nullable=false,
      max_fields=2,
      max_name_bytes=32,
    ).unwrap(),
  ).unwrap()
  let source_view_cid = declared.views[0].view_cid
  let selected = ["Score__c", "Gate__c"]
  let keyed = prepare_salesforce_declared_page_projection(
    declared,
    (resource, source_view_cid),
    selected,
    _ => Some(number),
    live,
    describe_limits,
    128,
  ).unwrap()
  let keyed_page = @catalog.salesforce_declared_query_page(keyed, "v62.0").unwrap()
  assert_eq(keyed_page.request.fixed, [
    ("q", "SELECT Score__c,Gate__c,Id FROM Account"),
  ])
  assert_true(
    @local.installed_projected_list_column_capacity(keyed_page.columns)
    is Some(_),
  )
  assert_eq(keyed_page.unique_key, Some("Id"))
  assert_eq(selected, ["Score__c", "Gate__c"])
  let changed_identity = @utf8.encode(
    (
      #|{"name":"Account","queryable":true,"fields":[{"name":"Gate__c","type":"int","nillable":false,"filterable":false},{"name":"Id","type":"string","nillable":false},{"name":"Score__c","type":"int","nillable":false,"filterable":true}]}
    ),
  )
  assert_true(
    prepare_salesforce_declared_page_projection(
      declared,
      (resource, source_view_cid),
      selected,
      _ => Some(number),
      changed_identity,
      describe_limits,
      128,
    )
    is Err(Preparation(Undeclared(SchemaChanged("Id")))),
  )
  let checked = bind_salesforce_checked_projection(
    broad, schema, "crm/main", declared, source_view_cid,
  ).unwrap()
  assert_true(
    bind_salesforce_checked_projection(
      broad,
      schema,
      "crm/main",
      declared,
      "sha256:" + "f".repeat(64),
    )
    is Err(Undeclared(Undeclared)),
  )
  assert_true(
    bind_salesforce_checked_projection(
      broad, schema, "crm/other", declared, source_view_cid,
    )
    is Err(ForeignSource),
  )
  let exact = salesforce_checked_integer_fixture(
    (
      #|{"and":[{"gte":[{"field":"Score__c"},{"literal":4}]},{"lt":[{"field":"Score__c"},{"literal":8}]}]}
    ),
  )
  let (sent, decision) = salesforce_integer_prefilter(checked, exact).unwrap()
  assert_eq(decision, @environment.Exact)
  assert_eq(
    @catalog.read_projection_soql(sent),
    "SELECT Score__c,Gate__c FROM Account WHERE Score__c >= 4 AND Score__c < 8",
  )
  let changed = @utf8.encode(
    (
      #|{"name":"Account","queryable":true,"fields":[{"name":"Score__c","type":"int","nillable":false,"filterable":true},{"name":"Gate__c","type":"string","nillable":false,"filterable":false}]}
    ),
  )
  let changed_plan = @catalog.prepare_adopted_read_projection(
    declared,
    resource,
    ["Score__c", "Gate__c"],
    changed,
    describe_limits,
    128,
  ).unwrap()
  assert_true(
    check_salesforce_bound_projection(declared, changed_plan, source_view_cid)
    is Err(Undeclared(SchemaChanged("Gate__c"))),
  )
  let foreign = @utf8.encode(
    (
      #|{"name":"Contact","queryable":true,"fields":[{"name":"Score__c","type":"int","nillable":false,"filterable":true},{"name":"Gate__c","type":"int","nillable":false,"filterable":false}]}
    ),
  )
  assert_true(
    @catalog.prepare_adopted_read_projection(
      declared,
      resource,
      ["Score__c", "Gate__c"],
      foreign,
      describe_limits,
      128,
    )
    is Err(Describe(ResourceMismatch)),
  )
  assert_true(@catalog.read_projection_observation(sent) is None)
  assert_false(
    @catalog.read_projection_matches_site_scope(
      sent,
      binding.namespace_id,
      binding.principal,
      binding.environment,
      binding.site_key,
      binding.site_generation,
      binding.connector_registration,
      binding.connector_revision,
      binding.resource_origin,
      binding.run_invocation_cid,
      binding.dispatch_request_cid,
    ),
  )
  let partial = salesforce_checked_integer_fixture(
    (
      #|{"and":[{"gte":[{"field":"Score__c"},{"literal":4}]},{"lt":[{"field":"Gate__c"},{"literal":5}]}]}
    ),
  )
  let (sent, decision) = salesforce_integer_prefilter(checked, partial).unwrap()
  assert_eq(decision, @environment.Prefilter)
  assert_eq(
    @catalog.read_projection_soql(sent),
    "SELECT Score__c,Gate__c FROM Account WHERE Score__c >= 4",
  )
  let dangerous = salesforce_checked_integer_fixture(
    (
      #|{"and":[{"gte":[{"field":"Score__c"},{"literal":4}]},{"gt":[{"divide":[{"literal":1},{"field":"Gate__c"}]},{"literal":0}]}]}
    ),
  )
  assert_true(
    salesforce_integer_prefilter(checked, dangerous) is Err(SemanticMismatch),
  )
  assert_eq(
    @catalog.read_projection_soql(checked),
    "SELECT Score__c,Gate__c FROM Account",
  )
}
