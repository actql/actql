///|
/// Original existing-Owner receipt and successor, not physical COMMIT ACK.
/// The first terminal time/body stays immutable across lost-response lookup.
struct LocalSDKDeliveryTerminal {
  first : LocalSDKReadDeliveryPreparation
  disposition : SDKDeliveryTerminalDisposition
  proposal : @publication.PublicationStoreTerminalProposal
  mut storage_phase : SDKTerminalStoragePhase
}

///|
priv enum SDKTerminalStoragePhase {
  Unoffered
  Offered
  Validated
  Consumed
}

///|
#derive(Eq)
priv enum SDKDeliveryTerminalDisposition {
  Succeeded
  Failed
  Cancelled
}

///|
pub(all) enum LocalSDKDeliveryTerminalIssue[E] {
  Current(LocalSDKReadPayloadCodecIssue[E])
  Observation(LocalSDKReadDeliveryObservationIssue[E])
  Query(E)
  Encoding(LocalSDKPayloadEncodingIssue)
  Issuance(@publication.DeliveryIssuanceIssue)
  ChangedOriginal
  MissingOriginal
  UnresolvedOriginal
}

///|
/// Reuse sink completion and delivery issuance after the original streaming
/// head/current/availability are observed. Preparing these bytes makes no
/// Store mutation, durable acknowledgement or Run terminal transition.
pub fn[E] LocalSDKPayloadEncoding::prepare_terminal_for_source(
  self : LocalSDKPayloadEncoding,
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
  max_results : Int32,
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, E],
  current : () -> Result[Unit, E],
  cancelled~ : Bool = false,
) -> Result[LocalSDKDeliveryTerminal, LocalSDKDeliveryTerminalIssue[E]] {
  match
    validate_local_sdk_payload_encoding_source_current(
      source,
      account,
      finite,
      selection,
      host_adoption_cid,
      owner,
      view,
      self.first,
      result_name,
      format,
      attempt_id,
      observed_at,
      max_results,
      read,
      current,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Current(issue))
  }
  let disposition = if cancelled { Cancelled } else { Succeeded }
  if self.terminal is Some(original) {
    // An unattempted cached proposal does not acquire a new terminal timestamp.
    // An attempted/unknown write uses observation, never this preparation path.
    return if disposition == original.disposition {
      Ok(original)
    } else {
      Err(ChangedOriginal)
    }
  }
  let (receipt, record) = if cancelled {
    if self.issue is Some(issue) {
      return Err(Encoding(issue))
    }
    let (confirmed, offered) = match self.sink.stop_unaccepted_offer() {
      Ok(prefix) => prefix
      Err(issue) => return Err(Encoding(Sink(issue)))
    }
    if confirmed < 0L || confirmed > 65536L {
      return Err(ChangedOriginal)
    }
    let exposure = if offered is None { "exact" } else { "unknown_additional" }
    let record = match
      @publication.issue_delivery_record(
        self.first.attempt,
        Some(self.first.streaming),
        @publication.delivery_failure_terminal_state(
          @publication.prepare_delivery_failure_terminal(true),
        ),
        confirmed,
        exposure,
        offered.map(value => value.to_int64()),
        None,
        None,
        None,
        observed_at,
        [],
        65536,
        8192,
        64,
      ) {
      Ok(record) => record
      Err(issue) => return Err(Issuance(issue))
    }
    (None, record)
  } else {
    match self.prepare_successful_delivery_contracts(observed_at, 65536L) {
      Ok((receipt, record)) => (Some(receipt), record)
      Err(issue) => return Err(issue)
    }
  }
  Ok(self.retain_delivery_terminal(receipt, record, disposition))
}

///|
fn[E] LocalSDKPayloadEncoding::prepare_successful_delivery_contracts(
  self : LocalSDKPayloadEncoding,
  observed_at : String,
  max_confirmed : Int64,
) -> Result[
  (@publication.PublicationContract, @publication.PublicationContract),
  LocalSDKDeliveryTerminalIssue[E],
] {
  let summary = match self.confirm_sink() {
    Ok(value) => value
    Err(issue) => return Err(Encoding(issue))
  }
  if summary.confirmed_bytes < 0L ||
    summary.confirmed_bytes > max_confirmed ||
    !summary.delivered_sha256.has_prefix("sha256:") {
    return Err(ChangedOriginal)
  }
  match
    @publication.prepare_result_delivery_success(
      self.materials.index,
      self.materials.manifest,
      self.first.grant,
      self.first.attempt,
      self.first.streaming,
      summary.confirmed_bytes,
      summary.delivered_sha256[7:].to_owned(),
      observed_at,
      65536,
      8192,
      64,
    ) {
    Ok(value) => Ok(value)
    Err(issue) => Err(Issuance(issue))
  }
}

///|
fn sdk_delivery_terminal(
  first : LocalSDKReadDeliveryPreparation,
  receipt : @publication.PublicationContract?,
  record : @publication.PublicationContract,
  disposition : SDKDeliveryTerminalDisposition,
) -> LocalSDKDeliveryTerminal {
  {
    first,
    disposition,
    proposal: @publication.publication_store_terminal_proposal(
      first.attempt,
      first.streaming,
      record,
      receipt,
    ),
    storage_phase: Unoffered,
  }
}

///|
/// Lend the original terminal CAS once. A refused physical offer leaves the
/// proposal available for original observation, but never for a second offer.
pub fn[T, E] LocalSDKDeliveryTerminal::offer_storage_write(
  self : Self,
  offer : () -> Result[T, E],
  unavailable : E,
) -> Result[T, E] {
  match self.storage_phase {
    Unoffered => ()
    Offered | Validated | Consumed => return Err(unavailable)
  }
  self.storage_phase = Consumed
  offer().map(original => {
    self.storage_phase = Offered
    original
  })
}

///|
/// Consume the staged result of that offer. Validation includes the original
/// physical Write's currentness checks and return of the lent transport.
pub fn[E] LocalSDKDeliveryTerminal::validate_storage_write(
  self : Self,
  validate : () -> Result[LocalSDKTerminalApplied, E],
  unavailable : E,
) -> Result[Unit, E] {
  guard self.storage_phase is Offered else { return Err(unavailable) }
  self.storage_phase = Consumed
  validate().bind(applied => {
    guard physical_equal(applied.terminal, self) else {
      return Err(unavailable)
    }
    self.storage_phase = Validated
    Ok(())
  })
}

///|
/// The original physical writer reports a known COMMIT and return once.
pub fn LocalSDKDeliveryTerminal::confirm_storage_write(self : Self) -> Bool {
  guard self.storage_phase is Validated else { return false }
  self.storage_phase = Consumed
  true
}

///|
fn LocalSDKPayloadEncoding::retain_delivery_terminal(
  self : LocalSDKPayloadEncoding,
  receipt : @publication.PublicationContract?,
  record : @publication.PublicationContract,
  disposition : SDKDeliveryTerminalDisposition,
) -> LocalSDKDeliveryTerminal {
  let terminal = sdk_delivery_terminal(self.first, receipt, record, disposition)
  self.terminal = Some(terminal)
  terminal
}

///|
/// The second synchronous borrow of one terminal Write. The Common proposal
/// owns the expected head, so the earlier physical row need not be retained.
struct LocalSDKTerminalStorageRead[E] {
  terminal : LocalSDKDeliveryTerminal
  head_confirmed : Bool
  current : () -> Result[Unit, E]
}

///|
/// Compare the earlier observation while its original transfer is still lent.
/// A closed reader must supply its exact head before the next window.
pub fn[E] LocalSDKDeliveryTerminal::storage_read(
  self : Self,
  closed : Bool,
  observed : @host.ClientJournalPhysicalRow?,
  current : () -> Result[Unit, E],
  unavailable : E,
) -> Result[LocalSDKTerminalStorageRead[E], E] {
  if closed {
    guard observed is Some(row) &&
      (row.key, row.revision, row.body) == self.proposal.streaming_head() else {
      return Err(unavailable)
    }
  }
  Ok({ terminal: self, head_confirmed: closed, current, })
}

///|
/// The new contracts require absence. An unconfirmed head needs its full body.
pub fn[E] LocalSDKTerminalStorageRead::targets(
  self : Self[E],
) -> Array[(String, String, Int32)] {
  let proposal = self.terminal.proposal
  let targets = proposal
    .contract_keys()
    .map(key => (@publication.PUBLICATION_STORE_CONTRACT_NAMESPACE, key, 0))
  if !self.head_confirmed {
    targets.push(
      (
        @publication.PUBLICATION_STORE_DELIVERY_HEAD_NAMESPACE,
        proposal.head_key,
        proposal.streaming_head_bytes(),
      ),
    )
  }
  targets
}

///|
pub fn[E] LocalSDKTerminalStorageRead::is_head_position(
  self : Self[E],
  position : Int32,
) -> Bool {
  !self.head_confirmed &&
  position == self.terminal.proposal.contract_keys().length()
}

///|
/// Consume the exact window inside that same original Write. This prepares
/// mutation data before the physical storage acknowledgement.
pub fn[E] LocalSDKTerminalStorageRead::mutations(
  self : Self[E],
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, E],
) -> Result[
  Array[@host.ClientJournalPhysicalMutation],
  LocalSDKDeliveryTerminalIssue[E],
] {
  match (self.current)() {
    Err(issue) => return Err(Query(issue))
    Ok(_) => ()
  }
  let proposal = self.terminal.proposal
  for key in proposal.contract_keys() {
    match read(@publication.PUBLICATION_STORE_CONTRACT_NAMESPACE, key) {
      Err(issue) => return Err(Query(issue))
      Ok(Some(_)) => return Err(UnresolvedOriginal)
      Ok(None) => ()
    }
  }
  if !self.head_confirmed {
    match
      read(
        @publication.PUBLICATION_STORE_DELIVERY_HEAD_NAMESPACE,
        proposal.head_key,
      ) {
      Err(issue) => return Err(Query(issue))
      Ok(None) => return Err(MissingOriginal)
      Ok(Some(head)) =>
        if (head.key, head.revision, head.body) != proposal.streaming_head() {
          return Err(ChangedOriginal)
        }
    }
  }
  match (self.current)() {
    Err(issue) => return Err(Query(issue))
    Ok(_) => ()
  }
  Ok(
    proposal
    .mutations()
    .map(row => {
      let (namespace_name, key, expected_revision, body) = row
      { target: { namespace_name, key, }, expected_revision, body, }
    }),
  )
}

///|
/// Direct callers observe the head with the absent contract keys.
pub fn[E] LocalSDKDeliveryTerminal::storage_mutations_from_store(
  self : Self,
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, E],
  current : () -> Result[Unit, E],
) -> Result[
  Array[@host.ClientJournalPhysicalMutation],
  LocalSDKDeliveryTerminalIssue[E],
] {
  let observation : LocalSDKTerminalStorageRead[E] = {
    terminal: self,
    head_confirmed: false,
    current,
  }
  observation.mutations(read)
}

///|
priv struct SDKTerminalSuccessorRow {
  table : String
  key : String
  original : (Int64, Bytes)?
}

///|
fn sdk_terminal_applied_row(
  row : (String, String, Int64?, Bytes),
) -> SDKTerminalSuccessorRow {
  let (table, key, expected_revision, body) = row
  let revision = expected_revision.map(previous => previous + 1L).unwrap_or(0L)
  { table, key, original: Some((revision, body)), }
}

///|
fn SDKTerminalSuccessorRow::matches(
  self : SDKTerminalSuccessorRow,
  row : @host.ClientJournalPhysicalRow,
) -> Bool {
  self.original is Some((revision, body)) &&
  row.key == self.key &&
  row.revision == revision &&
  row.body == body
}

///|
fn LocalSDKDeliveryTerminal::staged_successor_rows(
  self : LocalSDKDeliveryTerminal,
) -> Array[SDKTerminalSuccessorRow] {
  let terminal = self.proposal.mutations()
  let head = sdk_terminal_applied_row(terminal.pop().unwrap())
  let first = self.first
  let evidence = first.evidence
  let contract_row = contract => SDKTerminalSuccessorRow::{
    table: @publication.PUBLICATION_STORE_CONTRACT_NAMESPACE,
    key: @publication.publication_contract_identity(contract),
    original: Some(
      (0L, @utf8.encode(@publication.publication_contract_json(contract))),
    ),
  }
  let rows : Array[SDKTerminalSuccessorRow] = [
    {
      table: @publication.PUBLICATION_STORE_DELIVERY_ATTEMPT_NAMESPACE,
      key: first.attempt_key,
      original: Some((0L, @utf8.encode(self.proposal.head_key))),
    },
    contract_row(first.attempt),
    {
      table: @publication.PUBLICATION_STORE_READ_EVIDENCE_NAMESPACE,
      key: evidence.key,
      original: Some((evidence.revision, evidence.body)),
    },
    contract_row(first.grant),
    {
      table: @publication.PUBLICATION_STORE_GRANT_USAGE_NAMESPACE,
      key: first.usage_key,
      original: None,
    },
    head,
  ]
  for row in terminal {
    rows.push(sdk_terminal_applied_row(row))
  }
  rows
}

///|
/// Supply bounded exact keys in the same order Common validates them. The
/// original terminal write transaction owns the physical rows it returns.
pub fn LocalSDKDeliveryTerminal::staged_successor_targets(
  self : LocalSDKDeliveryTerminal,
) -> Array[(String, String, Int32)] {
  self
  .staged_successor_rows()
  .map(row => {
    let limit = match row.original {
      Some((_, body)) => body.length()
      None => 65536
    }
    (row.table, row.key, limit)
  })
}

///|
/// Applied revisions checked against this nominal terminal proposal.
/// The physical writer still owns the COMMIT and its reply.
struct LocalSDKTerminalApplied {
  terminal : LocalSDKDeliveryTerminal
}

///|
/// Validate the ordered physical replies to this exact terminal proposal.
/// The entered writer owns the original offer and admits no other writes
/// between its prewrite observations and these staged revisions.
pub fn[E] LocalSDKDeliveryTerminal::validate_applied_for_source(
  self : LocalSDKDeliveryTerminal,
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
  staged : Array[@host.ClientJournalPhysicalStagedMutation],
  current : () -> Result[Unit, E],
) -> Result[LocalSDKTerminalApplied, LocalSDKDeliveryTerminalIssue[E]] {
  match current() {
    Err(issue) => return Err(Query(issue))
    Ok(_) => ()
  }
  let first = self.first
  guard first.first_phase is CommittedFirstDelivery else {
    return Err(UnresolvedOriginal)
  }
  match
    check_sdk_payload_binding(
      source, account, finite, selection, host_adoption_cid, view, first, result_name,
      format, attempt_id,
    ) {
    Err(issue) => return Err(Current(issue))
    Ok(_) => ()
  }
  let count = if self.proposal.receipt is Some(_) { 3 } else { 2 }
  guard staged.length() == count else { return Err(ChangedOriginal) }
  for ordinal in 0..<count {
    let expected = if ordinal == count - 1 { 1L } else { 0L }
    if !(staged[ordinal] is @host.AppliedMutation(actual) && actual == expected) {
      return Err(ChangedOriginal)
    }
  }
  match current() {
    Err(issue) => return Err(Query(issue))
    Ok(_) => ()
  }
  match source.validate_view(owner, view) {
    Err(issue) => return Err(Current(Store(Preparation(issue))))
    Ok(_) => ()
  }
  match owner.observed_result_read_materials(view, result_name, max_results) {
    Err(issue) => Err(Current(Store(Preparation(StoredChain(issue)))))
    Ok(actual) if @publication.publication_contract_identity(actual.index) ==
      @publication.publication_contract_identity(first.materials.index) =>
      Ok({ terminal: self, })
    Ok(_) => Err(ChangedOriginal)
  }
}

///|
fn[E] LocalSDKDeliveryTerminal::observe_staged_successor_rows(
  self : LocalSDKDeliveryTerminal,
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, E],
) -> Result[Unit, LocalSDKDeliveryTerminalIssue[E]] {
  let first = self.first
  for expected in self.staged_successor_rows() {
    let row = match read(expected.table, expected.key) {
      Err(issue) => return Err(Query(issue))
      Ok(None) if expected.table ==
        @publication.PUBLICATION_STORE_READ_EVIDENCE_NAMESPACE =>
        return Err(Current(Store(MissingEvidence)))
      Ok(None) => return Err(MissingOriginal)
      Ok(Some(row)) if row.key == expected.key => row
      Ok(Some(_)) => return Err(ChangedOriginal)
    }
    if expected.original is Some(_) {
      if !expected.matches(row) {
        return Err(ChangedOriginal)
      }
      continue
    }
    if row.revision < 0L || row.body.length() > 65536 {
      return Err(ChangedOriginal)
    }
    let usage = @utf8.decode(row.body) catch {
      _ => return Err(ChangedOriginal)
    }
    match
      @publication.prepare_delivery_grant_usage_claim(
        first.grant,
        Some(usage),
        first.attempt,
        65536,
        8192,
        64,
      ) {
      Err(issue) => return Err(Observation(Usage(issue)))
      Ok(claim) if @publication.delivery_grant_usage_claim_is_new(claim) =>
        return Err(MissingOriginal)
      Ok(_) => ()
    }
  }
  Ok(())
}

///|
/// Validate only the actually saved successor/receipt through existing lookup
/// and success-evidence Owners. Query failure remains distinct from absence;
/// lookup grants no write retry, payload replay or execution permission.
pub fn[E] LocalSDKDeliveryTerminal::observe_for_source(
  self : LocalSDKDeliveryTerminal,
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
) -> Result[Unit, LocalSDKDeliveryTerminalIssue[E]] {
  let saved = match
    observe_local_sdk_read_delivery_for_source(
      source, account, finite, selection, host_adoption_cid, owner, view, result_name,
      format, attempt_id, max_results, read, current,
    ) {
    Ok(saved) => saved
    Err(issue) => return Err(Observation(issue))
  }
  if @publication.publication_contract_json(saved.grant) !=
    @publication.publication_contract_json(self.first.grant) ||
    @publication.publication_contract_json(saved.attempt) !=
    @publication.publication_contract_json(self.first.attempt) {
    return Err(ChangedOriginal)
  }
  guard saved.record is Some(record) else { return Err(UnresolvedOriginal) }
  if saved.action == @publication.DeliveryRejectUnresolvedAttempt {
    return Err(UnresolvedOriginal)
  }
  if !self.proposal.matches(record, saved.receipt) {
    return Err(ChangedOriginal)
  }
  match current() {
    Err(issue) => Err(Query(issue))
    Ok(_) => Ok(())
  }
}

///|
/// Existing live-run entry preserves its original preflight/current checks.
pub fn[E] LocalSDKPayloadEncoding::prepare_terminal_from_store(
  self : LocalSDKPayloadEncoding,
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
  max_results : Int32,
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, E],
  current : () -> Result[Unit, E],
  cancelled~ : Bool = false,
) -> Result[LocalSDKDeliveryTerminal, LocalSDKDeliveryTerminalIssue[E]] {
  self.prepare_terminal_for_source(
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
    cancelled~,
  )
}

///|
/// Existing live-run entry preserves its original preflight/current checks.
pub fn[E] LocalSDKDeliveryTerminal::observe_from_store(
  self : LocalSDKDeliveryTerminal,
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
) -> Result[Unit, LocalSDKDeliveryTerminalIssue[E]] {
  self.observe_for_source(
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
