///|
#export_name("calendarProjectCalendarList")
pub fn calendar_project_calendar_list(
  bytes : Bytes,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_rows : Int32,
  max_cursor_units : Int32,
  max_value_nodes : Int32,
  max_value_text_bytes : Int32,
) -> Result[@catalog.CalendarListPage, @catalog.CalendarListIssue] {
  @catalog.project_calendar_list(bytes, {
    max_bytes,
    max_nodes,
    max_depth,
    max_rows,
    max_cursor_units,
    max_value_nodes,
    max_value_text_bytes,
  })
}

///|
#export_name("calendarListRowsWire")
pub fn calendar_list_rows_wire(
  page : @catalog.CalendarListPage,
  names : Array[String],
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, @catalog.CalendarListIssue] {
  @catalog.calendar_list_rows_wire(page, names, max_bytes, max_nodes, max_depth)
}

///|
#export_name("calendarListMetadataJson")
pub fn calendar_list_metadata_json(page : @catalog.CalendarListPage) -> String {
  (
    {
      "responseSha256": Json(page.response_sha256),
      "rowCount": Json(@catalog.calendar_list_row_count(page)),
      "ids": Json(@catalog.calendar_list_ids(page)),
      "nextPageToken": match page.next_page_token {
        Some(value) => Json(value)
        None => Json::null()
      },
    } : Json).stringify()
}

///|
#export_name("calendarListSchemaWire")
pub fn calendar_list_schema_wire(
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, @catalog.CalendarListIssue] {
  @catalog.calendar_list_schema_wire(max_bytes, max_nodes, max_depth)
}

///|
#export_name("calendarListRelationFactsWire")
pub fn calendar_list_relation_facts_wire() -> String {
  @catalog.calendar_list_facts_wire()
}

///|
#export_name("calendarListColumnNames")
pub fn calendar_list_column_names() -> Array[String] {
  @catalog.calendar_list_column_names()
}
