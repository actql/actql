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
  ConfirmComment
}

///|
/// The Host attaches the original credential and grant for the selected
/// operation. The mutation body must be the exact admitted wire.
pub fn comment_http_request(
  exchange : CommentExchange,
  body : Bytes,
) -> @http.Request {
  let operation = match exchange {
    CheckSubject | ConfirmComment => "github:graphql:read"
    CreateComment => "github:issues:comment:create"
  }
  {
    operation,
    verb: Post,
    path: "/graphql",
    headers: request_headers(),
    response_headers,
    body,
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
