///|
/// The existing physical response framing is shared by original Local and
/// Site journals. Only formal identity, status and an exact byte digest are
/// framed; response data is neither parsed nor normalized. The caller checks
/// original dispatch custody and holds its existing storage transaction.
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
  @effect.effect_response_record_fields(metadata, body, max_body_bytes)
}
