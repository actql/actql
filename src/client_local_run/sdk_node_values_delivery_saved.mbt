///|
/// Observe one historical attempt in the original read-only Publication scope.
/// Its issuance evidence is checked without selecting a new clock or grant.
pub fn[E] read_local_node_values_sdk_delivery_attempt(
  saved : @host.ClientLocalSavedRunOriginal,
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  result_name : String,
  principal : String,
  purpose : String,
  attempt_id : String,
  max_results : Int32,
  read : (String, String, Int32) -> Result[@host.ClientJournalPhysicalRow?, E],
  current : () -> Result[Unit, E],
) -> Result[String, LocalSDKReadDeliveryObservationIssue[E]] {
  match current() {
    Err(issue) => return Err(Observation(issue))
    Ok(_) => ()
  }
  guard !result_name.is_empty() && !attempt_id.is_empty() else {
    return Err(Store(Preparation(InvalidSelection)))
  }
  let (request, materials) = match
    observe_node_values_sdk_read_materials(
      saved, owner, view, result_name, max_results,
    ) {
    Err(issue) => return Err(Store(Preparation(issue)))
    Ok(value) => value
  }
  let attempt_key = @publication.delivery_attempt_storage_key(attempt_id)
  let attempt_cid = match
    read(
      @publication.PUBLICATION_STORE_DELIVERY_ATTEMPT_NAMESPACE,
      attempt_key,
      71,
    ) {
    Err(issue) => return Err(Observation(issue))
    Ok(None) =>
      return current()
        .map(_ => "{\"kind\":\"not_found\"}")
        .map_err(issue => Observation(issue))
    Ok(Some(row)) if row.key == attempt_key &&
      row.revision == 0L &&
      @publication.admit_publication_store_contract_pointer(row.body)
      is Some(cid) => cid
    Ok(Some(_)) => return Err(ChangedOriginal)
  }
  let contract = (namespace_name, key) => read(namespace_name, key, 65536)
  let attempt = match
    sdk_delivery_stored_contract(
      "delivery_attempt",
      attempt_cid,
      contract,
      require_original=true,
    ) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  let grant_cid = match @publication.delivery_attempt_read_grant_cid(attempt) {
    Err(issue) => return Err(Issuance(issue))
    Ok(value) => value
  }
  let grant = match
    sdk_delivery_stored_contract(
      "result_read_grant",
      grant_cid,
      contract,
      require_original=true,
    ) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  let index = match @publication.project_public_index_read(materials.index) {
    Err(issue) => return Err(Issuance(issue))
    Ok(value) => value
  }
  let scope : @publication.DeliveryAttemptLookupScope = {
    namespace_id: index.namespace_id,
    authority_scope_cid: index.authority_scope_cid,
    run_definition_cid: index.run_definition_cid,
    principal_id: principal,
    purpose,
    result_name,
    attempt_id,
  }
  let original = match
    describe_node_values_sdk_read_original(request, materials, attempt_id) {
    Err(issue) => return Err(Store(Preparation(issue)))
    Ok(value) => value
  }
  match
    @publication.delivery_attempt_lookup_matches_evidence(
      attempt,
      grant,
      materials.manifest,
      scope,
      original.authorization.1,
      original.ceiling.1,
      original.egress.1,
    ) {
    Err(issue) => return Err(Issuance(issue))
    Ok(false) => return Err(ChangedOriginal)
    Ok(true) => ()
  }
  let (key, packet) = match local_sdk_read_evidence_packet(original) {
    Err(issue) => return Err(Store(Preparation(issue)))
    Ok(value) => value
  }
  match
    read(
      @publication.PUBLICATION_STORE_READ_EVIDENCE_NAMESPACE,
      key,
      packet.length(),
    ) {
    Err(issue) => return Err(Observation(issue))
    Ok(None) => return Err(Store(MissingEvidence))
    Ok(Some(row)) if row.key == key && row.revision == 0L && row.body == packet =>
      ()
    Ok(Some(_)) => return Err(Store(ChangedEvidence))
  }
  let (record, receipt, action) = match
    observe_sdk_delivery_continuation(
      attempt,
      grant,
      read,
      require_streaming_original=true,
    ) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  match current() {
    Err(issue) => return Err(Observation(issue))
    Ok(_) => ()
  }
  sdk_delivery_lookup_wire({ grant, attempt, record, receipt, action, })
}
