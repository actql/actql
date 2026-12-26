///|
#derive(Eq, Debug)
pub(all) enum NativeSignatureIssue {
  UnsupportedTarget
  InvalidInput
  LibraryLoad(String)
  InvalidPublicKey(String)
  InvalidPrivateKey(String)
  UnsupportedKey(String)
  Verification(String)
  Signing(String)
  CleanupPending
  CloseUnconfirmed(String)
}

///|
/// The installed environment supplies its synchronous cryptographic operations.
/// Admitting these capabilities never generates a key or grants signing access.
pub(all) struct LocalCryptoPrimitives {
  random : (Int32) -> Result[Bytes, NativeSignatureIssue]
  equal_tag : (Bytes, Bytes) -> Result[Bool, NativeSignatureIssue]
  verify_ed25519 : ((String, Bytes, Bytes) -> Result[Bool, NativeSignatureIssue])?
  ed25519_public_key_raw32 : ((String) -> Result[Bytes, NativeSignatureIssue])?
  generate_ed25519_private_pem : (() -> Result[Bytes, NativeSignatureIssue])?
  sign_original_ed25519 : ((Bytes, Bytes, Bytes) -> Result[
    Bytes,
    NativeSignatureIssue,
  ])?
  project_original_ed25519 : ((Bytes) -> Result[Bytes, NativeSignatureIssue])?
  private_cipher : ((Bytes, Bytes, Bytes, Bool) -> Result[
    Bytes,
    NativePrivateEvidenceIssue,
  ])?
}

///|
/// Synchronous Web Crypto operations borrowed by the Workerd Host.
/// Absence or failure of a primitive is not a negative tag comparison.
pub fn workerd_crypto_primitives(
  random : (Int32) -> Bytes?,
  compare : (Bytes, Bytes) -> Bool?,
) -> LocalCryptoPrimitives {
  {
    random: count => {
      match random(count) {
        Some(bytes) => Ok(bytes)
        None => Err(Verification("secure random generation failed"))
      }
    },
    equal_tag: (left, right) => {
      match compare(left, right) {
        Some(equal) => Ok(equal)
        None => Err(Verification("secure comparison failed"))
      }
    },
    verify_ed25519: None,
    ed25519_public_key_raw32: None,
    generate_ed25519_private_pem: None,
    sign_original_ed25519: None,
    project_original_ed25519: None,
    private_cipher: None,
  }
}

///|
/// Open crypto from the caller's supplied primitives where supported.
pub fn bind_local_crypto(
  primitives : LocalCryptoPrimitives,
) -> Result[Library, NativeSignatureIssue] {
  bind_local_crypto_backend(primitives)
}

///|
/// Both ready and partial receivers remain with the same installed owner until
/// explicit component and module retirement. This is not an installed profile.
pub(all) enum NativeCryptoComponentAcquisition {
  ReadyCryptoComponent(OriginalCryptoComponent)
  PendingCryptoComponent(OriginalCryptoComponent, NativeSignatureIssue)
}

///|
/// A partial Library retains its own component borrow and cleanup receiver.
pub(all) enum NativeCryptoLibraryAcquisition {
  ReadyCryptoLibrary(Library)
  PendingCryptoLibrary(Library, NativeSignatureIssue)
}
