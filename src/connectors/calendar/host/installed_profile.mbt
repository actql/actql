///|
pub struct CalendarSourceProfile {
  connector_id : String
  site_path : String
  account : String
  read : CalendarListReadLimits
  max_declaration_bytes : Int32
  max_declaration_nodes : Int32
  max_secret_bytes : Int32
  max_ca_bytes : Int32
}

///|
pub fn admit_calendar_source_profile(
  profile : @decode.Cursor,
) -> Result[CalendarSourceProfile, @local.InstalledHttpSourceInstallationIssue] {
  let text = @credential.installed_credential_site_text
  guard @decode.closed_object(profile, [
      "version", "connectorId", "siteProfilePath", "accountConfigurationWire", "limits",
      "queryAliases",
    ])
    is Ok(fields) &&
    text(fields, "version") == Some("actql-installed-calendar-source/0.1") &&
    text(fields, "connectorId") is Some(connector_id) &&
    @local.installed_http_source_absolute_path(fields, "siteProfilePath")
    is Some(site_path) &&
    @decode.required(fields, "accountConfigurationWire").bind(@decode.text)
    is Ok(account) &&
    @decode.lookup(fields, "limits") is Some(limits) else {
    return Err(Profile)
  }
  let names = [
    "maxResponseBytes", "maxNodes", "maxDepth", "maxPages", "maxRows", "maxRequests",
    "perPage", "maxCursorUnits", "maxValueNodes", "maxValueTextBytes", "maxRowsWireBytes",
    "maxRowsWireNodes", "maxRowsWireDepth", "maxDeclarationBytes", "maxDeclarationNodes",
    "maxSecretBytes", "maxCaBytes",
  ]
  guard @decode.closed_object(limits, names) is Ok(limits) else {
    return Err(Limits)
  }
  let positive = @local.installed_http_source_positive_int
  guard positive(limits, "maxResponseBytes") is Some(max_bytes) &&
    positive(limits, "maxNodes") is Some(max_nodes) &&
    positive(limits, "maxDepth") is Some(max_depth) &&
    positive(limits, "maxPages") is Some(max_pages) &&
    positive(limits, "maxRows") is Some(max_rows) &&
    positive(limits, "maxRequests") is Some(max_requests) &&
    positive(limits, "perPage") is Some(page_size) &&
    positive(limits, "maxCursorUnits") is Some(max_cursor_units) &&
    positive(limits, "maxValueNodes") is Some(max_value_nodes) &&
    positive(limits, "maxValueTextBytes") is Some(max_value_text_bytes) &&
    positive(limits, "maxRowsWireBytes") is Some(wire_bytes) &&
    positive(limits, "maxRowsWireNodes") is Some(wire_nodes) &&
    positive(limits, "maxRowsWireDepth") is Some(wire_depth) &&
    positive(limits, "maxDeclarationBytes") is Some(max_declaration_bytes) &&
    positive(limits, "maxDeclarationNodes") is Some(max_declaration_nodes) &&
    positive(limits, "maxSecretBytes") is Some(max_secret_bytes) &&
    positive(limits, "maxCaBytes") is Some(max_ca_bytes) &&
    [
      max_bytes, max_nodes, max_depth, max_pages, max_rows, max_requests, page_size,
      max_cursor_units, max_value_nodes, max_value_text_bytes, wire_bytes, wire_nodes,
      wire_depth, max_declaration_bytes, max_declaration_nodes, max_secret_bytes,
      max_ca_bytes,
    ]
    .iter()
    .all(value => value < 2147483647) &&
    page_size <= 250 &&
    max_pages <= max_requests else {
    return Err(Limits)
  }
  Ok({
    connector_id,
    site_path,
    account,
    read: {
      response: {
        max_bytes,
        max_nodes,
        max_depth,
        max_rows: page_size,
        max_cursor_units,
        max_value_nodes,
        max_value_text_bytes,
      },
      progress: { max_pages, max_requests, max_rows, page_size, },
      wire_bytes,
      wire_nodes,
      wire_depth,
    },
    max_declaration_bytes,
    max_declaration_nodes,
    max_secret_bytes,
    max_ca_bytes,
  })
}
