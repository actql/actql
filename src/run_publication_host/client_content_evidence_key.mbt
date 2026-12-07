///|
pub(all) enum ClientContentKeyDirectoryPlan {
  CreateContentKeyDirectory
  ReadContentKeyDirectory
  ObserveUnopenedContentKeyStore
  NoContentKeyDirectory
  RefuseContentKeyDirectory
  ConflictingContentKeyDirectory
}

///|
pub fn plan_client_content_key_directory(
  mode : String,
  root_admission : String,
  has_supplied_result_key : Bool,
  directory_exists : Bool,
  store_admission : String,
) -> ClientContentKeyDirectoryPlan {
  match
    (
      mode, directory_exists, root_admission, has_supplied_result_key, store_admission,
    ) {
    ("fresh", false, _, _, _) => CreateContentKeyDirectory
    ("fresh", true, _, _, _) => ConflictingContentKeyDirectory
    ("retained" | "publication" | "checkpoint", true, _, _, _) =>
      ReadContentKeyDirectory
    ("publication", false, "new", _, "") => ObserveUnopenedContentKeyStore
    ("publication", false, "new", _, "unopened")
    | ("checkpoint", false, "new", true, _) => CreateContentKeyDirectory
    ("publication", false, _, _, _) => NoContentKeyDirectory
    _ => RefuseContentKeyDirectory
  }
}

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
pub fn ClientContentKeyFile::filename(self : ClientContentKeyFile) -> String {
  match self {
    ContentKeyBinding => "private-evidence-binding"
    ContentKeyMaterial => "private-evidence.key"
  }
}

///|
pub(all) struct ClientContentKeyFiles[Cause] {
  random : () -> Result[Bytes, Cause]
  read : (ClientContentKeyFile, Int32) -> Result[Bytes, Cause]
  create : (ClientContentKeyFile, Bytes) -> Result[Unit, Cause]
}

///|
pub(all) enum ClientContentKeyIssue[Cause] {
  ContentKeyFileFailure(Cause)
  ContentKeyChanged
  ContentKeyMaterialChanged
  ContentKeySize
}

///|
/// One sequence for synchronous and asynchronous file ports. A failed physical
/// step ends this selection; only a fresh installation can request random bytes.
pub(all) enum ClientContentKeyStep[E] {
  ContentKeyDone(Result[Bytes, ClientContentKeyIssue[E]])
  ContentKeyRandom((Result[Bytes, E]) -> ClientContentKeyStep[E])
  ContentKeyRead(
    ClientContentKeyFile,
    Int32,
    (Result[Bytes, E]) -> ClientContentKeyStep[E],
  )
  ContentKeyCreate(
    ClientContentKeyFile,
    Bytes,
    (Result[Unit, E]) -> ClientContentKeyStep[E],
  )
}

///|
fn[T, E] content_key_step(
  result : Result[T, E],
  next : (T) -> ClientContentKeyStep[E],
) -> ClientContentKeyStep[E] {
  match result {
    Ok(value) => next(value)
    Err(cause) => ContentKeyDone(Err(ContentKeyFileFailure(cause)))
  }
}

///|
pub fn[E] plan_client_content_evidence_key(
  store : ClientPublicationLogicalStoreBinding,
  source : ClientContentKeySource,
) -> ClientContentKeyStep[E] {
  let prefix = @utf8.encode("sha256:" + @sha.hex(@utf8.encode(store.wire())))
  let size = prefix.length()
  fn key_digest(key : Bytes) {
    @utf8.encode("sha256:" + @sha.hex(key))
  }
  match source {
    SuppliedContentKey(key) =>
      ContentKeyDone(
        if key.length() == 32 {
          Ok(key)
        } else {
          Err(ContentKeySize)
        },
      )
    CreateContentKey =>
      ContentKeyRandom(random => {
        content_key_step(random, key => {
          guard key.length() == 32 else {
            return ContentKeyDone(Err(ContentKeySize))
          }
          // Publish the binding first and the key last.
          ContentKeyCreate(ContentKeyBinding, prefix + key_digest(key), binding => {
            content_key_step(binding, _ => {
              ContentKeyCreate(ContentKeyMaterial, key, material => {
                content_key_step(material, _ => ContentKeyDone(Ok(key)))
              })
            })
          })
        })
      })
    ReopenContentKey =>
      ContentKeyRead(ContentKeyBinding, 2 * size, read => {
        content_key_step(read, binding => {
          guard binding.length() == 2 * size &&
            binding[:size].to_owned() == prefix else {
            return ContentKeyDone(Err(ContentKeyChanged))
          }
          ContentKeyRead(ContentKeyMaterial, 32, material => {
            content_key_step(material, key => {
              ContentKeyDone(
                if key.length() != 32 {
                  Err(ContentKeySize)
                } else if binding[size:].to_owned() != key_digest(key) {
                  Err(ContentKeyMaterialChanged)
                } else {
                  Ok(key)
                },
              )
            })
          })
        })
      })
  }
}

///|
pub fn[E] select_client_content_evidence_key(
  store : ClientPublicationLogicalStoreBinding,
  source : ClientContentKeySource,
  files : ClientContentKeyFiles[E],
) -> Result[Bytes, ClientContentKeyIssue[E]] {
  for step = plan_client_content_evidence_key(store, source) {
    match step {
      ContentKeyDone(result) => break result
      ContentKeyRandom(next) => continue next((files.random)())
      ContentKeyRead(file, limit, next) =>
        continue next((files.read)(file, limit))
      ContentKeyCreate(file, bytes, next) =>
        continue next((files.create)(file, bytes))
    }
  }
}

///|
/// Compare the fingerprints of the already bound Store, key and adoption phase.
/// The binding contains the key digest, never key material.
pub fn client_content_store_binding(
  binding : Bytes,
  contract : Bytes,
  adopted : Bool,
) -> Bytes {
  let phase = if adopted { "adopted" } else { "pending" }
  let observed = @utf8.encode(
    "content-evidence-store:" + phase + ":sha256:" + @sha.hex(contract),
  )
  binding + @utf8.encode("sha256:" + @sha.hex(observed + binding))
}
