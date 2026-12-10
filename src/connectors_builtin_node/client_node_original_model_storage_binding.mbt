///|
pub struct ClientNodeOriginalModelStorageBinding {
  files : ClientNodeModelEvidenceFiles
  generation_cid : String
  contract : String
  evidence : @publication.RunEvidenceValue
}

///|
fn original_model_store_authority() -> String {
  "sha256:" + @sha.hex(b"actql-local-host-continuation-store/0.1")
}

///|
fn original_model_store_contract_wire() -> String {
  @publication.model_original_storage_contract_wire(
    original_model_store_authority(),
  ).unwrap()
}

///|
fn matches_original_model_store_contract(
  files : ClientNodeModelEvidenceFiles,
  contract : Bytes,
) -> Bool {
  let fd = node_open_model_evidence_file(
    node_content_path(files.root, "store.json"),
  )
  defer node_content_close(fd)
  read_model_evidence_file_exact(
    fd,
    contract.length(),
    node_publication_coded_error("PublicationStoreAuthorityMismatch"),
  ) ==
  contract
}

///|
/// Observe the original continuation Store using the combined Journal's
/// owner. Fresh adoption writes the same immutable contract as the old Store.
/// Only the digest of the already selected Checkpoint key is retained.
#export_name("clientBindNodeOriginalModelStorage")
pub fn client_bind_node_original_model_storage(
  files : ClientNodeModelEvidenceFiles,
  checkpoint_key : Bytes,
  max_wire_bytes : Int64,
  current : () -> Unit,
) -> Result[ClientNodeOriginalModelStorageBinding, @node_journal.HostError] {
  let unavailable = node_publication_coded_error(
    "PublicationStoreAuthorityMismatch",
  )
  guard files.layout is OriginalModelStateFiles &&
    !(files.state is EvidenceFilesCleanupPending) &&
    checkpoint_key.length() == 32 else {
    return Err(unavailable)
  }
  let authority = original_model_store_authority()
  let generation_cid = "sha256:" + @sha.hex(checkpoint_key)
  let contract = original_model_store_contract_wire()
  let wire = @utf8.encode(contract)
  guard wire.length().to_int64() <= max_wire_bytes else {
    return Err(
      node_publication_coded_error("PublicationStoreBootstrapWireLimit"),
    )
  }
  files.journal
  .read((_, _) => {
    current()
    if files.state is EvidenceFilesUninitialized {
      files.ensure_directories()
      let fd = node_content_open(
        node_content_path(files.root, "store.json"),
        "wx",
        0o600,
      )
      {
        defer node_content_close(fd)
        sync_model_evidence_file(fd, wire, unavailable)
      }
      node_content_sync_directory(files.root)
    }
    guard matches_original_model_store_contract(files, wire) &&
      @publication.seal_model_original_storage_binding(
        authority, contract, generation_cid,
      )
      is Ok(evidence) else {
      return Err(unavailable)
    }
    Ok({ files, generation_cid, contract, evidence, })
  })
  .bind(result => result)
}

///|
/// Re-observe this binding under a new loan of the same already adopted Store.
#export_name("clientReadNodeOriginalModelStorage")
pub fn client_read_node_original_model_storage(
  binding : ClientNodeOriginalModelStorageBinding,
  files : ClientNodeModelEvidenceFiles,
  checkpoint_key : Bytes,
  current : () -> Unit,
) -> Result[@publication.RunEvidenceValue, @node_journal.HostError] {
  guard physical_equal(binding.files, files) &&
    !(files.state is EvidenceFilesCleanupPending) else {
    return Err(
      node_publication_coded_error("ForeignOriginalModelStorageBinding"),
    )
  }
  guard checkpoint_key.length() == 32 &&
    "sha256:" + @sha.hex(checkpoint_key) == binding.generation_cid else {
    return Err(node_publication_coded_error("PrivateEvidenceKeyMismatch"))
  }
  files.journal
  .read((_, _) => {
    current()
    if matches_original_model_store_contract(
        files,
        @utf8.encode(binding.contract),
      ) {
      Ok(binding.evidence)
    } else {
      Err(node_publication_coded_error("PublicationStoreAuthorityMismatch"))
    }
  })
  .bind(result => result)
}
