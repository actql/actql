///|
pub let notion_source_profile_version : String = "actql-installed-notion-source/0.1"

///|
pub fn notion_users_http_list() -> @list.HttpListDefinition[Unit] {
  {
    registration: "notion",
    revision: "notion/0.1",
    resource_kind: "notion_users",
    authentication: @http.rest_bearer_auth(),
    list: @catalog.notion_user_list_definition(),
    max_page_size: Some(@catalog.notion_user_list_page_size_limit()),
    request_headers: [
      ("accept", "application/json"),
      @catalog.notion_user_list_version_header(),
    ],
    response_headers: [],
  }
}
