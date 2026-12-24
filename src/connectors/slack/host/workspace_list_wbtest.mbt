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
