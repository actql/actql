///|
/// The canonical file request has a value for UPDATE and omits it for DELETE.
/// Warm and saved callers share the writer and back it before entry.
fn file_request_wire(
  binding : String,
  mapping : String,
  target : @canonical.CanonicalValue,
  value : @canonical.CanonicalValue?,
  before : @canonical.CanonicalValue,
  version : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, Unit] {
  try {
    let writer = @encode.writer(max_bytes, max_nodes, max_depth)
    emit_file_request(writer, binding, mapping, target, value, before, version)
    Ok(@encode.finish(writer))
  } catch {
    _ => Err(())
  }
}

///|
// One protocol body for measurement and emission. Original canonical subtrees
// remain borrowed; measuring cannot issue a request, CID, grant or text body.
fn emit_file_request(
  writer : @encode.Writer,
  binding : String,
  mapping : String,
  target : @canonical.CanonicalValue,
  value : @canonical.CanonicalValue?,
  before : @canonical.CanonicalValue,
  version : String,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  @encode.key(writer, "before")
  @canonical.emit_value(before, writer)
  @encode.key(writer, "binding")
  @encode.string_value(writer, binding)
  @encode.key(writer, "mapping")
  @encode.string_value(writer, mapping)
  @encode.key(writer, "target")
  @canonical.emit_value(target, writer)
  if value is Some(fields) {
    @encode.key(writer, "value")
    @canonical.emit_value(fields, writer)
  }
  @encode.key(writer, "version")
  @encode.string_value(writer, version)
  @encode.end_object(writer)
}

///|
/// A physical insertion uses the assigned CREATE key or the ordered key
/// already bound to the approved UPSERT row. It has no old row version.
fn file_insert_request_wire(
  binding : String,
  mapping : String,
  identity : String,
  value : @canonical.CanonicalValue,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  ordered_target~ : @canonical.CanonicalValue?,
) -> Result[String, Unit] {
  guard ordered_target is None || ordered_target is Some(@canonical.Array(_)) else {
    return Err(())
  }
  try {
    let writer = @encode.writer(max_bytes, max_nodes, max_depth)
    emit_file_insert_request(
      writer, binding, mapping, identity, value, ordered_target,
    )
    Ok(@encode.finish(writer))
  } catch {
    _ => Err(())
  }
}

///|
fn emit_file_insert_request(
  writer : @encode.Writer,
  binding : String,
  mapping : String,
  identity : String,
  value : @canonical.CanonicalValue,
  ordered_target : @canonical.CanonicalValue?,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  @encode.key(writer, "binding")
  @encode.string_value(writer, binding)
  @encode.key(writer, "mapping")
  @encode.string_value(writer, mapping)
  @encode.key(writer, "target")
  match ordered_target {
    None => @encode.string_value(writer, identity)
    Some(target) => @canonical.emit_value(target, writer)
  }
  @encode.key(writer, "value")
  @canonical.emit_value(value, writer)
  @encode.end_object(writer)
}
