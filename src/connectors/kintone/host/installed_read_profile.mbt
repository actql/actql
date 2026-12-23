///|
pub let kintone_source_profile_version : String = "actql-installed-kintone-source/0.1"

///|
const KINTONE_SITE_VERSION = "actql-installed-kintone-site/0.1"

///|
priv struct KintoneSourceReadProfile {
  connector_id : String
  app_id : String
  resource : String
  form_resource : String
  fields : Array[String]
  site_path : String
  metadata_path : String
  account_wire : String
  form : @catalog.FormFieldLimits
  page : @catalog.RecordPageLimits
  values : @catalog.RecordValueLimits
  declaration : @rows.RowDeclarationLimits
  max_contract_pairs : Int32
  max_request_bytes : Int32
  max_requests : Int32
  max_pages : Int32
  max_rows : Int32
  max_secret_bytes : Int32
}

///|
fn kintone_positive_identifier(value : String) -> Bool {
  !value.is_empty() &&
  value[0] != '0' &&
  value.iter().all(character => character >= '0' && character <= '9')
}

///|
fn kintone_source_read_fields(cursor : @decode.Cursor) -> Array[String]? {
  guard @decode.array_length(cursor) is Some(count) && count <= 998 else {
    return None
  }
  let names : Set[String] = Set([])
  let fields = []
  for index in 0..<count {
    guard @decode.element_at(cursor, index) is Some(item) &&
      @decode.text(item) is Ok(field) &&
      !field.is_empty() &&
      field != "$id" &&
      field != "$revision" &&
      field.iter().all(c => c >= '\u0020' && c != '\u007f') &&
      !names.contains(field) else {
      return None
    }
    names.insert(field)
    fields.push(field)
  }
  Some(fields)
}

///|
fn kintone_source_read_profile(
  cursor : @decode.Cursor,
) -> Result[
  KintoneSourceReadProfile,
  @local.InstalledHttpSourceInstallationIssue,
] {
  let text = @credential.installed_credential_site_text
  guard @decode.closed_object(cursor, [
      "version", "connectorId", "appId", "resource", "formResource", "fieldCodes",
      "metadataPath", "siteProfilePath", "accountConfigurationWire", "limits", "queryAliases",
    ])
    is Ok(profile) &&
    text(profile, "version") == Some(kintone_source_profile_version) &&
    text(profile, "connectorId") is Some(connector_id) &&
    text(profile, "appId") is Some(app_id) &&
    kintone_positive_identifier(app_id) &&
    text(profile, "resource") is Some(resource) &&
    text(profile, "formResource") is Some(form_resource) &&
    resource != form_resource &&
    @decode.lookup(profile, "fieldCodes").bind(kintone_source_read_fields)
    is Some(fields) &&
    @local.installed_http_source_absolute_path(profile, "metadataPath")
    is Some(metadata_path) &&
    @local.installed_http_source_absolute_path(profile, "siteProfilePath")
    is Some(site_path) &&
    text(profile, "accountConfigurationWire") is Some(account_wire) &&
    @decode.lookup(profile, "limits") is Some(limits) &&
    @decode.closed_object(limits, [
      "maxResponseBytes", "maxNodes", "maxDepth", "maxFields", "maxNameUnits", "maxColumns",
      "maxCells", "maxTableRows", "maxValueNodes", "maxValueDepth", "maxValueTextBytes",
      "maxContractPairs", "maxRequestBytes", "maxRequests", "maxPages", "perPage",
      "maxSecretBytes", "maxRows", "maxDeclarationBytes", "maxDeclarationNodes",
    ])
    is Ok(limits) else {
    return Err(Profile)
  }
  let positive = @local.installed_http_source_positive_int
  guard positive(limits, "maxResponseBytes") is Some(max_bytes) &&
    positive(limits, "maxNodes") is Some(max_nodes) &&
    positive(limits, "maxDepth") is Some(max_depth) &&
    positive(limits, "maxFields") is Some(max_fields) &&
    positive(limits, "maxNameUnits") is Some(max_name_units) &&
    positive(limits, "maxColumns") is Some(max_columns) &&
    positive(limits, "maxCells") is Some(max_cells) &&
    positive(limits, "maxTableRows") is Some(max_table_rows) &&
    positive(limits, "maxValueNodes") is Some(max_value_nodes) &&
    positive(limits, "maxValueDepth") is Some(max_value_depth) &&
    positive(limits, "maxValueTextBytes") is Some(max_value_text_bytes) &&
    positive(limits, "maxContractPairs") is Some(max_contract_pairs) &&
    positive(limits, "maxRequestBytes") is Some(max_request_bytes) &&
    positive(limits, "maxRequests") is Some(max_requests) &&
    positive(limits, "maxPages") is Some(max_pages) &&
    positive(limits, "perPage") is Some(per_page) &&
    positive(limits, "maxSecretBytes") is Some(max_secret_bytes) &&
    positive(limits, "maxRows") is Some(max_rows) &&
    positive(limits, "maxDeclarationBytes") is Some(declaration_bytes) &&
    positive(limits, "maxDeclarationNodes") is Some(declaration_nodes) &&
    per_page <= 500 &&
    per_page <= max_rows &&
    max_pages <= max_requests &&
    max_requests <= 10000 &&
    max_bytes.to_int64() * max_requests.to_int64() <= 2147483647L else {
    return Err(Limits)
  }
  Ok({
    connector_id,
    app_id,
    resource,
    form_resource,
    fields,
    site_path,
    metadata_path,
    account_wire,
    form: { max_bytes, max_nodes, max_depth, max_fields, max_name_units, },
    page: {
      max_bytes,
      max_nodes,
      max_depth,
      max_rows: per_page,
      max_columns,
      max_cells,
      max_table_rows,
    },
    values: {
      max_columns,
      max_name_bytes: max_name_units,
      max_nodes: max_value_nodes,
      max_depth: max_value_depth,
      max_text_bytes: max_value_text_bytes,
    },
    declaration: {
      max_bytes: declaration_bytes,
      max_nodes: declaration_nodes,
      max_depth,
      max_views: 1,
      max_fields: max_columns,
    },
    max_contract_pairs,
    max_request_bytes,
    max_requests,
    max_pages,
    max_rows,
    max_secret_bytes,
  })
}

///|
pub fn kintone_source_selected_files(
  profile : @decode.Cursor,
) -> Result[Array[String], @local.InstalledHttpSourceInstallationIssue] {
  kintone_source_read_profile(profile).map(profile => [profile.metadata_path])
}

///|
fn kintone_source_read_site(
  cursor : @decode.Cursor,
) -> Result[
  (@local.InstalledHttpSourceSite, @local.InstalledHttpSourceSecret, String?),
  @local.InstalledHttpSourceInstallationIssue,
] {
  let site = match
    @local.admit_installed_http_source_site_with_fields(
      cursor,
      KINTONE_SITE_VERSION,
      ["guestSpaceId"],
    ) {
    Ok(site) => site
    Err(issue) => return Err(issue)
  }
  guard site.secret is Environment(name) else { return Err(Site) }
  let secret = @local.InstalledHttpSourceSecret::AcquisitionEnvironment(name)
  match @decode.lookup_original_field(cursor, "guestSpaceId") {
    None => Ok((site, secret, None))
    Some(original) => {
      guard @decode.text(original) is Ok(id) && kintone_positive_identifier(id) else {
        return Err(Site)
      }
      Ok((site, secret, Some(id)))
    }
  }
}
