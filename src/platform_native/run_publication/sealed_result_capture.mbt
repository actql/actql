///|
const CAPTURE_REPLAY_CHUNK_BYTES = 65536

///|
/// Every value is bounded by its observed maximum in the exact checked
/// export. Six ASCII bytes per UTF-16 unit bound JSON field-name escapes.
fn sealed_capture_row_bound(
  output : @publication_host.PublicationOutputExport,
  fields : Array[String],
  bytes : Int64,
) -> Int32? {
  guard output.fixed_measurement() is Ok(measured) &&
    measured.column_max_value_bytes.length() == fields.length() else {
    return None
  }
  let mut bound = 2L
  for index, field in fields {
    bound += 4L +
      field.length().to_int64() * 6L +
      measured.column_max_value_bytes[index].to_int64()
    if bound >= bytes {
      return Some(bytes.to_int())
    }
  }
  Some(bound.to_int())
}
