///|
#export_name("slackProjectWorkspaceIdentity")
pub fn slack_project_workspace_identity(
  bytes : Bytes,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_identity_bytes : Int32,
) -> Result[@catalog.SlackWorkspaceIdentity, @list.ListIssue] {
  @catalog.project_slack_workspace_identity(
    bytes, max_bytes, max_nodes, max_depth, max_identity_bytes,
  )
}

///|
#export_name("slackWorkspaceIdentityMatches")
pub fn slack_workspace_identity_matches(
  identity : @catalog.SlackWorkspaceIdentity,
  workspace_id : String,
) -> Bool {
  @catalog.slack_workspace_identity_matches(identity, workspace_id)
}
