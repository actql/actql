///|
/// Read only the comment named by the original Created response. This does
/// not enumerate repository history or infer an outcome from an HTTP status.
/// IssueComment fields follow https://docs.github.com/en/graphql/reference/issues#issuecomment.
pub let comment_confirmation_query : String = "query ActqlConfirmComment($id: ID!) { node(id: $id) { __typename ... on IssueComment { id fullDatabaseId body issue { __typename id } repository { __typename id databaseId nameWithOwner } } } }"

///|
pub fn comment_confirmation_request(
  comment_node_id : String,
) -> Result[String, CommentRequestIssue] {
  if !valid_subject_id(comment_node_id) {
    return Err(InvalidSubjectId)
  }
  Ok(
    (
      {
        "query": Json(comment_confirmation_query),
        "variables": { "id": Json(comment_node_id) },
      } : Json).stringify(),
  )
}

///|
// The original Common DispatchKey CID is DATA here, never a new key, claim,
// credential or permission. Keep the same exact spelling as the stamp recipe.
fn comment_confirmation_tag_valid(tag : String) -> Bool {
  if tag.length() != 71 || !tag.has_prefix("sha256:") {
    return false
  }
  for character in tag[7:] {
    if !((character >= '0' && character <= '9') ||
      (character >= 'a' && character <= 'f')) {
      return false
    }
  }
  true
}

///|
const COMMENT_STAMP_SEPARATOR = "\n\n"

///|
const COMMENT_STAMP_PREFIX = "<!-- actql:effect:"

///|
const COMMENT_STAMP_SUFFIX = " -->"

///|
// Exact original DATA only; the caller independently binds this tag to the
// admitted Preview/DispatchKey. No CID, request or signing authority is issued.
fn original_comment_marked_body(
  logical_body : String,
  request_tag : String,
) -> Result[String, GraphqlResponseIssue] {
  if !comment_confirmation_tag_valid(request_tag) {
    return Err(InvalidResponse)
  }
  if logical_body.length() > 2 * max_comment_characters {
    return Err(BudgetExceeded)
  }
  let expected_body = logical_body +
    COMMENT_STAMP_SEPARATOR +
    COMMENT_STAMP_PREFIX +
    request_tag +
    COMMENT_STAMP_SUFFIX
  let mut characters = 0
  for _ in expected_body {
    characters += 1
    if characters > max_comment_characters {
      return Err(BudgetExceeded)
    }
  }
  Ok(expected_body)
}

///|
/// Verify the exact retained bytes and request CID against the original origin
/// and independently retained subject, text and dispatch tag.
pub fn admit_original_marked_comment_request(
  body : Bytes,
  limits : PageLimits,
  origin : String,
  request_cid : String,
  subject_id : String,
  logical_body : String,
  request_tag : String,
) -> Result[Unit, GraphqlResponseIssue] {
  if !valid_subject_id(subject_id) ||
    limits.max_bytes < 1 ||
    limits.max_nodes < 1 ||
    limits.max_depth < 1 ||
    limits.max_rows < 1 {
    return Err(InvalidResponse)
  }
  if body.length() > limits.max_bytes {
    return Err(BudgetExceeded)
  }
  if comment_request_bytes_cid(origin, body) != Some(request_cid) {
    return Err(BindingChanged)
  }
  let expected_body = match
    original_comment_marked_body(logical_body, request_tag) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard @source.parse_json_bytes(body, {
      max_input_bytes: limits.max_bytes,
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
    })
    is Ok(source) &&
    @decode.admit(source, {
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
      max_string_bytes: limits.max_bytes,
      max_total_string_bytes: limits.max_bytes,
    })
    is Ok(cursor) &&
    @decode.closed_object(cursor, ["query", "variables"]) is Ok(root) &&
    @decode.lookup(root, "query") is Some(query) &&
    @decode.text(query) == Ok(add_comment_mutation) &&
    @decode.lookup(root, "variables") is Some(variables) &&
    @decode.closed_object(variables, ["subjectId", "body"]) is Ok(variables) &&
    required_text(variables, "subjectId") == Ok(subject_id) &&
    required_text(variables, "body") == Ok(expected_body) else {
    return Err(BindingChanged)
  }
  Ok(())
}

///|
#derive(Eq)
pub(all) struct OriginalCommentBinding {
  version : String
  origin : String
  verb : String
  path : String
  subject_id : String
  logical_body : String
  request_tag : String
}

///|
/// Verify the persisted request against the independently retained approval
/// before lending the original immutable body to the common Effect driver.
pub fn admit_bound_original_comment(
  body : Bytes,
  limits : PageLimits,
  saved : OriginalCommentBinding,
  approved : OriginalCommentBinding,
  request_cid : String,
) -> Result[Unit, GraphqlResponseIssue] {
  guard saved == approved &&
    approved.version == comment_request_version &&
    approved.origin.has_prefix("https://") &&
    approved.verb == "POST" &&
    approved.path == "/graphql" else {
    return Err(BindingChanged)
  }
  admit_original_marked_comment_request(
    body,
    limits,
    approved.origin,
    request_cid,
    approved.subject_id,
    approved.logical_body,
    approved.request_tag,
  )
}

///|
/// The original provider identifiers after a fully matched read-back.
#derive(Eq, Debug)
pub struct ConfirmedComment {
  id : Int64
  node_id : String
  subject_id : String
}

///|
/// Compare a bounded original read-back with the independently retained
/// request and Created response. Exact content includes the original marker;
/// equivalent or unmarked content is insufficient. This pure comparison does
/// not admit a Run outcome, perform a read, issue a grant or authorize resend.
/// Every refusal leaves the caller's possible mutation outcome unresolved.
pub fn project_comment_confirmation_response(
  body : Bytes,
  limits : PageLimits,
  comment_id : Int64,
  comment_node_id : String,
  subject_id : String,
  repository : GraphqlRepository,
  logical_body : String,
  request_tag : String,
) -> Result[ConfirmedComment, GraphqlResponseIssue] {
  if comment_id < 1L ||
    !valid_subject_id(comment_node_id) ||
    !valid_subject_id(subject_id) ||
    !comment_confirmation_tag_valid(request_tag) {
    return Err(InvalidResponse)
  }
  let expected_body = match
    original_comment_marked_body(logical_body, request_tag) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let data = match admit_body(body, limits) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard @decode.lookup(data, "node") is Some(cursor) &&
    @decode.open_object(cursor) is Ok(node) else {
    return Err(SubjectUnavailable)
  }
  match required_text(node, "__typename") {
    Ok("IssueComment") => ()
    Ok(other) => return Err(WrongType(other))
    Err(issue) => return Err(Row(issue))
  }
  match comment_repository(node, repository) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  guard required_text(node, "id") is Ok(actual_node_id) &&
    actual_node_id == comment_node_id &&
    required_comment_database_id(node) is Ok(actual_id) &&
    actual_id == comment_id &&
    @decode.lookup(node, "issue") is Some(issue_cursor) &&
    @decode.open_object(issue_cursor) is Ok(issue) &&
    required_text(issue, "__typename") == Ok("Issue") &&
    required_text(issue, "id") == Ok(subject_id) else {
    return Err(ForeignSubject)
  }
  if required_text(node, "body") != Ok(expected_body) {
    return Err(BindingChanged)
  }
  Ok({ id: actual_id, node_id: actual_node_id, subject_id, })
}
