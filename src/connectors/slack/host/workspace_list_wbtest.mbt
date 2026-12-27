///|
test "each regular Slack list requires the same first workspace observation" {
  let operation = slack_workspace_identity_operation()
  assert_true(operation.verb is JsonPost)
  assert_true(operation.route is FixedPath("/api/auth.test", ExactPath))
  assert_eq(operation.request_headers, [("accept", "application/json")])
  let response = @list.admit_response(
    b"{\"ok\":true,\"team_id\":\"T-original\",\"user_id\":\"U-original\"}", 1024,
    16, 4,
  ).unwrap()
  for
    (resource, path) in [
      ("users", "/api/users.list"),
      ("channels", "/api/conversations.list"),
      ("conversations", "/api/conversations.list"),
    ] {
    let preparation = slack_workspace_list(resource, "T-original").unwrap()
    assert_eq(preparation.request.operation, operation.name)
    assert_eq(preparation.request.path, "/api/auth.test")
    assert_eq(preparation.request.body, b"{}")
    assert_eq(preparation.list.request.path, path)
    let identity = name => @list.bounded_identity_field(response.root, name, 10)
    assert_true(
      (preparation.observe)(preparation.identity, response, identity)
      is Ok(true),
    )
    assert_true(
      (preparation.observe)("T-foreign", response, identity) is Ok(false),
    )
    assert_true(
      (preparation.observe)(preparation.identity, response, name => {
        @list.bounded_identity_field(response.root, name, 9)
      })
      is Err(BudgetExceeded),
    )
  }
  assert_true(slack_workspace_list("messages", "T-original") is Err(_))
}

///|
fn slack_catalog_adoption_fixture() -> @local.InstalledHttpSourceAdoption {
  let original = @source.parse_json_bytes(
    b"{\"version\":\"actql-installed-slack-source/0.1\",\"connectorId\":\"workspace\",\"workspaceId\":\"T-original\",\"limits\":{\"maxResponseBytes\":8192,\"maxTotalResponseBytes\":24576,\"maxNodes\":512,\"maxDepth\":16,\"maxRows\":20,\"maxPages\":4,\"maxRequests\":5,\"perPage\":10,\"maxRequestBytes\":2,\"maxCursorBytes\":128,\"maxIdentityBytes\":128,\"maxTargetBytes\":1024,\"maxValueNodes\":100,\"maxValueTextBytes\":4096,\"maxRowsWireBytes\":8192,\"maxRowsWireNodes\":200,\"maxRowsWireDepth\":8,\"maxDeclarationBytes\":4096,\"maxDeclarationNodes\":1000}}",
    { max_input_bytes: 8192, max_nodes: 128, max_depth: 16, },
  ).unwrap()
  let cursor = @decode.admit(original, {
    max_nodes: 128,
    max_depth: 16,
    max_string_bytes: 8192,
    max_total_string_bytes: 8192,
  }).unwrap()
  {
    profile: @local.installed_http_source_profile(cursor),
    origin: "https://127.0.0.1:12345",
    site_fields: Map([]),
    files: Map([]),
    project_store_command: None,
    fund: (_, _) => true,
  }
}

///|
test "the adopted Slack list profile declares the four resources and their original operations" {
  let adoption = slack_catalog_adoption_fixture()
  assert_true(
    admit_slack_source_definition({ ..adoption, fund: (_, _) => false, })
    is Err(Limits),
  )
  let admitted = admit_slack_source_definition(adoption)
  let definition = match admitted {
    Ok(definition) => definition
    Err(Profile) => fail("Slack profile or catalogue refused")
    Err(Limits) => fail("Slack reader limits refused")
    Err(Site) => fail("Slack Site refused")
  }
  assert_eq(definition.declaration.views.length(), 4)
  for name in ["channels", "conversations", "messages", "users"] {
    assert_true(
      definition.declaration.views.iter().any(view => view.resource == name),
    )
  }
  assert_eq(
    definition.operations.iter().map(operation => operation.name).collect(),
    [
      "slack:workspace:identity", "slack:users:list", "slack:channels:list", "slack:messages:history",
      "slack:messages:replies",
    ],
  )
  assert_true(definition.operations[0].verb is JsonPost)
}

///|
test "one funded Slack Catalog keeps the four original views and five operations" {
  let adoption = slack_catalog_adoption_fixture()
  let original = admit_slack_source_definition(adoption).unwrap()
  let funding = []
  let definition = slack_source_catalog({
    ..adoption,
    fund: (retained, work) => {
      funding.push((retained, work))
      true
    },
  }).unwrap()
  guard definition.catalog is AdoptedDeclaration(catalog) else {
    fail("the views must share the retained adoption original")
  }
  let mut retained = 0L
  let mut peak = 0L
  let mut workspace = 0L
  for (bytes, work) in funding {
    peak = Int64::max(peak, retained + work)
    retained += bytes
    if bytes == 0L {
      workspace = Int64::max(workspace, work)
    }
  }
  let wires = [
    catalog.catalog,
    catalog.manifest_entry,
    ..catalog.contracts,
    ..catalog.view_bodies,
  ]
  let wire_bytes = wires.fold(
    (size, wire) => size + wire.length().to_int64(),
    init=0L,
  )
  assert_true(retained >= wire_bytes)
  assert_true(workspace > retained)
  let admit = (retained_limit, work_limit) => {
    let live = Ref(0L)
    slack_source_catalog({
      ..adoption,
      fund: (bytes, work) => {
        if bytes > retained_limit - live.val || work > work_limit - live.val {
          return false
        }
        live.val += bytes
        true
      },
    })
  }
  assert_true(admit(retained, peak) is Ok(_))
  assert_true(admit(retained - 1L, peak) is Err(Limits))
  assert_true(admit(retained, peak - 1L) is Err(Limits))
  assert_eq(catalog.views.length(), 4)
  let views = Map::from_array(catalog.views.map(view => (view.resource, view)))
  for view in original.declaration.views {
    let current = views.get(view.resource).unwrap()
    assert_eq(current.carrier_schema_cid, view.carrier_schema_cid)
    assert_eq(current.fields, view.fields)
  }
  let messages = views.get("messages").unwrap()
  assert_eq(
    messages.fields.length(),
    @catalog.slack_message_column_names().length(),
  )
  assert_true(messages.fields.contains("reply_count"))
  let limits = adoption.profile.dimensions.unwrap()
  assert_eq(
    @list.declared_schema_wire(
      @catalog.slack_message_fields(),
      limits.declaration_bytes,
      limits.declaration_nodes,
      limits.response_depth,
    ).unwrap(),
    @catalog.slack_message_schema_wire(
      limits.declaration_bytes,
      limits.declaration_nodes,
      limits.response_depth,
    ).unwrap(),
  )
  assert_eq(
    definition.operations.iter().map(operation => operation.name).collect(),
    [
      "slack:workspace:identity", "slack:users:list", "slack:channels:list", "slack:messages:history",
      "slack:messages:replies",
    ],
  )
  assert_true(definition.operations[0].verb is JsonPost)
  assert_true(
    definition.operations[3].route
    is FixedPath("/api/conversations.history", ExactPath),
  )
  assert_true(
    definition.operations[4].route
    is FixedPath("/api/conversations.replies", ExactPath),
  )
}

///|
test "Slack Project connections retain the workspace and reject invalid references before Site admission" {
  let valid =
    #|"workspace_id":"T-123",
  let malformed =
    #|"workspace_id":"T\r123",
  for
    (field, expected) in [
      (valid, Ok("T-123")),
      ("", Err(@host.ClientProjectHttpConnectionRefusal::Required)),
      (malformed, Err(Invalid)),
    ] {
    let wire =
      $|{"version":"actql-connectors/0.1","connections":{"team":{"connector":"slack",\{field}"credentials":{"token":{"env":"SLACK_TOKEN"}}}}}
    let result = @host.admit_client_project_connections(wire)
      .unwrap()
      .funded_http_connection(
        0,
        Default(slack_source_origin),
        "/project",
        _ => Ok(()),
        issue => issue,
        profile_parameters=slack_project_profile_parameters,
      )
    match (result, expected) {
      (Ok(connection), Ok(workspace)) => {
        assert_eq(connection.connection_alias, "team")
        assert_eq(connection.origin, slack_source_origin)
        assert_true(connection.token is Environment("SLACK_TOKEN"))
        assert_eq(connection.profile_parameters, [("workspaceId", workspace)])
      }
      (Err({ path, reason, }), Err(expected)) => {
        assert_eq(path, "connections.team.workspace_id")
        assert_eq(reason, expected)
      }
      _ => fail("Expected the declared Slack workspace contract")
    }
  }
}
