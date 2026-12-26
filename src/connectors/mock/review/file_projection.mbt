///|
// Admit one bounded canonical request. DELETE uses the same five original
// identity/guard fields without an authored value. Callers fund construction.
pub fn file_preview_request_wire(
  binding : String,
  mapping : String,
  target : Json,
  value : Json,
  before : Json,
  version : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  deleting~ : Bool = false,
  inserting~ : Bool = false,
) -> Result[String, Unit] {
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
    return Err(())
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
    max_nodes,
    max_depth,
    max_bytes,
    data_keys=true,
  ) catch {
    _ => return Err(())
  }
  guard @canonical.object_field(root, "target") is Some(original_target) &&
    @canonical.object_field(root, "binding")
    is Some(@canonical.String(original_binding)) &&
    @canonical.object_field(root, "mapping")
    is Some(@canonical.String(original_mapping)) else {
    return Err(())
  }
  let original_value = @canonical.object_field(root, "value")
  if inserting {
    guard original_value is Some(value) else { return Err(()) }
    return file_insert_request_wire(
      original_binding,
      original_mapping,
      "",
      value,
      max_bytes,
      max_nodes,
      max_depth,
      ordered_target=Some(original_target),
    )
  }
  guard @canonical.object_field(root, "before") is Some(original_before) &&
    @canonical.object_field(root, "version")
    is Some(@canonical.String(original_version)) else {
    return Err(())
  }
  if deleting != (original_value is None) {
    return Err(())
  }
  file_request_wire(
    original_binding, original_mapping, original_target, original_value, original_before,
    original_version, max_bytes, max_nodes, max_depth,
  )
}

///|
// Pure prepared DATA only. The caller matches the SAME actual physical ACK
// before recording it; this template grants no outcome or published Result.
pub fn file_outcome_wire(
  identity : String,
  ordered_identity : @canonical.CanonicalValue?,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> String? {
  try {
    let writer = match ordered_identity {
      None => @encode.writer(max_bytes, 8, 3)
      Some(@canonical.Array(_)) =>
        @encode.writer(max_bytes, max_nodes, max_depth)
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
