///|
pub fn calendar_prepare_free_busy_query(
  calendars : Array[String],
  start : String,
  end : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_calendars : Int32,
  max_rows : Int32,
  max_request_bytes : Int32,
  max_value_nodes : Int32,
  max_value_text_bytes : Int32,
) -> Result[@catalog.CalendarFreeBusyQuery, @catalog.CalendarFreeBusyIssue] {
  @catalog.prepare_calendar_free_busy_query(calendars, start, end, {
    max_bytes,
    max_nodes,
    max_depth,
    max_calendars,
    max_rows,
    max_request_bytes,
    max_value_nodes,
    max_value_text_bytes,
  })
}

///|
#export_name("calendarFreeBusyRequestWire")
pub fn calendar_free_busy_request_wire(
  query : @catalog.CalendarFreeBusyQuery,
) -> String {
  @catalog.calendar_free_busy_request_wire(query)
}

///|
#export_name("calendarProjectFreeBusy")
pub fn calendar_project_free_busy(
  bytes : Bytes,
  query : @catalog.CalendarFreeBusyQuery,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_calendars : Int32,
  max_rows : Int32,
  max_request_bytes : Int32,
  max_value_nodes : Int32,
  max_value_text_bytes : Int32,
) -> Result[@catalog.CalendarFreeBusyPage, @catalog.CalendarFreeBusyIssue] {
  @catalog.project_calendar_free_busy(bytes, query, {
    max_bytes,
    max_nodes,
    max_depth,
    max_calendars,
    max_rows,
    max_request_bytes,
    max_value_nodes,
    max_value_text_bytes,
  })
}

///|
#export_name("calendarFreeBusyMatchesQuery")
pub fn calendar_free_busy_matches_query(
  page : @catalog.CalendarFreeBusyPage,
  query : @catalog.CalendarFreeBusyQuery,
) -> Bool {
  @catalog.calendar_free_busy_matches_query(page, query)
}

///|
pub fn calendar_free_busy_rows_wire(
  page : @catalog.CalendarFreeBusyPage,
  names : Array[String],
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, @catalog.CalendarFreeBusyIssue] {
  @catalog.calendar_free_busy_rows_wire(
    page, names, max_bytes, max_nodes, max_depth,
  )
}

///|
#export_name("calendarFreeBusyMetadataJson")
pub fn calendar_free_busy_metadata_json(
  page : @catalog.CalendarFreeBusyPage,
) -> String {
  (
    {
      "responseSha256": Json(page.response_sha256),
      "rowCount": Json(@catalog.calendar_free_busy_row_count(page)),
    } : Json).stringify()
}

///|
#export_name("calendarFreeBusySchemaWire")
pub fn calendar_free_busy_schema_wire(
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, @catalog.CalendarFreeBusyIssue] {
  @catalog.calendar_free_busy_schema_wire(max_bytes, max_nodes, max_depth)
}

///|
pub fn calendar_free_busy_column_names() -> Array[String] {
  @catalog.calendar_free_busy_column_names()
}

///|
#export_name("calendarFreeBusyRelationFactsWire")
pub fn calendar_free_busy_relation_facts_wire() -> String {
  @catalog.calendar_free_busy_facts_wire()
}

///|
#export_name("calendarPrepareFreeBusyRequest")
pub fn calendar_prepare_free_busy_request(
  wire : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_calendars : Int32,
  max_rows : Int32,
  max_request_bytes : Int32,
  max_value_nodes : Int32,
  max_value_text_bytes : Int32,
) -> Result[@catalog.CalendarFreeBusyQuery, @catalog.CalendarFreeBusyIssue] {
  @catalog.prepare_calendar_free_busy_request(wire, {
    max_bytes,
    max_nodes,
    max_depth,
    max_calendars,
    max_rows,
    max_request_bytes,
    max_value_nodes,
    max_value_text_bytes,
  })
}

///|
#export_name("calendarFreeBusyRequestSchemaWire")
pub fn calendar_free_busy_request_schema_wire(
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, @catalog.CalendarFreeBusyIssue] {
  @catalog.calendar_free_busy_request_schema_wire(
    max_bytes, max_nodes, max_depth,
  )
}

///|
#export_name("calendarPrepareFreeBusyQuery")
pub fn calendar_prepare_free_busy_query__js(
  js_arg_0 : FixedArray[String],
  js_arg_1 : String,
  js_arg_2 : String,
  js_arg_3 : Int32,
  js_arg_4 : Int32,
  js_arg_5 : Int32,
  js_arg_6 : Int32,
  js_arg_7 : Int32,
  js_arg_8 : Int32,
  js_arg_9 : Int32,
  js_arg_10 : Int32,
) -> Result[@catalog.CalendarFreeBusyQuery, @catalog.CalendarFreeBusyIssue] {
  let js_boundary_export_result = calendar_prepare_free_busy_query(
    Array::from_fixed_array(js_arg_0),
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    js_arg_5,
    js_arg_6,
    js_arg_7,
    js_arg_8,
    js_arg_9,
    js_arg_10,
  )
  js_boundary_export_result
}

///|
#export_name("calendarFreeBusyRowsWire")
pub fn calendar_free_busy_rows_wire__js(
  js_arg_0 : @catalog.CalendarFreeBusyPage,
  js_arg_1 : FixedArray[String],
  js_arg_2 : Int32,
  js_arg_3 : Int32,
  js_arg_4 : Int32,
) -> Result[String, @catalog.CalendarFreeBusyIssue] {
  let js_boundary_export_result = calendar_free_busy_rows_wire(
    js_arg_0,
    Array::from_fixed_array(js_arg_1),
    js_arg_2,
    js_arg_3,
    js_arg_4,
  )
  js_boundary_export_result
}

///|
#export_name("calendarFreeBusyColumnNames")
pub fn calendar_free_busy_column_names__js() -> FixedArray[String] {
  let js_boundary_export_result = calendar_free_busy_column_names()
  FixedArray::from_array(js_boundary_export_result[:])
}
