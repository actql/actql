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
/// The accepted Run supplies its contributing Source policy. The
/// validated publication already holds the exact retention body to publish.
pub fn ClientLocalNodeValuesPublicationOriginal::captured_result_retention(
  self : Self,
  rows : @publication.PublicationCommitStoreRows,
) -> Result[
  ClientJournalPhysicalMutation?,
  @publication.CommittedPublicationIssue,
] {
  guard self.retained_source is Some(prepared) else { return Ok(None) }
  guard prepared_client_publication_data_policy_cid(prepared) is Some(policy) else {
    return Err(CommittedPublicationRetention)
  }
  rows
  .captured_result_retention(selected => selected == policy)
  .map(retention => captured_result_retention_write(self.request, retention))
}

///|
/// The validated Result may use a contributor to the accepted Policy graph.
/// Retain its exact sealed contract when its policy was admitted.
pub fn ClientEffectDispatchReceiptSet::captured_result_retention(
  self : Self,
  rows : @publication.PublicationCommitStoreRows,
  fund : (ClientTaskPolicyConstructionStage) -> Bool,
) -> Result[
  ClientJournalPhysicalMutation?,
  @publication.CommittedPublicationIssue,
] {
  guard self.original.current is Some((_, (run, policy, _))) else {
    return Err(CommittedPublicationOriginal)
  }
  captured_effect_result_retention(run, policy, rows, fund)
}

///|
fn captured_effect_result_retention(
  run : ClientRunJournalEncoding,
  policy : String?,
  rows : @publication.PublicationCommitStoreRows,
  fund : (ClientTaskPolicyConstructionStage) -> Bool,
) -> Result[
  ClientJournalPhysicalMutation?,
  @publication.CommittedPublicationIssue,
] {
  if rows.effect_without_results() {
    return Ok(None)
  }
  guard run.publication_policy_originals is Some(wire) else { return Ok(None) }
  guard policy is Some(original) &&
    client_saved_run_retention(
      @utf8.encode(original),
      run.request,
      run.definition,
    )
    is Ok(accepted) &&
    read_client_run_policy_originals(wire, fund=Some(fund)) is Ok(bodies) else {
    return Err(CommittedPublicationRetention)
  }
  rows
  .captured_result_retention(selected => {
    bodies
    .iter()
    .any(body => {
      @publication.captured_effect_dependency_body_kind(body) == "data_policy" &&
      @publication.captured_effect_dependency_body_cid(body) == selected
    })
  })
  .bind(retention => {
    if @publication.result_retention_bounds_equal(accepted, retention) {
      Ok(captured_result_retention_write(run.request, retention))
    } else {
      Err(CommittedPublicationRetention)
    }
  })
}

///|
fn captured_result_retention_write(
  request : ClientRequestIdentity,
  retention : @publication.PublicationContract,
) -> ClientJournalPhysicalMutation? {
  Some({
    target: captured_result_retention_key(request),
    expected_revision: None,
    body: @publication.publication_store_contract_pointer(retention),
  })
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
