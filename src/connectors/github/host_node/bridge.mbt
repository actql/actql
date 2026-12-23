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
