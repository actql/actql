///|
pub(all) enum HostHttpFailure {
  SubmissionUnknown(String)
  OwnedReadRefusal(String)
  ReadAttemptRefusal(String)
  Refused(String)
}

///|
// The private Python wire contract projects these same refusal rules.
let host_http_submission_refusals : FixedArray[(String, Int32, String)] = [
  ("submit-intent", 403, "ClientRunStartDenied"),
  ("submit-named-intent", 403, "ClientRunStartDenied"),
]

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
  for (route, refusal_status, refusal_code) in host_http_submission_refusals {
    if operation == route && status == refusal_status && code == refusal_code {
      return Refused(code)
    }
  }
  if host_operation_is_submission(operation) {
    return SubmissionUnknown(code)
  }
  if operation == "read" && status == 403 && code == "ClientConnectionDenied" {
    return ReadAttemptRefusal(code)
  }
  match (operation, code) {
    ("read", "ResultAccessDenied" | "ClientAuthenticationDenied") =>
      OwnedReadRefusal(code)
    _ => Refused(code)
  }
}
