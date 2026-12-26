///|
let sheets_append_effect_operation : String = "sheets:cells:append"

///|
/// The adopted Sheet's one literal append. A batch acknowledgement cannot
/// establish a physical row coordinate or authorize a second append.
pub fn installed_sheets_append_codec(
  publication : @catalog.SheetsSourcePublication,
  origin : String,
  connector_id : String,
  selection : @installed_effect.InstalledEffectMappingSelection,
  max_saved_response_bytes : Int32,
) -> Result[
  @installed_effect.InstalledEffectMutationCodec,
  @installed_effect.InstalledHttpEffectDeclarationIssue,
] {
  guard max_saved_response_bytes > 0 && selection.resource == "append_rows" else {
    return Err(InvalidConfiguration)
  }
  let request_bytes = 300000
  let read_bytes = 2000000
  let response_bytes = Int32::min(max_saved_response_bytes, read_bytes)
  let nodes = 200000
  let depth = 32
  let cells = 6400
  let row_input : @installed_effect.ParseLimits = {
    max_input_bytes: 100000,
    max_nodes: 10000,
    max_depth: 16,
  }
  let spreadsheet_id = publication.spreadsheet_id
  let sheet_id = publication.append_sheet_id
  let columns = publication.columns
  let read_limits : @catalog.Limits = {
    max_bytes: read_bytes,
    max_nodes: nodes,
    max_depth: depth,
    max_cells: cells,
  }
  let request_limits = { ..read_limits, max_bytes: request_bytes, }
  let reply_limits = { ..read_limits, max_bytes: response_bytes, }
  guard sheets_append_request_construction_profile(
      @utf8.encode(publication.columns_wire()).length(),
      columns.length(),
      row_input.max_input_bytes,
      row_input.max_nodes,
      row_input.max_depth,
      request_bytes,
      response_bytes,
      nodes,
      depth,
      metadata_bytes=read_bytes,
    )
    is Some(
      [(request, _, _), (no_target, _, _), (response, _, _), (metadata, _, _)],
    ) else {
    return Err(ConfigurationCapacity)
  }
  guard @installed_effect.installed_http_effect_value_cid({
      "version": "actql-sheets-append-boundary/0.1",
      "api_origin": Json(origin),
      "spreadsheet_id": Json(spreadsheet_id),
      "sheet_id": Json(sheet_id),
    })
    is Some(boundary) &&
    @installed_effect.installed_opaque_collection_effect_footprint(
      "sheets",
      selection.resource,
      "sheet_collection",
      boundary,
    )
    is Some(footprint) else {
    return Err(InvalidConfiguration)
  }
  let (read_method, read_path, read_headers) = @catalog.range_target_http_read(
    spreadsheet_id,
  )
  let describe : @installed_effect.InstalledEffectMutationRead = {
    resource: "rows",
    role: Metadata,
    input: None,
    request: {
      operation: "sheets:grid:read",
      verb: read_method,
      path: read_path,
      headers: read_headers,
      response_headers: [],
      body: b"",
      max_request_bytes: 0,
      max_response_bytes: read_bytes,
    },
    capacity: metadata,
    project: receipt => {
      let response = receipt.response
      guard response.accepted &&
        response.status >= 200 &&
        response.status < 300 &&
        @catalog.check_target(
          response.body,
          spreadsheet_id,
          publication.range,
          sheet_id,
          columns,
          read_limits,
        )
        is Ok(_) else {
        return None
      }
      Some(Verified)
    },
  }
  let path = "/v4/spreadsheets/" + spreadsheet_id + ":batchUpdate"
  let prepare = (value : String, reserve : (Int64, Int64) -> Bool) => {
    guard reserve(request.retained_bytes, request.execution_bytes) else {
      return Err(@installed_effect.ConfigurationCapacity)
    }
    guard prepare_sheets_append_body(columns, value, sheet_id, request_limits)
      is Ok(body) &&
      @catalog.append_request_identity(origin, path, body) is Ok(cid) else {
      return Err(@installed_effect.InvalidConfiguration)
    }
    Ok((body, cid))
  }
  Ok({
    revision: "sheets/0.1",
    site_scope: spreadsheet_id,
    binding: { connector_id, origin, selection, },
    describe: [describe],
    commit_policy: SignedReview,
    target_read_recipes: [],
    recovery: {
      site_binding_version: "actql-installed-sheets-append-binding/0.1",
      generation_version: "actql-installed-sheets-append-generation/0.1",
      envelope_version: "actql-installed-sheets-append-recovery/0.1",
      kind: "sheets-append-requests",
      binding_fields: {
        "connectorId": Json(connector_id),
        "origin": Json(origin),
        "spreadsheetId": Json(spreadsheet_id),
        "sheetId": Json(sheet_id),
      },
      writes: [
        {
          "resource": Json(selection.resource),
          "mappingRef": Json(selection.mapping_ref),
          "mappingCid": Json(selection.mapping_cid),
        },
      ],
    },
    candidate: (value, _, reserve) => {
      prepare(value, reserve).map(pair => {
        logical_cid: pair.1,
        footprint,
        checks: [],
      })
    },
    prepare: (row, reserve) => {
      prepare(row.value_wire, reserve).map(pair => {
        let (body, cid) = pair
        {
          original: { logical_cid: cid, request_cid: cid, body, },
          recovery_wire: row.dispatch_key_cid + "/" + cid,
          request: {
            operation: sheets_append_effect_operation,
            verb: Post,
            path,
            headers: [("accept", "application/json")],
            response_headers: [],
            body: @utf8.encode(body),
            max_request_bytes: request_bytes,
            max_response_bytes: response_bytes,
          },
          project: (_, reply) => {
            guard @catalog.classify_append(
                reply.status,
                reply.body,
                spreadsheet_id,
                reply_limits,
              )
              is Applied else {
              return None
            }
            Some({
              "state": "applied",
              "result": {
                "spreadsheet_id": Json(spreadsheet_id),
                "sheet_id": Json(sheet_id),
                "acknowledged_rows": 1,
              },
            })
          },
        }
      })
    },
    recipe: {
      operation: sheets_append_effect_operation,
      max_rows: 100,
      max_recovery_bytes: request_bytes,
      row_input,
      request,
      finalization: request,
      target: no_target,
      writes: [
        {
          operation: sheets_append_effect_operation,
          verb: Post,
          max_request_bytes: request_bytes,
          max_response_bytes: response_bytes,
          response,
        },
      ],
    },
  })
}

///|
pub struct InstalledSheetsAppendOriginal {
  publication : @catalog.SheetsSourcePublication
  declaration : @local.RowDeclaration
  mapping : @local.RowMapping
}

///|
pub fn installed_sheets_append_sources(
  sources : @decode.Cursor,
) -> Array[@local.RowMappingSource]? {
  guard @decode.elements(sources) is Ok(entries) &&
    !entries.is_empty() &&
    entries.length() <= 64 else {
    return None
  }
  let declared : Array[@local.RowMappingSource] = Array(
    capacity=entries.length(),
  )
  for entry in entries {
    guard @decode.closed_object(entry, ["target", "field", "null_behavior"])
      is Ok(fields) &&
      @decode.nonempty_text_field(fields, "target") is Some(target) &&
      @decode.nonempty_text_field(fields, "field") is Some(field) &&
      @decode.nonempty_text_field(fields, "null_behavior") == Some("reject") else {
      return None
    }
    declared.push({ target, field, null_behavior: "reject", })
  }
  Some(declared)
}

///|
/// The published Catalog and selected Result sources determine the same
/// append Mapping used by the original Sheets publication.
pub fn restore_installed_sheets_append(
  wire : String,
  connector_id : String,
  site : @installed_effect.InstalledHttpEffectPublishedSite,
  sources : @decode.Cursor,
  fund : (Int64, Int64) -> Bool,
) -> Result[
  InstalledSheetsAppendOriginal,
  @installed_effect.InstalledHttpEffectDeclarationIssue,
] {
  guard installed_sheets_append_sources(sources) is Some(sources) else {
    return Err(InvalidConfiguration)
  }
  let publication = match
    read_installed_sheets_effect_publication(
      wire,
      connector_id,
      site.origin,
      site.fields,
      fund,
    ) {
    Ok(publication) => publication
    Err(issue) => return Err(issue)
  }
  let declaration = match
    @local.restore_installed_primitive_row_declaration(
      connector_id,
      "sheets",
      "sheets/0.1",
      publication.views(false).stringify(),
      Some(publication.catalog_cid),
      fund,
    ) {
    Ok(value) => value
    Err(Limits) => return Err(ConfigurationCapacity)
    Err(_) => return Err(InvalidConfiguration)
  }
  prepare_installed_sheets_append_mapping(
    publication, declaration, sources, fund,
  ).map(mapping => { publication, declaration, mapping, })
}

///|
fn prepare_installed_sheets_append_mapping(
  publication : @catalog.SheetsSourcePublication,
  declaration : @local.RowDeclaration,
  sources : Array[@local.RowMappingSource],
  fund : (Int64, Int64) -> Bool,
) -> Result[
  @local.RowMapping,
  @installed_effect.InstalledHttpEffectDeclarationIssue,
] {
  let columns = publication.columns.map(column => Json(column.name))
  let writes = (
    {
      "writes": [
        {
          "resource": "append_rows",
          "resource_kind": "sheet_collection",
          "primary_identity": Json::null(),
          "collection_identity": {
            "spreadsheet_id": Json(publication.spreadsheet_id),
            "sheet_id": Json(publication.append_sheet_id),
          },
          "fields": publication.columns_json(),
          "create": {
            "fields": Json::array(columns),
            "required": Json::array(columns),
            "permission": Json(sheets_append_effect_operation),
          },
        },
      ],
    } : Json).stringify()
  @local.prepare_installed_row_create_mapping(
    declaration, writes, "append_rows", sources, fund,
  ).map_err(issue => {
    match issue {
      Limits => ConfigurationCapacity
      _ => InvalidConfiguration
    }
  })
}

///|
pub fn admits_installed_sheets_append(sources : @decode.Cursor) -> Bool {
  installed_sheets_append_sources(sources) is Some(_)
}

///|
fn read_published_sheets_append(
  input : @installed_effect.InstalledHttpEffectPublishedOriginalInput,
) -> Result[
  InstalledSheetsAppendOriginal,
  @installed_effect.InstalledHttpEffectDeclarationIssue,
] {
  sheets_effect_publication_wire(input).bind(wire => {
    restore_installed_sheets_append(
      wire,
      input.connector_id,
      input.site,
      input.writes,
      input.fund,
    )
  })
}

///|
fn sheets_effect_publication_wire(
  input : @installed_effect.InstalledHttpEffectPublishedOriginalInput,
) -> Result[String, @installed_effect.InstalledHttpEffectDeclarationIssue] {
  let bytes = input.publication_bytes.length()
  guard bytes > 0 && bytes <= 1048576 else { return Err(InvalidConfiguration) }
  guard @installed_effect.preparation_representation_cost(
      @installed_effect.preparation_string_units(bytes.to_int64()),
    )
    is Some(decode_bytes) &&
    (input.fund)(0L, decode_bytes) else {
    return Err(ConfigurationCapacity)
  }
  let wire = @utf8.decode(input.publication_bytes) catch {
    _ => return Err(InvalidConfiguration)
  }
  Ok(wire)
}

///|
pub fn installed_sheets_append_declaration(
  input : @installed_effect.InstalledHttpEffectPublishedOriginalInput,
  visible : (String) -> Bool,
) -> Result[
  (@local.RowDeclaration, Array[String])?,
  @installed_effect.InstalledHttpEffectDeclarationIssue,
] {
  read_published_sheets_append(input).map(original => {
    if visible(original.mapping.resource) {
      Some((original.declaration, [original.mapping.body]))
    } else {
      None
    }
  })
}

///|
pub fn installed_sheets_append_delivery(
  input : @installed_effect.InstalledHttpEffectPublishedOriginalInput,
  _environment : @environment.WireEnvironment,
  kind : String,
  selection : @installed_effect.InstalledEffectMappingSelection,
  max_saved_response_bytes : Int32,
) -> Result[
  @installed_effect.InstalledEffectMutationCodec,
  @installed_effect.InstalledHttpEffectDeclarationIssue,
] {
  read_published_sheets_append(input).bind(original => {
    let mapping = original.mapping
    guard kind == "create" &&
      selection.resource == mapping.resource &&
      selection.mapping_ref == mapping.mapping_ref &&
      selection.mapping_cid == mapping.mapping_cid else {
      return Err(InvalidConfiguration)
    }
    installed_sheets_append_codec(
      original.publication,
      input.site.origin,
      input.connector_id,
      selection,
      max_saved_response_bytes,
    )
  })
}
