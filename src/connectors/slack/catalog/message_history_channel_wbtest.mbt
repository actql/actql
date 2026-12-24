///|
fn history_channel_page(raw : String) -> SlackListPage {
  project_slack_list(slack_channels, @utf8.encode(raw), {
    max_bytes: 8192,
    max_nodes: 512,
    max_depth: 16,
    max_rows: 10,
    max_cursor_bytes: 64,
    max_value_nodes: 100,
    max_value_text_bytes: 4096,
  }).unwrap()
}

///|
fn history_channel_limits() -> @list.DecodeLimits {
  {
    max_bytes: 8192,
    max_nodes: 512,
    max_depth: 16,
    max_rows: 10,
    max_cursor_bytes: 64,
    max_value_nodes: 100,
    max_value_text_bytes: 4096,
  }
}

///|
test "Slack history uses the selected admitted channel key" {
  let raw = "{\"ok\":true,\"channels\":[{\"id\":\"C1\"},{\"id\":\"C2\"}]}"
  let page = history_channel_page(raw)
  let channel = @list.page_keys(page.data)[1]
  let history = prepare_slack_message_history(
    channel,
    history_channel_limits(),
    field_contract=_ => None,
  ).unwrap()
  let request = begin_slack_message_history(history)
  assert_eq(slack_message_history_request_channel(request), "C2")
  assert_eq(slack_message_history_request_latest(request), None)
}

///|
test "Slack history rejects a channel outside its decode text bound" {
  assert_true(
    prepare_slack_message_history(
      "C1",
      { ..history_channel_limits(), max_value_text_bytes: 1, },
      field_contract=_ => None,
    )
    is Err(InvalidCell("channel")),
  )
}
