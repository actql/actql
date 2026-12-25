///|
fn http_project_connection(
  entry : String,
  connection_alias~ : String = "calendar",
) -> Result[ClientProjectHttpConnection, ClientProjectHttpConnectionIssue] {
  let wire =
    $|{"version":"actql-connectors/0.1","connections":{"\{connection_alias}":\{entry}}}
  admit_client_project_connections(wire)
  .unwrap()
  .funded_http_connection(
    0,
    Default("https://www.googleapis.com"),
    "/project",
    _ => Ok(()),
    issue => issue,
  )
}

///|
test "Calendar project connection borrows a credential reference and a default origin" {
  let connection = http_project_connection(
    (
      #|{"connector":"calendar","credentials":{"token":{"env":"GOOGLE_CALENDAR_TOKEN"}}}
    ),
    connection_alias="work_calendar",
  ).unwrap()
  assert_eq(connection.connection_alias, "work_calendar")
  assert_eq(connection.origin, "https://www.googleapis.com")
  assert_true(connection.token is Environment("GOOGLE_CALENDAR_TOKEN"))
  assert_true(connection.ca_path is None)
  let connection = http_project_connection(
    (
      #|{"connector":"calendar","api_origin":"https://127.0.0.1:8443","ca_path":"test-ca.pem","credentials":{"token":{"path":"./keys/calendar"}}}
    ),
  ).unwrap()
  assert_eq(connection.origin, "https://127.0.0.1:8443")
  assert_eq(connection.ca_path, Some("/project/test-ca.pem"))
  assert_true(connection.token is File("/project/keys/calendar"))
}

///|
test "Calendar project connection reports the rejected field before any credential use" {
  assert_true(
    http_project_connection(
      (
        #|{"connector":"calendar","api_origin":"https://example.test:443","credentials":{"token":{"env":"GOOGLE_CALENDAR_TOKEN"}}}
      ),
    )
    is Err({ path: "connections.calendar.api_origin", reason: Invalid, }),
  )
  assert_true(
    http_project_connection(
      (
        #|{"connector":"calendar","credentials":{"token":{"env":"GOOGLE_CALENDAR_TOKEN","path":"./secret"}}}
      ),
    )
    is Err({ path: "connections.calendar.credentials.token", reason: Invalid, }),
  )
  assert_true(
    http_project_connection(
      (
        #|{"connector":"calendar","credentials":{}}
      ),
    )
    is Err(
      { path: "connections.calendar.credentials.token", reason: Required, },
    ),
  )
  assert_true(
    http_project_connection(
      (
        #|{"connector":"calendar","credentials":{"token":{"secret":"forbidden"}}}
      ),
    )
    is Err(
      {
        path: "connections.calendar.credentials.token.secret",
        reason: Unexpected,
      },
    ),
  )
}
