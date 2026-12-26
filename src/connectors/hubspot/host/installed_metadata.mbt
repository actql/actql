///|
const METADATA_VERSION = "actql-hubspot-read-metadata/0.1"

///|
pub struct HubSpotInstalledObject {
  resource : String
  schema_wire : String
  catalog : @catalog.PropertyCatalog
}

///|
fn hubspot_account_parse_limits(
  profile : HubSpotInstalledProfile,
) -> @source.ParseLimits {
  let limits = profile.metadata_limits
  {
    max_input_bytes: limits.max_bytes,
    max_nodes: limits.max_nodes,
    max_depth: limits.max_depth,
  }
}

///|
fn hubspot_metadata_body_issue(
  issue : @local.InstalledHttpSourceBase64Issue,
) -> @local.InstalledHttpSourceInstallationIssue {
  match issue {
    InvalidEncoding | BodyLimit => Profile
    Capacity => Limits
  }
}

///|
pub fn load_hubspot_source_original(
  profile : HubSpotInstalledProfile,
  adoption : @local.InstalledHttpSourceAdoption,
  origin : String,
) -> Result[
  Array[HubSpotInstalledObject],
  @local.InstalledHttpSourceInstallationIssue,
] {
  guard adoption.files.get(profile.metadata_path) is Some(file) else {
    return Err(Profile)
  }
  load_hubspot_metadata(profile, file.cursor, origin, adoption.fund)
}

///|
fn load_hubspot_metadata(
  profile : HubSpotInstalledProfile,
  document : @decode.Cursor,
  origin : String,
  fund : (Int64, Int64) -> Bool,
) -> Result[
  Array[HubSpotInstalledObject],
  @local.InstalledHttpSourceInstallationIssue,
] {
  let text = @decode.nonempty_text_field
  guard @decode.closed_object(document, [
      "version", "connectorId", "portalId", "apiOrigin", "accountBody", "objects",
    ])
    is Ok(metadata) &&
    text(metadata, "version") == Some(METADATA_VERSION) &&
    text(metadata, "connectorId") == Some(profile.connector_id) &&
    text(metadata, "portalId") == Some(profile.portal_id) &&
    text(metadata, "apiOrigin") == Some(origin) &&
    @decode.required(metadata, "accountBody").bind(@decode.text)
    is Ok(encoded_account) &&
    @decode.lookup(metadata, "objects") is Some(objects) &&
    @decode.array_length(objects) == Some(profile.resources.length()) else {
    return Err(Profile)
  }
  let limits = profile.metadata_limits
  let body = match
    @local.decode_funded_installed_http_base64(
      encoded_account,
      limits.max_bytes,
      (size, units) => {
        @catalog.account_initialization_construction_capacity(
          size,
          units,
          profile.portal_id.length(),
          limits.max_bytes,
          limits.max_nodes,
          limits.max_depth,
        )
      },
      fund,
    ) {
    Ok(body) => body
    Err(issue) => return Err(hubspot_metadata_body_issue(issue))
  }
  guard @catalog.project_account_identity(
      body,
      hubspot_account_parse_limits(profile),
    )
    is Ok(account) &&
    @catalog.recheck_account_identity(account, profile.portal_id) is Ok(_) else {
    return Err(Profile)
  }

  let originals : Map[String, HubSpotInstalledObject] = Map([])
  for index in 0..<profile.resources.length() {
    guard @decode.element_at(objects, index) is Some(entry) &&
      @decode.closed_object(entry, ["resource", "objectType", "propertiesBody"])
      is Ok(entry) &&
      text(entry, "resource") is Some(resource) &&
      profile.resources.get(resource) is Some(object_type) &&
      text(entry, "objectType") == Some(object_type) &&
      !originals.contains(resource) &&
      @decode.required(entry, "propertiesBody").bind(@decode.text)
      is Ok(encoded) else {
      return Err(Profile)
    }
    let body = match
      @local.decode_funded_installed_http_base64(
        encoded,
        limits.max_bytes,
        (size, units) => {
          @catalog.object_initialization_construction_capacity(
            size,
            units,
            object_type.length(),
            limits,
            profile.max_columns,
            limits.max_name_units,
            profile.declaration_bytes,
            profile.declaration_nodes,
            limits.max_depth,
          )
        },
        fund,
      ) {
      Ok(body) => body
      Err(issue) => return Err(hubspot_metadata_body_issue(issue))
    }
    guard @catalog.project_properties(body, object_type, limits) is Ok(catalog) else {
      return Err(Profile)
    }
    let names = @catalog.property_names(catalog)
    guard @catalog.object_schema_wire(
        catalog,
        names,
        profile.max_columns,
        limits.max_name_units,
        profile.declaration_bytes,
        profile.declaration_nodes,
        limits.max_depth,
      )
      is Ok(schema_wire) else {
      return Err(Profile)
    }
    originals[resource] = { resource, schema_wire, catalog, }
  }
  Ok(profile.resources.keys().map(resource => originals[resource]).collect())
}
