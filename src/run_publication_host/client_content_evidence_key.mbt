///|
pub(all) enum ClientContentKeyDirectoryPlan {
  CreateContentKeyDirectory
  CreateContentKeyInDirectory
  ReadContentKeyDirectory
  ObserveUnopenedContentKeyStore
  NoContentKeyDirectory
  RefuseContentKeyDirectory
  ConflictingContentKeyDirectory
}

///|
/// Choose the key file plan only after the Journal has checked its pending original.
pub fn plan_client_content_evidence_startup(
  kind : String,
  pending : Bool,
  can_finish : Bool,
) -> String? {
  match (kind, pending, can_finish) {
    ("fresh", true, true) => Some("fresh")
    ("retained", true, true) => Some("recovering")
    ("retained", false, _) => Some("retained")
    _ => None
  }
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
    ("recovering", false, _, _, _) => CreateContentKeyDirectory
    ("recovering", true, _, _, "") => ObserveUnopenedContentKeyStore
    ("recovering", true, _, _, "unopened") => CreateContentKeyInDirectory
    ("recovering", true, _, _, "occupied") => ReadContentKeyDirectory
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
struct ClientContentKeySelection {
  material : Bytes
  adoption_binding : Bytes?
}

///|
pub fn ClientContentKeySelection::key(
  self : ClientContentKeySelection,
) -> Bytes {
  self.material
}

///|
pub fn ClientContentKeySelection::adoption_binding(
  self : ClientContentKeySelection,
) -> Bytes? {
  self.adoption_binding
}

///|
/// One sequence for synchronous and asynchronous file ports. A failed physical
/// step ends this selection; only a fresh installation can request random bytes.
pub(all) enum ClientContentKeyStep[E] {
  ContentKeyDone(Result[ClientContentKeySelection, ClientContentKeyIssue[E]])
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
  publication_contract? : Bytes,
) -> ClientContentKeyStep[E] {
  let store_wire = @utf8.encode(store.wire())
  let prefix = @utf8.encode("sha256:" + @sha.hex(store_wire))
  let size = prefix.length()
  let sealed_store = publication_contract.unwrap_or(store_wire)
  fn selected(
    material : Bytes,
    base : Bytes,
    pending : Bool,
  ) -> ClientContentKeySelection {
    {
      material,
      adoption_binding: if pending {
        Some(content_store_binding(base, sealed_store, adopted=true))
      } else {
        None
      },
    }
  }
  fn key_digest(key : Bytes) {
    @utf8.encode("sha256:" + @sha.hex(key))
  }
  match source {
    SuppliedContentKey(key) =>
      ContentKeyDone(
        if key.length() == 32 {
          Ok({ material: key, adoption_binding: None, })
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
          let base = prefix + key_digest(key)
          let pending = publication_contract is Some(_)
          // Publish the binding first and the key last. The separate Store
          // uses a pending binding until its physical contract is checked.
          let binding = content_store_binding(
            base,
            sealed_store,
            adopted=!pending,
          )
          ContentKeyCreate(ContentKeyBinding, binding, binding => {
            content_key_step(binding, _ => {
              ContentKeyCreate(ContentKeyMaterial, key, material => {
                content_key_step(material, _ => {
                  ContentKeyDone(Ok(selected(key, base, pending)))
                })
              })
            })
          })
        })
      })
    ReopenContentKey =>
      ContentKeyRead(ContentKeyBinding, 3 * size + 1, read => {
        content_key_step(read, binding => {
          guard binding.length() == 3 * size + 1 &&
            binding[:size].to_owned() == prefix else {
            return ContentKeyDone(Err(ContentKeyChanged))
          }
          let base = binding[:2 * size].to_owned()
          let pending = binding[2 * size] == b'P'
          guard (!pending || publication_contract is Some(_)) &&
            binding ==
            content_store_binding(base, sealed_store, adopted=!pending) else {
            return ContentKeyDone(Err(ContentKeyChanged))
          }
          ContentKeyRead(ContentKeyMaterial, 32, material => {
            content_key_step(material, key => {
              ContentKeyDone(
                if key.length() != 32 {
                  Err(ContentKeySize)
                } else if base[size:].to_owned() != key_digest(key) {
                  Err(ContentKeyMaterialChanged)
                } else {
                  Ok(selected(key, base, pending))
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
      ContentKeyDone(result) => break result.map(selection => selection.key())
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
fn content_store_binding(
  binding : Bytes,
  contract : Bytes,
  adopted~ : Bool,
) -> Bytes {
  let phase = if adopted { "A" } else { "P" }
  let observed = @utf8.encode(
    "content-evidence-store:" + phase + ":sha256:" + @sha.hex(contract),
  )
  binding + @utf8.encode(phase + "sha256:" + @sha.hex(observed + binding))
}
