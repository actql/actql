///|
#export_name("slackCoalesceMessageOriginals")
pub fn slack_coalesce_message_originals(
  history : @catalog.SlackMessageHistory,
  replies : FixedArray[@catalog.SlackMessageReplies],
  max_rows : Int32,
  max_occurrences : Int32,
  max_work : Int32,
  max_comparison_nodes : Int32,
  max_comparison_depth : Int32,
  max_comparison_text_bytes : Int32,
) -> Result[@catalog.SlackMessageProjection, @catalog.SlackMessagePageIssue] {
  @catalog.coalesce_slack_message_originals_view(history, replies[:], {
    max_rows,
    max_occurrences,
    max_work,
    comparison: {
      max_nodes: max_comparison_nodes,
      max_depth: max_comparison_depth,
      max_text_bytes: max_comparison_text_bytes,
    },
  })
}

///|
#export_name("slackMessageProjectionRowCount")
pub fn slack_message_projection_row_count(
  original : @catalog.SlackMessageProjection,
) -> Int32 {
  @catalog.slack_message_projection_row_count(original)
}

///|
#export_name("slackMessageProjectionRowsWire")
pub fn slack_message_projection_rows_wire(
  original : @catalog.SlackMessageProjection,
  names : FixedArray[String],
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, @catalog.SlackMessagePageIssue] {
  @catalog.slack_message_projection_rows_wire_view(
    original,
    names[:],
    max_bytes,
    max_nodes,
    max_depth,
  )
}
