///|
pub let hubspot_source_profile_version : String = "actql-installed-hubspot-source/0.1"

///|
pub struct HubSpotInstalledProfile {
  connector_id : String
  portal_id : String
  metadata_path : String
  resources : Map[String, String]
  metadata_limits : @catalog.PropertyLimits
  page_limits : @catalog.ObjectPageLimits
  max_pages : Int32
  max_rows : Int32
  max_requests : Int32
  total_response_bytes : Int64
  wire_bytes : Int32
  wire_nodes : Int32
  wire_depth : Int32
  declaration_bytes : Int32
  declaration_nodes : Int32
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
  original : @local.InstalledHttpSourceProfile,
) -> Result[
  HubSpotInstalledProfile,
  @local.InstalledHttpSourceInstallationIssue,
] {
  let text = @decode.nonempty_text_field
  guard original.fields([
      "connectorId", "portalId", "resources", "metadataPath", "queryAliases",
    ])
    is Ok(profile) &&
    text(profile, "connectorId") is Some(connector_id) &&
    text(profile, "portalId") is Some(portal_id) &&
    hubspot_portal_id(portal_id) &&
    @local.installed_http_source_absolute_path(profile, "metadataPath")
    is Some(metadata_path) &&
    @decode.lookup(profile, "resources") is Some(resource_list) &&
    @decode.array_length(resource_list) is Some(resource_count) &&
    resource_count > 0 else {
    return Err(Profile)
  }
  guard original.dimensions is Some(size) &&
    original.limits([
      "maxProperties", "maxNameUnits", "maxColumns", "maxCursorUnits", "maxRowsWireBytes",
      "maxRowsWireNodes", "maxRowsWireDepth", "maxObjects",
    ])
    is Ok(limits) else {
    return Err(Limits)
  }
  let positive = (fields, name) => {
    @local.installed_http_source_positive_int(fields, name).filter(value => {
      value < 2147483647
    })
  }
  guard positive(limits, "maxProperties") is Some(max_properties) &&
    positive(limits, "maxNameUnits") is Some(max_name_units) &&
    positive(limits, "maxColumns") is Some(max_columns) &&
    positive(limits, "maxCursorUnits") is Some(max_cursor_units) &&
    positive(limits, "maxRowsWireBytes") is Some(wire_bytes) &&
    positive(limits, "maxRowsWireNodes") is Some(wire_nodes) &&
    positive(limits, "maxRowsWireDepth") is Some(wire_depth) &&
    positive(limits, "maxObjects") is Some(max_objects) &&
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
      !resources.contains(resource) else {
      return Err(Profile)
    }
    resources[resource] = object_type
  }
  Ok({
    connector_id,
    portal_id,
    metadata_path,
    resources,
    max_pages: size.pages,
    max_rows: size.rows,
    max_requests: size.requests,
    total_response_bytes: size.total_response_bytes,
    wire_bytes,
    wire_nodes,
    wire_depth,
    declaration_bytes: size.declaration_bytes,
    declaration_nodes: size.declaration_nodes,
    metadata_limits: {
      max_bytes: size.response_bytes,
      max_nodes: size.response_nodes,
      max_depth: size.response_depth,
      max_properties,
      max_name_units,
    },
    page_limits: {
      max_bytes: size.response_bytes,
      max_nodes: size.response_nodes,
      max_depth: size.response_depth,
      max_rows: Int32::min(size.rows, size.page_size),
      max_columns,
      max_cursor_units,
      max_value_nodes: size.value_nodes,
      max_value_text_bytes: size.value_text_bytes,
    },
  })
}

///|
pub fn hubspot_source_selected_files(
  profile : @local.InstalledHttpSourceProfile,
) -> Result[Array[String], @local.InstalledHttpSourceInstallationIssue] {
  read_hubspot_source_profile(profile).map(original => [original.metadata_path])
}
