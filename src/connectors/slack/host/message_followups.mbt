///|
let slack_history_operation = "slack:messages:history"

///|
let slack_history_path = "/api/conversations.history"

///|
let slack_replies_operation = "slack:messages:replies"

///|
let slack_replies_path = "/api/conversations.replies"

///|
fn slack_message_get(
  name : String,
  path : String,
) -> @local.InstalledHttpSourceOperation {
  {
    name,
    route: FixedPath(path, ExactPath),
    verb: Get,
    metadata: NoMetadataAuthorization,
    request_headers: [("accept", "application/json")],
    response_headers: [],
  }
}

///|
/// The existing workspace and conversation-list operations remain shared.
/// These two operations are selected under the same messages acquisition.
pub fn slack_message_followup_operations() -> FixedArray[
  @local.InstalledHttpSourceOperation,
] {
  [
    slack_message_get(slack_history_operation, slack_history_path),
    slack_message_get(slack_replies_operation, slack_replies_path),
  ]
}

///|
fn slack_message_followup_target(
  operation : String,
  path : String,
  query : Array[(String, String)],
  cursor : String?,
  exclusive : (String, String?),
  target_bytes : Int32,
) -> Result[@local.InstalledHttpSourceRequest, @catalog.SlackMessagePageIssue] {
  if cursor is Some(cursor) {
    query.push(("cursor", cursor))
  }
  if exclusive is (parameter, Some(timestamp)) {
    query.push((parameter, timestamp))
    query.push(("inclusive", "false"))
  }
  guard @http.credential_query_target(path, query[:], target_bytes)
    is Some(target) else {
    return Err(BudgetExceeded)
  }
  Ok({ operation, path: target.text(), body: b"", })
}

///|
pub fn slack_history_followup_request(
  history : @catalog.SlackMessageHistory,
  original : @catalog.SlackMessageHistoryRequest,
  page_size : Int32,
  target_bytes : Int32,
) -> Result[@local.InstalledHttpSourceRequest, @catalog.SlackMessagePageIssue] {
  guard @catalog.slack_message_history_request_matches(history, original) else {
    return Err(ForeignHistoryRequest)
  }
  let query = [
    ("channel", @catalog.slack_message_history_request_channel(original)),
    ("limit", Int32::min(page_size, 999).to_string()),
  ]
  slack_message_followup_target(
    slack_history_operation,
    slack_history_path,
    query,
    @catalog.slack_message_history_request_cursor(original),
    ("latest", @catalog.slack_message_history_request_latest(original)),
    target_bytes,
  )
}

///|
pub fn slack_replies_followup_request(
  replies : @catalog.SlackMessageReplies,
  original : @catalog.SlackMessageRepliesRequest,
  page_size : Int32,
  target_bytes : Int32,
) -> Result[@local.InstalledHttpSourceRequest, @catalog.SlackMessagePageIssue] {
  guard @catalog.slack_message_replies_request_matches(replies, original) else {
    return Err(ForeignRepliesRequest)
  }
  let query = [
    ("channel", @catalog.slack_message_replies_request_channel(original)),
    ("ts", @catalog.slack_message_replies_request_ts(original)),
    ("limit", page_size.to_string()),
  ]
  slack_message_followup_target(
    slack_replies_operation,
    slack_replies_path,
    query,
    @catalog.slack_message_replies_request_cursor(original),
    ("oldest", @catalog.slack_message_replies_request_oldest(original)),
    target_bytes,
  )
}

///|
/// Accept the original response once. The shared Reader sends the next
/// request and owns its accounting. Completion leaves the exact page for
/// selecting replies once this conversation's history is complete.
pub fn slack_accept_history_followup(
  history : @catalog.SlackMessageHistory,
  original : @catalog.SlackMessageHistoryRequest,
  body : Bytes,
  page_size : Int32,
  target_bytes : Int32,
) -> Result[
  (
    @catalog.SlackMessagePage,
    (@catalog.SlackMessageHistoryRequest, @local.InstalledHttpSourceProjection)?,
  ),
  @catalog.SlackMessagePageIssue,
] {
  @catalog.admit_slack_message_history_page(history, original, body).bind(page => {
    match @catalog.next_slack_message_history_request(history, page) {
      Ok(None) => Ok((page, None))
      Ok(Some(next)) =>
        slack_history_followup_request(history, next, page_size, target_bytes).map(request => {
            (page, Some((next, ContinueFollowup(Next(request)))))
          },
        )
      Err(issue) => Err(issue)
    }
  })
}

///|
pub fn slack_accept_replies_followup(
  replies : @catalog.SlackMessageReplies,
  original : @catalog.SlackMessageRepliesRequest,
  body : Bytes,
  page_size : Int32,
  target_bytes : Int32,
) -> Result[
  (
    @catalog.SlackMessageRepliesPage,
    (@catalog.SlackMessageRepliesRequest, @local.InstalledHttpSourceProjection)?,
  ),
  @catalog.SlackMessagePageIssue,
] {
  @catalog.admit_slack_message_replies_page(replies, original, body).bind(page => {
    match @catalog.next_slack_message_replies_request(replies, page) {
      Ok(None) => Ok((page, None))
      Ok(Some(next)) =>
        slack_replies_followup_request(replies, next, page_size, target_bytes).map(request => {
            (page, Some((next, ContinueFollowup(Next(request)))))
          },
        )
      Err(issue) => Err(issue)
    }
  })
}
