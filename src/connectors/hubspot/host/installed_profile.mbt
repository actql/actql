///|
pub let hubspot_source_profile_version : String = "actql-installed-hubspot-source/0.1"

///|
let hubspot_metadata_limit_fields : Array[String] = [
  "maxProperties", "maxNameUnits", "maxColumns", "maxObjects",
]

///|
priv struct HubSpotSourceReadLimits {
  max_properties : Int32
  max_name_units : Int32
  max_columns : Int32
  max_objects : Int32
}

///|
pub struct HubSpotInstalledProfile {
  connector_id : String
  portal_id : String
  metadata_path : String
  resources : Map[String, String]
  metadata_limits : @catalog.PropertyLimits
  max_columns : Int32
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
  guard original.dimensions is Some(size) else { return Err(Limits) }
  let source_limits : HubSpotSourceReadLimits = match
    original.reader_defaults() {
    Some(policy) =>
      {
        max_properties: policy.catalog_fields,
        max_name_units: policy.name_bytes,
        max_columns: policy.columns,
        max_objects: policy.members,
      }
    None => {
      guard original.list_limits(hubspot_metadata_limit_fields) is Ok(limits) else {
        return Err(Limits)
      }
      let positive = name => {
        @local.installed_http_source_positive_int(limits, name).filter(value => {
          value < 2147483647
        })
      }
      guard positive("maxProperties") is Some(max_properties) &&
        positive("maxNameUnits") is Some(max_name_units) &&
        positive("maxColumns") is Some(max_columns) &&
        positive("maxObjects") is Some(max_objects) else {
        return Err(Limits)
      }
      { max_properties, max_name_units, max_columns, max_objects, }
    }
  }
  guard resource_count <= source_limits.max_objects else { return Err(Limits) }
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
    max_columns: source_limits.max_columns,
    declaration_bytes: size.declaration_bytes,
    declaration_nodes: size.declaration_nodes,
    metadata_limits: {
      max_bytes: size.response_bytes,
      max_nodes: size.response_nodes,
      max_depth: size.response_depth,
      max_properties: source_limits.max_properties,
      max_name_units: source_limits.max_name_units,
    },
  })
}

///|
pub fn hubspot_source_selected_files(
  profile : @local.InstalledHttpSourceProfile,
) -> Result[Array[String], @local.InstalledHttpSourceInstallationIssue] {
  read_hubspot_source_profile(profile).map(original => [original.metadata_path])
}
