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
  let positive = @local.installed_http_source_positive_int
  guard positive(limits, "maxResponseBytes") is Some(max_bytes) &&
    positive(limits, "maxTotalResponseBytes") is Some(total_response_bytes) &&
    positive(limits, "maxNodes") is Some(max_nodes) &&
    positive(limits, "maxDepth") is Some(max_depth) &&
    positive(limits, "maxRows") is Some(max_page_rows) &&
    positive(limits, "maxTotalRows") is Some(max_rows) &&
    positive(limits, "maxPages") is Some(max_pages) &&
    positive(limits, "pageSize") is Some(page_size) &&
    positive(limits, "maxCursorBytes") is Some(max_cursor_bytes) &&
    positive(limits, "maxIdentityBytes") is Some(max_identity_bytes) &&
    positive(limits, "maxTargetBytes") is Some(target_bytes) &&
    positive(limits, "maxValueNodes") is Some(max_value_nodes) &&
    positive(limits, "maxValueTextBytes") is Some(max_value_text_bytes) &&
    positive(limits, "maxRowsWireBytes") is Some(wire_bytes) &&
    positive(limits, "maxRowsWireNodes") is Some(wire_nodes) &&
    positive(limits, "maxRowsWireDepth") is Some(wire_depth) &&
    positive(limits, "maxDeclarationBytes") is Some(declaration_bytes) &&
    positive(limits, "maxDeclarationNodes") is Some(declaration_nodes) &&
    positive(limits, "maxSecretBytes") is Some(secret_bytes) &&
    positive(limits, "maxCaBytes") is Some(ca_bytes) &&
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
