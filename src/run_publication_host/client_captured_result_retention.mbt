///|
fn captured_result_retention_key(
  request : ClientRequestIdentity,
) -> ClientJournalPhysicalKey {
  {
    namespace_name: "client_captured_result_retention",
    key: client_request_scope_cid(request),
  }
}

///|
/// Retain the envelope accepted with this exact Model Request and checked Source.
pub fn ClientLocalNodeValuesFirstWrite::model_source_retention(
  self : Self,
  prepared : PreparedClientProgram,
  request : ClientRequestIdentity,
  policy : String,
) -> @publication.PublicationContract? {
  guard self.original.infer_materials is Some(material) &&
    physical_equal(self.original.request, request) &&
    physical_equal(material.compiled.owner, prepared) &&
    prepared_client_has_checked_sources(prepared) &&
    prepared_client_publication_data_policy_cid(prepared) == Some(policy) else {
    return None
  }
  self.model_retention
}

///|
/// The admitted Task's original Request, never a caller-selected Result,
/// determines whether a retention reference must exist.
pub fn ClientLocalSavedRunOriginal::captured_result_retention_key(
  self : Self,
) -> ClientJournalPhysicalKey? {
  if self.owner_required is Some(SavedSourceOwnerRequired) ||
    self.published_captured_model ||
    (
      (
        self.published_effect_preview is Some(_) ||
        self.claimed_effect_without_checkpoint()
      ) &&
      self.original.run.publication_policy_originals is Some(_)
    ) {
    Some(captured_result_retention_key(self.original.run.request))
  } else {
    None
  }
}

///|
/// Read the CID on the same original Read. A missing reference is a refusal
/// for a captured Task; a Source-free Run doesn't read this namespace.
pub fn[E] read_client_captured_result_retention(
  target : ClientJournalPhysicalKey?,
  read : (ClientJournalPhysicalBodyTarget) -> Result[
    ClientJournalPhysicalRow?,
    E,
  ],
  changed : E,
) -> Result[String?, E] {
  guard target is Some(key) else { return Ok(None) }
  read_client_publication_store_row(
    read,
    {
      key,
      max_body_bytes: @publication.PUBLICATION_STORE_CONTRACT_POINTER_BYTES.to_int64(),
    },
    Some(0L),
    changed,
  ).bind(row => {
    guard row is Some(original) &&
      @publication.admit_publication_store_contract_pointer(original.body)
      is Some(cid) else {
      return Err(changed)
    }
    Ok(Some(cid))
  })
}
