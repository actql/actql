// GitHub Issue comment creation through the GraphQL API, addressed by the
// Issue's global node ID. The connector sends two fixed documents: a
// read-only subject check and the `addComment` mutation. Callers supply
// typed variables only, and the comment body is sent exactly as given.

///|
/// The fixed subject check sent before a comment: the node must be an Issue
/// of the published repository. It does not exclude a move between this
/// read and the send.
pub let comment_subject_query : String = "query ActqlCommentSubject($id: ID!) { node(id: $id) { __typename ... on Issue { id number repository { __typename id databaseId nameWithOwner } } } }"

///|
/// The fixed comment mutation. The reply names the created comment and the
/// subject it was added to.
pub let add_comment_mutation : String = "mutation ActqlAddComment($subjectId: ID!, $body: String!) { addComment(input: {subjectId: $subjectId, body: $body}) { commentEdge { node { id fullDatabaseId } } subject { __typename id } } }"

///|
/// GitHub's documented maximum comment body length, in characters.
pub let max_comment_characters : Int32 = 65536

///|
/// The existing global-node-ID request bound, in UTF-16 units.
pub let max_comment_subject_units : Int32 = 256

///|
#derive(Eq, Debug)
pub(all) enum CommentRequestIssue {
  InvalidSubjectId
  InvalidBody
  InvalidRequestTag
  RequestIdentityUnavailable
}

///|
fn valid_subject_id(subject_id : String) -> Bool {
  !subject_id.is_empty() && subject_id.length() <= max_comment_subject_units
}

///|
/// The JSON body of a subject check.
pub fn comment_subject_request(
  subject_id : String,
) -> Result[String, CommentRequestIssue] {
  if !valid_subject_id(subject_id) {
    return Err(InvalidSubjectId)
  }
  Ok(
    (
      {
        "query": Json(comment_subject_query),
        "variables": { "id": Json(subject_id) },
      } : Json).stringify(),
  )
}

///|
/// The JSON body of one comment mutation. The body is not normalized: the
/// sent bytes are the request's identity.
pub fn add_comment_request(
  subject_id : String,
  body : String,
) -> Result[String, CommentRequestIssue] {
  if !valid_subject_id(subject_id) {
    return Err(InvalidSubjectId)
  }
  let mut characters = 0
  for _ in body {
    characters = characters + 1
  }
  if characters == 0 || characters > max_comment_characters {
    return Err(InvalidBody)
  }
  Ok(
    (
      {
        "query": Json(add_comment_mutation),
        "variables": { "subjectId": Json(subject_id), "body": Json(body) },
      } : Json).stringify(),
  )
}

///|
pub let comment_request_version : String = "actql-github-comment-create-request/0.1"

///|
pub(all) enum LogicalCommentIssue {
  ForeignResource
  InvalidRequest
}

///|
pub struct LogicalComment {
  origin : String
  subject_id : String
  body : String
}

///|
/// The configured Site supplies the original origin. The checked source row
/// supplies scalar text, which the Effect will later bind to its DispatchKey.
pub fn admit_logical_comment(
  origin : String,
  resource : String,
  subject_id : String,
  body : String,
) -> Result[LogicalComment, LogicalCommentIssue] {
  guard resource == CommentExchange::CreateComment.resource() else {
    return Err(ForeignResource)
  }
  guard origin.has_prefix("https://") &&
    !subject_id.is_empty() &&
    @text.validate_scalar_text(origin) is Ok(_) &&
    @text.validate_scalar_text(subject_id) is Ok(_) &&
    @text.validate_scalar_text(body) is Ok(_) else {
    return Err(InvalidRequest)
  }
  Ok({ origin, subject_id, body, })
}

///|
/// Identity of the exact request body that the Effect Ledger claims. Encode
/// each part as a decimal UTF-8 byte length, a colon and the original bytes.
pub fn comment_request_cid(origin : String, body : String) -> String? {
  comment_request_bytes_cid(origin, @utf8.encode(body))
}

///|
fn comment_request_bytes_cid(origin : String, body : Bytes) -> String? {
  let hash = @sha.hasher()
  try {
    for
      bytes in [
        @utf8.encode(comment_request_version),
        @utf8.encode(origin),
        @utf8.encode("POST"),
        @utf8.encode("/graphql"),
        body,
      ] {
      @sha.update(hash, @utf8.encode(bytes.length().to_string() + ":"))
      @sha.update(hash, bytes)
    }
    Some("sha256:" + @sha.finish_hex(hash))
  } catch {
    _ => None
  }
}

///|
pub(all) struct FinalizedCommentRequest {
  body : String
  request_cid : String
}

///|
/// Finalize the authorized logical text with its already issued DispatchKey.
/// The same marker validator is used to admit saved request and confirmation facts.
pub fn finalize_comment_request(
  origin : String,
  subject_id : String,
  logical_body : String,
  request_tag : String,
) -> Result[FinalizedCommentRequest, CommentRequestIssue] {
  let marked = match original_comment_marked_body(logical_body, request_tag) {
    Ok(body) => body
    Err(BudgetExceeded) => return Err(InvalidBody)
    Err(_) => return Err(InvalidRequestTag)
  }
  let body = match add_comment_request(subject_id, marked) {
    Ok(body) => body
    Err(issue) => return Err(issue)
  }
  guard comment_request_cid(origin, body) is Some(request_cid) else {
    return Err(RequestIdentityUnavailable)
  }
  Ok({ body, request_cid, })
}

///|
/// The Issue a subject check resolved.
#derive(Eq, Debug)
pub(all) struct CommentSubject {
  node_id : String
  number : Int64
  repository : GraphqlRepository
}

///|
/// Project a subject check. The subject is accepted only when it is that
/// exact node, an Issue (a pull request is refused), in exactly the
/// published repository.
pub fn project_comment_subject_response(
  body : Bytes,
  limits : PageLimits,
  subject_id : String,
  expected_node_id : String,
  expected_database_id : Int64,
  expected_name_with_owner : String,
) -> Result[CommentSubject, GraphqlResponseIssue] {
  let data = match admit_body(body, limits) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let node = match @decode.field(data, "node") {
    Present(value) =>
      match @decode.open_object(value) {
        Ok(object) => object
        Err(_) => return Err(InvalidResponse)
      }
    ExplicitNull => return Err(SubjectUnavailable)
    Missing => return Err(InvalidResponse)
  }
  guard @decode.lookup(node, "__typename") is Some(type_cursor) &&
    @decode.text(type_cursor) is Ok(type_name) else {
    return Err(InvalidResponse)
  }
  if type_name != "Issue" {
    return Err(WrongType(type_name))
  }
  guard @decode.lookup(node, "id") is Some(id_cursor) &&
    @decode.text(id_cursor) is Ok(node_id) &&
    @decode.lookup(node, "number") is Some(number_cursor) &&
    @decode.safe_integer(number_cursor) is Ok(number) &&
    number > 0L &&
    @decode.lookup(node, "repository") is Some(repository_cursor) &&
    @decode.open_object(repository_cursor) is Ok(repository_object) else {
    return Err(InvalidResponse)
  }
  if node_id != subject_id {
    return Err(ForeignSubject)
  }
  let repository = match repository_of(repository_object) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if repository.database_id != expected_database_id {
    return Err(ForeignRepository)
  }
  if repository.node_id != expected_node_id {
    return Err(IdRepresentationChanged)
  }
  if repository.name_with_owner != expected_name_with_owner {
    return Err(BindingChanged)
  }
  Ok({ node_id, number, repository, })
}

///|
/// The settled meaning of one comment exchange. Only a documented success or
/// a documented refusal settles the row; every other observation leaves the
/// send unknown, and nothing here infers success from content.
#derive(Eq, Debug)
pub(all) enum CommentOutcome {
  Created(id~ : Int64, node_id~ : String)
  Refused(status~ : Int32)
  Rejected(kind~ : String)
  Unknown
}

///|
/// Classify a comment mutation response.
///
/// - HTTP 200 whose `addComment` names a created comment on exactly the
///   requested subject, an Issue, with no `errors`: created.
/// - HTTP 200 with a non-empty `errors` list of well-formed errors (each an
///   object with a string `message`) and no `data` member: the GraphQL
///   specification states such an error was raised before execution, so
///   nothing was applied; rejected. A malformed error list stays unknown. A rate limit stays unknown, as GitHub does not
///   document that a throttled mutation was not applied.
/// - HTTP 200 with `errors` and `data` (even null): execution began; unknown.
/// - 403 with observed headers and no rate-limit evidence: refused. A 403
///   recovered without headers is unknown.
/// - Other documented HTTP refusals settle even when headers are absent.
/// - Anything else, including a reply naming another subject: unknown.
pub fn classify_comment_response(
  status : Int32,
  headers : HeaderObservation?,
  body : Bytes,
  limits : PageLimits,
  subject_id : String,
) -> CommentOutcome {
  if status != 200 {
    if status == 403 && headers is None {
      return Unknown
    }
    let headers = headers.unwrap_or({ entries: [], })
    return match classify_failure(status, headers) {
      PermissionDenied | NotFound | Gone | Unprocessable => Refused(status~)
      RateLimited(_) | ProviderUnavailable | Unexpected(_) => Unknown
    }
  }
  if limits.max_bytes <= 0 || body.length() > limits.max_bytes {
    return Unknown
  }
  guard @source.parse_json_bytes(body, {
      max_input_bytes: limits.max_bytes,
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
    })
    is Ok(node) &&
    @decode.admit(node, {
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
      max_string_bytes: limits.max_bytes,
      max_total_string_bytes: limits.max_bytes,
    })
    is Ok(root) &&
    @decode.open_object(root) is Ok(object) else {
    return Unknown
  }
  match @decode.field(object, "errors") {
    Missing => ()
    _ => {
      guard @decode.field(object, "data") is Missing &&
        @decode.lookup(object, "errors") is Some(errors) &&
        @decode.elements(errors) is Ok(items) &&
        !items.is_empty() else {
        return Unknown
      }
      let mut kind = ""
      for item in items {
        // A request error is a well-formed GraphQL error: an object with a
        // string `message`. Anything else is not evidence that execution
        // never began.
        guard @decode.open_object(item) is Ok(error) &&
          @decode.field(error, "message") is Present(message) &&
          @decode.text(message) is Ok(_) else {
          return Unknown
        }
        let text = match @decode.field(error, "type") {
          Present(value) =>
            match @decode.text(value) {
              Ok(text) if !text.is_empty() => text
              _ => return Unknown
            }
          Missing => "UNKNOWN"
          ExplicitNull => return Unknown
        }
        if text == "RATE_LIMITED" {
          return Unknown
        }
        if kind.is_empty() {
          kind = text
        }
      }
      return Rejected(kind~)
    }
  }
  guard @decode.lookup(object, "data") is Some(data_cursor) &&
    @decode.open_object(data_cursor) is Ok(data) &&
    @decode.lookup(data, "addComment") is Some(payload_cursor) &&
    @decode.open_object(payload_cursor) is Ok(payload) &&
    @decode.lookup(payload, "commentEdge") is Some(edge_cursor) &&
    @decode.open_object(edge_cursor) is Ok(edge) &&
    @decode.lookup(edge, "node") is Some(comment_cursor) &&
    @decode.open_object(comment_cursor) is Ok(comment) &&
    @decode.lookup(comment, "id") is Some(node_cursor) &&
    @decode.text(node_cursor) is Ok(node_id) &&
    !node_id.is_empty() &&
    required_comment_database_id(comment) is Ok(id) &&
    @decode.lookup(payload, "subject") is Some(subject_cursor) &&
    @decode.open_object(subject_cursor) is Ok(subject) &&
    @decode.lookup(subject, "__typename") is Some(type_cursor) &&
    @decode.text(type_cursor) is Ok("Issue") &&
    @decode.lookup(subject, "id") is Some(subject_cursor_id) &&
    @decode.text(subject_cursor_id) is Ok(answered) &&
    answered == subject_id else {
    return Unknown
  }
  Created(id~, node_id~)
}
