///|
fn full_graphql_columns(
  fields : Array[(String, String)],
) -> Result[GraphqlIssuePage, GraphqlResponseIssue] {
  project(
    graphql_node(
      "R_A",
      1296269,
      "octo/hello",
      "{\"hasNextPage\":false,\"endCursor\":null}",
      graphql_issue(7, fields),
    ),
  )
}

///|
test "GraphQL public state reasons have explicit native enum correspondence" {
  for
    (native, value) in [
      ("COMPLETED", "completed"),
      ("DUPLICATE", "duplicate"),
      ("NOT_PLANNED", "not_planned"),
      ("REOPENED", "reopened"),
    ] {
    let page = full_graphql_columns([("stateReason", "\"" + native + "\"")]).unwrap()
    assert_eq(page.rows[0].state_reason, Some(value))
  }
  assert_eq(full_graphql_columns([]).unwrap().rows[0].state_reason, None)
  assert_true(
    full_graphql_columns([("stateReason", "\"completed\"")]) is Err(_),
  )
}

///|
test "GraphQL arrays retain all observed text and do not infer completion from a bounded first page" {
  let values = "{\"totalCount\":3,\"pageInfo\":{\"hasNextPage\":true,\"endCursor\":\"opaque cursor\"},\"nodes\":[{\"name\":\" é \"},{\"name\":\"é\"}]}"
  let page = full_graphql_columns([("labels", values)]).unwrap()
  assert_eq(page.rows[0].labels, [" é ", "é"])
  assert_eq(page.pending_fields, [
    { row_index: 0, field: "labels", after: "opaque cursor", total_count: 3L, },
  ])
  assert_true(
    full_graphql_columns([
      ("labels", values.replace(old="\"opaque cursor\"", new="null")),
    ])
    is Err(_),
  )
  assert_true(
    full_graphql_columns([
      (
        "labels",
        values.replace(old="\"hasNextPage\":true", new="\"hasNextPage\":false"),
      ),
    ])
    is Err(_),
  )
  let complete = full_graphql_columns([
    (
      "labels",
      values
      .replace(old="\"totalCount\":3", new="\"totalCount\":2")
      .replace(old="\"hasNextPage\":true", new="\"hasNextPage\":false"),
    ),
  ]).unwrap()
  assert_eq(complete.pending_fields, [])
  assert_eq(complete.rows[0].labels, [" é ", "é"])
}

///|
test "GraphQL native integer count and shape violations remain refusal" {
  for token in ["-1", "1.5", "2147483648", "\"7\"", "null"] {
    assert_true(full_graphql_columns([("number", token)]) is Err(_))
  }
  for value in ["null", "[]", "{}", "{\"totalCount\":0,\"nodes\":[]}"] {
    assert_true(full_graphql_columns([("assignees", value)]) is Err(_))
  }
}
