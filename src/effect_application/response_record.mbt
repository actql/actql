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
pub struct EffectResponseRecordMetadata {
  credential_use_cid : String
  status_code : Int32
  body_sha256 : String
}

///|
pub fn prepare_effect_response_record_metadata(
  credential_use_cid : String,
  status_code : Int32,
  body : Bytes,
  max_body_bytes : Int64,
) -> EffectResponseRecordMetadata? {
  guard max_body_bytes >= 0L &&
    body.length().to_int64() <= max_body_bytes &&
    effect_response_coordinates_valid(credential_use_cid, status_code) else {
    return None
  }
  Some({ credential_use_cid, status_code, body_sha256: @sha.hex(body), })
}

///|
pub fn EffectResponseRecordMetadata::wire(self : Self) -> Bytes {
  @utf8.encode(
    self.credential_use_cid +
    "\n" +
    self.status_code.to_string() +
    "\n" +
    self.body_sha256,
  )
}

///|
/// Encode the original response metadata with an exact payload digest.
pub fn effect_response_record_metadata(
  credential_use_cid : String,
  status_code : Int32,
  body : Bytes,
  max_body_bytes : Int64,
) -> Bytes? {
  prepare_effect_response_record_metadata(
    credential_use_cid, status_code, body, max_body_bytes,
  ).map(value => value.wire())
}

///|
/// Decode the exact response header before selecting its original body.
pub fn decode_effect_response_record_metadata(
  metadata : Bytes,
) -> EffectResponseRecordMetadata? {
  guard metadata.length() == 140 else { return None }
  let text = @utf8.decode(metadata) catch { _ => return None }
  let parts = text.split("\n").map(value => value.to_owned()).to_array()
  guard parts.length() == 3 else { return None }
  let status = @string.parse_int(parts[1]) catch { _ => return None }
  guard effect_response_coordinates_valid(parts[0], status) &&
    status.to_string() == parts[1] &&
    effect_cid_valid("sha256:" + parts[2]) else {
    return None
  }
  Some({
    credential_use_cid: parts[0],
    status_code: status,
    body_sha256: parts[2],
  })
}

///|
pub fn EffectResponseRecordMetadata::matches_body(
  self : Self,
  body : Bytes,
  max_body_bytes : Int64,
) -> Bool {
  body.length().to_int64() <= max_body_bytes &&
  @sha.hex(body) == self.body_sha256
}

///|
/// Check the retained metadata against the original payload bytes.
pub fn effect_response_record_fields(
  metadata : Bytes,
  body : Bytes,
  max_body_bytes : Int64,
) -> (String, Int32)? {
  guard decode_effect_response_record_metadata(metadata) is Some(original) &&
    original.matches_body(body, max_body_bytes) else {
    return None
  }
  Some((original.credential_use_cid, original.status_code))
}
