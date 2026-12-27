///|
#export_name("clientWorkerdCrypto")
pub fn client_workerd_crypto(
  random : (Int32) -> Bytes?,
  compare : (Bytes, Bytes) -> Bool?,
  generate : () -> Bytes?,
  project_original : (Bytes) -> Bytes?,
  project_public : (String) -> Bytes?,
  sign_original : (Bytes, Bytes, Bytes) -> Bytes?,
  verify : (String, Bytes, Bytes) -> Bool?,
) -> @local_crypto.LocalCryptoPrimitives {
  let base = @local_crypto.workerd_crypto_primitives(random, compare)
  {
    ..base,
    generate_ed25519_private_pem: Some(() => {
      match generate() {
        Some(value) => Ok(value)
        None => Err(Signing("Ed25519 key generation unavailable"))
      }
    }),
    project_original_ed25519: Some(bytes => {
      match project_original(bytes) {
        Some(value) => Ok(value)
        None => Err(InvalidPrivateKey("private key projection failed"))
      }
    }),
    ed25519_public_key_raw32: Some(pem => {
      match project_public(pem) {
        Some(value) => Ok(value)
        None => Err(InvalidPublicKey("public key projection failed"))
      }
    }),
    sign_original_ed25519: Some((bytes, expected, message) => {
      match sign_original(bytes, expected, message) {
        Some(value) => Ok(value)
        None => Err(Signing("physical signing result unavailable"))
      }
    }),
    verify_ed25519: Some((pem, message, signature) => {
      match verify(pem, message, signature) {
        Some(value) => Ok(value)
        None => Err(Verification("signature verification failed"))
      }
    }),
  }
}
