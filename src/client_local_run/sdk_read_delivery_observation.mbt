///|
/// Original same-Store delivery metadata, never a payload/replay permit.
struct LocalSDKReadDeliveryObservation {
  grant : @publication.PublicationContract
  attempt : @publication.PublicationContract
  record : @publication.PublicationContract?
  receipt : @publication.PublicationContract?
  action : @publication.ExistingDeliveryAttemptAction
}

///|
pub(all) enum LocalSDKReadDeliveryObservationIssue[E] {
  Store(LocalSDKReadStoreIssue[E])
  Observation(E)
  MissingAttempt
  MissingOriginal
  ChangedOriginal
  Contract(@publication.PublicationContractIssue)
  Issuance(@publication.DeliveryIssuanceIssue)
  Usage(@publication.DeliveryGrantUsageIssue)
}

///|
fn[E] sdk_delivery_stored_contract(
  kind : String,
  key : String,
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, E],
  require_original~ : Bool = false,
) -> Result[
  @publication.PublicationContract,
  LocalSDKReadDeliveryObservationIssue[E],
] {
  let row = match read(@publication.PUBLICATION_STORE_CONTRACT_NAMESPACE, key) {
    Err(issue) => return Err(Observation(issue))
    Ok(None) => return Err(MissingOriginal)
    Ok(Some(row)) => row
  }
  if row.key != key || row.revision < 0L || row.body.length() > 65536 {
    return Err(ChangedOriginal)
  }
  let wire = @utf8.decode(row.body) catch { _ => return Err(ChangedOriginal) }
  let contract = match
    @publication.admit_publication_contract(kind, wire, 65536, 8192, 64) {
    Ok(contract) => contract
    Err(issue) => return Err(Contract(issue))
  }
  if @publication.publication_contract_identity(contract) != key ||
    (
      require_original &&
      (
        row.revision != 0L ||
        wire != @publication.publication_contract_json(contract)
      )
    ) {
    return Err(ChangedOriginal)
  }
  Ok(contract)
}

///|
/// Observe the original occurrence after a first install or lost ACK. The
/// same attempt key is read once; no Store insert, new attempt, usage claim,
/// clock renewal or payload access is performed. Older requested-at values
/// remain the actual saved attempt, validated by the existing lookup Owner.
/// Query failures and partial originals are not confirmed missing attempts.
pub fn[E] observe_local_sdk_read_delivery_for_source(
  source : LocalSDKReadSource,
  account : @authorization.AdmittedAccountConfiguration,
  finite : @host.ClientLocalRunPolicyOriginal,
  selection : @publication.LocalSDKResultReadSelection,
  host_adoption_cid : String,
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  result_name : String,
  format : String,
  attempt_id : String,
  max_results : Int32,
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, E],
  current : () -> Result[Unit, E],
) -> Result[
  LocalSDKReadDeliveryObservation,
  LocalSDKReadDeliveryObservationIssue[E],
] {
  // Metadata lookup uses current authority, not current payload availability.
  // Retained grants/timestamps are validated later and are never renewed.
  match current() {
    Err(issue) => return Err(Observation(issue))
    Ok(_) => ()
  }
  match
    validate_sdk_read_original_binding(
      source, account, finite, selection, host_adoption_cid, result_name, format,
      attempt_id,
    ) {
    Err(issue) => return Err(Store(Preparation(issue)))
    Ok(_) => ()
  }
  // Scope/nominal custody must be complete even for a confirmed missing key.
  match owner.observed_result_read_materials(view, result_name, max_results) {
    Err(issue) => return Err(Store(Preparation(StoredChain(issue))))
    Ok(_) => ()
  }
  let attempt_key = @publication.delivery_attempt_storage_key(attempt_id)
  let row = match
    read(@publication.PUBLICATION_STORE_DELIVERY_ATTEMPT_NAMESPACE, attempt_key) {
    Err(issue) => return Err(Observation(issue))
    Ok(None) => {
      match current() {
        Err(issue) => return Err(Observation(issue))
        Ok(_) => ()
      }
      match
        validate_sdk_read_original_binding(
          source, account, finite, selection, host_adoption_cid, result_name, format,
          attempt_id,
        ) {
        Err(issue) => return Err(Store(Preparation(issue)))
        Ok(_) => ()
      }
      match
        owner.observed_result_read_materials(view, result_name, max_results) {
        Err(issue) => return Err(Store(Preparation(StoredChain(issue))))
        Ok(_) => return Err(MissingAttempt)
      }
    }
    Ok(Some(row)) => row
  }
  if row.key != attempt_key || row.revision < 0L {
    return Err(ChangedOriginal)
  }
  guard @publication.admit_publication_store_contract_pointer(row.body)
    is Some(attempt_cid) else {
    return Err(ChangedOriginal)
  }
  let attempt = match
    sdk_delivery_stored_contract("delivery_attempt", attempt_cid, read) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let requested_at = match @publication.delivery_attempt_requested_at(attempt) {
    Ok(value) => value
    Err(issue) => return Err(Issuance(issue))
  }
  // Recompute the saved body's binding at its actual admitted request time.
  // Current authority remains independent; this grants no present byte access.
  let expected = match
    issue_local_sdk_read_grant_for_source(
      source, account, finite, selection, host_adoption_cid, owner, view, result_name,
      format, attempt_id, requested_at, max_results, read, current,
    ) {
    Ok(grant) => grant
    Err(issue) => return Err(Store(issue))
  }
  let grant_cid = match @publication.delivery_attempt_read_grant_cid(attempt) {
    Ok(cid) => cid
    Err(issue) => return Err(Issuance(issue))
  }
  let grant = match
    sdk_delivery_stored_contract("result_read_grant", grant_cid, read) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if @publication.publication_contract_json(grant) !=
    @publication.publication_contract_json(expected) {
    return Err(ChangedOriginal)
  }
  let materials = match
    owner.observed_result_read_materials(view, result_name, max_results) {
    Ok(materials) => materials
    Err(issue) => return Err(Store(Preparation(StoredChain(issue))))
  }
  let index = match @publication.project_public_index_read(materials.index) {
    Ok(index) => index
    Err(issue) => return Err(Issuance(issue))
  }
  let (principal, _, purpose, _, _, _, _) = @publication.local_sdk_result_read_selection_parameters(
    selection,
  )
  let scope : @publication.DeliveryAttemptLookupScope = {
    namespace_id: index.namespace_id,
    authority_scope_cid: index.authority_scope_cid,
    run_definition_cid: index.run_definition_cid,
    principal_id: principal,
    purpose,
    result_name,
    attempt_id,
  }
  match
    @publication.delivery_attempt_lookup_matches_scope(attempt, grant, scope) {
    Err(issue) => return Err(Issuance(issue))
    Ok(false) => return Err(ChangedOriginal)
    Ok(true) => ()
  }
  let (record, receipt, action) = match
    observe_sdk_delivery_continuation(attempt, grant, (table, key, _) => {
      read(table, key)
    }) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  // The physical readers may revoke authority or cancel the borrowed full
  // chain. Recheck after the last read before exposing even private metadata.
  let final_grant = match
    issue_local_sdk_read_grant_for_source(
      source, account, finite, selection, host_adoption_cid, owner, view, result_name,
      format, attempt_id, requested_at, max_results, read, current,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Store(issue))
  }
  if @publication.publication_contract_json(final_grant) !=
    @publication.publication_contract_json(grant) {
    return Err(ChangedOriginal)
  }
  Ok({ grant, attempt, record, receipt, action, })
}

///|
fn[E] observe_sdk_delivery_grant_use(
  attempt : @publication.PublicationContract,
  grant : @publication.PublicationContract,
  grant_cid : String,
  row : @host.ClientJournalPhysicalRow,
) -> Result[Unit, LocalSDKReadDeliveryObservationIssue[E]] {
  if row.key != grant_cid || row.revision < 0L || row.body.length() > 65536 {
    return Err(ChangedOriginal)
  }
  let usage_wire = @utf8.decode(row.body) catch {
    _ => return Err(ChangedOriginal)
  }
  let usage = match
    @publication.prepare_delivery_grant_usage_claim(
      grant,
      Some(usage_wire),
      attempt,
      65536,
      8192,
      64,
    ) {
    Ok(usage) => usage
    Err(issue) => return Err(Usage(issue))
  }
  if @publication.delivery_grant_usage_claim_is_new(usage) {
    // A proposed successor is not evidence that the original use was saved.
    return Err(MissingOriginal)
  }
  Ok(())
}

///|
fn[E] observe_sdk_delivery_continuation(
  attempt : @publication.PublicationContract,
  grant : @publication.PublicationContract,
  read : (String, String, Int32) -> Result[@host.ClientJournalPhysicalRow?, E],
  require_streaming_original~ : Bool = false,
) -> Result[
  (
    @publication.PublicationContract?,
    @publication.PublicationContract?,
    @publication.ExistingDeliveryAttemptAction,
  ),
  LocalSDKReadDeliveryObservationIssue[E],
] {
  let attempt_cid = @publication.publication_contract_identity(attempt)
  let grant_cid = @publication.publication_contract_identity(grant)
  let row = match
    read(@publication.PUBLICATION_STORE_GRANT_USAGE_NAMESPACE, grant_cid, 65536) {
    Err(issue) => return Err(Observation(issue))
    Ok(None) => return Err(MissingOriginal)
    Ok(Some(row)) => row
  }
  match observe_sdk_delivery_grant_use(attempt, grant, grant_cid, row) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let (record, receipt) = match
    read(
      @publication.PUBLICATION_STORE_DELIVERY_HEAD_NAMESPACE,
      attempt_cid,
      65536,
    ) {
    Err(issue) => return Err(Observation(issue))
    Ok(None) if require_streaming_original => return Err(MissingOriginal)
    Ok(None) => (None, None)
    Ok(Some(head)) =>
      match
        @host.observe_client_publication_delivery_record(
          attempt,
          head,
          65536,
          8192,
          64,
          read,
          require_streaming_original~,
        ) {
        Ok((record, receipt)) => (Some(record), receipt)
        Err(Read(issue)) => return Err(Observation(issue))
        Err(MissingRecord | MissingReceipt) => return Err(MissingOriginal)
        Err(ChangedOriginal) => return Err(ChangedOriginal)
        Err(Contract(issue)) => return Err(Contract(issue))
        Err(Issuance(issue)) => return Err(Issuance(issue))
      }
  }
  let action = @publication.prepare_existing_delivery_attempt(record)
  if action == @publication.DeliveryConfirmSucceededRecord && receipt is None {
    return Err(MissingOriginal)
  }
  Ok((record, receipt, action))
}

///|
pub fn local_sdk_read_delivery_observation_action(
  original : LocalSDKReadDeliveryObservation,
) -> @publication.ExistingDeliveryAttemptAction {
  original.action
}

///|
pub fn local_sdk_read_delivery_observation_original(
  original : LocalSDKReadDeliveryObservation,
  ordinal : Int32,
) -> Result[(String, String)?, LocalSDKReadOriginalsIssue] {
  let contract = match ordinal {
    0 => Some(original.grant)
    1 => Some(original.attempt)
    2 => original.record
    3 => original.receipt
    _ => return Err(InvalidOriginal)
  }
  Ok(
    contract.map(contract => {
      (
        @publication.publication_contract_json(contract),
        @publication.publication_contract_identity(contract),
      )
    }),
  )
}

///|
/// Existing Client delivery-attempt response, produced only by Common's
/// original read-only observation. Confirmed missing is never replay permission.
/// The initial Source-free response allowance is unchanged; oversized metadata
/// is refused, not truncated or reported as a missing/succeeded occurrence.
pub fn[E] local_sdk_read_delivery_lookup_wire_for_source(
  source : LocalSDKReadSource,
  account : @authorization.AdmittedAccountConfiguration,
  finite : @host.ClientLocalRunPolicyOriginal,
  selection : @publication.LocalSDKResultReadSelection,
  host_adoption_cid : String,
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  result_name : String,
  format : String,
  attempt_id : String,
  max_results : Int32,
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, E],
  current : () -> Result[Unit, E],
) -> Result[String, LocalSDKReadDeliveryObservationIssue[E]] {
  let observed = match
    observe_local_sdk_read_delivery_for_source(
      source, account, finite, selection, host_adoption_cid, owner, view, result_name,
      format, attempt_id, max_results, read, current,
    ) {
    Ok(observed) => observed
    Err(MissingAttempt) => return Ok("{\"kind\":\"not_found\"}")
    Err(issue) => return Err(issue)
  }
  sdk_delivery_lookup_wire(observed)
}

///|
fn[E] sdk_delivery_lookup_wire(
  observed : LocalSDKReadDeliveryObservation,
) -> Result[String, LocalSDKReadDeliveryObservationIssue[E]] {
  // These are already admitted canonical contract objects. No user text is
  // concatenated, interpreted as a contract or used to build an authority.
  let attempt = @publication.publication_contract_json(observed.attempt)
  let record = observed.record
    .map(@publication.publication_contract_json)
    .unwrap_or("null")
  let receipt = observed.receipt
    .map(@publication.publication_contract_json)
    .unwrap_or("null")
  let wire = "{\"attempt\":" +
    attempt +
    ",\"hostReleaseReceipt\":" +
    receipt +
    ",\"kind\":\"found\",\"record\":" +
    record +
    "}"
  if @utf8.encode(wire).length() > 8192 {
    return Err(Store(Preparation(Codec(CapacityExceeded))))
  }
  Ok(wire)
}

///|
/// Existing live-run entrance retains its original preflight/current checks.
pub fn[E] observe_local_sdk_read_delivery_from_store(
  preflight : LocalPublicationPreflight,
  account : @authorization.AdmittedAccountConfiguration,
  finite : @host.ClientLocalRunPolicyOriginal,
  selection : @publication.LocalSDKResultReadSelection,
  host_adoption_cid : String,
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  result_name : String,
  format : String,
  attempt_id : String,
  max_results : Int32,
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, E],
  current : () -> Result[Unit, E],
) -> Result[
  LocalSDKReadDeliveryObservation,
  LocalSDKReadDeliveryObservationIssue[E],
] {
  observe_local_sdk_read_delivery_for_source(
    live_sdk_read_source(preflight, selection~),
    account,
    finite,
    selection,
    host_adoption_cid,
    owner,
    view,
    result_name,
    format,
    attempt_id,
    max_results,
    read,
    current,
  )
}

///|
/// Existing live-run entrance retains its original preflight/current checks.
pub fn[E] local_sdk_read_delivery_lookup_wire(
  preflight : LocalPublicationPreflight,
  account : @authorization.AdmittedAccountConfiguration,
  finite : @host.ClientLocalRunPolicyOriginal,
  selection : @publication.LocalSDKResultReadSelection,
  host_adoption_cid : String,
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  result_name : String,
  format : String,
  attempt_id : String,
  max_results : Int32,
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, E],
  current : () -> Result[Unit, E],
) -> Result[String, LocalSDKReadDeliveryObservationIssue[E]] {
  local_sdk_read_delivery_lookup_wire_for_source(
    live_sdk_read_source(preflight, selection~),
    account,
    finite,
    selection,
    host_adoption_cid,
    owner,
    view,
    result_name,
    format,
    attempt_id,
    max_results,
    read,
    current,
  )
}
