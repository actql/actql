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
  @local.admit_installed_http_identity_list(
    adoption,
    connector_id,
    @catalog.slack_http_list_definitions(),
    slack_workspace_identity_operation(),
    selection => {
      guard selection.target_resource() is Some(resource) else {
        return Err(InvalidResponse)
      }
      slack_workspace_list(resource, workspace)
    },
  )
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
