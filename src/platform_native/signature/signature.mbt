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
/// The installed environment supplies synchronous entropy and tag comparison.
/// Admitting these capabilities never generates a key or grants signing access.
pub(all) struct LocalCryptoPrimitives {
  random : (Int32) -> Result[Bytes, NativeSignatureIssue]
  equal_tag : (Bytes, Bytes) -> Result[Bool, NativeSignatureIssue]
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
