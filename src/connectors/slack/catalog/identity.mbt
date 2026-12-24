///|
// Vendor observation only. It is neither a Credential grant nor evidence that
// a different request, token, workspace or later use is authorized.
pub struct SlackWorkspaceIdentity {
  priv team_id : String
  user_id : String
  response_sha256 : String
}

///|
fn slack_workspace_identity_fields(
  root : @decode.ObjectView,
  read_identity : (String) -> Result[String, @list.ListIssue],
) -> Result[(String, String), @list.ListIssue] {
  if slack_response_envelope(root) is Err(_) {
    return Err(InvalidResponse)
  }
  read_identity("team_id").bind(team_id => {
    read_identity("user_id").map(user_id => (team_id, user_id))
  })
}

///|
pub fn slack_workspace_observation_matches(
  root : @decode.ObjectView,
  workspace_id : String,
  read_identity : (String) -> Result[String, @list.ListIssue],
) -> Result[Bool, @list.ListIssue] {
  slack_workspace_identity_fields(root, read_identity).map(identity => {
    identity.0 == workspace_id
  })
}

///|
pub fn project_slack_workspace_identity(
  bytes : Bytes,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_identity_bytes : Int32,
) -> Result[SlackWorkspaceIdentity, @list.ListIssue] {
  if max_identity_bytes <= 0 {
    return Err(InvalidLimits)
  }
  let root = match
    @list.admit_response(bytes, max_bytes, max_nodes, max_depth) {
    Ok(input) => input.root
    Err(issue) => return Err(issue)
  }
  slack_workspace_identity_fields(root, name => {
    @list.bounded_identity_field(root, name, max_identity_bytes)
  }).map(identity => {
    team_id: identity.0,
    user_id: identity.1,
    response_sha256: @sha.hex(bytes),
  })
}

///|
pub fn slack_workspace_identity_matches(
  identity : SlackWorkspaceIdentity,
  workspace_id : String,
) -> Bool {
  identity.team_id == workspace_id
}
