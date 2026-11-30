///|
/// Initial delivery materials selected by the existing issuance/usage Owners.
/// No payload may be disclosed from this preparation: its same-Store writes
/// and subsequent original observation are separate physical obligations.
struct LocalSDKReadDeliveryPreparation {
  grant : @publication.PublicationContract
  attempt : @publication.PublicationContract
  streaming : @publication.PublicationContract
  attempt_key : String
  usage_key : String
  usage_revision : Int64?
  usage : @publication.DeliveryGrantUsageClaim
  evidence : @host.ClientJournalPhysicalRow
  install_evidence : Bool
  evidence_append : Bool
  materials : @publication.ObservedResultReadMaterials
  view : @publication.PublicationCommitReadView
  account_cid : String
  request_scope : String
  result_name : String
  format : String
  mut first_phase : LocalSDKFirstDeliveryPhase
}

///|
priv enum LocalSDKDeliveryPayloadPhase {
  BeforeSDKDeliveryPayload
  PreparingSDKDeliveryPayload
  EncodingSDKDeliveryPayload(LocalSDKPayloadEncoding)
  SDKDeliveryTerminalWithPayload(LocalSDKPayloadEncoding)
  SDKDeliveryTerminalWithoutPayload(LocalSDKDeliveryTerminal)
  RetiredSDKDeliveryPayload
}

///|
/// Post-COMMIT custody for the original first delivery and its one encoder.
/// The first-delivery proof does not retain this owner or the encoder.
priv struct LocalSDKDeliveryPayloadProgress {
  first : LocalSDKReadDeliveryPreparation
  mut phase : LocalSDKDeliveryPayloadPhase
}

///|
fn sdk_delivery_payload_progress(
  first : LocalSDKReadDeliveryPreparation,
) -> LocalSDKDeliveryPayloadProgress {
  { first, phase: BeforeSDKDeliveryPayload, }
}

///|
fn LocalSDKDeliveryPayloadProgress::can_begin_payload(
  self : Self,
) -> Bool {
  self.first.first_phase is CommittedFirstDelivery &&
  self.phase is BeforeSDKDeliveryPayload
}

///|
fn LocalSDKDeliveryPayloadProgress::begin_payload(self : Self) -> Bool {
  guard self.can_begin_payload() else { return false }
  self.phase = PreparingSDKDeliveryPayload
  true
}

///|
fn LocalSDKDeliveryPayloadProgress::retain_payload(
  self : Self,
  encoding : LocalSDKPayloadEncoding,
) -> Bool {
  guard self.phase is PreparingSDKDeliveryPayload &&
    physical_equal(encoding.first, self.first) else {
    return false
  }
  self.phase = EncodingSDKDeliveryPayload(encoding)
  true
}

///|
fn LocalSDKDeliveryPayloadProgress::payload_encoding(
  self : Self,
) -> LocalSDKPayloadEncoding? {
  match self.phase {
    EncodingSDKDeliveryPayload(encoding)
    | SDKDeliveryTerminalWithPayload(encoding) => Some(encoding)
    _ => None
  }
}

///|
fn LocalSDKDeliveryPayloadProgress::can_prepare_payload_terminal(
  self : Self,
) -> Bool {
  self.first.first_phase is CommittedFirstDelivery &&
  (
    self.phase is BeforeSDKDeliveryPayload ||
    self.phase is PreparingSDKDeliveryPayload ||
    self.phase is EncodingSDKDeliveryPayload(_)
  )
}

///|
// Retain a proposal only after the caller's original Read validated it.
// Physical application and COMMIT acknowledgement remain separate.
fn LocalSDKDeliveryPayloadProgress::retain_payload_terminal(
  self : Self,
  terminal : LocalSDKDeliveryTerminal,
) -> Bool {
  guard self.can_prepare_payload_terminal() &&
    physical_equal(terminal.first, self.first) else {
    return false
  }
  match self.phase {
    EncodingSDKDeliveryPayload(encoding) if encoding.terminal is Some(original) &&
      physical_equal(original, terminal) => {
      self.phase = SDKDeliveryTerminalWithPayload(encoding)
      true
    }
    BeforeSDKDeliveryPayload | PreparingSDKDeliveryPayload if terminal.disposition !=
      Succeeded => {
      self.phase = SDKDeliveryTerminalWithoutPayload(terminal)
      true
    }
    _ => false
  }
}

///|
fn LocalSDKDeliveryPayloadProgress::payload_terminal(
  self : Self,
) -> LocalSDKDeliveryTerminal? {
  match self.phase {
    SDKDeliveryTerminalWithPayload(encoding) => encoding.terminal
    SDKDeliveryTerminalWithoutPayload(terminal) => Some(terminal)
    _ => None
  }
}

///|
fn LocalSDKDeliveryPayloadProgress::release_payload(self : Self) -> Unit {
  if self.payload_encoding() is Some(encoding) {
    encoding.cancel_frames()
  }
  self.phase = RetiredSDKDeliveryPayload
}

///|
/// Admit the first delivery and codec's original execution allowance before
/// assembly. Mutation transfer and physical file work have separate funding.
pub fn reserve_local_sdk_first_delivery_workspace(
  ledger : @resources.Ledger,
) -> Result[@resources.SharedCapacity, @resources.LedgerIssue] {
  @resources.reserve_shared_capacity(ledger, 16L * 1048576L + 8192L)
}

///|
/// The caller has retired the preparation and every borrower. This
/// reservation backs retained Core state and carries no physical Host loan.
pub fn settle_local_sdk_first_delivery_workspace(
  workspace : @resources.SharedCapacity,
) -> Result[Unit, @resources.LedgerIssue] {
  @resources.close_shared_capacity(workspace).bind(_ => {
    @resources.settle_shared_capacity(workspace)
  })
}

///|
priv enum LocalSDKFirstDeliveryPhase {
  PreparedFirstDelivery
  CheckingFirstDelivery
  ValidatedFirstDelivery
  RefusedFirstDelivery
  UnknownFirstDelivery
  CommittedFirstDelivery
}

///|
/// The outcome comes from the trusted physical Store on its original write.
pub(all) enum LocalSDKFirstDeliveryOutcome {
  FirstCommitConfirmed
  FirstCommitUnknown
}

///|
pub(all) enum LocalSDKReadDeliveryIssue[E] {
  Store(LocalSDKReadStoreIssue[E])
  Observation(E)
  ChangedObservation
  ExistingAttempt
  UnresolvedUsage
  Issuance(@publication.DeliveryIssuanceIssue)
  Usage(@publication.DeliveryGrantUsageIssue)
}

///|
/// Prepare the original first delivery under the same trusted Store frame.
/// Existing attempt metadata requires its separate lookup path, never a new
/// attempt, renewed grant, payload replay or inferred completion. Query failure
/// is distinct from a confirmed missing row. The caller reserves transfer and
/// physical metadata capacity before applying the returned original CAS.
pub fn[E] prepare_local_sdk_read_delivery_for_source(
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
  observed_at : String,
  max_results : Int,
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, E],
  current : () -> Result[Unit, E],
) -> Result[LocalSDKReadDeliveryPreparation, LocalSDKReadDeliveryIssue[E]] {
  let (original, decision) = match
    sdk_read_store_observation(
      source, account, finite, selection, host_adoption_cid, owner, view, result_name,
      format, attempt_id, observed_at, max_results, read, current,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Store(issue))
  }
  guard decision is Retained(evidence) else {
    return Err(Store(MissingEvidence))
  }
  let grant = match
    issue_sdk_read_grant_for_original(
      original, finite, selection, result_name, format,
    ) {
    Ok(grant) => grant
    Err(issue) => return Err(Store(Grant(issue)))
  }
  let prepared = match
    prepare_sdk_read_delivery_with_grant(
      original, grant, evidence, false, account, view, result_name, format, attempt_id,
      observed_at, read,
    ) {
    Ok(prepared) => prepared
    Err(issue) => return Err(issue)
  }
  match
    read(@publication.PUBLICATION_STORE_READ_EVIDENCE_NAMESPACE, evidence.key) {
    Err(issue) => return Err(Store(Observation(issue)))
    Ok(Some(row)) if row.key == evidence.key &&
      row.revision == evidence.revision &&
      row.body == evidence.body => ()
    Ok(None) => return Err(Store(MissingEvidence))
    Ok(Some(_)) => return Err(Store(ChangedEvidence))
  }
  check_sdk_read_original_current(
    original, source, account, owner, view, result_name, max_results, current,
  )
  .map(_ => prepared)
  .map_err(issue => Store(issue))
}

///|
fn[E] prepare_sdk_read_delivery_with_grant(
  original : LocalSDKReadOriginals,
  grant : @publication.PublicationContract,
  evidence : @host.ClientJournalPhysicalRow,
  install_evidence : Bool,
  account : @authorization.AdmittedAccountConfiguration,
  view : @publication.PublicationCommitReadView,
  result_name : String,
  format : String,
  attempt_id : String,
  observed_at : String,
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, E],
  install_group? : Bool = false,
  evidence_append? : Bool = false,
  read_group? : ((Array[(String, String, Int)]) -> Result[
    Array[Result[@host.ClientJournalPhysicalRow?, E]],
    E,
  ])? = None,
) -> Result[LocalSDKReadDeliveryPreparation, LocalSDKReadDeliveryIssue[E]] {
  if attempt_id != original.attempt_id || evidence.key != original.attempt_key {
    return Err(ChangedObservation)
  }
  let attempt_key = original.attempt_key
  let materials = original.materials
  let attempt_candidate = @publication.issue_delivery_attempt(
    materials.index,
    materials.manifest,
    grant,
    result_name,
    format,
    attempt_id,
    observed_at,
    65536,
    8192,
    64,
  )
  let streaming_candidate = attempt_candidate.bind(attempt => {
    @publication.issue_delivery_record(
      attempt,
      None,
      "streaming",
      0,
      "exact",
      None,
      None,
      None,
      None,
      observed_at,
      [],
      65536,
      8192,
      64,
    )
  })
  let usage_key = @publication.publication_contract_identity(grant)
  // Pure candidates may select the physical group before their outcomes are
  // used. Consume each observation at its original point in the decision.
  let observed = match (read_group, attempt_candidate, streaming_candidate) {
    (Some(observe), Ok(attempt), Ok(streaming)) => {
      let targets = [
        (
          @publication.PUBLICATION_STORE_DELIVERY_ATTEMPT_NAMESPACE,
          attempt_key,
          262144,
        ),
        (@publication.PUBLICATION_STORE_GRANT_USAGE_NAMESPACE, usage_key, 65536),
      ]
      for
        target in sdk_first_delivery_absence_targets(grant, attempt, streaming) {
        targets.push(target)
      }
      let rows = match observe(targets) {
        Err(issue) => return Err(Observation(issue))
        Ok(rows) if rows.length() == targets.length() => rows
        Ok(_) => return Err(ChangedObservation)
      }
      Some((targets, rows))
    }
    _ => None
  }
  let mut next = 0
  fn take(
    table : String,
    key : String,
  ) -> Result[@host.ClientJournalPhysicalRow?, LocalSDKReadDeliveryIssue[E]] {
    guard observed is Some((targets, rows)) else {
      return read(table, key).map_err(issue => Observation(issue))
    }
    guard next < targets.length() &&
      targets[next].0 == table &&
      targets[next].1 == key else {
      return Err(ChangedObservation)
    }
    let row = rows[next]
    next += 1
    row.map_err(issue => Observation(issue))
  }
  match
    take(@publication.PUBLICATION_STORE_DELIVERY_ATTEMPT_NAMESPACE, attempt_key) {
    Err(issue) => return Err(issue)
    Ok(Some(row)) => {
      if row.key != attempt_key || row.revision < 0L {
        return Err(ChangedObservation)
      }
      return Err(ExistingAttempt)
    }
    Ok(None) => ()
  }
  let attempt = match attempt_candidate {
    Ok(attempt) => attempt
    Err(issue) => return Err(Issuance(issue))
  }
  let saved_usage = match
    take(@publication.PUBLICATION_STORE_GRANT_USAGE_NAMESPACE, usage_key) {
    Ok(row) => row
    Err(issue) => return Err(issue)
  }
  let (usage_revision, existing_wire) = match saved_usage {
    None => (None, None)
    Some(row) => {
      if row.key != usage_key ||
        row.revision < 0L ||
        row.revision == 9223372036854775807L ||
        row.body.length() > 65536 {
        return Err(ChangedObservation)
      }
      let wire = @utf8.decode(row.body) catch {
        _ => return Err(Usage(DeliveryGrantUsageInvalidWire))
      }
      (Some(row.revision), Some(wire))
    }
  }
  let usage = match
    @publication.prepare_delivery_grant_usage_claim(
      grant, existing_wire, attempt, 65536, 8192, 64,
    ) {
    Ok(usage) => usage
    Err(issue) => return Err(Usage(issue))
  }
  // A claimed original use without its durable attempt mapping is not a
  // fresh delivery. Preserve the partial/unknown installation for lookup.
  if !@publication.delivery_grant_usage_claim_is_new(usage) {
    return Err(UnresolvedUsage)
  }
  let streaming = match streaming_candidate {
    Ok(streaming) => streaming
    Err(issue) => return Err(Issuance(issue))
  }
  if install_group {
    match
      check_sdk_read_delivery_installation_slots(
        sdk_first_delivery_absence_targets(grant, attempt, streaming),
        take,
      ) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
  }
  Ok({
    grant,
    attempt,
    streaming,
    attempt_key,
    usage_key,
    usage_revision,
    usage,
    evidence,
    install_evidence,
    evidence_append,
    materials,
    view,
    account_cid: account.configuration_cid(),
    request_scope: @host.client_request_scope_cid(original.request),
    result_name,
    format,
    first_phase: PreparedFirstDelivery,
  })
}

///|
pub fn[E] LocalSDKReadDeliveryPreparation::validate_first_commit(
  self : LocalSDKReadDeliveryPreparation,
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, E],
  current : () -> Result[Unit, E],
) -> Result[Unit, LocalSDKReadDeliveryIssue[E]] {
  self.validate_first_staged(
    () => observe_sdk_read_delivery_group(self, read),
    current,
  )
}

///|
/// Check the ordered CAS replies from this preparation's exact mutation offer.
/// The physical adapter supplies them from its same entered Publication Write,
/// including a bounded exact-byte comparison when it kept the evidence row.
/// The existing physical commit and return still decide the outcome.
pub fn[E] LocalSDKReadDeliveryPreparation::validate_first_applied_commit(
  self : LocalSDKReadDeliveryPreparation,
  staged : Array[@host.ClientJournalPhysicalStagedMutation],
  current : () -> Result[Unit, E],
) -> Result[Unit, LocalSDKReadDeliveryIssue[E]] {
  self.validate_first_applied_commit_from(() => Ok(staged), current)
}

///|
/// Enter the first-delivery phase before calling the original Store writer.
/// The writer's ordered CAS replies are checked before COMMIT.
fn[E] LocalSDKReadDeliveryPreparation::validate_first_applied_commit_from(
  self : LocalSDKReadDeliveryPreparation,
  apply : () -> Result[Array[@host.ClientJournalPhysicalStagedMutation], E],
  current : () -> Result[Unit, E],
) -> Result[Unit, LocalSDKReadDeliveryIssue[E]] {
  self.validate_first_staged(
    () => {
      let staged = match apply() {
        Ok(staged) => staged
        Err(issue) => return Err(Observation(issue))
      }
      // Order of publication_store_first_delivery_rows. Evidence may have
      // been kept after an exact comparison. All other slots require real CAS.
      guard self.install_evidence && staged.length() == 7 else {
        return Err(ChangedObservation)
      }
      for ordinal, receipt in staged {
        let revision = match (ordinal, receipt) {
          (_, @host.AppliedMutation(revision))
          | (0, @host.RetainedExactMutation(revision)) => revision
          _ => return Err(ChangedObservation)
        }
        let expected = match ordinal {
          0 => self.evidence.revision
          5 => sdk_read_delivery_usage_revision(self)
          _ => 0L
        }
        if revision != expected {
          return Err(ChangedObservation)
        }
      }
      Ok(())
    },
    current,
  )
}

///|
fn[E] LocalSDKReadDeliveryPreparation::validate_first_staged(
  self : LocalSDKReadDeliveryPreparation,
  validate : () -> Result[Unit, LocalSDKReadDeliveryIssue[E]],
  current : () -> Result[Unit, E],
) -> Result[Unit, LocalSDKReadDeliveryIssue[E]] {
  match self.first_phase {
    PreparedFirstDelivery => self.first_phase = CheckingFirstDelivery
    CheckingFirstDelivery => {
      self.first_phase = RefusedFirstDelivery
      return Err(ChangedObservation)
    }
    ValidatedFirstDelivery
    | RefusedFirstDelivery
    | UnknownFirstDelivery
    | CommittedFirstDelivery => return Err(ChangedObservation)
  }
  let observed = validate().bind(_ => {
    current().map_err(issue => Observation(issue))
  })
  match observed {
    Err(issue) => {
      self.first_phase = RefusedFirstDelivery
      Err(issue)
    }
    Ok(_) if self.first_phase is CheckingFirstDelivery => {
      self.first_phase = ValidatedFirstDelivery
      Ok(())
    }
    Ok(_) => Err(ChangedObservation)
  }
}

///|
/// Promotion requires the same precommit-validated preparation. Discovering
/// an existing streaming record cannot construct or promote this object.
pub fn LocalSDKReadDeliveryPreparation::observe_first_commit(
  self : LocalSDKReadDeliveryPreparation,
  outcome : LocalSDKFirstDeliveryOutcome,
) -> Bool {
  guard self.first_phase is ValidatedFirstDelivery else { return false }
  self.first_phase = match outcome {
    FirstCommitConfirmed => CommittedFirstDelivery
    FirstCommitUnknown => UnknownFirstDelivery
  }
  true
}

///|
/// Original bounded contracts for the same initial atomic Store installation.
/// Their wire bytes are neither a confirmed use nor a durable delivery ACK.
pub fn local_sdk_read_delivery_original(
  original : LocalSDKReadDeliveryPreparation,
  ordinal : Int,
) -> Result[(String, String), LocalSDKReadOriginalsIssue] {
  let contract = match ordinal {
    0 => original.grant
    1 => original.attempt
    2 => original.streaming
    _ => return Err(InvalidOriginal)
  }
  Ok(
    (
      @publication.publication_contract_json(contract),
      @publication.publication_contract_identity(contract),
    ),
  )
}

///|
pub fn local_sdk_read_delivery_attempt_key(
  original : LocalSDKReadDeliveryPreparation,
) -> String {
  original.attempt_key
}

///|
/// The physical supplier applies this original revision in the same TX as
/// the attempt/contracts/streaming record. A failed or unknown COMMIT retains
/// the original attempt and loans and proceeds only through explicit lookup.
pub fn local_sdk_read_delivery_usage_row(
  original : LocalSDKReadDeliveryPreparation,
) -> (String, Int64?, Bytes) {
  (
    original.usage_key,
    original.usage_revision,
    @utf8.encode(@publication.delivery_grant_usage_claim_wire(original.usage)),
  )
}

///|
/// Keep the original typed first-installation preparation for its CAS
/// projection. Wire bytes or saved metadata cannot reconstruct this nominal
/// preparation. This is not a Store ACK, byte-disclosure permit or new attempt.
pub fn[E] prepare_local_sdk_read_delivery_installation_for_source(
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
  observed_at : String,
  max_results : Int,
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, E],
  current : () -> Result[Unit, E],
) -> Result[LocalSDKReadDeliveryPreparation, LocalSDKReadDeliveryIssue[E]] {
  let prepared = match
    prepare_local_sdk_read_delivery_for_source(
      source, account, finite, selection, host_adoption_cid, owner, view, result_name,
      format, attempt_id, observed_at, max_results, read, current,
    ) {
    Ok(prepared) => prepared
    Err(issue) => return Err(issue)
  }
  match
    check_sdk_read_delivery_installation_slots(
      sdk_first_delivery_absence_targets(
        prepared.grant,
        prepared.attempt,
        prepared.streaming,
      ),
      (table, key) => read(table, key).map_err(issue => Observation(issue)),
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let final_grant = match
    issue_local_sdk_read_grant_for_source(
      source, account, finite, selection, host_adoption_cid, owner, view, result_name,
      format, attempt_id, observed_at, max_results, read, current,
    ) {
    Ok(grant) => grant
    Err(issue) => return Err(Store(issue))
  }
  if @publication.publication_contract_json(final_grant) !=
    @publication.publication_contract_json(prepared.grant) {
    return Err(ChangedObservation)
  }
  Ok(prepared)
}

///|
fn sdk_first_delivery_absence_targets(
  grant : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  streaming : @publication.PublicationContract,
) -> Array[(String, String, Int)] {
  let targets = [grant, attempt, streaming].map(contract => {
    (
      @publication.PUBLICATION_STORE_CONTRACT_NAMESPACE,
      @publication.publication_contract_identity(contract),
      0,
    )
  })
  targets.push(
    (
      @publication.PUBLICATION_STORE_DELIVERY_HEAD_NAMESPACE,
      @publication.publication_contract_identity(attempt),
      0,
    ),
  )
  targets
}

///|
fn[E] check_sdk_read_delivery_installation_slots(
  targets : Array[(String, String, Int)],
  read : (String, String) -> Result[
    @host.ClientJournalPhysicalRow?,
    LocalSDKReadDeliveryIssue[E],
  ],
) -> Result[Unit, LocalSDKReadDeliveryIssue[E]] {
  for (table, key, _) in targets {
    match read(table, key) {
      Err(issue) => return Err(issue)
      Ok(Some(_)) => return Err(UnresolvedUsage)
      Ok(None) => ()
    }
  }
  Ok(())
}

///|
/// Prepare one first-delivery group against the actual Store snapshot. The
/// attempt-bound evidence and grant share one original source and validation.
pub fn[E] prepare_local_sdk_read_delivery_group_for_source(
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
  observed_at : String,
  max_results : Int,
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, E],
  current : () -> Result[Unit, E],
  read_group? : ((Array[(String, String, Int)]) -> Result[
    Array[Result[@host.ClientJournalPhysicalRow?, E]],
    E,
  ])? = None,
) -> Result[LocalSDKReadDeliveryPreparation, LocalSDKReadDeliveryIssue[E]] {
  let (original, decision) = match
    sdk_read_store_observation(
      source, account, finite, selection, host_adoption_cid, owner, view, result_name,
      format, attempt_id, observed_at, max_results, read, current,
    ) {
    Ok(original) => original
    Err(issue) => return Err(Store(issue))
  }
  let grant = match
    issue_sdk_read_grant_for_original(
      original, finite, selection, result_name, format,
    ) {
    Ok(grant) => grant
    Err(issue) => return Err(Store(Grant(issue)))
  }
  let evidence = match decision {
    Append(row) | Retained(row) => row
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
      observed_at,
      read,
      install_group=true,
      evidence_append=decision is Append(_),
      read_group~,
    ) {
    Ok(prepared) => prepared
    Err(issue) => return Err(issue)
  }
  match
    check_sdk_read_original_current(
      original, source, account, owner, view, result_name, max_results, current,
    ) {
    Err(issue) => Err(Store(issue))
    Ok(_) => Ok(prepared)
  }
}

///|
/// The same original preparation has already observed an absent Attempt.
/// For the canonical Write an evidence row without its Attempt is unresolved.
/// Existing delivery lookup bypasses this reservation plan.
pub fn[E] LocalSDKReadDeliveryPreparation::prepare_first_evidence_reservation(
  self : LocalSDKReadDeliveryPreparation,
  maximum_scopes : Int64,
  observe_usage : (String, @host.ClientJournalPhysicalInventory) -> Result[
    @host.ClientJournalPhysicalInventory,
    E,
  ],
) -> Result[
  @host.ClientPublicationReadEvidenceReservation,
  LocalSDKReadDeliveryIssue[E],
] {
  guard self.install_evidence && self.first_phase is PreparedFirstDelivery else {
    return Err(ChangedObservation)
  }
  guard self.evidence_append else { return Err(UnresolvedUsage) }
  match
    @host.prepare_client_publication_read_evidence_reservation(
      self.request_scope,
      maximum_scopes,
      self.evidence.body.length().to_int64(),
      observe_usage,
    ) {
    Err(issue) => Err(Observation(issue))
    Ok(_) if !(self.first_phase is PreparedFirstDelivery) =>
      Err(ChangedObservation)
    Ok(Some(reservation)) => Ok(reservation)
    Ok(None) => Err(Store(Preparation(Codec(CapacityExceeded))))
  }
}

///|
/// Exact Store keys for the mutable phase of the original first delivery.
/// The physical supplier bounds each observation before copying its body.
pub fn sdk_read_delivery_phase_rows(
  first : LocalSDKReadDeliveryPreparation,
) -> Array[(String, String, Int)] {
  let attempt = @publication.publication_contract_identity(first.attempt)
  [
    (
      @publication.PUBLICATION_STORE_DELIVERY_ATTEMPT_NAMESPACE,
      first.attempt_key,
      @publication.PUBLICATION_STORE_CONTRACT_POINTER_BYTES,
    ),
    (
      @publication.PUBLICATION_STORE_READ_EVIDENCE_NAMESPACE,
      first.evidence.key,
      first.evidence.body.length(),
    ),
    (
      @publication.PUBLICATION_STORE_GRANT_USAGE_NAMESPACE,
      first.usage_key,
      65536,
    ),
    (
      @publication.PUBLICATION_STORE_DELIVERY_HEAD_NAMESPACE,
      attempt,
      @utf8.encode(@publication.publication_contract_json(first.streaming)).length(),
    ),
  ]
}

///|
/// The first delivery already owns the schema identity. In a closed Saved
/// read, bind that point to the same physical read as the delivery rows.
pub fn sdk_read_delivery_schema_target(
  first : LocalSDKReadDeliveryPreparation,
) -> (String, String, Int) {
  (
    @publication.PUBLICATION_STORE_SCHEMA_NAMESPACE,
    first.materials.read.result_schema_cid,
    65536,
  )
}

///|
fn sdk_read_delivery_usage_revision(
  prepared : LocalSDKReadDeliveryPreparation,
) -> Int64 {
  match prepared.usage_revision {
    Some(revision) => revision + 1L
    None => 0L
  }
}

///|
fn sdk_read_delivery_staged_rows(
  prepared : LocalSDKReadDeliveryPreparation,
) -> Array[(String, String, Int64, Bytes)] {
  let evidence = prepared.evidence
  @publication.publication_store_first_delivery_rows(
    (evidence.key, evidence.revision, evidence.body),
    prepared.grant,
    prepared.attempt,
    prepared.streaming,
    sdk_read_delivery_usage_revision(prepared),
    prepared.usage,
  )
}

///|
/// First delivery writes the authenticated evidence and ordered attempt group.
pub fn sdk_read_delivery_installation_mutations(
  prepared : LocalSDKReadDeliveryPreparation,
) -> Array[@host.ClientJournalPhysicalMutation] {
  let rows : Array[@host.ClientJournalPhysicalMutation] = []
  for
    ordinal, (namespace_name, key, _, body) in sdk_read_delivery_staged_rows(
      prepared,
    ) {
    if ordinal != 0 || prepared.install_evidence {
      rows.push({
        target: { namespace_name, key, },
        expected_revision: if namespace_name ==
          @publication.PUBLICATION_STORE_GRANT_USAGE_NAMESPACE {
          prepared.usage_revision
        } else {
          None
        },
        body,
      })
    }
  }
  rows
}

///|
/// Exact ordered targets for a bounded read of the seven staged rows.
pub fn sdk_read_delivery_staged_targets(
  prepared : LocalSDKReadDeliveryPreparation,
) -> Array[(String, String, Int)] {
  sdk_read_delivery_staged_rows(prepared).map(row => {
    let (table, key, _, body) = row
    (table, key, body.length())
  })
}

///|
pub fn[E] observe_sdk_read_delivery_group(
  prepared : LocalSDKReadDeliveryPreparation,
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, E],
) -> Result[Unit, LocalSDKReadDeliveryIssue[E]] {
  if !prepared.install_evidence {
    return Err(ChangedObservation)
  }
  for (table, key, revision, body) in sdk_read_delivery_staged_rows(prepared) {
    match check_sdk_read_delivery_row(table, key, revision, body, read) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
  }
  Ok(())
}

///|
fn[E] check_sdk_read_delivery_row(
  table : String,
  key : String,
  revision : Int64,
  body : Bytes,
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, E],
) -> Result[Unit, LocalSDKReadDeliveryIssue[E]] {
  match read(table, key) {
    Err(issue) => Err(Observation(issue))
    Ok(Some(row)) if row.key == key &&
      row.revision == revision &&
      row.body == body => Ok(())
    Ok(_) => Err(ChangedObservation)
  }
}

///|
const SDK_DELIVERY_INSTALLATION_MAX : Int = 1048576

///|
const SDK_DELIVERY_INSTALLATION_NODES : Int = 128

///|
const SDK_DELIVERY_INSTALLATION_DEPTH : Int = 6

///|
fn write_sdk_read_delivery_installation_row(
  writer : @encode.Writer,
  table : String,
  key : String,
  revision : Int64?,
  body : String,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  @encode.key(writer, "body")
  @encode.string_value(writer, body)
  @encode.key(writer, "key")
  @encode.string_value(writer, key)
  @encode.key(writer, "revision")
  match revision {
    None => @encode.null_value(writer)
    Some(revision) => @encode.decimal_number_value(writer, revision.to_string())
  }
  @encode.key(writer, "table")
  @encode.string_value(writer, table)
  @encode.end_object(writer)
}

///|
// Measure and emit the same ordered group, with its original evidence first.
fn write_sdk_read_delivery_installation(
  writer : @encode.Writer,
  prepared : LocalSDKReadDeliveryPreparation,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_array(writer)
  if prepared.install_evidence {
    let evidence = prepared.evidence
    let body = @utf8.decode(evidence.body) catch {
      _ => raise @encode.OutputLimit
    }
    write_sdk_read_delivery_installation_row(
      writer,
      @publication.PUBLICATION_STORE_READ_EVIDENCE_NAMESPACE,
      evidence.key,
      None,
      body,
    )
  }
  for contract in [prepared.grant, prepared.attempt, prepared.streaming] {
    write_sdk_read_delivery_installation_row(
      writer,
      @publication.PUBLICATION_STORE_CONTRACT_NAMESPACE,
      @publication.publication_contract_identity(contract),
      None,
      @publication.publication_contract_json(contract),
    )
  }
  let attempt_cid = @publication.publication_contract_identity(prepared.attempt)
  write_sdk_read_delivery_installation_row(
    writer,
    @publication.PUBLICATION_STORE_DELIVERY_ATTEMPT_NAMESPACE,
    prepared.attempt_key,
    None,
    attempt_cid,
  )
  write_sdk_read_delivery_installation_row(
    writer,
    @publication.PUBLICATION_STORE_GRANT_USAGE_NAMESPACE,
    prepared.usage_key,
    prepared.usage_revision,
    @publication.delivery_grant_usage_claim_wire(prepared.usage),
  )
  write_sdk_read_delivery_installation_row(
    writer,
    @publication.PUBLICATION_STORE_DELIVERY_HEAD_NAMESPACE,
    attempt_cid,
    None,
    @publication.publication_contract_json(prepared.streaming),
  )
  @encode.end_array(writer)
}

///|
/// Measure without allocating a transport body or re-reading the Store.
pub fn measure_sdk_read_delivery_installation(
  prepared : LocalSDKReadDeliveryPreparation,
) -> Int raise @encode.EncodeFailure {
  let writer = @encode.measuring_writer(
    SDK_DELIVERY_INSTALLATION_MAX,
    SDK_DELIVERY_INSTALLATION_NODES,
    SDK_DELIVERY_INSTALLATION_DEPTH,
  )
  write_sdk_read_delivery_installation(writer, prepared)
  @encode.finish_measurement(writer)
}

///|
/// Emit the same proposal inside the original measured physical capacity.
pub fn sdk_read_delivery_installation_wire(
  prepared : LocalSDKReadDeliveryPreparation,
  bytes : Int,
) -> String raise @encode.EncodeFailure {
  if bytes < 1 || bytes > SDK_DELIVERY_INSTALLATION_MAX {
    raise @encode.OutputLimit
  }
  let writer = @encode.writer(
    bytes,
    SDK_DELIVERY_INSTALLATION_NODES,
    SDK_DELIVERY_INSTALLATION_DEPTH,
  )
  write_sdk_read_delivery_installation(writer, prepared)
  @encode.finish(writer)
}

///|
/// Scratch for the same six streamed rows, apart from the output slot's wire
/// bytes. The canonical contract and usage text is borrowed from the proposal.
pub fn sdk_read_delivery_installation_transport_capacity(bytes : Int) -> Int64? {
  guard bytes >= 0 &&
    bytes <= SDK_DELIVERY_INSTALLATION_MAX &&
    @encode.text_writer_construction_inventory(
      bytes,
      SDK_DELIVERY_INSTALLATION_NODES,
      SDK_DELIVERY_INSTALLATION_DEPTH,
    )
    is Some(writer) else {
    return None
  }
  @execution.preparation_representation_cost({
    record_headers: writer.record_headers + 12L,
    reference_slots: writer.reference_slots + 20L,
    scalar_words: writer.scalar_words + 16L,
    owned_utf16_units: writer.owned_utf16_units + 20L,
    owned_wire_bytes: 0L,
  })
}

///|
/// Existing live-run entrance retains its original preflight/current checks.
pub fn[E] prepare_local_sdk_read_delivery_from_store(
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
  observed_at : String,
  max_results : Int,
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, E],
  current : () -> Result[Unit, E],
) -> Result[LocalSDKReadDeliveryPreparation, LocalSDKReadDeliveryIssue[E]] {
  prepare_local_sdk_read_delivery_for_source(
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
    observed_at,
    max_results,
    read,
    current,
  )
}

///|
/// Existing live-run entrance retains its original preflight/current checks.
pub fn[E] prepare_local_sdk_read_delivery_installation_from_store(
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
  observed_at : String,
  max_results : Int,
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, E],
  current : () -> Result[Unit, E],
) -> Result[LocalSDKReadDeliveryPreparation, LocalSDKReadDeliveryIssue[E]] {
  prepare_local_sdk_read_delivery_installation_for_source(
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
    observed_at,
    max_results,
    read,
    current,
  )
}
