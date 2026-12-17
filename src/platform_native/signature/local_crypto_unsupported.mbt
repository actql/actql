///|
fn bind_local_crypto_backend(
  _primitives : LocalCryptoPrimitives,
) -> Result[Library, NativeSignatureIssue] {
  Err(UnsupportedTarget)
}
