///|
#export_name("slackPrepareMessageHistory")
pub fn slack_prepare_message_history(
  channel : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_rows : Int32,
  max_cursor_bytes : Int32,
  max_value_nodes : Int32,
  max_value_text_bytes : Int32,
  max_pages : Int32,
) -> Result[@catalog.SlackMessageHistory, @catalog.SlackMessagePageIssue] {
  @catalog.prepare_slack_message_history(
    channel,
    {
      max_bytes,
      max_nodes,
      max_depth,
      max_rows,
      max_cursor_bytes,
      max_value_nodes,
      max_value_text_bytes,
    },
    max_pages,
  )
}

///|
#export_name("slackPrepareMessageHistoryWindow")
pub fn slack_prepare_message_history_window(
  channel : String,
  oldest : String?,
  latest : String?,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_rows : Int32,
  max_cursor_bytes : Int32,
  max_value_nodes : Int32,
  max_value_text_bytes : Int32,
  max_pages : Int32,
) -> Result[@catalog.SlackMessageHistory, @catalog.SlackMessagePageIssue] {
  @catalog.prepare_slack_message_history_window(
    channel,
    oldest,
    latest,
    {
      max_bytes,
      max_nodes,
      max_depth,
      max_rows,
      max_cursor_bytes,
      max_value_nodes,
      max_value_text_bytes,
    },
    max_pages,
  )
}

///|
#export_name("slackBeginMessageHistory")
pub fn slack_begin_message_history(
  history : @catalog.SlackMessageHistory,
) -> Result[@catalog.SlackMessageHistoryRequest, @catalog.SlackMessagePageIssue] {
  @catalog.begin_slack_message_history(history)
}

///|
#export_name("slackMessageHistoryRequestJson")
pub fn slack_message_history_request_json(
  request : @catalog.SlackMessageHistoryRequest,
) -> String {
  let cursor : Json = match
    @catalog.slack_message_history_request_cursor(request) {
    Some(value) => Json(value)
    None => Json::null()
  }
  let latest : Json = match
    @catalog.slack_message_history_request_latest(request) {
    Some(value) => Json(value)
    None => Json::null()
  }
  let value : Json = {
    "channel": Json(@catalog.slack_message_history_request_channel(request)),
    "ordinal": Json(@catalog.slack_message_history_request_ordinal(request)),
    "cursor": cursor,
    "latest": latest,
  }
  // An absent lower bound keeps the legacy private request bytes unchanged.
  if @catalog.slack_message_history_request_oldest(request) is Some(oldest) &&
    value is Object(fields) {
    fields["oldest"] = Json(oldest)
  }
  value.stringify()
}

///|
#export_name("slackMessageHistoryRequestMatches")
pub fn slack_message_history_request_matches(
  history : @catalog.SlackMessageHistory,
  request : @catalog.SlackMessageHistoryRequest,
) -> Bool {
  @catalog.slack_message_history_request_matches(history, request)
}

///|
#export_name("slackAdmitMessageHistoryPage")
pub fn slack_admit_message_history_page(
  history : @catalog.SlackMessageHistory,
  request : @catalog.SlackMessageHistoryRequest,
  bytes : Bytes,
) -> Result[@catalog.SlackMessagePage, @catalog.SlackMessagePageIssue] {
  @catalog.admit_slack_message_history_page(history, request, bytes)
}

///|
#export_name("slackMessageHistoryPageHasNext")
pub fn slack_message_history_page_has_next(
  page : @catalog.SlackMessagePage,
) -> Bool {
  page.next_cursor is Some(_) || page.has_more
}

///|
#export_name("slackNextMessageHistoryRequest")
pub fn slack_next_message_history_request(
  history : @catalog.SlackMessageHistory,
  page : @catalog.SlackMessagePage,
) -> Result[@catalog.SlackMessageHistoryRequest, @catalog.SlackMessagePageIssue] {
  match @catalog.next_slack_message_history_request(history, page) {
    Ok(Some(request)) => Ok(request)
    Ok(None) => Err(@catalog.InvalidPagination)
    Err(issue) => Err(issue)
  }
}

///|
#export_name("slackFinishMessageHistory")
pub fn slack_finish_message_history(
  history : @catalog.SlackMessageHistory,
  page : @catalog.SlackMessagePage,
) -> Result[Unit, @catalog.SlackMessagePageIssue] {
  match @catalog.next_slack_message_history_request(history, page) {
    Ok(None) => Ok(())
    Ok(Some(_)) => Err(@catalog.InvalidPagination)
    Err(issue) => Err(issue)
  }
}

///|
#export_name("slackCloseMessageHistory")
pub fn slack_close_message_history(
  history : @catalog.SlackMessageHistory,
) -> Unit {
  @catalog.close_slack_message_history(history)
}

///|
#export_name("slackMessagePageRowCount")
pub fn slack_message_page_row_count(page : @catalog.SlackMessagePage) -> Int32 {
  @catalog.slack_message_page_row_count(page)
}

///|
#export_name("slackMessagePageRowsWire")
pub fn slack_message_page_rows_wire(
  page : @catalog.SlackMessagePage,
  names : FixedArray[String],
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, @catalog.SlackMessagePageIssue] {
  @catalog.slack_message_page_rows_wire_view(
    page,
    names[:],
    max_bytes,
    max_nodes,
    max_depth,
  )
}

///|
#export_name("slackMessageColumnNames")
pub fn slack_message_column_names() -> FixedArray[String] {
  FixedArray::from_array(@catalog.slack_message_column_names())
}

///|
#export_name("slackMessageRelationFactsWire")
pub fn slack_message_relation_facts_wire() -> String {
  @catalog.slack_message_facts_wire()
}

///|
#export_name("slackMessageSchemaWire")
pub fn slack_message_schema_wire(
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, @catalog.SlackMessagePageIssue] {
  @catalog.slack_message_schema_wire(max_bytes, max_nodes, max_depth)
}

///|
#export_name("slackPrepareMessageHistoryFromChannel")
pub fn slack_prepare_message_history_from_channel(
  page : @catalog.SlackChannelListPage,
  index : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_rows : Int32,
  max_cursor_bytes : Int32,
  max_value_nodes : Int32,
  max_value_text_bytes : Int32,
  max_pages : Int32,
) -> Result[@catalog.SlackMessageHistory, @catalog.SlackMessagePageIssue] {
  @catalog.prepare_slack_message_history_from_channel(
    page,
    index,
    {
      max_bytes,
      max_nodes,
      max_depth,
      max_rows,
      max_cursor_bytes,
      max_value_nodes,
      max_value_text_bytes,
    },
    max_pages,
  )
}

///|
#export_name("slackMessageHistoryMatchesChannel")
pub fn slack_message_history_matches_channel(
  history : @catalog.SlackMessageHistory,
  page : @catalog.SlackChannelListPage,
  index : Int32,
) -> Bool {
  @catalog.slack_message_history_matches_channel(history, page, index)
}
