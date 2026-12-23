///|
pub let comment_http_request_bytes : Int32 = 300000

///|
pub let comment_page_limits : PageLimits = {
  max_bytes: 100000,
  max_nodes: 10000,
  max_depth: 32,
  max_rows: 1,
}

///|
pub(all) enum CommentExchange {
  CheckSubject
  CreateComment
}

///|
pub fn CommentExchange::resource(self : Self) -> String {
  match self {
    CheckSubject => "issues"
    CreateComment => "issue_comments"
  }
}

///|
/// An installed comment CREATE reads the original Issue before the mutation.
pub fn comment_effect_read_resources(
  write_resource : String,
) -> (String, @http.Request)? {
  let write = CreateComment
  let read = CheckSubject
  guard write_resource == write.resource() else { return None }
  Some((read.resource(), comment_http_exchange(read)))
}

///|
/// The Host supplies the exact admitted body and lends the original grant
/// to this declared operation at the physical boundary.
pub fn comment_http_exchange(exchange : CommentExchange) -> @http.Request {
  let operation = match exchange {
    CheckSubject => "github:graphql:read"
    CreateComment => "github:issues:comment:create"
  }
  {
    operation,
    verb: Post,
    path: "/graphql",
    headers: request_headers(),
    response_headers,
    body: b"",
    max_request_bytes: comment_http_request_bytes,
    max_response_bytes: comment_page_limits.max_bytes,
  }
}

///|
pub(all) enum CommentSubjectFailure {
  Exchange(ExchangeFailure)
  Graphql(GraphqlResponseIssue)
}

///|
pub fn CommentSubjectFailure::definitive(self : Self) -> Bool {
  match self {
    Exchange(PermissionDenied | NotFound | Gone) => true
    Graphql(
      WrongType(_)
      | SubjectUnavailable
      | Errors("NOT_FOUND")
      | Errors("FORBIDDEN")
      | ForeignSubject
      | ForeignRepository
      | IdRepresentationChanged
      | BindingChanged,
    ) => true
    _ => false
  }
}

///|
/// Observe the original, authorized subject check. A repository mismatch
/// cannot be repaired by choosing a different Issue or repository.
pub fn observe_comment_subject(
  response : @http.Response,
  limits : PageLimits,
  subject_id : String,
  repository : GraphqlRepository,
) -> Result[CommentSubject, CommentSubjectFailure] {
  if !response.accepted || response.status != 200 {
    return Err(
      Exchange(
        classify_failure(response.status, { entries: response.headers, }),
      ),
    )
  }
  project_comment_subject_response(
    response.body,
    limits,
    subject_id,
    repository.node_id,
    repository.database_id,
    repository.name_with_owner,
  ).map_err(issue => Graphql(issue))
}
