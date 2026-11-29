///|
pub fn begin_row_file_listing_envelope(
  writer : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  @encode.key(writer, "items")
  @encode.begin_array(writer)
}

///|
/// Write one original item into the caller's funded page writer. The numeric
/// and timestamp projections remain part of the current listing schema. The
/// exact signed-64 size remains text on the wire even when it is too large for
/// JSON number projection. The original receiver still admits every field.
pub fn emit_row_file_listing_item(
  writer : @encode.Writer,
  resource : @admitted.ReferenceValue,
  version~ : String,
  name~ : String,
  path~ : String?,
  media_type~ : String,
  metadata? : (Int64, String)? = None,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  @encode.key(writer, "resource")
  @identity.emit_value(resource.envelope, writer)
  @encode.key(writer, "version")
  @encode.string_value(writer, version)
  @encode.key(writer, "name")
  @encode.string_value(writer, name)
  @encode.key(writer, "path")
  match path {
    Some(path) => @encode.string_value(writer, path)
    None => @encode.null_value(writer)
  }
  if metadata is Some((size, timestamp)) {
    if size < 0L {
      raise @encode.InvalidNumber
    }
    @encode.key(writer, "size")
    @encode.string_value(writer, size.to_string())
    @encode.key(writer, "modified_time")
    @encode.string_value(writer, timestamp)
  }
  @encode.key(writer, "media_type")
  @encode.string_value(writer, media_type)
  @encode.key(writer, "size_bytes")
  match metadata {
    Some((size, _)) if size <= 9007199254740991L =>
      @encode.decimal_number_value(writer, size.to_string())
    _ => @encode.null_value(writer)
  }
  @encode.key(writer, "modified_at")
  match metadata {
    Some((_, timestamp)) => @encode.string_value(writer, timestamp)
    None => @encode.null_value(writer)
  }
  @encode.end_object(writer)
}

///|
/// Complete the ordinary listing envelope. Non-final pages name the next
/// request; the same RowRun verifies token identity, progress and charges.
pub fn end_row_file_listing_envelope(
  writer : @encode.Writer,
  request : String?,
  next : String?,
) -> Unit raise @encode.EncodeFailure {
  @encode.end_array(writer)
  @encode.key(writer, "request_token")
  match request {
    Some(token) => @encode.string_value(writer, token)
    None => @encode.null_value(writer)
  }
  @encode.key(writer, "next_token")
  match next {
    Some(token) => @encode.string_value(writer, token)
    None => @encode.null_value(writer)
  }
  @encode.end_object(writer)
}
