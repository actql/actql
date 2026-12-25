///|
test "BigQuery Job routes borrow JSON POST framing from the common physical port" {
  let routes = bigquery_job_operations("acme-project")
  assert_eq(routes.length(), 3)
  assert_true(routes[0].verb is JsonPost)
  assert_true(routes[1].verb is Get)
  assert_true(routes[2].verb is Get)
  for route in routes {
    assert_true(
      @http.credential_request_headers(route.request_headers) is Ok(_),
    )
    assert_true(route.request_headers == [("user-agent", "actql-bigquery/0.1")])
  }
}
