///|
/// Adapt the native saved response to the shared exact HTTP response framing.
pub fn effect_response_record_metadata(
  response : NativeEffectSavedResponse,
  max_body_bytes : Int64,
) -> Bytes? {
  @effect.effect_response_record_metadata(
    response.credential_use_cid,
    response.status_code,
    response.body,
    max_body_bytes,
  )
}

///|
/// Validate the same physical record without copying its payload or granting
/// evidence access. Storage callers retain the original bytes and budget.
pub fn effect_response_record_fields(
  metadata : Bytes,
  body : Bytes,
  max_body_bytes : Int64,
) -> (String, Int32)? {
  guard max_body_bytes >= 0L && body.length().to_int64() <= max_body_bytes else {
    return None
  }
  @effect.effect_response_record_fields(metadata, body, max_body_bytes)
}
