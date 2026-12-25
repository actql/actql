///|
fn gcs_content_crc32c_update(state : UInt32, bytes : BytesView) -> UInt32 {
  let mut crc = state
  for byte in bytes {
    crc = crc ^ byte.to_uint()
    for _ in 0..<8 {
      crc = (crc >> 1) ^ (if (crc & 1) == 1 { 0x82f63b78 } else { 0 })
    }
  }
  crc
}

///|
fn gcs_content_crc32c_text(state : UInt32) -> String {
  let crc = state ^ 0xffffffff
  @base64.encode(
    Bytes::makei(4, index => (crc >> (24 - 8 * index)).to_byte()).exact_view(),
  )
}

///|
pub(all) enum GcsStoredContentIssue[Cause] {
  SizeMismatch
  DigestMismatch
  Interrupted
  VerificationCharge(Cause)
}

///|
/// Validate the same raw stored bytes selected by the original Metadata.
/// The caller accounts each chunk and checks the Run's current fence before
/// capture. CRC32C and optional MD5 are provider integrity checks. SHA-256
/// supplies the existing content identity.
pub async fn[Cause] verify_gcs_stored_content(
  metadata : GcsContentMetadata,
  body : Bytes,
  charge : (Int32) -> Result[Unit, Cause],
  current : () -> Bool,
  yield_turn : async () -> Bool noraise,
) -> Result[String, GcsStoredContentIssue[Cause]] noraise {
  let size = body.length()
  guard size.to_int64() == metadata.size_bytes else { return Err(SizeMismatch) }
  let sha = @crypto.SHA256::new()
  let md5 = metadata.md5.map(_ => @crypto.MD5::new())
  let mut crc : UInt32 = 0xffffffff
  let mut offset = 0
  while offset < size {
    guard current() else { return Err(Interrupted) }
    let count = Int32::min(4096, size - offset)
    match charge(count) {
      Ok(_) => ()
      Err(issue) => return Err(VerificationCharge(issue))
    }
    let bytes = body[offset:offset + count]
    crc = gcs_content_crc32c_update(crc, bytes)
    sha.update(bytes)
    if md5 is Some(original) {
      original.update(bytes)
    }
    offset += count
    guard yield_turn() else { return Err(Interrupted) }
  }
  guard current() else { return Err(Interrupted) }
  guard gcs_content_crc32c_text(crc) == metadata.crc32c else {
    return Err(DigestMismatch)
  }
  if metadata.md5 is Some(expected) && md5 is Some(original) {
    let digest = original.finalize()
    let bytes = Bytes::makei(digest.length(), index => digest[index])
    guard @base64.encode(bytes.exact_view()) == expected else {
      return Err(DigestMismatch)
    }
  }
  Ok("sha256:" + @crypto.bytes_to_hex_string(sha.finalize()))
}
