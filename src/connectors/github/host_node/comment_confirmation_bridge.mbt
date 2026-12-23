///|
/// Existing provider DATA codec only. This issues no physical read, grant,
/// dispatch, Effect outcome or cleanup acknowledgement.
#export_name("githubCommentConfirmationRequestJson")
pub fn github_comment_confirmation_request_json(node_id : String) -> String {
  comment_request_json(@catalog.comment_confirmation_request(node_id))
}

///|
/// Original saved request DATA only. Admission does not prepare a request or
/// confer a dispatch permission; the actual Ledger claim remains mandatory.
#export_name("githubOriginalMarkedCommentRequestJson")
pub fn github_original_marked_comment_request_json(
  body : Bytes,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  saved_binding : FixedArray[String],
  approved_binding : FixedArray[String],
  request_cid : String,
) -> String {
  guard read_original_comment_binding(saved_binding) is Some(saved) &&
    read_original_comment_binding(approved_binding) is Some(approved) else {
    return (
      { "refused": @catalog.graphql_issue_diagnostic(BindingChanged) } : Json).stringify()
  }
  let json : Json = match
    @catalog.admit_bound_original_comment(
      body,
      { max_bytes, max_nodes, max_depth, max_rows: 1, },
      saved,
      approved,
      request_cid,
    ) {
    Ok(_) => { "original": { "subject_id": Json(approved.subject_id) } }
    Err(issue) => { "refused": @catalog.graphql_issue_diagnostic(issue) }
  }
  json.stringify()
}

///|
fn read_original_comment_binding(
  binding : FixedArray[String],
) -> @catalog.OriginalCommentBinding? {
  guard binding
    is [version, origin, verb, path, subject_id, logical_body, request_tag] else {
    return None
  }
  Some({ version, origin, verb, path, subject_id, logical_body, request_tag, })
}

///|
/// Compare only the caller's independently retained original tuple with one
/// bounded read-back. The returned object is provider DATA, not permission or
/// a terminal row receipt. Current scoped acquisition and the existing claim,
/// Outcome Receipt and CAS remain obligations of the actual Host caller.
#export_name("githubCommentConfirmationJson")
pub fn github_comment_confirmation_json(
  body : Bytes,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  comment_id : String,
  comment_node_id : String,
  subject_id : String,
  repository_node_id : String,
  repository_database_id : Double,
  repository_name_with_owner : String,
  logical_body : String,
  request_tag : String,
) -> String {
  // The repository's own GraphQL Int keeps its existing boundary.
  guard @catalog.parse_comment_database_id(comment_id) is Some(original_id) &&
    repository_database_id >= 1.0 &&
    repository_database_id <= 2147483647.0 &&
    repository_database_id.to_int().to_double() == repository_database_id else {
    return (
      { "refused": @catalog.graphql_issue_diagnostic(InvalidResponse) } : Json).stringify()
  }
  let json : Json = match
    @catalog.project_comment_confirmation_response(
      body,
      { max_bytes, max_nodes, max_depth, max_rows: 1, },
      original_id,
      comment_node_id,
      subject_id,
      {
        node_id: repository_node_id,
        database_id: repository_database_id.to_int64(),
        name_with_owner: repository_name_with_owner,
      },
      logical_body,
      request_tag,
    ) {
    Ok(comment) =>
      {
        "subject_id": Json(comment.subject_id),
        "observation": @catalog.confirmed_comment_effect_outcome(comment),
      }
    Err(issue) => { "refused": @catalog.graphql_issue_diagnostic(issue) }
  }
  json.stringify()
}
