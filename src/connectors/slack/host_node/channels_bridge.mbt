///|
#export_name("slackProjectConversationPage")
pub fn slack_project_conversation_page(
  resource : String,
  body : Bytes,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_rows : Int32,
  max_cursor_bytes : Int32,
  max_value_nodes : Int32,
  max_value_text_bytes : Int32,
) -> Result[
  @catalog.SlackChannelListPage,
  (String, @catalog.SlackChannelListIssue),
] {
  let limits : @catalog.SlackChannelListLimits = {
    max_bytes,
    max_nodes,
    max_depth,
    max_rows,
    max_cursor_bytes,
    max_value_nodes,
    max_value_text_bytes,
  }
  let page = match resource {
    "channels" => @catalog.project_slack_channel_list(body, limits)
    "conversations" => @catalog.project_slack_conversation_list(body, limits)
    "messages" => @catalog.project_slack_history_conversation_list(body, limits)
    _ => Err(InvalidSelection("resource"))
  }
  page.map_err(slack_channel_page_failure)
}

///|
#export_name("slackChannelListRowsWire")
pub fn slack_channel_list_rows_wire(
  page : @catalog.SlackChannelListPage,
  names : FixedArray[String],
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, @catalog.SlackChannelListIssue] {
  @catalog.slack_channel_list_rows_wire_view(
    page,
    names[:],
    max_bytes,
    max_nodes,
    max_depth,
  )
}

///|
#export_name("slackChannelListColumnNames")
pub fn slack_channel_list_column_names() -> FixedArray[String] {
  FixedArray::from_array(@catalog.slack_channel_list_column_names())
}

///|
#export_name("slackChannelListSchemaWire")
pub fn slack_channel_list_schema_wire(
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, @catalog.SlackChannelListIssue] {
  @catalog.slack_channel_list_schema_wire(max_bytes, max_nodes, max_depth)
}

///|
#export_name("slackChannelListRelationFactsWire")
pub fn slack_channel_list_relation_facts_wire() -> String {
  @catalog.slack_channel_list_facts_wire()
}

///|
#export_name("slackConversationListRowsWire")
pub fn slack_conversation_list_rows_wire(
  page : @catalog.SlackChannelListPage,
  names : FixedArray[String],
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, @catalog.SlackChannelListIssue] {
  @catalog.slack_conversation_list_rows_wire_view(
    page,
    names[:],
    max_bytes,
    max_nodes,
    max_depth,
  )
}

///|
#export_name("slackConversationListColumnNames")
pub fn slack_conversation_list_column_names() -> FixedArray[String] {
  FixedArray::from_array(@catalog.slack_conversation_list_column_names())
}

///|
#export_name("slackConversationListSchemaWire")
pub fn slack_conversation_list_schema_wire(
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, @catalog.SlackChannelListIssue] {
  @catalog.slack_conversation_list_schema_wire(max_bytes, max_nodes, max_depth)
}
