///|
pub struct CalendarSourceProfile {
  connector_id : String
  total_response_bytes : Int64
  read : CalendarListReadLimits
  max_declaration_bytes : Int32
  max_declaration_nodes : Int32
}

///|
pub fn admit_calendar_source_profile(
  profile : @local.InstalledHttpSourceProfile,
) -> Result[CalendarSourceProfile, @local.InstalledHttpSourceInstallationIssue] {
  let text = @decode.nonempty_text_field
  guard profile.fields(["connectorId", "queryAliases"]) is Ok(fields) &&
    text(fields, "connectorId") is Some(connector_id) else {
    return Err(Profile)
  }
  guard profile.dimensions is Some(size) &&
    profile.limits([
      "maxCursorUnits", "maxRowsWireBytes", "maxRowsWireNodes", "maxRowsWireDepth",
    ])
    is Ok(limits) else {
    return Err(Limits)
  }
  let positive = @local.installed_http_source_positive_int
  guard positive(limits, "maxCursorUnits") is Some(max_cursor_units) &&
    positive(limits, "maxRowsWireBytes") is Some(wire_bytes) &&
    positive(limits, "maxRowsWireNodes") is Some(wire_nodes) &&
    positive(limits, "maxRowsWireDepth") is Some(wire_depth) &&
    size.page_size <= 250 else {
    return Err(Limits)
  }
  Ok({
    connector_id,
    total_response_bytes: size.total_response_bytes,
    read: {
      response: {
        max_bytes: size.response_bytes,
        max_nodes: size.response_nodes,
        max_depth: size.response_depth,
        max_rows: size.page_size,
        max_cursor_units,
        max_value_nodes: size.value_nodes,
        max_value_text_bytes: size.value_text_bytes,
      },
      progress: {
        max_pages: size.pages,
        max_requests: size.requests,
        max_rows: size.rows,
        page_size: size.page_size,
      },
      wire_bytes,
      wire_nodes,
      wire_depth,
    },
    max_declaration_bytes: size.declaration_bytes,
    max_declaration_nodes: size.declaration_nodes,
  })
}
