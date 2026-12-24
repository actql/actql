// The existing Sheets identity domains, moved without changing their bytes.
// These are provider request identities, never approval or dispatch authority.

///|
#derive(Eq, Debug)
pub struct RangeFailure {
  code : String
  refusal : Issue?
}

///|
fn range_failure(code : String) -> RangeFailure {
  { code, refusal: None, }
}

///|
fn range_contract_failure(issue : Issue) -> RangeFailure {
  { code: "SheetsContractRefused", refusal: Some(issue), }
}

///|
pub fn range_failure_code(issue : RangeFailure) -> String {
  issue.code
}

///|
pub fn range_failure_refusal(issue : RangeFailure) -> Issue? {
  issue.refusal
}

///|
fn check_range_json_source(body : Bytes, limits : Limits) -> Bool {
  @source.parse_json_bytes_preserving(body, {
    max_input_bytes: limits.max_bytes,
    max_nodes: limits.max_nodes,
    max_depth: limits.max_depth,
  })
  is Ok(_)
}

///|
fn range_parse(
  wire : String,
  limits : Limits,
  code : String,
) -> Result[Json, RangeFailure] {
  // The preserving Source parser already checks UTF8, duplicate keys,
  // node count and container depth. Its decoded text occupies no more UTF8
  // bytes than the original JSON: escapes never increase that total. With
  // both decoder text limits equal to max_bytes, the discarded index below
  // used to repeat those same checks without supplying a retained Cursor.
  // Keep the original limit validation and byte refusal before parsing.
  let body = @utf8.encode(wire)
  guard check_limits(limits) is Ok(_) else { return Err(range_failure(code)) }
  // The checked Source tree stays inside this helper. Only its Boolean
  // verdict returns, before the separate native Json constructor starts.
  // No Source/index/parser frame is retained with the native Json result.
  guard body.length() <= limits.max_bytes &&
    check_range_json_source(body, limits) else {
    return Err(range_failure(code))
  }
  Ok(@json.parse(wire)) catch {
    _ => Err(range_failure(code))
  }
}

///|
fn range_canonical(
  value : Json,
  limits : Limits,
) -> Result[String, RangeFailure] {
  try {
    let value = @canonical.from_json(
      value,
      limits.max_nodes,
      limits.max_depth,
      limits.max_bytes,
      data_keys=true,
    )
    Ok(
      @canonical.stringify_value(
        value,
        limits.max_bytes,
        limits.max_nodes,
        limits.max_depth,
      ),
    )
  } catch {
    _ => Err(range_failure("SheetsRangeRecoveryMismatch"))
  }
}

///|
// Host configuration identity historically uses NFC for both keys and values,
// without newline conversion. Payload canonicalization above preserves data.
fn range_configuration_value(value : Json) -> Result[Json, RangeFailure] {
  match value {
    String(value) =>
      match @text.normalize_nfc(value) {
        Ok(value) => Ok(Json(value))
        Err(_) => Err(range_failure("InvalidCanonicalText"))
      }
    Array(values) => {
      let output = []
      for value in values {
        match range_configuration_value(value) {
          Ok(value) => output.push(value)
          Err(issue) => return Err(issue)
        }
      }
      Ok(Json::array(output))
    }
    Object(fields) => {
      let output : Map[String, Json] = Map([])
      for key, value in fields {
        let key = match @text.normalize_nfc(key) {
          Ok(value) => value
          Err(_) => return Err(range_failure("InvalidCanonicalText"))
        }
        match range_configuration_value(value) {
          Ok(value) => output[key] = value
          Err(issue) => return Err(issue)
        }
      }
      Ok(Json::object(output))
    }
    _ => Ok(value)
  }
}

///|
fn range_content_cid(
  value : Json,
  limits : Limits,
) -> Result[String, RangeFailure] {
  let normalized = match range_configuration_value(value) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match range_canonical(normalized, limits) {
    Ok(wire) => Ok("sha256:" + @sha.hex(@utf8.encode(wire)))
    Err(issue) => Err(issue)
  }
}

///|
fn range_json_value(range : GridRange) -> Json {
  {
    "sheetId": Json(range.sheet_id),
    "startRow": Json(range.start_row),
    "endRow": Json(range.end_row),
    "startColumn": Json(range.start_column),
    "endColumn": Json(range.end_column),
  }
}

///|
pub fn range_source_account_context(
  root : String,
  principal : String,
  limits : Limits,
) -> Result[String, RangeFailure] {
  range_content_cid(
    {
      "version": "actql-installed-row-source-context/0.1",
      "root": Json(root),
      "principalId": Json(principal),
      "connectorRegistration": "sheets",
    },
    limits,
  )
}

///|
pub fn range_site_binding_cid(
  context_cid : String,
  binding : Json,
  site_key : String,
  site_generation : Int32,
  namespace_id : String,
  environment : String,
  authority : String,
  key_id : String,
  limits : Limits,
) -> Result[String, RangeFailure] {
  range_content_cid(
    {
      "version": "actql-installed-sheets-binding/0.1",
      "context_cid": Json(context_cid),
      "binding": binding,
      "site_key": Json(site_key),
      "site_generation": Json(site_generation),
      "namespace_id": Json(namespace_id),
      "environment": Json(environment),
      "credential_authority_id": Json(authority),
      "credential_key_id": Json(key_id),
    },
    limits,
  )
}

///|
pub fn range_site_binding_wire_cid(
  context_cid : String,
  binding_wire : String,
  site_key : String,
  site_generation : Int32,
  namespace_id : String,
  environment : String,
  authority : String,
  key_id : String,
  limits : Limits,
) -> Result[String, RangeFailure] {
  range_parse(binding_wire, limits, "InvalidInstalledSheetsSite").bind(binding => {
    range_site_binding_cid(
      context_cid, binding, site_key, site_generation, namespace_id, environment,
      authority, key_id, limits,
    )
  })
}

///|
pub fn SheetsSourcePublication::range_binding(
  self : Self,
  origin : String,
) -> Json {
  {
    "api_origin": Json(origin),
    "spreadsheet_id": Json(self.spreadsheet_id),
    "read_grid": range_json_value(self.range),
    "append_sheet_id": Json(self.append_sheet_id),
    "columns": range_columns_json(self.columns),
  }
}

///|
pub fn canonical_range_reference(
  value : Json,
  limits : Limits,
) -> Result[String, RangeFailure] {
  range_canonical(value, limits)
}

///|
fn range_provider_identity_document(
  origin : String,
  spreadsheet_id : String,
) -> Json {
  {
    "version": "actql-sheets-provider/0.1",
    "api_origin": Json(origin),
    "spreadsheet_id": Json(spreadsheet_id),
  }
}

///|
fn range_identity_document(range : GridRange) -> Json {
  { "version": "actql-sheets-range/0.1", "range": range_json_value(range) }
}

///|
fn range_reference_document(
  provider_cid : String,
  identity_cid : String,
  catalog_cid : String,
  binding_cid : String,
) -> Json {
  {
    "$actql_ref": "resource",
    "version": "actql-resource-ref/0.1",
    "provider_namespace": "sheets",
    "resource_kind": "sheet_range",
    "provider_identity_cid": Json(provider_cid),
    "identity_cid": Json(identity_cid),
    "authority_scope_cid": Json(binding_cid),
    "boundary_cid": Json(catalog_cid),
  }
}

///|
pub fn range_reference(
  origin : String,
  spreadsheet_id : String,
  range : GridRange,
  catalog_cid : String,
  binding_cid : String,
  limits : Limits,
) -> Result[Json, RangeFailure] {
  let provider_cid = match
    range_content_cid(
      range_provider_identity_document(origin, spreadsheet_id),
      limits,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let identity_cid = match
    range_content_cid(range_identity_document(range), limits) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok(
    range_reference_document(
      provider_cid, identity_cid, catalog_cid, binding_cid,
    ),
  )
}

///|
fn range_request_cid(
  origin : String,
  path : String,
  body : String,
  target : String,
) -> Result[String, RangeFailure] {
  framed_request_identity(
    ["actql-sheets-update-request/0.1", origin, "POST", path, body, target],
    "InvalidSheetsUpdateBinding",
  )
}

///|
pub fn append_request_identity(
  origin : String,
  path : String,
  body : String,
) -> Result[String, RangeFailure] {
  framed_request_identity(
    ["actql-sheets-append-request/0.1", origin, "POST", path, body],
    "InvalidSheetsAppendBinding",
  )
}

///|
fn framed_request_identity(
  parts : Array[String],
  failure_code : String,
) -> Result[String, RangeFailure] {
  let hash = @sha.hasher()
  try {
    for part in parts {
      let bytes = @utf8.encode(part)
      @sha.update(hash, @utf8.encode(bytes.length().to_string() + ":"))
      @sha.update(hash, bytes)
    }
    Ok("sha256:" + @sha.finish_hex(hash))
  } catch {
    _ => Err(range_failure(failure_code))
  }
}
