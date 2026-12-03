// Calendar Events share the Common runtime which issued their original
// CheckEnvironment/Profile and all retained Map values. Keep opaque query/page
// operations together here; a separately compiled provider namespace is not an
// original-profile transport. No profile admission or physical authority.

///|
/// Return only the Profile retained by this original checker. This neither
/// admits provider JSON nor selects a default, installation, Source or grant.
/// The Host still owns passing its same checked-environment original here.
#export_name("calendarEventsProfileFromEnvironment")
pub fn client_calendar_events_profile_from_environment(
  environment : @program_check.CheckEnvironment,
) -> Result[@calendar_profile.Profile, @calendar_catalog.CalendarEventsIssue] {
  match @program_check.checking_environment_calendar_profile(environment) {
    Some(selected) => Ok(@check_environment.selected_calendar_profile(selected))
    None => Err(@calendar_catalog.TimeZoneUnavailable)
  }
}

///|
#export_name("calendarEventsQueryWire")
pub fn client_calendar_events_query_wire(
  query : @calendar_catalog.CalendarEventsQuery,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, @calendar_catalog.CalendarEventsIssue] {
  @calendar_catalog.calendar_events_query_wire(
    query, max_bytes, max_nodes, max_depth,
  )
}

///|
#export_name("calendarEventsQueryFromRequestWire")
pub fn client_calendar_events_query_from_request_wire(
  wire : String,
  profile : @calendar_profile.Profile,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_rows : Int32,
  max_identity_bytes : Int32,
  max_cursor_bytes : Int32,
  max_attendees : Int32,
  max_value_nodes : Int32,
  max_value_text_bytes : Int32,
  max_resolution_work : Int32,
) -> Result[
  @calendar_catalog.CalendarEventsQuery,
  @calendar_catalog.CalendarEventsIssue,
] {
  @calendar_catalog.prepare_calendar_events_request(wire, profile, {
    max_bytes,
    max_nodes,
    max_depth,
    max_rows,
    max_identity_bytes,
    max_cursor_bytes,
    max_attendees,
    max_value_nodes,
    max_value_text_bytes,
    max_resolution_work,
  })
}

///|
#export_name("calendarEventsRequestSchemaWire")
pub fn client_calendar_events_request_schema_wire(
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, @calendar_catalog.CalendarEventsIssue] {
  @calendar_catalog.calendar_events_request_schema_wire(
    max_bytes, max_nodes, max_depth,
  )
}

///|
#export_name("calendarProjectEvents")
pub fn client_calendar_project_events(
  bytes : Bytes,
  query : @calendar_catalog.CalendarEventsQuery,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_rows : Int32,
  max_identity_bytes : Int32,
  max_cursor_bytes : Int32,
  max_attendees : Int32,
  max_value_nodes : Int32,
  max_value_text_bytes : Int32,
  max_resolution_work : Int32,
) -> Result[
  @calendar_catalog.CalendarEventsPage,
  @calendar_catalog.CalendarEventsIssue,
] {
  @calendar_catalog.project_calendar_events(bytes, query, {
    max_bytes,
    max_nodes,
    max_depth,
    max_rows,
    max_identity_bytes,
    max_cursor_bytes,
    max_attendees,
    max_value_nodes,
    max_value_text_bytes,
    max_resolution_work,
  })
}

///|
#export_name("calendarEventsMatchesQuery")
pub fn client_calendar_events_matches_query(
  page : @calendar_catalog.CalendarEventsPage,
  query : @calendar_catalog.CalendarEventsQuery,
) -> Bool {
  @calendar_catalog.calendar_events_matches_query(page, query)
}

///|
#export_name("calendarEventsColumnNames")
pub fn client_calendar_events_column_names() -> FixedArray[String] {
  @calendar_catalog.calendar_events_column_names_fixed()
}

///|
pub fn client_calendar_events_rows_wire(
  page : @calendar_catalog.CalendarEventsPage,
  names : Array[String],
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, @calendar_catalog.CalendarEventsIssue] {
  @calendar_catalog.calendar_events_rows_wire(
    page, names, max_bytes, max_nodes, max_depth,
  )
}

///|
#export_name("calendarEventsMetadataWire")
pub fn client_calendar_events_metadata_wire(
  page : @calendar_catalog.CalendarEventsPage,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, @calendar_catalog.CalendarEventsIssue] {
  @calendar_catalog.calendar_events_metadata_wire(
    page, max_bytes, max_nodes, max_depth,
  )
}

///|
#export_name("calendarEventsSchemaWire")
pub fn client_calendar_events_schema_wire(
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, @calendar_catalog.CalendarEventsIssue] {
  @calendar_catalog.calendar_events_schema_wire(max_bytes, max_nodes, max_depth)
}

///|
#export_name("calendarEventsFactsWire")
pub fn client_calendar_events_facts_wire() -> String {
  @calendar_catalog.calendar_events_facts_wire()
}

///|
#export_name("calendarEventsRowsWire")
pub fn client_calendar_events_rows_wire__js(
  js_arg_0 : @calendar_catalog.CalendarEventsPage,
  js_arg_1 : FixedArray[String],
  js_arg_2 : Int32,
  js_arg_3 : Int32,
  js_arg_4 : Int32,
) -> Result[String, @calendar_catalog.CalendarEventsIssue] {
  let js_boundary_export_result = client_calendar_events_rows_wire(
    js_arg_0,
    Array::from_fixed_array(js_arg_1),
    js_arg_2,
    js_arg_3,
    js_arg_4,
  )
  js_boundary_export_result
}
