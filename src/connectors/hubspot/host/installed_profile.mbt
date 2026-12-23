///|
pub let hubspot_source_profile_version : String = "actql-installed-hubspot-source/0.1"

///|
pub struct HubSpotInstalledProfile {
  connector_id : String
  portal_id : String
  site_path : String
  metadata_path : String
  account_resource : String
  properties_resource : String
  account_wire : String
  resources : Map[String, String]
  metadata_limits : @catalog.PropertyLimits
  page_limits : @catalog.ObjectPageLimits
  max_pages : Int32
  max_rows : Int32
  max_requests : Int32
  wire_bytes : Int32
  wire_nodes : Int32
  wire_depth : Int32
  declaration_bytes : Int32
  declaration_nodes : Int32
  secret_bytes : Int32
}

///|
fn hubspot_portal_id(value : String) -> Bool {
  !value.is_empty() &&
  value.length() <= 11 &&
  value[0] != '0' &&
  value.iter().all(character => character >= '0' && character <= '9')
}

///|
pub fn read_hubspot_source_profile(
  original : @decode.Cursor,
) -> Result[
  HubSpotInstalledProfile,
  @local.InstalledHttpSourceInstallationIssue,
] {
  let text = @credential.installed_credential_site_text
  guard @decode.closed_object(original, [
      "version", "connectorId", "portalId", "resources", "metadataPath", "siteProfilePath",
      "metadataResources", "accountConfigurationWire", "limits", "queryAliases",
    ])
    is Ok(profile) &&
    text(profile, "version") == Some(hubspot_source_profile_version) &&
    text(profile, "connectorId") is Some(connector_id) &&
    text(profile, "portalId") is Some(portal_id) &&
    hubspot_portal_id(portal_id) &&
    @local.installed_http_source_absolute_path(profile, "siteProfilePath")
    is Some(site_path) &&
    @local.installed_http_source_absolute_path(profile, "metadataPath")
    is Some(metadata_path) &&
    text(profile, "accountConfigurationWire") is Some(account_wire) &&
    @decode.lookup(profile, "metadataResources") is Some(metadata_resources) &&
    @decode.closed_object(metadata_resources, ["account", "properties"])
    is Ok(metadata_resources) &&
    text(metadata_resources, "account") is Some(account_resource) &&
    text(metadata_resources, "properties") is Some(properties_resource) &&
    account_resource != properties_resource &&
    @decode.lookup(profile, "resources") is Some(resource_list) &&
    @decode.array_length(resource_list) is Some(resource_count) &&
    resource_count > 0 &&
    @decode.lookup(profile, "limits") is Some(limits) else {
    return Err(Profile)
  }
  guard @decode.closed_object(limits, [
      "maxResponseBytes", "maxNodes", "maxDepth", "maxProperties", "maxNameUnits",
      "maxPages", "maxRows", "maxRequests", "perPage", "maxColumns", "maxCursorUnits",
      "maxValueNodes", "maxValueTextBytes", "maxRowsWireBytes", "maxRowsWireNodes",
      "maxRowsWireDepth", "maxObjects", "maxDeclarationBytes", "maxDeclarationNodes",
      "maxSecretBytes",
    ])
    is Ok(limits) else {
    return Err(Limits)
  }
  let positive = (fields, name) => {
    @local.installed_http_source_positive_int(fields, name).filter(value => {
      value < 2147483647
    })
  }
  guard positive(limits, "maxResponseBytes") is Some(max_bytes) &&
    positive(limits, "maxNodes") is Some(max_nodes) &&
    positive(limits, "maxDepth") is Some(max_depth) &&
    positive(limits, "maxProperties") is Some(max_properties) &&
    positive(limits, "maxNameUnits") is Some(max_name_units) &&
    positive(limits, "maxPages") is Some(max_pages) &&
    positive(limits, "maxRows") is Some(max_rows) &&
    positive(limits, "maxRequests") is Some(max_requests) &&
    positive(limits, "perPage") is Some(per_page) &&
    positive(limits, "maxColumns") is Some(max_columns) &&
    positive(limits, "maxCursorUnits") is Some(max_cursor_units) &&
    positive(limits, "maxValueNodes") is Some(max_value_nodes) &&
    positive(limits, "maxValueTextBytes") is Some(max_value_text_bytes) &&
    positive(limits, "maxRowsWireBytes") is Some(wire_bytes) &&
    positive(limits, "maxRowsWireNodes") is Some(wire_nodes) &&
    positive(limits, "maxRowsWireDepth") is Some(wire_depth) &&
    positive(limits, "maxObjects") is Some(max_objects) &&
    positive(limits, "maxDeclarationBytes") is Some(declaration_bytes) &&
    positive(limits, "maxDeclarationNodes") is Some(declaration_nodes) &&
    positive(limits, "maxSecretBytes") is Some(secret_bytes) &&
    max_pages <= max_requests &&
    per_page <= max_rows &&
    resource_count <= max_objects else {
    return Err(Limits)
  }
  let resources : Map[String, String] = Map([])
  for index in 0..<resource_count {
    guard @decode.element_at(resource_list, index) is Some(entry) &&
      @decode.closed_object(entry, ["resource", "objectType"]) is Ok(entry) &&
      text(entry, "resource") is Some(resource) &&
      text(entry, "objectType") is Some(object_type) &&
      object_type != "." &&
      object_type != ".." &&
      resource != account_resource &&
      resource != properties_resource &&
      !resources.contains(resource) else {
      return Err(Profile)
    }
    resources[resource] = object_type
  }
  Ok({
    connector_id,
    portal_id,
    site_path,
    metadata_path,
    account_resource,
    properties_resource,
    account_wire,
    resources,
    max_pages,
    max_rows,
    max_requests,
    wire_bytes,
    wire_nodes,
    wire_depth,
    declaration_bytes,
    declaration_nodes,
    secret_bytes,
    metadata_limits: {
      max_bytes,
      max_nodes,
      max_depth,
      max_properties,
      max_name_units,
    },
    page_limits: {
      max_bytes,
      max_nodes,
      max_depth,
      max_rows: per_page,
      max_columns,
      max_cursor_units,
      max_value_nodes,
      max_value_text_bytes,
    },
  })
}

///|
pub fn hubspot_source_selected_files(
  profile : @decode.Cursor,
) -> Result[Array[String], @local.InstalledHttpSourceInstallationIssue] {
  guard @decode.open_object(profile) is Ok(fields) &&
    @local.installed_http_source_absolute_path(fields, "metadataPath")
    is Some(path) else {
    return Err(Profile)
  }
  Ok([path])
}
