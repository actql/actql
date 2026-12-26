///|
pub const CREDENTIAL_MAX_REQUEST_BYTES : Int32 = 1048576

///|
pub const CREDENTIAL_MAX_REQUEST_HEADER_COUNT : Int32 = 16

///|
pub const CREDENTIAL_MAX_HEADER_VALUE_BYTES : Int32 = 1024

///|
pub const CREDENTIAL_MAX_RESPONSE_HEADERS_BYTES : Int32 = 8192

///|
pub(all) enum RequestHeaderIssue {
  InvalidRequestHeaders
  ReservedRequestHeader
}

///|
pub fn RequestHeaderIssue::code(self : Self) -> String {
  match self {
    InvalidRequestHeaders => "InvalidHttpRequestHeaders"
    ReservedRequestHeader => "ReservedHttpRequestHeader"
  }
}

///|
pub(all) enum CredentialHttpAdmissionIssue {
  UnsupportedOperation
  InvalidOperation
  RequestHeaders(RequestHeaderIssue)
  ResponseHeaderNames
}

///|
pub fn CredentialHttpAdmissionIssue::code(self : Self) -> String {
  match self {
    UnsupportedOperation => "UnsupportedRemoteCredentialOperation"
    InvalidOperation => "InvalidRemoteCredentialOperation"
    RequestHeaders(issue) => issue.code()
    ResponseHeaderNames => "InvalidHttpResponseHeaderNames"
  }
}

///|
pub fn credential_http_header_counts(
  request_count : Int32,
  response_count : Int32,
) -> Result[Unit, CredentialHttpAdmissionIssue] {
  if request_count < 0 || request_count > CREDENTIAL_MAX_REQUEST_HEADER_COUNT {
    Err(RequestHeaders(InvalidRequestHeaders))
  } else if response_count < 0 || response_count > 16 {
    Err(ResponseHeaderNames)
  } else {
    Ok(())
  }
}

///|
struct CredentialRequestTarget {
  text : String
}

///|
pub fn CredentialRequestTarget::text(self : CredentialRequestTarget) -> String {
  self.text
}

///|
/// The signed Local GET scope contains only the original path. Keep encoded
/// delimiters in it and retain the full origin-form target for the request.
pub fn CredentialRequestTarget::path(self : CredentialRequestTarget) -> String {
  self.text.split("?").next().unwrap().to_owned()
}

///|
pub(all) enum CredentialReadRoute {
  ExactPath
  ChildPath
  ExactOrChildPath
}

///|
pub(all) struct CredentialReadTarget {
  route : CredentialReadRoute
  target : CredentialRequestTarget
}

///|
pub fn CredentialReadTarget::matches_path(
  self : Self,
  installed : String,
) -> Bool {
  let request = self.target.text()
  // Publication and Effect revalidation can register a complete request.
  // Only that verbatim target is authorized, including the encoded query.
  if installed.contains("?") {
    return self.route is ExactPath && request == installed
  }
  let exact = request == installed || request.has_prefix(installed + "?")
  match self.route {
    ExactPath => exact
    ExactOrChildPath if exact => true
    ChildPath | ExactOrChildPath => {
      let prefix = if installed.has_suffix("/") {
        installed
      } else {
        installed + "/"
      }
      let path = self.target.path()
      guard path.has_prefix(prefix) else { return false }
      let segment = path.unsafe_substring(
        start=prefix.length(),
        end=path.length(),
      )
      let dots = segment.to_lower().replace_all(old="%2e", new=".")
      !segment.is_empty() &&
      !segment.contains("/") &&
      dots != "." &&
      dots != ".."
    }
  }
}

///|
pub fn credential_read_routes_overlap(
  first : CredentialReadRoute,
  first_path : CredentialRequestTarget,
  second : CredentialReadRoute,
  second_path : CredentialRequestTarget,
) -> Bool {
  let first_exact = first is (ExactPath | ExactOrChildPath)
  let second_exact = second is (ExactPath | ExactOrChildPath)
  let first_children = first is (ChildPath | ExactOrChildPath)
  let second_children = second is (ChildPath | ExactOrChildPath)
  let same = first_path.text() == second_path.text()
  (first_exact && second_exact && same) ||
  (
    first_children &&
    second_children &&
    (
      same ||
      first_path.text() == second_path.text() + "/" ||
      first_path.text() + "/" == second_path.text()
    )
  ) ||
  (
    first_children &&
    second_exact &&
    CredentialReadTarget::{ route: ChildPath, target: second_path, }.matches_path(
      first_path.text(),
    )
  ) ||
  (
    first_exact &&
    second_children &&
    CredentialReadTarget::{ route: ChildPath, target: first_path, }.matches_path(
      second_path.text(),
    )
  )
}

///|
pub fn credential_request_target(target : String) -> CredentialRequestTarget? {
  if valid_credential_request_target(target) {
    Some({ text: target, })
  } else {
    None
  }
}

///|
/// Encode the declared query in order, admitting its exact origin-form bytes.
pub fn credential_query_target(
  path : String,
  query : ArrayView[(String, String)],
  max_bytes : Int32,
) -> CredentialRequestTarget? {
  guard credential_request_target(path) is Some(target) &&
    path.length() <= max_bytes else {
    return None
  }
  if query.is_empty() {
    return Some(target)
  }
  guard !path.contains("?") else { return None }
  let out = StringBuilder()
  out.write_string(path)
  let mut remaining = Int32::min(max_bytes, credential_request_target_max_bytes) -
    path.length()
  for index, (key, value) in query {
    guard !key.is_empty() &&
      remaining > 2 &&
      encode_async_query_component(key, remaining - 2) is Some(name) &&
      encode_async_query_component(value, remaining - 2 - name.length())
      is Some(value) else {
      return None
    }
    out.write_char(if index == 0 { '?' } else { '&' })
    out.write_string(name)
    out.write_char('=')
    out.write_string(value)
    remaining -= 2 + name.length() + value.length()
  }
  credential_request_target(out.to_string())
}

///|
let credential_request_target_max_bytes : Int32 = 2048

///|
/// Check the exact origin-form target, including an optional encoded query.
/// The accepted alphabet is ASCII, so the string length is its wire length.
fn valid_credential_request_target(target : String) -> Bool {
  if target.length() > credential_request_target_max_bytes ||
    !target.has_prefix("/") ||
    target.has_prefix("//") {
    return false
  }
  let mut remaining_hex = 0
  for character in target {
    if remaining_hex > 0 {
      if !((character >= '0' && character <= '9') ||
        (character >= 'a' && character <= 'f') ||
        (character >= 'A' && character <= 'F')) {
        return false
      }
      remaining_hex -= 1
    } else if character < '!' ||
      character > '~' ||
      character == '#' ||
      character == '\\' {
      return false
    } else if character == '%' {
      remaining_hex = 2
    }
  }
  remaining_hex == 0
}

///|
/// Check the physical bytes after the Host has acquired its request body.
pub fn valid_credential_request_bytes(
  verb : Method,
  bytes : Int32,
  limit : Int32,
) -> Bool {
  let allows_body = match verb {
    Get | Delete => false
    Post | Patch | Put => true
  }
  bytes >= 0 &&
  bytes <= limit &&
  limit <= CREDENTIAL_MAX_REQUEST_BYTES &&
  (allows_body || bytes == 0)
}

///|
pub fn credential_method(http_method : String) -> Method? {
  match http_method {
    "GET" => Some(Get)
    "POST" => Some(Post)
    "PUT" => Some(Put)
    "PATCH" => Some(Patch)
    "DELETE" => Some(Delete)
    _ => None
  }
}

///|
pub fn credential_request_body_shape(
  verb : Method,
  present : Bool,
  require_body~ : Bool = false,
) -> Bool {
  match verb {
    Get | Delete => !present
    Put => present
    Post | Patch => present || !require_body
  }
}

///|
fn credential_has_required_body(
  verb : Method,
  present : Bool,
  bytes : Double,
) -> Bool {
  credential_request_body_shape(verb, present, require_body=true) &&
  (if present { bytes > 0.0 } else { bytes == 0.0 })
}

///|
fn whole_request_extent(value : Double) -> Bool {
  value >= 0.0 && value <= 9007199254740991.0 && value == value.floor()
}

///|
/// Admit the exact request supplied to the credential owner before claim or
/// secret resolution. Both hosts measure physical bytes before invoking it.
/// Acquire the headers after admitting the body extent so the JS host can
/// snapshot bounded binary input before it reads any caller-owned header.
pub fn client_credential_http_admission(
  http_method : String,
  target : String,
  body_present : Bool,
  body_bytes : Double,
  request_limit : Double,
  binary_body : (Double, String)?,
  acquire_headers : () -> (Array[(String, String)], Array[String]),
) -> Result[CredentialRequestTarget, CredentialHttpAdmissionIssue] {
  guard credential_method(http_method) is Some(verb) else {
    return Err(UnsupportedOperation)
  }
  guard whole_request_extent(body_bytes) &&
    whole_request_extent(request_limit) &&
    body_bytes <= request_limit &&
    body_bytes <= CREDENTIAL_MAX_REQUEST_BYTES.to_double() &&
    credential_has_required_body(verb, body_present, body_bytes) else {
    return Err(InvalidOperation)
  }
  if binary_body is Some((limit, media)) {
    guard whole_request_extent(limit) &&
      limit <= request_limit &&
      body_bytes <= limit &&
      valid_request_header_value(media) else {
      return Err(InvalidOperation)
    }
  }
  let (request_headers, response_names) = acquire_headers()
  match admit_credential_request_headers(request_headers) {
    Err(issue) => return Err(RequestHeaders(issue))
    Ok(_) => ()
  }
  guard valid_credential_response_header_names(response_names) else {
    return Err(ResponseHeaderNames)
  }
  match credential_request_target(target) {
    Some(target) => Ok(target)
    None => Err(InvalidOperation)
  }
}

///|
pub fn reserved_credential_header(name : String) -> Bool {
  match name {
    "authorization"
    | "proxy-authorization"
    | "cookie"
    | "set-cookie"
    | "host"
    | "x-cybozu-api-token"
    | "x-cybozu-authorization"
    | "content-length"
    | "content-type"
    | "transfer-encoding"
    | "connection"
    | "upgrade"
    | "keep-alive"
    | "te"
    | "trailer"
    | "expect"
    | "proxy-connection"
    | "forwarded"
    | "x-forwarded-for"
    | "x-forwarded-host"
    | "x-forwarded-proto" => true
    _ => false
  }
}

///|
fn alphanumeric_header_character(character : Char) -> Bool {
  (character >= 'a' && character <= 'z') ||
  (character >= '0' && character <= '9')
}

///|
fn valid_header_name(name : String) -> Bool {
  if name.is_empty() || name.length() > 64 {
    return false
  }
  for index, character in name {
    if !alphanumeric_header_character(character) &&
      (index == 0 || character != '-') {
      return false
    }
  }
  true
}

///|
pub fn valid_request_header_value(value : String) -> Bool {
  if value.is_empty() ||
    value.length() > CREDENTIAL_MAX_HEADER_VALUE_BYTES ||
    value.has_prefix(" ") ||
    value.has_suffix(" ") {
    return false
  }
  for character in value {
    if character < ' ' || character > '~' {
      return false
    }
  }
  true
}

///|
pub fn admit_credential_request_headers(
  headers : Array[(String, String)],
) -> Result[Unit, RequestHeaderIssue] {
  admit_credential_request_header_fields(
    headers.length(),
    index => headers[index].0,
    index => headers[index].1,
  )
}

///|
/// Borrow each name first so a refused name does not acquire its value.
pub fn admit_credential_request_header_fields(
  count : Int32,
  name_at : (Int32) -> String,
  value_at : (Int32) -> String,
) -> Result[Unit, RequestHeaderIssue] {
  if credential_http_header_counts(count, 0) is Err(_) {
    return Err(InvalidRequestHeaders)
  }
  let seen : Array[String] = []
  for index in 0..<count {
    let name = name_at(index)
    if !valid_header_name(name) {
      return Err(InvalidRequestHeaders)
    }
    if reserved_credential_header(name) {
      return Err(ReservedRequestHeader)
    }
    if seen.contains(name) || !valid_request_header_value(value_at(index)) {
      return Err(InvalidRequestHeaders)
    }
    seen.push(name)
  }
  Ok(())
}

///|
struct CredentialRequestHeaders {
  entries : Array[(String, String)]
}

///|
pub fn credential_request_headers(
  entries : Array[(String, String)],
) -> Result[CredentialRequestHeaders, RequestHeaderIssue] {
  match admit_credential_request_headers(entries) {
    Ok(_) => Ok({ entries: entries.copy(), })
    Err(issue) => Err(issue)
  }
}

///|
pub fn CredentialRequestHeaders::entries(
  self : CredentialRequestHeaders,
) -> Array[(String, String)] {
  self.entries.copy()
}

///|
pub fn valid_credential_response_header_names(names : Array[String]) -> Bool {
  if credential_http_header_counts(0, names.length()) is Err(_) {
    return false
  }
  let seen : Array[String] = []
  for name in names {
    if !valid_header_name(name) ||
      reserved_credential_header(name) ||
      seen.contains(name) {
      return false
    }
    seen.push(name)
  }
  true
}
