///|
/// One live named delivery. The first Store acknowledgement and the
/// already-selected read clock are retained independently of physical Reads.
struct LocalNodeValuesSDKDelivery {
  progress : LocalSDKDeliveryPayloadProgress
  clock : @host.ClientLocalNodeReadClock
  max_bytes : Int32
}

///|
pub fn LocalNodeValuesSDKDelivery::observe_first_commit(
  self : Self,
  outcome : LocalSDKFirstDeliveryOutcome,
) -> Bool {
  self.progress.first.observe_first_commit(outcome)
}

///|
/// The Node read profile retains its original authorization preimage order
/// and independent named-read clock. Store custody and latest Account
/// evaluation still come from this authorized public operation.
fn node_values_sdk_read_hash(wire : String) -> (String, String) {
  (wire, "sha256:" + @sha.hex(@utf8.encode(wire)))
}

///|
fn node_values_sdk_read_authorization_wire(
  attempt_id : String,
) -> Result[String, LocalSDKReadOriginalsIssue] {
  try {
    let writer = @encode.writer(16384, 8, 3)
    @encode.begin_object(writer)
    @encode.key(writer, "version")
    @encode.string_value(writer, "actql-local-read/0.1")
    @encode.key(writer, "attemptId")
    @encode.string_value(writer, attempt_id)
    @encode.end_object(writer)
    Ok(@encode.finish(writer))
  } catch {
    @encode.OutputLimit => Err(Codec(CapacityExceeded))
    _ => Err(Codec(Encoding))
  }
}

///|
/// The physical scope has reobserved the authorized Run and Publisher.
fn observe_node_values_sdk_read_materials(
  saved : @host.ClientLocalSavedRunOriginal,
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  result_name : String,
  max_results : Int32,
) -> Result[
  (@host.ClientRequestIdentity, @publication.ObservedResultReadMaterials),
  LocalSDKReadOriginalsIssue,
] {
  let (snapshot, policy, _) = saved.originals()
  guard @host.client_saved_submission_run_identity(snapshot)
    is Some((request, definition)) &&
    saved.publication_binding() is Some(_) &&
    !result_name.is_empty() else {
    return Err(InvalidOriginal)
  }
  let materials = match
    owner.observed_result_read_materials(view, result_name, max_results) {
    Ok(value) => value
    Err(issue) => return Err(StoredChain(issue))
  }
  let index = match @publication.project_public_index_read(materials.index) {
    Ok(value) => value
    Err(issue) => return Err(Projection(issue))
  }
  let original_retention = @host.client_local_run_policy_original_retention(
    policy,
  )
  guard index.run_definition_cid ==
    @publication.publication_contract_identity(definition) &&
    index.authority_scope_cid ==
    @host.client_request_authority_scope_cid(request) &&
    @publication.publication_contract_json(materials.retention) ==
    @publication.publication_contract_json(original_retention) else {
    return Err(InvalidOriginal)
  }
  Ok((request, materials))
}

///|
/// The read scope has already re-observed the original Account and delegated
/// result when applicable. Check its stored Run, publication chain and own
/// finite Node retention before deriving the existing evidence and grant.
fn prepare_node_values_sdk_read_original(
  saved : @host.ClientLocalSavedRunOriginal,
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  clock : @host.ClientLocalNodeReadClock,
  result_name : String,
  attempt_id : String,
  max_results : Int32,
) -> Result[LocalSDKReadOriginals, LocalSDKReadOriginalsIssue] {
  if attempt_id.is_empty() {
    return Err(InvalidOriginal)
  }
  let (request, materials) = match
    observe_node_values_sdk_read_materials(
      saved, owner, view, result_name, max_results,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let (observed_at, expires_at) = clock.selection()
  match
    sdk_read_original_available(materials, result_name, expires_at, observed_at) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  describe_node_values_sdk_read_original(request, materials, attempt_id)
}

///|
fn describe_node_values_sdk_read_original(
  request : @host.ClientRequestIdentity,
  materials : @publication.ObservedResultReadMaterials,
  attempt_id : String,
) -> Result[LocalSDKReadOriginals, LocalSDKReadOriginalsIssue] {
  node_values_sdk_read_authorization_wire(attempt_id).map(wire => {
    request,
    attempt_id,
    attempt_key: @publication.delivery_attempt_storage_key(attempt_id),
    materials,
    authorization: node_values_sdk_read_hash(wire),
    ceiling: node_values_sdk_read_hash(
      "{\"version\":\"actql-local-read-ceiling/0.1\"}",
    ),
    egress: node_values_sdk_read_hash(
      "{\"version\":\"actql-local-egress/0.1\"}",
    ),
  })
}

///|
/// Prepare and stage the first delivery and evidence reservation in one
/// Publication Write. The Host separately acknowledges the physical outcome
/// before the original delivery can offer any bytes.
pub fn[E] prepare_local_node_values_sdk_first_delivery(
  saved : @host.ClientLocalSavedRunOriginal,
  account : @authorization.AdmittedAccountConfiguration,
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  clock : @host.ClientLocalNodeReadClock,
  requested_at : String,
  result_name : String,
  format : String,
  principal : String,
  purpose : String,
  attempt_id : String,
  max_bytes : Int32,
  max_results : Int32,
  maximum_scopes : Int64,
  read : (String, String, Int32) -> Result[@host.ClientJournalPhysicalRow?, E],
  observe_usage : (String, @host.ClientJournalPhysicalInventory) -> Result[
    @host.ClientJournalPhysicalInventory,
    E,
  ],
  reserve : (@host.ClientPublicationReadEvidenceReservation) -> Result[Unit, E],
  write : (String, String, Int64?, Bytes) -> Result[Int64, E],
  current : () -> Result[Unit, E],
  custody_lost : E,
) -> Result[LocalNodeValuesSDKDelivery, LocalSDKReadDeliveryIssue[E]] {
  match current() {
    Err(issue) => return Err(Observation(issue))
    Ok(_) => ()
  }
  if attempt_id.is_empty() || result_name.is_empty() {
    return Err(Store(Preparation(InvalidSelection)))
  }
  let attempt_key = @publication.delivery_attempt_storage_key(attempt_id)
  let attempt_namespace = @publication.PUBLICATION_STORE_DELIVERY_ATTEMPT_NAMESPACE
  match read(attempt_namespace, attempt_key, 262144) {
    Err(issue) => return Err(Observation(issue))
    Ok(Some(row)) if row.key == attempt_key && row.revision >= 0L =>
      return Err(ExistingAttempt)
    Ok(Some(_)) => return Err(ChangedObservation)
    Ok(None) => ()
  }
  let original = match
    prepare_node_values_sdk_read_original(
      saved, owner, view, clock, result_name, attempt_id, max_results,
    ) {
    Err(issue) => return Err(Store(Preparation(issue)))
    Ok(value) => value
  }
  let (evidence_key, packet) = match local_sdk_read_evidence_packet(original) {
    Err(issue) => return Err(Store(Preparation(issue)))
    Ok(original) => original
  }
  let evidence_namespace = @publication.PUBLICATION_STORE_READ_EVIDENCE_NAMESPACE
  match read(evidence_namespace, evidence_key, packet.length()) {
    Err(issue) => return Err(Observation(issue))
    Ok(Some(_)) => return Err(UnresolvedUsage)
    Ok(None) => ()
  }
  let (_, expires_at) = clock.selection()
  let grant = match
    @publication.issue_result_read_grant(
      original.materials.index,
      original.materials.manifest,
      [result_name],
      [format],
      principal,
      purpose,
      original.ceiling.1,
      max_bytes,
      1,
      expires_at,
      original.authorization.1,
      original.egress.1,
      65536,
      8192,
      64,
    ) {
    Err(issue) => return Err(Store(Grant(issue)))
    Ok(value) => value
  }
  let evidence : @host.ClientJournalPhysicalRow = {
    key: evidence_key,
    revision: 0L,
    body: packet,
  }
  let read_group : (Array[(String, String, Int32)]) -> Result[
    Array[Result[@host.ClientJournalPhysicalRow?, E]],
    E,
  ] = targets => {
    Ok(
      targets.map(target => {
        let (namespace_name, key, limit) = target
        if namespace_name == attempt_namespace && key == attempt_key {
          Ok(None)
        } else {
          read(namespace_name, key, limit)
        }
      }),
    )
  }
  let prepared = match
    prepare_sdk_read_delivery_with_grant(
      original,
      grant,
      evidence,
      true,
      account,
      view,
      result_name,
      format,
      attempt_id,
      requested_at,
      (namespace_name, key) => {
        if namespace_name == attempt_namespace && key == attempt_key {
          Ok(None)
        } else {
          Err(custody_lost)
        }
      },
      install_group=true,
      evidence_append=true,
      read_group=Some(read_group),
    ) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  match current() {
    Err(issue) => return Err(Observation(issue))
    Ok(_) => ()
  }
  guard owner.observed_result_read_materials(view, result_name, max_results)
    is Ok(actual) &&
    physical_equal(actual.index, original.materials.index) &&
    physical_equal(actual.manifest, original.materials.manifest) else {
    return Err(ChangedObservation)
  }
  let reservation = match
    prepared.prepare_first_evidence_reservation(maximum_scopes, observe_usage) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match current() {
    Err(issue) => Err(Observation(issue))
    Ok(_) =>
      prepared
      .validate_first_staged(
        () => {
          reserve(reservation)
          .map_err(issue => LocalSDKReadDeliveryIssue::Observation(issue))
          .bind(_ => {
            @publication.stage_publication_store_first_delivery(
              (prepared.evidence.key, prepared.evidence.body),
              prepared.grant,
              prepared.attempt,
              prepared.streaming,
              (prepared.usage_revision, prepared.usage),
              (table, key, revision, body) => {
                write(table, key, revision, body).map_err(issue => {
                  LocalSDKReadDeliveryIssue::Observation(issue)
                })
              },
              ChangedObservation,
            )
          })
        },
        current,
      )
      .map(_ => {
        progress: sdk_delivery_payload_progress(prepared),
        clock,
        max_bytes,
      })
  }
}
