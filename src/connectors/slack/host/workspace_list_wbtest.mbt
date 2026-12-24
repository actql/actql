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
test "the adopted Slack list profile declares the three regular resources and their original operations" {
  let original = @source.parse_json_bytes(
    b"{\"version\":\"actql-installed-slack-list-source/0.1\",\"connectorId\":\"workspace\",\"workspaceId\":\"T-original\",\"limits\":{\"maxResponseBytes\":8192,\"maxTotalResponseBytes\":24576,\"maxNodes\":512,\"maxDepth\":16,\"maxRows\":20,\"maxPages\":4,\"maxRequests\":5,\"perPage\":10,\"maxRequestBytes\":2,\"maxCursorBytes\":128,\"maxIdentityBytes\":128,\"maxTargetBytes\":1024,\"maxValueNodes\":100,\"maxValueTextBytes\":4096,\"maxRowsWireBytes\":8192,\"maxRowsWireNodes\":200,\"maxRowsWireDepth\":8,\"maxDeclarationBytes\":4096,\"maxDeclarationNodes\":1000}}",
    { max_input_bytes: 8192, max_nodes: 128, max_depth: 16, },
  ).unwrap()
  let cursor = @decode.admit(original, {
    max_nodes: 128,
    max_depth: 16,
    max_string_bytes: 8192,
    max_total_string_bytes: 8192,
  }).unwrap()
  let adoption : @local.InstalledHttpSourceAdoption = {
    profile: @local.installed_http_source_profile(cursor),
    origin: "https://127.0.0.1:12345",
    site_fields: Map([]),
    files: Map([]),
    fund: (_, _) => true,
  }
  assert_true(
    admit_slack_list_source_definition({ ..adoption, fund: (_, _) => false, })
    is Err(Limits),
  )
  let admitted = admit_slack_list_source_definition(adoption)
  let definition = match admitted {
    Ok(definition) => definition
    Err(Profile) => fail("Slack profile or catalogue refused")
    Err(Limits) => fail("Slack reader limits refused")
    Err(Site) => fail("Slack Site refused")
  }
  assert_eq(definition.declaration.views.length(), 3)
  for name in ["channels", "conversations", "users"] {
    assert_true(
      definition.declaration.views.iter().any(view => view.resource == name),
    )
  }
  assert_eq(
    definition.operations.iter().map(operation => operation.name).collect(),
    ["slack:workspace:identity", "slack:users:list", "slack:channels:list"],
  )
  assert_true(definition.operations[0].verb is JsonPost)
}
