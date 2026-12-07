///|
#export_name("githubCommentExchangeJson")
pub fn github_comment_exchange_json(origin : String, create : Bool) -> String {
  let request = @catalog.comment_http_exchange(
    if create {
      CreateComment
    } else {
      CheckSubject
    },
  )
  (
    {
      "operation": Json(request.operation),
      "http": {
        "origin": Json(origin),
        "method": Json(request.verb.name()),
        "path": Json(request.path),
        "headers": Json(
          request.headers.map(pair => Json([Json(pair.0), Json(pair.1)])),
        ),
        "responseHeaders": Json(
          request.response_headers.map(name => Json(name)),
        ),
        "maxRequestBytes": Json(request.max_request_bytes),
        "maxResponseBytes": Json(request.max_response_bytes),
      },
    } : Json).stringify()
}
