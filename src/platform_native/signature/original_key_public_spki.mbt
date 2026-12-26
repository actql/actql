///|
/// Read through the adopted private original and return only Ed25519 public
/// SPKI. An explicit public key must match that same original. A pending
/// physical child stays with the caller until its descriptor returns.
pub fn Library::project_original_ed25519_public_spki(
  self : Self,
  key : @filesystem.PrivateFileProjection,
  expected_public_pem : String?,
  retain_pending : (() -> Bool) -> Unit,
) -> Result[String, NativeSignatureIssue] {
  let expected = match expected_public_pem {
    None => None
    Some(pem) =>
      match self.ed25519_public_key_raw32(pem) {
        Ok(raw) => Some(raw)
        Err(issue) => return Err(issue)
      }
  }
  self
  .project_original_ed25519_raw32(key, retain_pending)
  .bind(raw => {
    guard raw.length() == 32 else {
      return Err(Verification("public key projection failed"))
    }
    if expected is Some(value) && value != raw {
      return Err(
        InvalidPrivateKey("original private and public keys do not match"),
      )
    }
    Ok(ed25519_public_spki_pem(raw))
  })
}

///|
fn ed25519_public_spki_pem(raw : Bytes) -> String {
  // RFC 8410 Ed25519 SubjectPublicKeyInfo prefix followed by the 32 public bytes.
  let der = b"\x30\x2a\x30\x05\x06\x03\x2b\x65\x70\x03\x21\x00" + raw
  "-----BEGIN PUBLIC KEY-----\n" +
  @base64.encode(der) +
  "\n-----END PUBLIC KEY-----\n"
}
