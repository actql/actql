// The GitHub provider's Node bridge. Every entry is pure: it receives what
// the common exchange observed (status, declared header pairs, body bytes)
// and returns bounded decoded DATA or opaque codec state. No entry performs I/O,
// holds a secret or decides authorization.

///|
fn headers_of(
  names : Array[String],
  values : Array[String],
) -> @catalog.HeaderObservation? {
  if names.length() != values.length() {
    return None
  }
  let entries = []
  for index = 0; index < names.length(); index = index + 1 {
    entries.push((names[index], values[index]))
  }
  Some({ entries, })
}

///|
fn optional_text(value : String?) -> Json {
  match value {
    Some(text) => Json::string(text)
    None => Json::null()
  }
}

///|
fn optional_number(value : Int64?) -> Json {
  match value {
    Some(number) => Json::number(number.to_double())
    None => Json::null()
  }
}

///|
fn issue_text(issue : @catalog.IssuePageIssue) -> Json {
  match issue {
    MissingRequiredField(field) =>
      { "issue": "MissingRequiredField", "field": Json(field) }
    NullRequiredField(field) =>
      { "issue": "NullRequiredField", "field": Json(field) }
    InvalidField(field) => { "issue": "InvalidField", "field": Json(field) }
  }
}

///|
fn basis_json(basis : @catalog.RateLimitBasis) -> Json {
  {
    "retryAfterSeconds": optional_number(basis.retry_after_seconds),
    "resetEpochSeconds": optional_number(basis.reset_epoch_seconds),
    "remaining": optional_number(basis.remaining),
    "resource": optional_text(basis.resource),
  }
}

///|
/// The fixed non-secret request headers, as `[[name, value], ...]`.
#export_name("githubRequestHeadersJson")
pub fn github_request_headers_json() -> String {
  let pairs : Array[Json] = @catalog.request_headers().map(pair => {
    [Json(pair.0), Json(pair.1)]
  })
  Json::array(pairs).stringify()
}

///|
/// The declared response header names, as a JSON array.
#export_name("githubResponseHeadersJson")
pub fn github_response_headers_json() -> String {
  Json(@catalog.response_headers).stringify()
}

///|
/// The REST API version this bridge states.
#export_name("githubApiVersion")
pub fn github_api_version() -> String {
  @catalog.api_version
}

///|
/// Classify a non-success status with its declared header observation.
pub fn github_classify_failure_json(
  status : Int32,
  names : Array[String],
  values : Array[String],
) -> String {
  guard headers_of(names, values) is Some(headers) else {
    return ({ "kind": "InvalidHeaders" } : Json).stringify()
  }
  let json : Json = match @catalog.classify_failure(status, headers) {
    RateLimited(basis) => { "kind": "RateLimited", "basis": basis_json(basis) }
    PermissionDenied => { "kind": "PermissionDenied" }
    NotFound => { "kind": "NotFound" }
    Gone => { "kind": "Gone" }
    Unprocessable => { "kind": "Unprocessable" }
    ProviderUnavailable => { "kind": "ProviderUnavailable" }
    Unexpected(code) => { "kind": "Unexpected", "status": Json(code) }
  }
  json.stringify()
}

///|
/// The rate-limit basis of any response (also a successful page).
pub fn github_rate_limit_basis_json(
  names : Array[String],
  values : Array[String],
) -> String {
  guard headers_of(names, values) is Some(headers) else {
    return ({ "kind": "InvalidHeaders" } : Json).stringify()
  }
  basis_json(@catalog.rate_limit_basis(headers)).stringify()
}

///|
fn comment_request_refusal(issue : @catalog.CommentRequestIssue) -> Json {
  {
    "refused": Json(
      match issue {
        InvalidSubjectId => "InvalidSubjectId"
        InvalidBody => "InvalidBody"
        InvalidRequestTag => "InvalidRequestTag"
        RequestIdentityUnavailable => "RequestIdentityUnavailable"
      },
    ),
  }
}

///|
fn comment_request_json(
  request : Result[String, @catalog.CommentRequestIssue],
) -> String {
  let json : Json = match request {
    Ok(body) => { "body": Json(body) }
    Err(issue) => comment_request_refusal(issue)
  }
  json.stringify()
}

///|
/// The subject check body for one comment: `{"body": "..."}` or
/// `{"refused": "..."}`.
#export_name("githubCommentSubjectRequestJson")
pub fn github_comment_subject_request_json(subject_id : String) -> String {
  comment_request_json(@catalog.comment_subject_request(subject_id))
}

///|
/// The comment mutation body: `{"body": "..."}` or `{"refused": "..."}`.
#export_name("githubAddCommentRequestJson")
pub fn github_add_comment_request_json(
  subject_id : String,
  body : String,
) -> String {
  comment_request_json(@catalog.add_comment_request(subject_id, body))
}

///|
#export_name("githubFinalizeCommentRequestJson")
pub fn github_finalize_comment_request_json(
  origin : String,
  subject_id : String,
  logical_body : String,
  request_tag : String,
) -> String {
  let json : Json = match
    @catalog.finalize_comment_request(
      origin, subject_id, logical_body, request_tag,
    ) {
    Ok(request) =>
      { "body": Json(request.body), "requestCid": Json(request.request_cid) }
    Err(issue) => comment_request_refusal(issue)
  }
  json.stringify()
}

///|
#export_name("githubCommentRequestCid")
pub fn github_comment_request_cid(origin : String, body : String) -> String? {
  @catalog.comment_request_cid(origin, body)
}

///|
/// Project a subject check: `{"subject": {"node_id", "number"}}` or
/// `{"refused": {...}}`.
#export_name("githubCommentSubjectJson")
pub fn github_comment_subject_json(
  body : Bytes,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  subject_id : String,
  expected_node_id : String,
  expected_database_id : Double,
  expected_name_with_owner : String,
) -> String {
  let json : Json = match
    @catalog.project_comment_subject_response(
      body,
      { max_bytes, max_nodes, max_depth, max_rows: 1, },
      subject_id,
      expected_node_id,
      expected_database_id.to_int64(),
      expected_name_with_owner,
    ) {
    Ok(subject) =>
      {
        "subject": {
          "node_id": Json(subject.node_id),
          "number": Json::number(subject.number.to_double()),
        },
      }
    Err(issue) => { "refused": graphql_issue_name(issue) }
  }
  json.stringify()
}

///|
/// Classify a comment mutation response: `{"outcome": "Created", "id": n,
/// "nodeId": "..."}`, `{"outcome": "Refused", "status": n}`,
/// `{"outcome": "Rejected", "type": "..."}` or `{"outcome": "Unknown"}`.
pub fn github_comment_outcome_json(
  status : Int32,
  names : Array[String],
  values : Array[String],
  body : Bytes,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  subject_id : String,
  headers_observed : Bool,
) -> String {
  let json : Json = match
    comment_outcome_from_observation(
      status, names, values, body, max_bytes, max_nodes, max_depth, subject_id, headers_observed,
    ) {
    Created(id~, node_id~) =>
      {
        "outcome": "Created",
        "id": Json::number(id.to_double()),
        "nodeId": Json(node_id),
      }
    Refused(status~) => { "outcome": "Refused", "status": Json(status) }
    Rejected(kind~) => { "outcome": "Rejected", "type": Json(kind) }
    Unknown => { "outcome": "Unknown" }
  }
  json.stringify()
}

///|
fn comment_outcome_from_observation(
  status : Int32,
  names : Array[String],
  values : Array[String],
  body : Bytes,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  subject_id : String,
  headers_observed : Bool,
) -> @catalog.CommentOutcome {
  guard headers_of(names, values) is Some(headers) else { return Unknown }
  @catalog.classify_comment_response(
    status,
    if headers_observed {
      Some(headers)
    } else {
      None
    },
    body,
    { max_bytes, max_nodes, max_depth, max_rows: 1, },
    subject_id,
  )
}

///|
#export_name("githubCommentEffectOutcomeJson")
pub fn github_comment_effect_outcome_json(
  status : Int32,
  names : FixedArray[String],
  values : FixedArray[String],
  body : Bytes,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  subject_id : String,
  headers_observed : Bool,
) -> String {
  let outcome = comment_outcome_from_observation(
    status,
    Array::from_fixed_array(names),
    Array::from_fixed_array(values),
    body,
    max_bytes,
    max_nodes,
    max_depth,
    subject_id,
    headers_observed,
  )
  @catalog.comment_effect_outcome(status, outcome).stringify()
}

///|
fn graphql_issue_name(issue : @catalog.GraphqlResponseIssue) -> Json {
  match issue {
    InvalidResponse => { "kind": "InvalidResponse" }
    RateLimited => { "kind": "RateLimited" }
    Errors(kind) => { "kind": "Errors", "type": Json(kind) }
    RepositoryUnavailable => { "kind": "RepositoryUnavailable" }
    SubjectUnavailable => { "kind": "SubjectUnavailable" }
    ForeignSubject => { "kind": "ForeignSubject" }
    WrongType(name) => { "kind": "WrongType", "type": Json(name) }
    ForeignRepository => { "kind": "ForeignRepository" }
    IdRepresentationChanged => { "kind": "IdRepresentationChanged" }
    BindingChanged => { "kind": "BindingChanged" }
    MissingCursor => { "kind": "MissingCursor" }
    BudgetExceeded => { "kind": "BudgetExceeded" }
    Row(row) => { "kind": "Row", "row": issue_text(row) }
  }
}

///|
/// Scalar validation over borrowed names, with no request or allocation.
#export_name("githubRepositoryAccessValid")
pub fn github_repository_access_valid(owner : String, name : String) -> Bool {
  @catalog.repository_access_valid(owner, name)
}

///|
#export_name("githubClassifyFailureJson")
pub fn github_classify_failure_json__js(
  js_arg_0 : Int32,
  js_arg_1 : FixedArray[String],
  js_arg_2 : FixedArray[String],
) -> String {
  let js_boundary_export_result = github_classify_failure_json(
    js_arg_0,
    Array::from_fixed_array(js_arg_1),
    Array::from_fixed_array(js_arg_2),
  )
  js_boundary_export_result
}

///|
#export_name("githubRateLimitBasisJson")
pub fn github_rate_limit_basis_json__js(
  js_arg_0 : FixedArray[String],
  js_arg_1 : FixedArray[String],
) -> String {
  let js_boundary_export_result = github_rate_limit_basis_json(
    Array::from_fixed_array(js_arg_0),
    Array::from_fixed_array(js_arg_1),
  )
  js_boundary_export_result
}

///|
#export_name("githubCommentOutcomeJson")
pub fn github_comment_outcome_json__js(
  js_arg_0 : Int32,
  js_arg_1 : FixedArray[String],
  js_arg_2 : FixedArray[String],
  js_arg_3 : Bytes,
  js_arg_4 : Int32,
  js_arg_5 : Int32,
  js_arg_6 : Int32,
  js_arg_7 : String,
  js_arg_8 : Bool,
) -> String {
  let js_boundary_export_result = github_comment_outcome_json(
    js_arg_0,
    Array::from_fixed_array(js_arg_1),
    Array::from_fixed_array(js_arg_2),
    js_arg_3,
    js_arg_4,
    js_arg_5,
    js_arg_6,
    js_arg_7,
    js_arg_8,
  )
  js_boundary_export_result
}
