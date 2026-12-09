///|
pub fn effect_response_coordinates_valid(
  credential_use_cid : String,
  status_code : Int32,
) -> Bool {
  effect_cid_valid(credential_use_cid) &&
  status_code >= 100 &&
  status_code <= 599
}

///|
/// Encode the original response metadata with an exact payload digest.
pub fn effect_response_record_metadata(
  credential_use_cid : String,
  status_code : Int32,
  body : Bytes,
  max_body_bytes : Int64,
) -> Bytes? {
  guard max_body_bytes >= 0L &&
    body.length().to_int64() <= max_body_bytes &&
    effect_response_coordinates_valid(credential_use_cid, status_code) else {
    return None
  }
  Some(
    @utf8.encode(
      credential_use_cid +
      "\n" +
      status_code.to_string() +
      "\n" +
      @sha.hex(body),
    ),
  )
}

///|
/// Check the retained metadata against the original payload bytes.
pub fn effect_response_record_fields(
  metadata : Bytes,
  body : Bytes,
  max_body_bytes : Int64,
) -> (String, Int32)? {
  guard max_body_bytes >= 0L &&
    body.length().to_int64() <= max_body_bytes &&
    metadata.length() == 140 else {
    return None
  }
  let text = @utf8.decode(metadata) catch { _ => return None }
  let parts = text.split("\n").map(value => value.to_owned()).to_array()
  guard parts.length() == 3 else { return None }
  let status = @string.parse_int(parts[1]) catch { _ => return None }
  guard effect_response_coordinates_valid(parts[0], status) &&
    status.to_string() == parts[1] &&
    @sha.hex(body) == parts[2] else {
    return None
  }
  Some((parts[0], status))
}
