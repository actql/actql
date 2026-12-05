///|
// Vendor observation only. It is neither a Credential grant nor evidence that
// a different request, token, workspace or later use is authorized.
pub struct SlackWorkspaceIdentity {
  priv team_id : String
  user_id : String
  response_sha256 : String
}

///|
fn workspace_identity_text(
  root : @decode.ObjectView,
  name : String,
  max_text_bytes : Int32,
) -> Result[String, @list.ListIssue] {
  guard @decode.lookup(root, name) is Some(cursor) &&
    @decode.text(cursor) is Ok(text) &&
    !text.is_empty() else {
    return Err(InvalidCell(name))
  }
  match
    @admitted.admit_usage(
      @contract.primitive(@contract.StringType, nullable=false),
      cursor,
      { max_nodes: 1, max_depth: 1, max_text_bytes, },
    ) {
    Ok(_) => Ok(text)
    Err(_) => Err(BudgetExceeded)
  }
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
  if slack_response_envelope(root) is Err(_) {
    return Err(InvalidResponse)
  }
  let team_id = match
    workspace_identity_text(root, "team_id", max_identity_bytes) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let user_id = match
    workspace_identity_text(root, "user_id", max_identity_bytes) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok({ team_id, user_id, response_sha256: @sha.hex(bytes), })
}

///|
pub fn slack_workspace_identity_matches(
  identity : SlackWorkspaceIdentity,
  workspace_id : String,
) -> Bool {
  identity.team_id == workspace_id
}
