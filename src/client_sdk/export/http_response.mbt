///|
#export_name("hostOperationIsSubmission")
pub fn host_operation_is_submission(operation : String) -> Bool {
  @client.host_operation_is_submission(operation)
}

///|
#export_name("hostHttpResponseSucceeded")
pub fn host_http_response_succeeded(status : Int32) -> Bool {
  @client.host_http_response_succeeded(status)
}

///|
#external
pub type HostHttpFailureReply

///|
extern "js" fn host_http_failure_reply(
  kind : String,
  code : String,
) -> HostHttpFailureReply = "(kind, code) => ({kind, code})"

///|
#export_name("classifyHostHttpFailure")
pub fn classify_host_http_failure(
  operation : String,
  status : Int32,
  candidate : JsonData,
) -> HostHttpFailureReply {
  let code = if candidate.is_string() {
    Some(candidate.as_text())
  } else {
    None
  }
  match @client.classify_host_http_failure(operation, status, code) {
    SubmissionUnknown(code) =>
      host_http_failure_reply("submissionUnknown", code)
    OwnedReadRefusal(code) => host_http_failure_reply("ownedReadRefusal", code)
    // An attempt refusal does not expand the SDK's DSN-safe error set.
    ReadAttemptRefusal(code) | Refused(code) =>
      host_http_failure_reply("refused", code)
  }
}
