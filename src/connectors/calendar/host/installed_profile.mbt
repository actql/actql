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
  let bounds = []
  for key in names {
    guard @decode.required(limits, key).bind(@decode.int32) is Ok(value) &&
      value > 0 &&
      value < 2147483647 else {
      return Err(Limits)
    }
    bounds.push(value)
  }
  guard bounds
    is [
      max_bytes,
      max_nodes,
      max_depth,
      max_pages,
      max_rows,
      max_requests,
      page_size,
      max_cursor_units,
      max_value_nodes,
      max_value_text_bytes,
      wire_bytes,
      wire_nodes,
      wire_depth,
      max_declaration_bytes,
      max_declaration_nodes,
      max_secret_bytes,
      max_ca_bytes,
    ] &&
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
