///|
const WORKSPACE_OPERATION = "slack:workspace:identity"

///|
const WORKSPACE_PATH = "/api/auth.test"

///|
pub let slack_source_origin = "https://slack.com"

///|
fn slack_workspace_id_valid(workspace : String) -> Bool {
  !workspace.is_empty() &&
  !workspace
  .iter()
  .any(character => character.to_int() < 32 || character.to_int() == 127)
}

///|
pub let slack_project_profile_parameters : Array[
  @http.ProjectHttpProfileParameter,
] = [
  {
    field: "workspace_id",
    profile_key: "workspaceId",
    accepts: slack_workspace_id_valid,
  },
]

///|
pub fn admit_slack_source_definition(
  adoption : @local.InstalledHttpSourceAdoption,
) -> Result[
  @local.InstalledHttpSourceDefinition,
  @local.InstalledHttpSourceInstallationIssue,
] {
  guard slack_workspace_profile(adoption.profile) is Ok((_, workspace)) &&
    slack_workspace_list("conversations", workspace) is Ok(identity) else {
    return Err(Profile)
  }
  let messages = slack_message_view()
  slack_source_catalog(adoption, messages~).bind(definition => {
    @local.admit_installed_http_identity_source(
      adoption,
      definition,
      selection => {
        guard selection.target_resource() is Some(resource) else {
          return Err(InvalidResponse)
        }
        slack_workspace_list(resource, workspace)
      },
      continued=Some(
        (
          messages,
          identity.request,
          read => slack_messages_codec(read, identity),
        ),
      ),
    )
  })
}

///|
fn slack_workspace_profile(
  profile : @local.InstalledHttpSourceProfile,
) -> Result[(String, String), @local.InstalledHttpSourceInstallationIssue] {
  guard profile.fields(["connectorId", "queryAliases", "workspaceId"])
    is Ok(fields) &&
    @decode.nonempty_text_field(fields, "connectorId") is Some(connector_id) &&
    @decode.nonempty_text_field(fields, "workspaceId") is Some(workspace) &&
    slack_workspace_id_valid(workspace) else {
    return Err(Profile)
  }
  Ok((connector_id, workspace))
}

///|
/// Assemble the four views from the same adopted original.
pub fn slack_source_catalog(
  adoption : @local.InstalledHttpSourceAdoption,
  messages~ : @local.InstalledHttpSourceRelationView = slack_message_view(),
) -> Result[
  @local.InstalledProjectedHttpSource,
  @local.InstalledHttpSourceInstallationIssue,
] {
  guard slack_workspace_profile(adoption.profile) is Ok((connector_id, _)) else {
    return Err(Profile)
  }
  @local.installed_http_list_catalog(
    adoption,
    connector_id,
    @catalog.slack_http_list_definitions(),
    slack_workspace_identity_operation(),
    related_views=[messages],
    related_operations=slack_message_followup_operations(),
  )
}

///|
fn slack_message_view() -> @local.InstalledHttpSourceRelationView {
  {
    resource: "messages",
    resource_kind: "slack_messages",
    fields: @catalog.slack_message_fields(),
    facts_wire: @catalog.slack_message_facts_wire(),
  }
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
