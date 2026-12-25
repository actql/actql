///|
pub fn Library::rs256_spki_sha256(
  _self : Self,
  _pem : Bytes,
  _passphrase : Bytes,
  _maximum : Int32,
) -> Result[Bytes, NativeSignatureIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Library::sign_rs256(
  _self : Self,
  _pem : Bytes,
  _passphrase : Bytes,
  _message : Bytes,
  _maximum : Int32,
) -> Result[Bytes, NativeSignatureIssue] {
  Err(UnsupportedTarget)
}
