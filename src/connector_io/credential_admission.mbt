///|
pub const CREDENTIAL_MAX_REQUEST_BYTES : Int32 = 1048576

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
struct CredentialRequestTarget {
  text : String
}

///|
pub fn CredentialRequestTarget::text(self : CredentialRequestTarget) -> String {
  self.text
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
/// Check the exact origin-form target, including an optional encoded query.
/// The accepted alphabet is ASCII, so the string length is its wire length.
fn valid_credential_request_target(target : String) -> Bool {
  if target.length() > 2048 ||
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
fn valid_request_header_value(value : String) -> Bool {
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
  if headers.length() > 16 {
    return Err(InvalidRequestHeaders)
  }
  let seen : Array[String] = []
  for entry in headers {
    let (name, value) = entry
    if !valid_header_name(name) {
      return Err(InvalidRequestHeaders)
    }
    if reserved_credential_header(name) {
      return Err(ReservedRequestHeader)
    }
    if seen.contains(name) || !valid_request_header_value(value) {
      return Err(InvalidRequestHeaders)
    }
    seen.push(name)
  }
  Ok(())
}

///|
pub fn valid_credential_response_header_names(names : Array[String]) -> Bool {
  if names.length() > 16 {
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
