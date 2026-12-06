///|
/// Observe one historical attempt in the original read-only Publication scope.
/// Its issuance evidence is checked without selecting a new clock or grant.
fn[E] observe_local_node_values_sdk_delivery_attempt(
  saved : @host.ClientLocalSavedRunOriginal,
  original : @host.ClientCommittedResultRead,
  result_name : String,
  principal : String,
  purpose : String,
  attempt_id : String,
  read : (String, String, Int32) -> Result[@host.ClientJournalPhysicalRow?, E],
) -> Result[
  LocalSDKReadDeliveryObservation?,
  LocalSDKReadDeliveryObservationIssue[E],
] {
  guard !result_name.is_empty() && !attempt_id.is_empty() else {
    return Err(Store(Preparation(InvalidSelection)))
  }
  let (snapshot, policy, _) = saved.originals()
  let selected = original.selected.selected()
  guard @host.client_saved_submission_run_identity(snapshot)
    is Some((request, _)) &&
    selected.matches_retention(
      @host.client_local_run_policy_original_retention(policy),
    ) else {
    return Err(Store(Preparation(InvalidOriginal)))
  }
  let attempt_cid = match
    @host.read_client_publication_attempt_pointer(
      target => {
        read(
          target.key.namespace_name,
          target.key.key,
          target.max_body_bytes.to_int(),
        ).map_err(issue => {
          LocalSDKReadDeliveryObservationIssue::Observation(issue)
        })
      },
      attempt_id,
      LocalSDKReadDeliveryObservationIssue::ChangedOriginal,
    ) {
    Err(issue) => return Err(issue)
    Ok(None) => return Ok(None)
    Ok(Some(cid)) => cid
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
  let publication = original.request
  let scope : @publication.DeliveryAttemptLookupScope = {
    namespace_id: publication.namespace_id,
    authority_scope_cid: publication.authority_scope_cid,
    run_definition_cid: publication.run_definition_cid,
    principal_id: principal,
    purpose,
    result_name,
    attempt_id,
  }
  let (authorization, ceiling, egress) = match
    node_values_sdk_read_preimages(attempt_id) {
    Err(issue) => return Err(Store(Preparation(issue)))
    Ok(value) => value
  }
  match
    selected.delivery_attempt_matches_evidence(
      attempt,
      grant,
      scope,
      authorization.1,
      ceiling.1,
      egress.1,
    ) {
    Err(issue) => return Err(Issuance(issue))
    Ok(false) => return Err(ChangedOriginal)
    Ok(true) => ()
  }
  let key = @publication.delivery_attempt_storage_key(attempt_id)
  let packet = match
    encode_local_sdk_read_evidence_packet(
      request,
      authorization.0,
      ceiling.0,
      egress.0,
    ) {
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
  observe_sdk_delivery_continuation(
    attempt,
    grant,
    read,
    require_streaming_original=true,
  ).map(observed => {
    let (record, receipt, action) = observed
    Some({ grant, attempt, record, receipt, action, })
  })
}

///|
pub fn[E] read_local_node_values_sdk_delivery_attempt(
  saved : @host.ClientLocalSavedRunOriginal,
  original : @host.ClientCommittedResultRead,
  result_name : String,
  principal : String,
  purpose : String,
  attempt_id : String,
  read : (String, String, Int32) -> Result[@host.ClientJournalPhysicalRow?, E],
) -> Result[String, LocalSDKReadDeliveryObservationIssue[E]] {
  observe_local_node_values_sdk_delivery_attempt(
    saved, original, result_name, principal, purpose, attempt_id, read,
  ).bind(observed => {
    match observed {
      None => Ok("{\"kind\":\"not_found\"}")
      Some(observed) => sdk_delivery_lookup_wire(observed)
    }
  })
}

///|
/// Use the original Local grant and evidence preimages with the common START
/// plan. A retained attempt supplies its saved grant and terminal observation.
pub fn[E] prepare_local_node_values_saved_result_read(
  saved : @host.ClientLocalSavedRunOriginal,
  original : @host.ClientCommittedResultRead,
  request : @host.ClientSavedResultReadRequest,
  observed_at : String,
  max_bytes : Int64,
  read : (String, String, Int32) -> Result[@host.ClientJournalPhysicalRow?, E],
) -> Result[
  @host.ClientSavedResultReadMaterials,
  LocalSDKReadDeliveryObservationIssue[E],
] {
  let selected = original.selected.selected()
  let observed = match
    observe_local_node_values_sdk_delivery_attempt(
      saved,
      original,
      request.result_name,
      request.principal_id,
      request.purpose,
      request.attempt_id,
      read,
    ) {
    Err(issue) => return Err(issue)
    Ok(observed) => observed
  }
  if observed is Some(previous) {
    return Ok({
      publication: original.request,
      selected,
      head: original.head,
      grant: previous.grant,
      read_evidence: b"",
      retained_evidence: None,
      attempt: RetainedSavedResult(
        previous.attempt,
        previous.grant,
        previous.record,
        previous.receipt,
      ),
    })
  }
  guard @host.select_client_local_node_read_clock(observed_at) is Some(clock) else {
    return Err(Store(Preparation(Expired)))
  }
  match selected.read_available_at(observed_at) {
    Ok(true) => ()
    Ok(false) => return Err(Store(Preparation(Expired)))
    Err(issue) => return Err(Issuance(issue))
  }
  let (_, expires_at) = clock.selection()
  let (snapshot, _, _) = saved.originals()
  guard @host.client_saved_submission_run_identity(snapshot)
    is Some((accepted, _)) else {
    return Err(Store(Preparation(InvalidOriginal)))
  }
  let (authorization, ceiling, egress) = match
    node_values_sdk_read_preimages(request.attempt_id) {
    Ok(value) => value
    Err(issue) => return Err(Store(Preparation(issue)))
  }
  let read_evidence = match
    encode_local_sdk_read_evidence_packet(
      accepted,
      authorization.0,
      ceiling.0,
      egress.0,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Store(Preparation(issue)))
  }
  let retained_evidence = match
    read(
      @publication.PUBLICATION_STORE_READ_EVIDENCE_NAMESPACE,
      @publication.delivery_attempt_storage_key(request.attempt_id),
      read_evidence.length(),
    ) {
    Ok(value) => value
    Err(issue) => return Err(Observation(issue))
  }
  if retained_evidence is Some(_) {
    return Err(Store(ChangedEvidence))
  }
  let terms : @publication.PublicationReadGrantTerms = {
    principal_id: request.principal_id,
    purpose: request.purpose,
    data_ceiling_cid: ceiling.1,
    max_bytes,
    max_uses: 1,
    expires_at,
    authorization_context_cid: authorization.1,
  }
  selected
  .issue_result_grant([request.format], terms, egress.1, request.limits)
  .map_err(issue => LocalSDKReadDeliveryObservationIssue::Issuance(issue))
  .map(grant => {
    publication: original.request,
    selected,
    head: original.head,
    grant,
    read_evidence,
    retained_evidence: None,
    attempt: FreshSavedResult,
  })
}
