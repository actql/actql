///|
pub fn registered_update_transport(
  revision : String,
  operation : String,
  verb : String,
  request_headers : @http.CredentialRequestHeaders?,
  response_headers : @http.CredentialResponseHeaderNames?,
) -> Bool {
  revision == "hubspot/0.1" &&
  operation == "hubspot:objects:batch-update" &&
  verb == "POST" &&
  request_headers is Some(request) &&
  request.entries() == [("accept", "application/json")] &&
  response_headers is Some(response) &&
  response.names().is_empty()
}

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
pub fn registered_update_mapping_path(
  mapping : @installed_effect.InstalledLinkedEffectMapping,
) -> String {
  registered_update_path(mapping.resource_type)
}

///|
pub let registered_update_recovery_kind : String = "hubspot-update-requests"

///|
pub fn registered_update_recovery_rows(
  recovery : @decode.Cursor,
  binding_cid : String,
  effect_id : String,
  row_count : Int32,
) -> @decode.Cursor? {
  guard @decode.closed_object(recovery, [
      "version", "binding", "member", "requests",
    ])
    is Ok(fields) &&
    installed_update_text(fields, "version") ==
    Some("actql-installed-hubspot-update-recovery/0.1") &&
    @decode.required(fields, "binding").bind(@decode.open_object) is Ok(binding) &&
    installed_update_text(binding, "siteBindingCid") == Some(binding_cid) &&
    @decode.required(fields, "member").bind(@decode.open_object)
    is Ok(descriptor) &&
    installed_update_text(descriptor, "effectId") == Some(effect_id) &&
    installed_update_text(descriptor, "kind") == Some("update") &&
    @decode.lookup(fields, "requests") is Some(rows) &&
    @decode.array_length(rows) == Some(row_count) else {
    return None
  }
  Some(rows)
}

///|
/// Lend the original request only when it belongs to this approved row.
/// The caller authenticates the review before passing its retained wire.
pub fn bind_registered_update_request(
  mapping : @installed_effect.InstalledLinkedEffectMapping,
  request : @decode.Cursor,
  approved : @installed_effect.InstalledLinkedEffectApprovedRow,
) -> @installed_effect.InstalledLinkedEffectBoundRow? {
  guard @decode.closed_object(request, [
      "logical", "logicalCid", "requestTag", "requestCid", "body",
    ])
    is Ok(request) &&
    installed_update_text(request, "logicalCid") is Some(logical_cid) &&
    installed_update_text(request, "requestTag") ==
    Some(approved.dispatch_key_cid) &&
    installed_update_text(request, "requestCid") is Some(request_cid) &&
    installed_update_text(request, "body") is Some(body) &&
    @decode.required(request, "logical").bind(value => {
      @decode.closed_object(value, [
        "version", "connectorId", "origin", "portalId", "resource", "mappingRef",
        "mappingCid", "markerProperty", "valueWire", "selectorWire",
      ])
    })
    is Ok(logical) &&
    installed_update_text(logical, "version") ==
    Some("actql-installed-hubspot-update-request/0.1") &&
    installed_update_text(logical, "connectorId") == Some(approved.connector_id) &&
    installed_update_text(logical, "origin") == Some(approved.origin) &&
    installed_update_text(logical, "portalId") == Some(approved.site_scope) &&
    installed_update_text(logical, "resource") == Some(approved.resource) &&
    installed_update_text(logical, "mappingRef") == Some(approved.mapping_ref) &&
    installed_update_text(logical, "mappingCid") == Some(approved.mapping_cid) &&
    installed_update_text(logical, "markerProperty") ==
    Some(mapping.marker_field) &&
    installed_update_text(logical, "valueWire") == Some(approved.value_wire) &&
    installed_update_text(logical, "selectorWire") ==
    Some(approved.selector_wire) else {
    return None
  }
  Some({ logical_cid, request_cid, body, })
}
