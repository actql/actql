///|
fn installed_update_resource(
  document : @decode.Cursor,
  members : String,
  resource : String,
) -> @decode.ObjectView? {
  guard @decode.open_object(document) is Ok(document) &&
    @decode.lookup(document, members) is Some(cursor) &&
    @decode.array_length(cursor) is Some(count) else {
    return None
  }
  let mut selected = None
  for index in 0..<count {
    guard @decode.element_at(cursor, index) is Some(item) &&
      @decode.open_object(item) is Ok(fields) else {
      return None
    }
    if installed_update_text(fields, "resource") == Some(resource) {
      guard selected is None else { return None }
      selected = Some(fields)
    }
  }
  selected
}

///|
/// Match the signed declaration to the Mapping already checked by the Run.
pub fn registered_update_mapping_original(
  profile : @decode.Cursor,
  source : @decode.Cursor,
  mapping : @decode.Cursor,
  connector_id : String,
  resource : String,
) -> @installed_effect.InstalledLinkedEffectMapping? {
  guard installed_update_resource(profile, "writes", resource) is Some(write) &&
    installed_update_resource(source, "resources", resource) is Some(selected) &&
    installed_update_text(selected, "objectType") is Some(object_type) &&
    object_type != "." &&
    object_type != ".." &&
    installed_update_text(write, "markerProperty") is Some(marker) &&
    marker != "id" &&
    @decode.open_object(mapping) is Ok(mapping) &&
    installed_update_text(mapping, "version") == Some("hubspot/0.1") &&
    installed_update_text(mapping, "target_ref") ==
    Some("connector://" + connector_id + "/" + resource) &&
    @decode.lookup(write, "fields") is Some(fields) &&
    @decode.lookup(mapping, "writable_fields") is Some(writable) &&
    @decode.array_length(fields) is Some(count) &&
    count > 0 &&
    @decode.array_length(writable) == Some(count) else {
    return None
  }
  // Installation sorts the Mapping fields. Match the signed declaration as a
  // set and reject repeated writes or a marker reused as a business property.
  let declared = []
  for index in 0..<count {
    guard @decode.element_at(fields, index).bind(value => {
        @decode.text(value).to_option()
      })
      is Some(field) &&
      field != marker &&
      field != "id" else {
      return None
    }
    declared.push(field)
  }
  declared.sort_by(@canonical.compare_utf16)
  for index, field in declared {
    let expected = @decode.element_at(writable, index).bind(value => {
      @decode.text(value).to_option()
    })
    guard (index == 0 || field != declared[index - 1]) &&
      expected == Some(field) else {
      return None
    }
  }
  Some({ resource_type: object_type, marker_field: marker, })
}

///|
pub fn registered_update_path(object_type : String) -> String {
  let path = StringBuilder()
  let hex = "0123456789ABCDEF"
  path.write_string("/crm/v3/objects/")
  for byte in @utf8.encode(object_type) {
    let n = byte.to_int()
    if (n >= 65 && n <= 90) ||
      (n >= 97 && n <= 122) ||
      (n >= 48 && n <= 57) ||
      n == 45 ||
      n == 46 ||
      n == 95 ||
      n == 126 {
      path.write_char(n.unsafe_to_char())
    } else {
      path.write_char('%')
      path.write_char(hex[n >> 4].to_int().unsafe_to_char())
      path.write_char(hex[n & 15].to_int().unsafe_to_char())
    }
  }
  path.write_string("/batch/update")
  path.to_string()
}

///|
/// Reconstruct the original logical and marked UPDATE under its adopted
/// Catalog. The caller funds the request and finalization constructors and
/// supplies the Host's actual dispatch key.
pub fn prepare_registered_update_delivery(
  mapping : @installed_effect.InstalledLinkedEffectMapping,
  execution : ExecutionMapping,
  binding : @installed_effect.InstalledEffectMutationBinding,
  site_scope : String,
  row : @installed_effect.InstalledEffectApprovedRow,
  body_limits : WriteBodyLimits,
  request_limits : RecordRequestLimits,
  response_limits : @source.ParseLimits,
) -> @installed_effect.InstalledEffectMutationDelivery? {
  guard execution.operation is Update &&
    execution.catalog.object_type == mapping.resource_type else {
    return None
  }
  let catalog = execution.catalog
  guard prepare_execution_write_body(
      execution,
      catalog,
      @utf8.encode(row.value_wire),
      request_limits.max_properties,
      body_limits,
    )
    is Ok(value) &&
    prepare_record_target(
      catalog,
      "id",
      @utf8.encode(row.selector_wire),
      body_limits,
    )
    is Ok(target) &&
    prepare_record_request_marker(
      catalog,
      mapping.marker_field,
      row.dispatch_key_cid,
      body_limits,
    )
    is Ok(marker) else {
    return None
  }
  let logical = registered_update_logical_value(
    mapping,
    binding.selection,
    binding.connector_id,
    binding.origin,
    site_scope,
    row.value_wire,
    row.selector_wire,
  )
  guard @installed_effect.installed_http_effect_value_cid(logical)
    is Some(logical_cid) &&
    prepare_marked_record_batch_request(
      catalog,
      Update,
      [{ body: value, target: Some(target), trace_id: logical_cid, }],
      marker,
      request_limits,
    )
    is Ok(batch) else {
    return None
  }
  let body = record_batch_request_body(batch)
  let saved : Map[String, Json] = {
    "logical": logical,
    "logicalCid": Json(logical_cid),
    "requestTag": Json(row.dispatch_key_cid),
    "body": Json(body),
  }
  guard @installed_effect.installed_http_effect_value_cid(Json::object(saved))
    is Some(request_cid) else {
    return None
  }
  saved["requestCid"] = Json(request_cid)
  let bytes = @utf8.encode(body)
  let saved = Json::object(saved)
  let units = saved.stringify().length()
  guard units <= 715827882 else { return None }
  let recovery_wire = try {
    let value = @identity.from_json(saved, units, units, units, data_keys=true)
    @identity.stringify_value(value, 3 * units, units, units)
  } catch {
    _ => return None
  } noraise {
    value => value
  }
  Some({
    original: { logical_cid, request_cid, body, },
    recovery_wire,
    request: {
      operation: "hubspot:objects:batch-update",
      verb: Post,
      path: registered_update_path(mapping.resource_type),
      headers: [("accept", "application/json")],
      response_headers: [],
      body: bytes,
      max_request_bytes: request_limits.max_body_bytes,
      max_response_bytes: response_limits.max_input_bytes,
    },
    project: (_, response) => {
      guard project_record_update_acknowledgement(
          batch,
          response.status,
          response.body,
          response_limits.max_input_bytes,
          response_limits.max_nodes,
          response_limits.max_depth,
          1,
        )
        is Ok(Some(id)) &&
        id == target.provider_value else {
        return None
      }
      Some({
        "state": "applied",
        "action": "updated",
        "result": { "id": Json(id) },
      })
    },
  })
}

///|
pub fn registered_update_logical_value(
  mapping : @installed_effect.InstalledLinkedEffectMapping,
  selection : @installed_effect.InstalledEffectMappingSelection,
  connector_id : String,
  origin : String,
  site_scope : String,
  value_wire : String,
  selector_wire : String,
) -> Json {
  {
    "version": "actql-installed-hubspot-update-request/0.1",
    "connectorId": Json(connector_id),
    "origin": Json(origin),
    "portalId": Json(site_scope),
    "resource": Json(selection.resource),
    "mappingRef": Json(selection.mapping_ref),
    "mappingCid": Json(selection.mapping_cid),
    "markerProperty": Json(mapping.marker_field),
    "valueWire": Json(value_wire),
    "selectorWire": Json(selector_wire),
  }
}
