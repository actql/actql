///|
// Admit one bounded canonical request. DELETE uses the same five original
// identity/guard fields without an authored value. Callers fund construction.
pub fn native_mock_effect_file_request_wire(
  binding : String,
  mapping : String,
  target : Json,
  value : Json,
  before : Json,
  version : String,
  deleting~ : Bool = false,
  inserting~ : Bool = false,
) -> Result[String, @rows.RowHostIssue] {
  if (deleting && !(value is Null)) ||
    (
      inserting &&
      (
        deleting ||
        !version.is_empty() ||
        !(before is Null) ||
        !(target is Array(_)) ||
        !(value is Object(_))
      )
    ) {
    return Err(@rows.RowHostIssue::InvalidSpecification)
  }
  let request : Json = {
    "binding": Json::string(binding),
    "mapping": Json::string(mapping),
    "target": target,
    "value": value,
    "version": Json::string(version),
    "before": before,
  }
  if deleting && request is Object(fields) {
    ignore(fields.remove("value"))
  }
  if inserting && request is Object(fields) {
    ignore(fields.remove("before"))
    ignore(fields.remove("version"))
  }
  // Preserve the combined admission limits and normalization.
  let root = @canonical.from_json(
    request,
    local_project_mock_relation_wire_nodes,
    local_project_mock_relation_wire_depth,
    local_project_mock_relation_wire_bytes,
    data_keys=true,
  ) catch {
    _ => return Err(@rows.RowHostIssue::InvalidSpecification)
  }
  guard @canonical.object_field(root, "target") is Some(original_target) &&
    @canonical.object_field(root, "binding")
    is Some(@canonical.String(original_binding)) &&
    @canonical.object_field(root, "mapping")
    is Some(@canonical.String(original_mapping)) else {
    return Err(@rows.RowHostIssue::InvalidSpecification)
  }
  let original_value = @canonical.object_field(root, "value")
  if inserting {
    guard original_value is Some(value) else {
      return Err(@rows.RowHostIssue::InvalidSpecification)
    }
    return native_local_effect_file_insert_request_wire(
      original_binding,
      original_mapping,
      "",
      value,
      local_project_mock_relation_wire_bytes,
      local_project_mock_relation_wire_nodes,
      local_project_mock_relation_wire_depth,
      ordered_target=Some(original_target),
    ).map_err(_ => @rows.RowHostIssue::InvalidSpecification)
  }
  guard @canonical.object_field(root, "before") is Some(original_before) &&
    @canonical.object_field(root, "version")
    is Some(@canonical.String(original_version)) else {
    return Err(@rows.RowHostIssue::InvalidSpecification)
  }
  if deleting != (original_value is None) {
    return Err(@rows.RowHostIssue::InvalidSpecification)
  }
  native_local_effect_file_request_wire(
    original_binding, original_mapping, original_target, original_value, original_before,
    original_version, local_project_mock_relation_wire_bytes, local_project_mock_relation_wire_nodes,
    local_project_mock_relation_wire_depth,
  ).map_err(_ => @rows.RowHostIssue::InvalidSpecification)
}

///|
// Pure prepared DATA only. The caller matches the SAME actual physical ACK
// before recording it; this template grants no outcome or published Result.
pub fn saved_effect_file_outcome_wire(
  identity : String,
  ordered_identity : @canonical.CanonicalValue?,
  limits : @rows.RowPageLimits,
) -> String? {
  try {
    let writer = match ordered_identity {
      None => @encode.writer(limits.max_bytes, 8, 3)
      Some(@canonical.Array(_)) =>
        @encode.writer(limits.max_bytes, limits.max_nodes, limits.max_depth)
      _ => return None
    }
    @encode.begin_object(writer)
    @encode.key(writer, "result")
    @encode.begin_object(writer)
    @encode.key(writer, "id")
    match ordered_identity {
      None => @encode.string_value(writer, identity)
      Some(value) => @canonical.emit_value(value, writer)
    }
    @encode.end_object(writer)
    @encode.key(writer, "state")
    @encode.string_value(writer, "applied")
    @encode.end_object(writer)
    Some(@encode.finish(writer))
  } catch {
    _ => None
  }
}
