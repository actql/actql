///|
/// Choose an opaque generation before writing its original payload record.
/// Both backends hash the same 32 random bytes and use the same CID spelling.
pub fn[Failure] generate_local_opaque_cid(
  random_bytes : (Int32) -> Result[Bytes, Failure],
  sha256_hex : (Bytes) -> Result[String, Failure],
) -> Result[String, Failure] {
  random_bytes(32).bind(sha256_hex).map(hex => "sha256:" + hex)
}
