///|
pub(all) enum ClientSavedResultAttemptRead {
  FreshSavedResult
  RetainedSavedResult(
    @publication.PublicationContract, // attempt
    @publication.PublicationContract, // original grant
    @publication.PublicationContract?, // latest record
    @publication.PublicationContract?, // receipt
  )
}

///|
/// The selected publication was admitted inside the Run owner's original Read.
/// Values here are the result of the existing current authorization, grant
/// issuance and persistent read-evidence owner.
pub(all) struct ClientSavedResultReadMaterials {
  publication : @publication.PublicationRequestContext
  selected : @publication.CommittedResultSelection
  head : ClientJournalPhysicalExactRow
  grant : @publication.PublicationContract
  read_evidence : Bytes
  retained_evidence : ClientJournalPhysicalRow?
  attempt : ClientSavedResultAttemptRead
}

///|
priv struct ClientSavedResultStart[Evidence] {
  selected : @publication.CommittedResultSelection
  grant : @publication.PublicationContract
  attempt : @publication.PublicationContract
  streaming : @publication.PublicationContract
  evidence : Evidence
  max_bytes : Int64
  plan : ClientJournalPhysicalWritePlan
}

///|
enum ClientSavedResultAdmission[Evidence] {
  BeginSavedResult(ClientSavedResultStart[Evidence])
  ConfirmSavedResult(
    @publication.ResultDeliveryCompletion[@publication.PublicationContract],
  )
}

///|
/// Complete the bounded opening Read before its physical scope is returned.
/// Only a fresh attempt needs the grant-use point.
pub fn[Evidence, Cause] prepare_client_saved_result_read(
  request : ClientSavedResultReadRequest,
  at : String,
  original : ClientSavedResultReadMaterials,
  evidence : Evidence,
  read_usage : (ClientJournalPhysicalBodyTarget) -> Result[
    ClientJournalPhysicalRow?,
    Cause,
  ],
) -> Result[
  ClientSavedResultAdmission[Evidence],
  ClientSavedResultReadIssue[Cause],
] {
  let {
    publication,
    selected,
    head,
    grant,
    read_evidence,
    retained_evidence,
    attempt,
  } = original
  let scope : @publication.DeliveryAttemptLookupScope = {
    namespace_id: publication.namespace_id,
    authority_scope_cid: publication.authority_scope_cid,
    run_definition_cid: publication.run_definition_cid,
    principal_id: request.principal_id,
    purpose: request.purpose,
    result_name: request.result_name,
    attempt_id: request.attempt_id,
  }
  if attempt is RetainedSavedResult(attempt, grant, latest, receipt) {
    return confirm_saved_result(
      request, scope, selected, attempt, grant, latest, receipt,
    ).map(value => ConfirmSavedResult(value))
  }
  let limits = request.limits
  let attempt = match
    selected.issue_attempt_in_scope(grant, scope, request.format, at, limits) {
    Ok(value) => value
    Err(issue) => return Err(SavedResultIssuanceFailure(issue))
  }
  guard @publication.result_read_grant_byte_limit(grant) is Some(granted_bytes) else {
    return Err(SavedResultOriginalMismatch)
  }
  let max_bytes = Int64::min(
    granted_bytes,
    request.max_output_bytes.unwrap_or(granted_bytes),
  )
  let streaming = match
    @publication.issue_delivery_start_record(
      attempt,
      at,
      limits.wire_bytes,
      limits.nodes,
      limits.depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(SavedResultIssuanceFailure(issue))
  }
  let usage = match
    read_usage({
      key: {
        namespace_name: @publication.PUBLICATION_STORE_GRANT_USAGE_NAMESPACE,
        key: @publication.publication_contract_identity(grant),
      },
      max_body_bytes: limits.wire_bytes.to_int64(),
    }) {
    Ok(row) => row.map(row => (row.revision, row.body))
    Err(cause) => return Err(SavedResultStorageFailure(cause))
  }
  let (previous, claim) = match
    @publication.prepare_first_delivery_grant_use(
      grant,
      attempt,
      usage,
      limits.wire_bytes,
      limits.nodes,
      limits.depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(SavedResultGrantUseFailure(issue))
  }
  let attempt_key = @publication.delivery_attempt_storage_key(
    request.attempt_id,
  )
  let rows = @publication.publication_store_first_delivery_mutations(
    (attempt_key, read_evidence),
    grant,
    attempt,
    streaming,
    previous,
    claim,
  )
  let guards : Array[ClientJournalPhysicalExactRow] = [head]
  if retained_evidence is Some(row) {
    if (row.key, row.revision, row.body) != (attempt_key, 0L, read_evidence) {
      return Err(SavedResultOriginalMismatch)
    }
    guards.push({
      namespace_name: @publication.PUBLICATION_STORE_READ_EVIDENCE_NAMESPACE,
      row,
    })
    ignore(rows.remove(0))
  }
  Ok(
    BeginSavedResult({
      selected,
      grant,
      attempt,
      streaming,
      evidence,
      max_bytes,
      plan: {
        guards: FixedArray::from_array(guards),
        mutations: saved_result_mutations(rows),
        exact_replacement: None,
      },
    }),
  )
}

///|
fn saved_result_mutations(
  rows : Array[(String, String, Int64?, Bytes)],
) -> FixedArray[ClientJournalPhysicalMutation] {
  FixedArray::makei(rows.length(), i => {
    let (namespace_name, key, expected_revision, body) = rows[i]
    { target: { namespace_name, key, }, expected_revision, body, }
  })
}

///|
fn[Cause] confirm_saved_result(
  request : ClientSavedResultReadRequest,
  scope : @publication.DeliveryAttemptLookupScope,
  selected : @publication.CommittedResultSelection,
  attempt : @publication.PublicationContract,
  grant : @publication.PublicationContract,
  latest : @publication.PublicationContract?,
  receipt : @publication.PublicationContract?,
) -> Result[
  @publication.ResultDeliveryCompletion[@publication.PublicationContract],
  ClientSavedResultReadIssue[Cause],
] {
  guard @publication.delivery_attempt_requested_at(attempt) is Ok(at) &&
    selected.issue_attempt_in_scope(
      grant,
      scope,
      request.format,
      at,
      request.limits,
    )
    is Ok(expected) &&
    @publication.publication_contract_identity(expected) ==
    @publication.publication_contract_identity(attempt) else {
    return Err(SavedResultOriginalMismatch)
  }
  match @publication.prepare_existing_delivery_attempt(latest) {
    @publication.DeliveryConfirmSucceededRecord => ()
    @publication.DeliveryRejectUnresolvedAttempt =>
      return Err(SavedResultAttemptUnresolved)
    @publication.DeliveryRejectTerminalAttempt =>
      return Err(SavedResultAttemptClosed)
    @publication.ExistingDeliveryAttemptInvalid =>
      return Err(SavedResultOriginalMismatch)
  }
  guard latest is Some(record) &&
    receipt is Some(receipt) &&
    @publication.project_delivery_record(record) is Ok(facts) &&
    facts.delivered_sha256 is Some(sha256) else {
    return Err(SavedResultOriginalMismatch)
  }
  @publication.validate_delivery_success_evidence(attempt, receipt, record)
  .map_err(issue => SavedResultIssuanceFailure(issue))
  .map(_ => {
    attempt,
    record,
    receipt,
    sha256,
    origin: @publication.ConfirmedDelivery,
    confirmed: facts.confirmed_byte_count,
  })
}
