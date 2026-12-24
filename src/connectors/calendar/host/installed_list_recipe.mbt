///|
pub let calendar_source_profile_version : String = "actql-installed-calendar-source/0.1"

///|
pub fn calendar_http_list() -> @list.HttpListDefinition[Unit] {
  {
    registration: "calendar",
    revision: "calendar/0.1",
    resource_kind: "calendar_list",
    authentication: @http.rest_bearer_auth(),
    list: @catalog.calendar_list_definition(),
    max_page_size: Some(@catalog.calendar_list_page_size_limit()),
    request_headers: [("accept", "application/json")],
    response_headers: [],
  }
}
