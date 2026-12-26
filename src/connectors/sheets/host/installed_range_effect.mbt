///|
priv enum InstalledSheetsRangeBinding {
  Update(@catalog.RangeBinding)
  Clear(@catalog.ClearRangeBinding)
}

///|
priv struct PreparedSheetsRangeMutation {
  original : @installed_effect.InstalledEffectBoundRow
  recovery_suffix : String
  acknowledges : (@http.Response) -> Bool
}

///|
let sheets_preview_clear_marker : String = "00000000-0000-4000-8000-000000000000"

///|
fn sheets_clear_dispatch_marker(dispatch : String) -> String {
  let digest = dispatch["sha256:".length():].to_owned()
  let a = digest[:8].to_owned()
  let b = digest[8:12].to_owned()
  let c = digest[12:15].to_owned()
  let d = digest[15:18].to_owned()
  let e = digest[18:30].to_owned()
  a + "-" + b + "-4" + c + "-8" + d + "-" + e
}

///|
fn sheets_saved_clear_marker(dispatch : String, saved : String?) -> String? {
  guard saved is Some(saved) else {
    return Some(sheets_clear_dispatch_marker(dispatch))
  }
  // The signed envelope also checks the exact reconstructed request CID.
  // Recovery may lend the UUID from a request made before this codec.
  let prefix = dispatch + "/"
  let marker_start = prefix.length() + dispatch.length() + 1
  guard saved.has_prefix(prefix) &&
    saved.length() == marker_start + @catalog.clear_marker_text_units() &&
    saved[marker_start - 1] == '/' else {
    return None
  }
  Some(saved[marker_start:].to_owned())
}

///|
/// The admitted ResourceRef remains the target for both the original bounded
/// UpdateCells and the atomic values-only clear with its marker.
pub fn installed_sheets_range_codec(
  publication : @catalog.SheetsSourcePublication,
  origin : String,
  connector_id : String,
  selection : @installed_effect.InstalledEffectMappingSelection,
  binding_cid : String,
  clear : Bool,
  fund : (Int64, Int64) -> Bool,
) -> Result[
  @installed_effect.InstalledEffectMutationCodec,
  @installed_effect.InstalledHttpEffectDeclarationIssue,
] {
  guard selection.resource == "range_target" &&
    @publication.valid_contract_cid(selection.mapping_cid) &&
    @publication.valid_contract_cid(binding_cid) else {
    return Err(InvalidConfiguration)
  }
  let spreadsheet_id = publication.spreadsheet_id
  let provider_binding = publication.range_binding(origin)
  guard provider_binding is Object(fields) else {
    return Err(InvalidConfiguration)
  }
  let configuration : Json = {
    "origin": Json(origin),
    "spreadsheetId": Json(spreadsheet_id),
    "range": fields["read_grid"],
    "columns": fields["columns"],
  }
  let configuration_wire = configuration.stringify()
  guard sheets_range_installation_construction_capacity(
      @utf8.encode(configuration_wire).length(),
      publication.columns.length(),
      @utf8.encode(origin).length(),
      @utf8.encode(spreadsheet_id).length(),
    )
    is Some(installed) &&
    fund(installed.retained_bytes, installed.execution_bytes) else {
    return Err(ConfigurationCapacity)
  }
  let max_request_bytes = 300000
  let max_response_bytes = 2000000
  let row_input : @source.ParseLimits = {
    max_input_bytes: 100000,
    max_nodes: 10000,
    max_depth: 16,
  }
  let limits : @catalog.Limits = {
    max_bytes: max_response_bytes,
    max_nodes: 200000,
    max_depth: 32,
    max_cells: 6400,
  }
  let request_limits = { ..limits, max_bytes: max_request_bytes, }
  guard @catalog.range_reference(
      origin,
      spreadsheet_id,
      publication.range,
      publication.catalog_cid,
      binding_cid,
      limits,
    )
    is Ok(reference) &&
    @catalog.canonical_range_reference(reference, limits) is Ok(target_wire) else {
    return Err(InvalidConfiguration)
  }
  let binding = if clear {
    guard @catalog.admit_clear_range_binding(
        configuration_wire,
        selection.mapping_cid,
        binding_cid,
        target_wire,
        request_limits,
      )
      is Ok(binding) else {
      return Err(InvalidConfiguration)
    }
    InstalledSheetsRangeBinding::Clear(binding)
  } else {
    guard @catalog.admit_range_binding(
        configuration_wire,
        selection.mapping_cid,
        binding_cid,
        target_wire,
        request_limits,
      )
      is Ok(binding) else {
      return Err(InvalidConfiguration)
    }
    InstalledSheetsRangeBinding::Update(binding)
  }
  let metadata = match binding {
    Update(binding) => @catalog.range_construction_metadata(binding)
    Clear(binding) => @catalog.clear_range_construction_metadata(binding)
  }
  guard sheets_range_request_capacity(
      metadata,
      row_input.max_input_bytes,
      row_input.max_nodes,
      row_input.max_depth,
      clear,
    )
    is Some(request) &&
    sheets_range_response_capacity(
      max_response_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    is Some(response) &&
    @execution.execution_capacity(0L, 0L) is Some(no_target) &&
    @installed_effect.installed_opaque_collection_effect_footprint(
      "sheets",
      selection.resource,
      "sheet_range",
      publication.catalog_cid,
    )
    is Some(footprint) else {
    return Err(ConfigurationCapacity)
  }
  let operation = if clear {
    "sheets:cells:clear"
  } else {
    "sheets:cells:update"
  }
  let path = "/v4/spreadsheets/" + spreadsheet_id + ":batchUpdate"
  let prepare = fn(
    value : String,
    selector : String,
    dispatch : String?,
    saved : String?,
    reserve : (Int64, Int64) -> Bool,
  ) -> Result[
    PreparedSheetsRangeMutation,
    @installed_effect.InstalledHttpEffectDeclarationIssue,
  ] {
    guard reserve(request.retained_bytes, request.execution_bytes) else {
      return Err(ConfigurationCapacity)
    }
    match binding {
      Update(binding) => {
        guard @catalog.prepare_range_request(binding, value, selector)
          is Ok(raw) else {
          return Err(InvalidConfiguration)
        }
        let project = (response : @http.Response) => {
          @catalog.classify_append(
            response.status,
            response.body,
            spreadsheet_id,
            limits,
          )
          is Applied
        }
        let cid = @catalog.range_request_identity(raw)
        Ok({
          original: {
            logical_cid: cid,
            request_cid: cid,
            body: @catalog.range_request_body(raw),
          },
          recovery_suffix: "",
          acknowledges: project,
        })
      }
      Clear(binding) => {
        // Preview commits the exact value and target before a dispatch key
        // exists. Both sealing and recovery select the physical marker under
        // that row's original key.
        guard @catalog.prepare_clear_range_request(
            binding, value, selector, sheets_preview_clear_marker,
          )
          is Ok(preview) &&
          @catalog.clear_range_request_identity(binding, preview) is Ok(logical) else {
          return Err(InvalidConfiguration)
        }
        let marker = match dispatch {
          None => sheets_preview_clear_marker
          Some(key) => {
            guard sheets_saved_clear_marker(key, saved) is Some(marker) else {
              return Err(InvalidConfiguration)
            }
            marker
          }
        }
        let raw = if marker == sheets_preview_clear_marker {
          preview
        } else {
          guard reserve(request.retained_bytes, request.execution_bytes) else {
            return Err(ConfigurationCapacity)
          }
          guard @catalog.prepare_clear_range_request(
              binding, value, selector, marker,
            )
            is Ok(raw) else {
            return Err(InvalidConfiguration)
          }
          raw
        }
        guard @catalog.clear_range_request_identity(binding, raw) is Ok(cid) &&
          @catalog.clear_range_request_body(binding, raw) is Ok(body) else {
          return Err(InvalidConfiguration)
        }
        let project = (response : @http.Response) => {
          @catalog.classify_clear(
            response.status,
            response.body,
            spreadsheet_id,
            publication.range,
            marker,
            limits,
          )
          is Applied
        }
        Ok({
          original: { logical_cid: logical, request_cid: cid, body, },
          recovery_suffix: "/" + marker,
          acknowledges: project,
        })
      }
    }
  }
  // A clear's logical request and its marker-bearing physical request may
  // coexist during finalization.
  guard @execution.add_execution_capacity(
      request,
      if clear {
        request
      } else {
        no_target
      },
    )
    is Some(finalization) else {
    return Err(ConfigurationCapacity)
  }
  let kind = if clear {
    "sheets-clear-requests"
  } else {
    "sheets-range-requests"
  }
  let row_count = publication.range.end_row - publication.range.start_row
  let row_count_field = if clear { "cleared_rows" } else { "acknowledged_rows" }
  Ok({
    revision: "sheets/0.1",
    site_scope: spreadsheet_id,
    describe: [],
    target_read_recipes: [],
    recovery: {
      site_binding_version: "actql-installed-sheets-range-binding/0.1",
      generation_version: "actql-installed-sheets-range-generation/0.1",
      envelope_version: "actql-installed-sheets-range-request-recovery/0.1",
      kind,
      binding_fields: {
        "connectorId": Json(connector_id),
        "origin": Json(origin),
        "originalBindingCid": Json(binding_cid),
        "target": Json(target_wire),
      },
      writes: [
        {
          "resource": Json(selection.resource),
          "commandRef": Json(selection.mapping_ref),
          "commandCid": Json(selection.mapping_cid),
        },
      ],
    },
    candidate: (value, selector, reserve) => {
      prepare(value, selector, None, None, reserve).map(prepared => {
        logical_cid: prepared.original.logical_cid,
        footprint,
        checks: [],
      })
    },
    prepare: (row, reserve) => {
      guard row.connector_id == connector_id &&
        row.site_scope == spreadsheet_id &&
        row.origin == origin &&
        row.resource == selection.resource &&
        row.mapping_ref == selection.mapping_ref &&
        row.mapping_cid == selection.mapping_cid &&
        @publication.valid_contract_cid(row.dispatch_key_cid) else {
        return Err(InvalidConfiguration)
      }
      prepare(
        row.value_wire,
        row.selector_wire,
        Some(row.dispatch_key_cid),
        row.saved_request_wire,
        reserve,
      ).map(prepared => {
        let original = prepared.original
        {
          original,
          recovery_wire: row.dispatch_key_cid +
          "/" +
          original.request_cid +
          prepared.recovery_suffix,
          request: {
            operation,
            verb: Post,
            path,
            headers: [("accept", "application/json")],
            response_headers: [],
            body: @utf8.encode(original.body),
            max_request_bytes,
            max_response_bytes,
          },
          project: (_, reply) => {
            guard (prepared.acknowledges)(reply) else { return None }
            let result : Map[String, Json] = Map([
              ("spreadsheet_id", Json(spreadsheet_id)),
              ("sheet_id", Json(publication.range.sheet_id)),
              (row_count_field, Json(row_count)),
            ])
            Some({ "state": "applied", "result": Json::object(result) })
          },
        }
      })
    },
    recipe: {
      operation,
      max_rows: 100,
      max_recovery_bytes: @catalog.range_saved_recovery_wire_byte_limit(),
      row_input,
      request,
      finalization,
      target: no_target,
      writes: [
        {
          operation,
          verb: Post,
          max_request_bytes,
          max_response_bytes,
          response,
        },
      ],
    },
  })
}
