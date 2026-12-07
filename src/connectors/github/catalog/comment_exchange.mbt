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
