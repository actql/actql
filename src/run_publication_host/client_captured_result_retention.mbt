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
/// The accepted Task supplies the Run and contributing Source policy. The
/// validated publication already holds the exact retention body to publish.
pub fn ClientLocalNodeValuesFirstWrite::captured_result_retention(
  self : Self,
  rows : @publication.PublicationCommitStoreRows,
) -> Result[
  ClientJournalPhysicalMutation?,
  @publication.CommittedPublicationIssue,
] {
  guard self.original.captured_task_materials is Some(material) else {
    return Ok(None)
  }
  guard prepared_client_publication_data_policy_cid(material.compiled.owner)
    is Some(policy) else {
    return Err(CommittedPublicationRetention)
  }
  rows
  .captured_result_retention(policy)
  .map(retention => {
    Some({
      target: captured_result_retention_key(self.original.request),
      expected_revision: None,
      body: @publication.publication_store_contract_pointer(retention),
    })
  })
}

///|
/// The admitted Task's original Request, never a caller-selected Result,
/// determines whether a retention reference must exist.
pub fn ClientLocalSavedRunOriginal::captured_result_retention_key(
  self : Self,
) -> ClientJournalPhysicalKey? {
  if self.owner_required is Some(SavedSourceOwnerRequired) {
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
