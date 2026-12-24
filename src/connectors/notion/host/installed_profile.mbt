///|
pub let notion_source_profile_version : String = "actql-installed-notion-source/0.1"

///|
priv struct NotionInstalledProfile {
  connector_id : String
  response : @catalog.NotionUserListLimits
  total_response_bytes : Int64
  max_rows : Int32
  max_requests : Int32
  page_size : Int32
  target_bytes : Int32
  wire_bytes : Int32
  wire_nodes : Int32
  wire_depth : Int32
  declaration_bytes : Int32
  declaration_nodes : Int32
}

///|
fn read_notion_source_profile(
  profile : @local.InstalledHttpSourceProfile,
) -> Result[NotionInstalledProfile, @local.InstalledHttpSourceInstallationIssue] {
  let text = @decode.nonempty_text_field
  guard profile.fields(["connectorId"]) is Ok(fields) &&
    text(fields, "connectorId") is Some(connector_id) else {
    return Err(Profile)
  }
  let keys = [
    "maxCursorBytes", "maxIdentityBytes", "maxTargetBytes", "maxRowsWireBytes", "maxRowsWireNodes",
    "maxRowsWireDepth",
  ]
  guard profile.dimensions is Some(size) && profile.limits(keys) is Ok(limits) else {
    return Err(Limits)
  }
  let positive = @local.installed_http_source_positive_int
  guard positive(limits, "maxCursorBytes") is Some(max_cursor_bytes) &&
    positive(limits, "maxIdentityBytes") is Some(max_identity_bytes) &&
    positive(limits, "maxTargetBytes") is Some(target_bytes) &&
    positive(limits, "maxRowsWireBytes") is Some(wire_bytes) &&
    positive(limits, "maxRowsWireNodes") is Some(wire_nodes) &&
    positive(limits, "maxRowsWireDepth") is Some(wire_depth) &&
    size.page_size <= @catalog.notion_user_list_page_size_limit() else {
    return Err(Limits)
  }
  Ok({
    connector_id,
    total_response_bytes: size.total_response_bytes,
    max_rows: size.rows,
    max_requests: size.requests,
    page_size: size.page_size,
    target_bytes,
    wire_bytes,
    wire_nodes,
    wire_depth,
    declaration_bytes: size.declaration_bytes,
    declaration_nodes: size.declaration_nodes,
    response: {
      max_bytes: size.response_bytes,
      max_nodes: size.response_nodes,
      max_depth: size.response_depth,
      max_cursor_bytes,
      max_identity_bytes,
      max_value_nodes: size.value_nodes,
      max_value_text_bytes: size.value_text_bytes,
      max_rows: Int32::min(size.rows, size.page_size),
    },
  })
}
