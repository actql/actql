///|
pub fn calendar_http_list() -> @list.HttpListDefinition[Unit] {
  let definition = @catalog.calendar_rest_list()
  {
    registration: definition.connector,
    revision: definition.connector + "/0.1",
    resource_kind: "calendar_list",
    authentication: @http.rest_bearer_auth(),
    list: definition.list,
    max_page_size: definition.page_limit,
    request_headers: [("accept", "application/json")],
    response_headers: [],
  }
}
