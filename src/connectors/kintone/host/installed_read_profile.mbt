///|
pub let kintone_source_profile_version : String = "actql-installed-kintone-source/0.1"

///|
let kintone_source_metadata_limits : Array[String] = [
  "maxFields", "maxNameUnits", "maxColumns", "maxCells", "maxTableRows", "maxValueDepth",
  "maxContractPairs",
]

///|
priv struct KintoneSourceReadLimits {
  max_fields : Int32
  max_name_units : Int32
  max_columns : Int32
  max_cells : Int32
  max_table_rows : Int32
  max_value_depth : Int32
  max_contract_pairs : Int32
}

///|
priv struct KintoneSourceReadProfile {
  connector_id : String
  app_id : String
  resource : String
  fields : Array[String]
  metadata_path : String
  form : @catalog.FormFieldLimits
  page : @catalog.RecordPageLimits
  values : @catalog.RecordValueLimits
  declaration : @rows.RowDeclarationLimits
  max_contract_pairs : Int32
  max_request_bytes : Int32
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
  cursor : @local.InstalledHttpSourceProfile,
) -> Result[
  KintoneSourceReadProfile,
  @local.InstalledHttpSourceInstallationIssue,
] {
  let text = @decode.nonempty_text_field
  guard cursor.fields([
      "connectorId", "appId", "resource", "fieldCodes", "metadataPath", "queryAliases",
    ])
    is Ok(profile) &&
    text(profile, "connectorId") is Some(connector_id) &&
    text(profile, "appId") is Some(app_id) &&
    kintone_positive_identifier(app_id) &&
    text(profile, "resource") is Some(resource) &&
    @decode.lookup(profile, "fieldCodes").bind(kintone_source_read_fields)
    is Some(fields) &&
    @local.installed_http_source_absolute_path(profile, "metadataPath")
    is Some(metadata_path) &&
    cursor.dimensions is Some(size) else {
    return Err(Profile)
  }
  let source_limits : KintoneSourceReadLimits = match cursor.reader_defaults() {
    Some(policy) =>
      {
        max_fields: policy.catalog_fields,
        max_name_units: policy.name_bytes,
        max_columns: policy.columns,
        max_cells: policy.catalog_fields,
        max_table_rows: policy.limits.response_nodes,
        max_value_depth: policy.limits.wire_depth,
        max_contract_pairs: policy.limits.response_nodes,
      }
    None => {
      guard cursor.list_limits(kintone_source_metadata_limits) is Ok(limits) else {
        return Err(Profile)
      }
      let positive = name => {
        @local.installed_http_source_positive_int(limits, name)
      }
      guard positive("maxFields") is Some(max_fields) &&
        positive("maxNameUnits") is Some(max_name_units) &&
        positive("maxColumns") is Some(max_columns) &&
        positive("maxCells") is Some(max_cells) &&
        positive("maxTableRows") is Some(max_table_rows) &&
        positive("maxValueDepth") is Some(max_value_depth) &&
        positive("maxContractPairs") is Some(max_contract_pairs) else {
        return Err(Limits)
      }
      {
        max_fields,
        max_name_units,
        max_columns,
        max_cells,
        max_table_rows,
        max_value_depth,
        max_contract_pairs,
      }
    }
  }
  guard size.page_size <= 500 && size.request_bytes > 0 else {
    return Err(Limits)
  }
  Ok({
    connector_id,
    app_id,
    resource,
    fields,
    metadata_path,
    form: {
      max_bytes: size.response_bytes,
      max_nodes: size.response_nodes,
      max_depth: size.response_depth,
      max_fields: source_limits.max_fields,
      max_name_units: source_limits.max_name_units,
    },
    page: {
      max_bytes: size.response_bytes,
      max_nodes: size.response_nodes,
      max_depth: size.response_depth,
      max_rows: Int32::min(size.rows, size.page_size),
      max_columns: source_limits.max_columns,
      max_cells: source_limits.max_cells,
      max_table_rows: source_limits.max_table_rows,
    },
    values: {
      max_columns: source_limits.max_columns,
      max_name_bytes: source_limits.max_name_units,
      max_nodes: size.value_nodes,
      max_depth: source_limits.max_value_depth,
      max_text_bytes: size.value_text_bytes,
    },
    declaration: {
      max_bytes: size.declaration_bytes,
      max_nodes: size.declaration_nodes,
      max_depth: size.response_depth,
      max_views: 1,
      max_fields: source_limits.max_columns,
    },
    max_contract_pairs: source_limits.max_contract_pairs,
    max_request_bytes: size.request_bytes,
  })
}

///|
pub fn kintone_source_selected_files(
  profile : @local.InstalledHttpSourceProfile,
) -> Result[Array[String], @local.InstalledHttpSourceInstallationIssue] {
  kintone_source_read_profile(profile).map(profile => [profile.metadata_path])
}
