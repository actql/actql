///|
pub let notion_source_profile_version : String = "actql-installed-notion-source/0.1"

///|
priv struct NotionInstalledProfile {
  connector_id : String
  site_path : String
  account : String
  response : @catalog.NotionUserListLimits
  total_response_bytes : Int32
  max_rows : Int32
  max_pages : Int32
  page_size : Int32
  target_bytes : Int32
  wire_bytes : Int32
  wire_nodes : Int32
  wire_depth : Int32
  declaration_bytes : Int32
  declaration_nodes : Int32
  secret_bytes : Int32
  ca_bytes : Int32
}

///|
fn read_notion_source_profile(
  profile : @decode.Cursor,
) -> Result[NotionInstalledProfile, @local.InstalledHttpSourceInstallationIssue] {
  let text = @credential.installed_credential_site_text
  guard @decode.closed_object(profile, [
      "version", "connectorId", "siteProfilePath", "accountConfigurationWire", "limits",
    ])
    is Ok(fields) &&
    text(fields, "version") == Some(notion_source_profile_version) &&
    text(fields, "connectorId") is Some(connector_id) &&
    @local.installed_http_source_absolute_path(fields, "siteProfilePath")
    is Some(site_path) &&
    @decode.required(fields, "accountConfigurationWire").bind(@decode.text)
    is Ok(account) &&
    @decode.lookup(fields, "limits") is Some(limits) else {
    return Err(Profile)
  }
  let keys = [
    "maxResponseBytes", "maxTotalResponseBytes", "maxNodes", "maxDepth", "maxRows",
    "maxTotalRows", "maxPages", "pageSize", "maxCursorBytes", "maxIdentityBytes",
    "maxTargetBytes", "maxValueNodes", "maxValueTextBytes", "maxRowsWireBytes", "maxRowsWireNodes",
    "maxRowsWireDepth", "maxDeclarationBytes", "maxDeclarationNodes", "maxSecretBytes",
    "maxCaBytes",
  ]
  guard @decode.closed_object(limits, keys) is Ok(limits) else {
    return Err(Limits)
  }
  let values = []
  for key in keys {
    guard @decode.required(limits, key).bind(@decode.int32) is Ok(value) &&
      value > 0 else {
      return Err(Limits)
    }
    values.push(value)
  }
  guard values
    is [
      max_bytes,
      total_response_bytes,
      max_nodes,
      max_depth,
      max_page_rows,
      max_rows,
      max_pages,
      page_size,
      max_cursor_bytes,
      max_identity_bytes,
      target_bytes,
      max_value_nodes,
      max_value_text_bytes,
      wire_bytes,
      wire_nodes,
      wire_depth,
      declaration_bytes,
      declaration_nodes,
      secret_bytes,
      ca_bytes,
    ] &&
    page_size <= @catalog.notion_user_list_page_size_limit() else {
    return Err(Limits)
  }
  Ok({
    connector_id,
    site_path,
    account,
    total_response_bytes,
    max_rows,
    max_pages,
    page_size,
    target_bytes,
    wire_bytes,
    wire_nodes,
    wire_depth,
    declaration_bytes,
    declaration_nodes,
    secret_bytes,
    ca_bytes,
    response: {
      max_bytes,
      max_nodes,
      max_depth,
      max_cursor_bytes,
      max_identity_bytes,
      max_value_nodes,
      max_value_text_bytes,
      max_rows: Int32::min(max_page_rows, page_size),
    },
  })
}
