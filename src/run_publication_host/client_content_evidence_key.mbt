///|
pub(all) enum ClientContentKeySource {
  SuppliedContentKey(Bytes)
  CreateContentKey
  ReopenContentKey
}

///|
pub(all) enum ClientContentKeyFile {
  ContentKeyBinding
  ContentKeyMaterial
}

///|
/// File creation commits exclusively in the Host's original private directory.
/// Read returns at most one byte past the limit so the caller can detect excess.
pub(all) struct ClientContentKeyFiles[Cause] {
  random : () -> Result[Bytes, Cause]
  read : (ClientContentKeyFile, Int32) -> Result[Bytes, Cause]
  create : (ClientContentKeyFile, Bytes) -> Result[Unit, Cause]
}

///|
pub(all) enum ClientContentKeyIssue[Cause] {
  ContentKeyFileFailure(Cause)
  ContentKeyChanged
  ContentKeySize
}

///|
/// Reopen checks the logical Store binding before reading the recorded key.
/// Supplied configuration and a mock's configured key use the same input.
pub fn[E] select_client_content_evidence_key(
  store : ClientPublicationLogicalStoreBinding,
  source : ClientContentKeySource,
  files : ClientContentKeyFiles[E],
) -> Result[Bytes, ClientContentKeyIssue[E]] {
  let binding = @utf8.encode("sha256:" + @sha.hex(@utf8.encode(store.wire())))
  let original = match source {
    SuppliedContentKey(key) => Ok(key)
    CreateContentKey => (files.random)()
    ReopenContentKey => {
      let saved = match (files.read)(ContentKeyBinding, binding.length()) {
        Ok(saved) => saved
        Err(cause) => return Err(ContentKeyFileFailure(cause))
      }
      guard saved == binding else { return Err(ContentKeyChanged) }
      (files.read)(ContentKeyMaterial, 32)
    }
  }
  let key = match original {
    Ok(key) => key
    Err(cause) => return Err(ContentKeyFileFailure(cause))
  }
  guard key.length() == 32 else { return Err(ContentKeySize) }
  if source is CreateContentKey {
    // A durable key is the last step once the Store binding is in place.
    (files.create)(ContentKeyBinding, binding)
    .bind(_ => (files.create)(ContentKeyMaterial, key))
    .map_err(cause => ContentKeyFileFailure(cause))
    .map(_ => key)
  } else {
    Ok(key)
  }
}
