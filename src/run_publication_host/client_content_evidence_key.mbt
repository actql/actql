///|
pub(all) enum ClientContentKeySource {
  SuppliedContentKey(Bytes)
  CreateContentKey
  ReopenContentKey
}

///|
pub(all) enum ClientContentKeyFile {
  ContentKeyIntent
  ContentKeyMaterial
  ContentKeyAdoption
}

///|
/// File creation commits exclusively in the Host's original private directory.
pub(all) struct ClientContentKeyFiles[Cause] {
  random : () -> Result[Bytes, Cause]
  read : (ClientContentKeyFile, Int32) -> Result[Bytes, Cause]
  create : (ClientContentKeyFile, Bytes) -> Result[Unit, Cause]
}

///|
pub(all) enum ClientContentKeyIssue[Cause] {
  ContentKeyFileFailure(Cause)
  ContentKeyChanged
  ContentKeyEncoding
}

///|
fn[E] client_content_key_record(
  fields : ArrayView[(String, String)],
) -> Result[Bytes, ClientContentKeyIssue[E]] {
  try {
    let writer = @encode.writer(4096, 16, 2)
    @encode.begin_object(writer)
    for field in fields {
      let (name, value) = field
      @encode.key(writer, name)
      @encode.string_value(writer, value)
    }
    @encode.end_object(writer)
    Ok(@utf8.encode(@encode.finish(writer)))
  } catch {
    _ => Err(ContentKeyEncoding)
  }
}

///|
fn[E] client_content_key_records(
  store : ClientPublicationLogicalStoreBinding,
  key : Bytes,
) -> Result[(Bytes, Bytes), ClientContentKeyIssue[E]] {
  let key_id = "sha256:" + @sha.hex(key)
  let binding = "sha256:" + @sha.hex(@utf8.encode(store.wire()))
  client_content_key_record([
    ("purpose", "local-private-evidence"),
    ("storeBindingCid", binding),
    ("keyId", key_id),
  ]).bind(intent => {
    client_content_key_record([
      ("intentCid", "sha256:" + @sha.hex(intent)),
      ("storeBindingCid", binding),
      ("keyId", key_id),
    ]).map(adoption => (intent, adoption))
  })
}

///|
/// A reopened installation can only adopt its recorded key generation.
/// Supplied configuration and a mock's configured key use the same input.
pub fn[E] select_client_content_evidence_key(
  store : ClientPublicationLogicalStoreBinding,
  source : ClientContentKeySource,
  files : ClientContentKeyFiles[E],
) -> Result[Bytes, ClientContentKeyIssue[E]] {
  let original = match source {
    SuppliedContentKey(key) => Ok(key)
    CreateContentKey => (files.random)()
    ReopenContentKey => (files.read)(ContentKeyMaterial, 32)
  }
  let key = match original {
    Ok(key) => key
    Err(cause) => return Err(ContentKeyFileFailure(cause))
  }
  guard key.length() == 32 else { return Err(ContentKeyChanged) }
  if source is SuppliedContentKey(_) {
    return Ok(key)
  }
  client_content_key_records(store, key).bind(records => {
    let (intent, adoption) = records
    let original = if source is CreateContentKey {
      (files.create)(ContentKeyIntent, intent)
      .bind(_ => (files.create)(ContentKeyMaterial, key))
      .bind(_ => (files.create)(ContentKeyAdoption, adoption))
      .map(_ => records)
    } else {
      (files.read)(ContentKeyIntent, intent.length()).bind(saved_intent => {
        (files.read)(ContentKeyAdoption, adoption.length()).map(saved_adoption => {
          (saved_intent, saved_adoption)
        })
      })
    }
    original
    .map_err(cause => ContentKeyFileFailure(cause))
    .bind(saved => {
      if saved == records {
        Ok(key)
      } else {
        Err(ContentKeyChanged)
      }
    })
  })
}
