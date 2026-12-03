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
    InvalidLimits => { "issue": "InvalidLimits" }
    BudgetExceeded => { "issue": "BudgetExceeded" }
    InvalidResponse => { "issue": "InvalidResponse" }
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
/// Project one 200 listing page: `{"page": {...}}` or `{"refused": {...}}`.
#export_name("githubIssuePageJson")
pub fn github_issue_page_json(
  body : Bytes,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_rows : Int32,
) -> String {
  let json : Json = match
    @catalog.project_issue_page(body, {
      max_bytes,
      max_nodes,
      max_depth,
      max_rows,
    }) {
    Ok(page) => {
      let rows = page.rows.map(issue_row_json)
      {
        "page": {
          "rows": Json::array(rows),
          "excludedPullRequests": Json(page.excluded_pull_requests),
          "providerItems": Json(page.provider_items),
        },
      }
    }
    Err(issue) => { "refused": issue_text(issue) }
  }
  json.stringify()
}

///|
fn issue_list_locator_json(locator : @catalog.NextPage) -> Json {
  let query : Array[Json] = locator.query.map(pair => {
    [Json(pair.0), Json(pair.1)]
  })
  {
    "path": Json(locator.path),
    "query": Json::array(query),
    "page": Json(locator.page),
  }
}

///|
#export_name("githubIssueListStartJson")
pub fn github_issue_list_start_json(
  owner : String,
  repository : String,
  page_size : Int32,
) -> String {
  let value : Json = match
    @catalog.issue_list_start(owner, repository, page_size) {
    Ok(locator) => { "first": issue_list_locator_json(locator) }
    Err(InvalidRepository) => { "refused": Json("InvalidRepository") }
    Err(InvalidPageSize) => { "refused": Json("InvalidPageSize") }
  }
  value.stringify()
}

///|
#export_name("githubIssueListFilterAllowed")
pub fn github_issue_list_filter_allowed(name : String) -> Bool {
  @catalog.issue_list_filter_allowed(name)
}

///|
/// The next page from an observed `Link` value (`has_link` false when the
/// response carried none): `{"next": null}`, `{"next": {...}}` or
/// `{"refused": "..."}`.
#export_name("githubNextPageJson")
pub fn github_next_page_json(
  has_link : Bool,
  link : String,
  origin : String,
  path : String,
  page : Int32,
  max_locator_units : Int32,
) -> String {
  let observed = if has_link { Some(link) } else { None }
  let json : Json = match
    @catalog.next_page(observed, origin, path, page, max_locator_units) {
    Ok(None) => { "next": Json::null() }
    Ok(Some(next)) => { "next": issue_list_locator_json(next) }
    Err(issue) => {
      let name = match issue {
        MalformedLink => "MalformedLink"
        ForeignOrigin => "ForeignOrigin"
        ForeignResource => "ForeignResource"
        NonAdvancingPage => "NonAdvancingPage"
        LocatorTooLong => "LocatorTooLong"
      }
      { "refused": Json(name) }
    }
  }
  json.stringify()
}

///|
fn comment_request_json(
  request : Result[String, @catalog.CommentRequestIssue],
) -> String {
  let json : Json = match request {
    Ok(body) => { "body": Json(body) }
    Err(InvalidSubjectId) => { "refused": "InvalidSubjectId" }
    Err(InvalidBody) => { "refused": "InvalidBody" }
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
) -> String {
  guard headers_of(names, values) is Some(headers) else {
    return ({ "outcome": "Unknown" } : Json).stringify()
  }
  let json : Json = match
    @catalog.classify_comment_response(
      status,
      headers,
      body,
      { max_bytes, max_nodes, max_depth, max_rows: 1, },
      subject_id,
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
fn graphql_repository_json(repository : @catalog.GraphqlRepository) -> Json {
  {
    "node_id": Json(repository.node_id),
    "database_id": Json::number(repository.database_id.to_double()),
    "name_with_owner": Json(repository.name_with_owner),
  }
}

///|
/// Scalar validation over borrowed names, with no request or allocation.
#export_name("githubRepositoryAccessValid")
pub fn github_repository_access_valid(owner : String, name : String) -> Bool {
  @catalog.repository_access_valid(owner, name)
}

///|
/// The publication lookup body for `owner/name`: the fixed query only.
#export_name("githubRepositoryRequest")
pub fn github_repository_request(owner : String, name : String) -> String {
  @catalog.repository_request(owner, name)
}

///|
#export_name("githubGraphqlOuterCursorHistory")
pub fn github_graphql_outer_cursor_history() -> @catalog.GraphqlOuterCursorHistory {
  @catalog.prepare_graphql_outer_cursor_history()
}

///|
#export_name("githubRecordGraphqlOuterCursor")
pub fn github_record_graphql_outer_cursor(
  history : @catalog.GraphqlOuterCursorHistory,
  cursor : String,
) -> Bool {
  @catalog.record_graphql_outer_cursor(history, cursor)
}

///|
/// One Issue page request body for the published node ID, or a refusal:
/// `{"body": "..."}` or `{"refused": "..."}`. Callers supply variables only.
pub fn github_issues_request_json(
  node_id : String,
  first : Int32,
  has_after : Bool,
  after : String,
  state : String,
  labels : Array[String],
  has_since : Bool,
  since : String,
) -> String {
  let json : Json = match
    @catalog.issues_request(
      node_id,
      first,
      if has_after {
        Some(after)
      } else {
        None
      },
      { state, labels, since: if has_since { Some(since) } else { None }, },
    ) {
    Ok(body) => { "body": Json(body) }
    Err(issue) => {
      let name = match issue {
        InvalidNodeId => "InvalidNodeId"
        InvalidPageSize => "InvalidPageSize"
        InvalidCursor => "InvalidCursor"
        InvalidState => "InvalidState"
        InvalidLabel => "InvalidLabel"
        InvalidSince => "InvalidSince"
      }
      { "refused": Json(name) }
    }
  }
  json.stringify()
}

///|
/// Project one Issue page of the published repository:
/// `{"page": {...}}` or `{"refused": {"kind": ...}}`.
#export_name("githubIssuesPageJson")
pub fn github_issues_page_json(
  body : Bytes,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_rows : Int32,
  expected_node_id : String,
  expected_database_id : Double,
  expected_name_with_owner : String,
) -> String {
  let json : Json = match
    @catalog.project_issues_response(
      body,
      { max_bytes, max_nodes, max_depth, max_rows, },
      expected_node_id,
      expected_database_id.to_int64(),
      expected_name_with_owner,
    ) {
    Ok(page) =>
      if page.pending_fields.is_empty() {
        { "page": graphql_page_json(page) }
      } else {
        { "refused": { "kind": "IncompleteIssueFields" } }
      }
    Err(issue) => { "refused": graphql_issue_name(issue) }
  }
  json.stringify()
}

///|
/// Project a publication lookup: `{"repository": {...}}` or `{"refused": ...}`.
#export_name("githubRepositoryResponseJson")
pub fn github_repository_response_json(
  body : Bytes,
  max_bytes : Int32,
) -> String {
  let json : Json = match
    @catalog.project_repository_response(body, {
      max_bytes,
      max_nodes: 20000,
      max_depth: 32,
      max_rows: 1,
    }) {
    Ok(repository) => { "repository": graphql_repository_json(repository) }
    Err(issue) => { "refused": graphql_issue_name(issue) }
  }
  json.stringify()
}

///|
// Signed64 values cross the canonical Relation boundary as exact decimal
// strings under their int64 Contracts, never as binary64 JSON placeholders.
fn issue_row_json(row : @catalog.IssueRow) -> Json {
  {
    "number": Json(row.number.to_string()),
    "node_id": Json(row.node_id),
    "title": Json(row.title),
    "state": Json(row.state),
    "state_reason": optional_text(row.state_reason),
    "body": optional_text(row.body),
    "author": optional_text(row.author),
    "assignees": Json(row.assignees),
    "labels": Json(row.labels),
    "url": Json(row.url),
    "comments": Json(row.comments.to_string()),
    "milestone": optional_text(row.milestone),
    "created_at": Json(row.created_at),
    "updated_at": Json(row.updated_at),
    "closed_at": optional_text(row.closed_at),
  }
}

///|
fn graphql_page_json(page : @catalog.GraphqlIssuePage) -> Json {
  {
    "rows": Json(page.rows.map(issue_row_json)),
    "hasNextPage": Json(page.has_next_page),
    "endCursor": optional_text(page.end_cursor),
    "repository": graphql_repository_json(page.repository),
  }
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
  )
  js_boundary_export_result
}

///|
#export_name("githubIssuesRequestJson")
pub fn github_issues_request_json__js(
  js_arg_0 : String,
  js_arg_1 : Int32,
  js_arg_2 : Bool,
  js_arg_3 : String,
  js_arg_4 : String,
  js_arg_5 : FixedArray[String],
  js_arg_6 : Bool,
  js_arg_7 : String,
) -> String {
  let js_boundary_export_result = github_issues_request_json(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    Array::from_fixed_array(js_arg_5),
    js_arg_6,
    js_arg_7,
  )
  js_boundary_export_result
}
