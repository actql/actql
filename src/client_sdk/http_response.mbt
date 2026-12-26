///|
pub(all) enum HostHttpFailure {
  SubmissionUnknown(String)
  OwnedReadRefusal(String)
  Refused(String)
}

///|
pub fn host_operation_is_submission(operation : String) -> Bool {
  match operation {
    "submit-intent" | "submit-named-intent" | "restart-intent" => true
    _ => false
  }
}

///|
pub fn host_http_response_succeeded(status : Int32) -> Bool {
  @http.http_status_succeeded(status)
}

///|
fn valid_host_http_error_code(code : String) -> Bool {
  if code.is_empty() || code.length() > 80 {
    return false
  }
  for index, character in code {
    let letter = (character >= 'A' && character <= 'Z') ||
      (character >= 'a' && character <= 'z')
    let digit = character >= '0' && character <= '9'
    if !letter && (index == 0 || (!digit && character != '_')) {
      return false
    }
  }
  true
}

///|
/// A failed transport reply cannot establish the outcome of an original
/// submission. Only the two established read refusals are owned SDK failures.
pub fn classify_host_http_failure(
  operation : String,
  status : Int32,
  candidate : String?,
) -> HostHttpFailure {
  let code = match candidate {
    Some(code) if valid_host_http_error_code(code) => code
    _ => "HostHTTP\{status}"
  }
  // This refusal belongs only to the attempted call. It supplies no
  // durable outcome and cannot authorize a restart.
  if operation is ("submit-intent" | "submit-named-intent") &&
    status == 403 &&
    code == "ClientRunStartDenied" {
    return Refused(code)
  }
  if host_operation_is_submission(operation) {
    return SubmissionUnknown(code)
  }
  match (operation, code) {
    ("read", "ResultAccessDenied" | "ClientAuthenticationDenied") =>
      OwnedReadRefusal(code)
    _ => Refused(code)
  }
}
