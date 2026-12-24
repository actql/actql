///|
fn followup_message_limits() -> @catalog.SlackMessagePageLimits {
  {
    max_bytes: 16384,
    max_nodes: 512,
    max_depth: 16,
    max_rows: 16,
    max_cursor_bytes: 128,
    max_value_nodes: 1024,
    max_value_text_bytes: 16384,
  }
}

///|
test "Slack history lends the accepted page's opaque cursor then its exclusive timestamp" {
  let history = @catalog.prepare_slack_message_history(
    "C1",
    followup_message_limits(),
    4,
  ).unwrap()
  let first = @catalog.begin_slack_message_history(history).unwrap()
  let initial = slack_history_followup_request(history, first, 1000, 2048).unwrap()
  assert_eq(initial.path, "/api/conversations.history?channel=C1&limit=999")
  assert_true(
    slack_history_followup_request(history, first, 1000, 1)
    is Err(BudgetExceeded),
  )
  let (_, continuation) = slack_accept_history_followup(
    history, first, b"{\"ok\":true,\"messages\":[{\"type\":\"message\",\"ts\":\"10.000000001\",\"text\":\"first\"}],\"has_more\":true,\"response_metadata\":{\"next_cursor\":\"opaque+/=\"}}",
    1000, 2048,
  ).unwrap()
  guard continuation is Some((next, ContinueFollowup(Next(request)))) else {
    fail("expected the original cursor continuation")
  }
  assert_eq(request.operation, initial.operation)
  assert_eq(
    request.path,
    "/api/conversations.history?channel=C1&limit=999&cursor=opaque%2B%2F%3D",
  )
  assert_true(
    slack_history_followup_request(history, first, 1000, 2048)
    is Err(ForeignHistoryRequest),
  )
  let (_, continuation) = slack_accept_history_followup(
    history, next, b"{\"ok\":true,\"messages\":[{\"type\":\"message\",\"ts\":\"9.999999999\",\"text\":\"second\"}],\"has_more\":true}",
    1000, 2048,
  ).unwrap()
  guard continuation is Some((last, ContinueFollowup(Next(request)))) else {
    fail("expected the original history timestamp")
  }
  assert_eq(
    request.path,
    "/api/conversations.history?channel=C1&limit=999&latest=9.999999999&inclusive=false",
  )
  let (_, continuation) = slack_accept_history_followup(
    history, last, b"{\"ok\":true,\"messages\":[{\"type\":\"message\",\"ts\":\"9.000000001\",\"text\":\"last\"}],\"has_more\":false}",
    1000, 2048,
  ).unwrap()
  assert_true(continuation is None)
}

///|
test "Slack replies lend the original parent and an exclusive oldest timestamp" {
  let page_limits = followup_message_limits()
  let history = @catalog.prepare_slack_message_history("C1", page_limits, 4).unwrap()
  let original = @catalog.begin_slack_message_history(history).unwrap()
  let (page, done) = slack_accept_history_followup(
    history, original, b"{\"ok\":true,\"messages\":[{\"type\":\"message\",\"ts\":\"1.000001\",\"thread_ts\":\"1.000001\",\"text\":\"parent\",\"reply_count\":2}],\"has_more\":false}",
    4, 2048,
  ).unwrap()
  assert_true(done is None)
  let replies = @catalog.prepare_slack_message_replies(page, 0, {
    page: page_limits,
    comparison: { max_nodes: 2048, max_depth: 16, max_text_bytes: 32768, },
    max_pages: 4,
    max_total_rows: 16,
    max_total_bytes: 32768,
    max_work: 100000,
  }).unwrap()
  let original = @catalog.begin_slack_message_replies(replies).unwrap()
  let initial = slack_replies_followup_request(replies, original, 4, 2048).unwrap()
  assert_eq(
    initial.path,
    "/api/conversations.replies?channel=C1&ts=1.000001&limit=4",
  )
  let (_, continuation) = slack_accept_replies_followup(
    replies, original, b"{\"ok\":true,\"messages\":[{\"type\":\"message\",\"ts\":\"1.000001\",\"thread_ts\":\"1.000001\"},{\"type\":\"message\",\"ts\":\"1.000001001\",\"thread_ts\":\"1.000001\"}],\"has_more\":true}",
    4, 2048,
  ).unwrap()
  guard continuation is Some((next, ContinueFollowup(Next(request)))) else {
    fail("expected the original replies timestamp")
  }
  assert_eq(request.operation, initial.operation)
  assert_eq(
    request.path,
    "/api/conversations.replies?channel=C1&ts=1.000001&limit=4&oldest=1.000001001&inclusive=false",
  )
  let (_, done) = slack_accept_replies_followup(
    replies, next, b"{\"ok\":true,\"messages\":[{\"type\":\"message\",\"ts\":\"1.000001002\",\"thread_ts\":\"1.000001\"}],\"has_more\":false}",
    4, 2048,
  ).unwrap()
  assert_true(done is None)
}
