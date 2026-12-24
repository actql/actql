///|
const WORKSPACE_OPERATION = "slack:workspace:identity"

///|
const WORKSPACE_PATH = "/api/auth.test"

///|
pub let slack_list_source_profile_version : String = "actql-installed-slack-list-source/0.1"

///|
pub fn admit_slack_list_source_definition(
  adoption : @local.InstalledHttpSourceAdoption,
) -> Result[
  @local.InstalledHttpSourceDefinition,
  @local.InstalledHttpSourceInstallationIssue,
] {
  guard adoption.profile.fields(["connectorId", "queryAliases", "workspaceId"])
    is Ok(fields) &&
    @decode.nonempty_text_field(fields, "connectorId") is Some(connector_id) &&
    @decode.nonempty_text_field(fields, "workspaceId") is Some(workspace) &&
    !workspace
    .iter()
    .any(character => character.to_int() < 32 || character.to_int() == 127) else {
    return Err(Profile)
  }
  let definitions = @catalog.slack_http_list_definitions()
  @local.installed_http_list_catalog(
    adoption, connector_id, "slack", "slack/0.1", definitions,
  ).bind(catalog => {
    let operations = [slack_workspace_identity_operation()]
    let seen : Set[String] = Set([])
    for definition in definitions {
      let request = definition.list.request
      if !seen.contains(request.operation) {
        seen.insert(request.operation)
        operations.push({
          name: request.operation,
          route: FixedPath(request.path, ExactPath),
          verb: Get,
          metadata: NoMetadataAuthorization,
          request_headers: definition.request_headers,
          response_headers: definition.response_headers,
        })
      }
    }
    @local.admit_installed_http_identity_list(
      adoption,
      {
        catalog,
        authentication: definitions[0].authentication,
        operations: FixedArray::from_array(operations),
        quota_refusal: None,
        max_page_size: definitions[0].max_page_size,
      },
      selection => {
        guard selection.target_resource() is Some(resource) else {
          return Err(InvalidResponse)
        }
        slack_workspace_list(resource, workspace)
      },
    )
  })
}

///|
pub fn slack_workspace_identity_operation() -> @local.InstalledHttpSourceOperation {
  {
    name: WORKSPACE_OPERATION,
    route: FixedPath(WORKSPACE_PATH, ExactPath),
    verb: JsonPost,
    metadata: NoMetadataAuthorization,
    request_headers: [("accept", "application/json")],
    response_headers: [],
  }
}

///|
pub fn slack_workspace_list(
  resource : String,
  workspace : String,
) -> Result[
  @local.InstalledHttpIdentityList,
  @local.InstalledHttpSourceCodecIssue,
] {
  @catalog.slack_http_list_definition(resource)
  .map_err(_ => @local.InstalledHttpSourceCodecIssue::InvalidResponse)
  .map(definition => {
    identity: workspace,
    request: {
      operation: WORKSPACE_OPERATION,
      path: WORKSPACE_PATH,
      body: b"{}",
    },
    list: definition.list,
    observe: (selected, response, identity) => {
      @catalog.slack_workspace_observation_matches(
        response.root,
        selected,
        identity,
      )
    },
  })
}
