///|
const METADATA_VERSION = "actql-hubspot-read-metadata/0.1"

///|
pub struct HubSpotInstalledObject {
  resource : String
  schema_wire : String
  catalog : @catalog.PropertyCatalog
  columns : Int32
  field_units : Int64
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
fn hubspot_base64_body_size(encoded : String, maximum : Int32) -> Int32? {
  let length = encoded.length()
  if length % 4 != 0 {
    return None
  }
  let padding = if encoded.has_suffix("==") {
    2L
  } else if encoded.has_suffix("=") {
    1L
  } else {
    0L
  }
  let bytes = length.to_int64() / 4L * 3L - padding
  if bytes <= maximum.to_int64() {
    Some(bytes.to_int())
  } else {
    None
  }
}

///|
fn hubspot_base64_body(encoded : String, size : Int32) -> Bytes? {
  try {
    let body = @base64.decode(encoded[:])
    if body.length() == size && @base64.encode(body.exact_view()) == encoded {
      Some(body)
    } else {
      None
    }
  } catch {
    _ => None
  }
}

///|
fn funded_hubspot_construction(
  fund : (Int64, Int64) -> Bool,
  quote : @execution.ExecutionCapacity?,
) -> Bool {
  quote is Some(capacity) &&
  fund(capacity.retained_bytes, capacity.execution_bytes)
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
  let text = @credential.installed_credential_site_text
  guard adoption.files.get(profile.metadata_path) is Some(file) &&
    @decode.closed_object(file.cursor, [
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
  guard hubspot_base64_body_size(encoded_account, limits.max_bytes)
    is Some(account_size) else {
    return Err(Profile)
  }
  guard funded_hubspot_construction(
    adoption.fund,
    @catalog.account_initialization_construction_capacity(
      account_size,
      encoded_account.length(),
      profile.portal_id.length(),
      limits.max_bytes,
      limits.max_nodes,
      limits.max_depth,
    ),
  ) else {
    return Err(Limits)
  }
  guard hubspot_base64_body(encoded_account, account_size) is Some(body) &&
    @catalog.project_account_identity(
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
      is Ok(encoded) &&
      hubspot_base64_body_size(encoded, limits.max_bytes) is Some(size) else {
      return Err(Profile)
    }
    guard funded_hubspot_construction(
      adoption.fund,
      @catalog.object_initialization_construction_capacity(
        size,
        encoded.length(),
        object_type.length(),
        limits,
        profile.page_limits.max_columns,
        limits.max_name_units,
        profile.declaration_bytes,
        profile.declaration_nodes,
        limits.max_depth,
      ),
    ) else {
      return Err(Limits)
    }
    guard hubspot_base64_body(encoded, size) is Some(body) &&
      @catalog.project_properties(body, object_type, limits) is Ok(catalog) else {
      return Err(Profile)
    }
    let names = @catalog.property_names(catalog)
    guard @catalog.object_schema_wire(
        catalog,
        names,
        profile.page_limits.max_columns,
        limits.max_name_units,
        profile.declaration_bytes,
        profile.declaration_nodes,
        limits.max_depth,
      )
      is Ok(schema_wire) else {
      return Err(Profile)
    }
    originals[resource] = {
      resource,
      schema_wire,
      catalog,
      columns: names.length() + 1,
      field_units: names
      .iter()
      .fold(init=2L, (total, name) => total + name.length().to_int64()),
    }
  }
  Ok(profile.resources.keys().map(resource => originals[resource]).collect())
}
