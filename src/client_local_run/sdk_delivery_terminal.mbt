///|
/// Original existing-Owner receipt and successor, not physical COMMIT ACK.
/// The first terminal time/body stays immutable across lost-response lookup.
struct LocalSDKDeliveryTerminal {
  first : LocalSDKReadDeliveryPreparation
  receipt : @publication.PublicationContract?
  record : @publication.PublicationContract
  head_key : String
  original_head : Bytes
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
  CapacityExceeded
  EncodingFailure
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
  max_results : Int,
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, E],
  current : () -> Result[Unit, E],
  cancelled? : Bool = false,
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
  if self.terminal is Some(original) {
    // An unattempted cached proposal does not acquire a new terminal timestamp.
    // An attempted/unknown write uses observation, never this preparation path.
    return if cancelled == (original.receipt is None) {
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
        confirmed.to_int(),
        exposure,
        offered,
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
    let summary = match self.confirm_sink() {
      Ok(value) => value
      Err(issue) => return Err(Encoding(issue))
    }
    if summary.confirmed_bytes < 0L ||
      summary.confirmed_bytes > 65536L ||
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
        summary.confirmed_bytes.to_int(),
        summary.delivered_sha256[7:].to_owned(),
        observed_at,
        65536,
        8192,
        64,
      ) {
      Ok((receipt, record)) => (Some(receipt), record)
      Err(issue) => return Err(Issuance(issue))
    }
  }
  let terminal : LocalSDKDeliveryTerminal = {
    first: self.first,
    receipt,
    record,
    head_key: @publication.publication_contract_identity(self.first.attempt),
    original_head: @utf8.encode(
      @publication.publication_contract_json(self.first.streaming),
    ),
  }
  self.terminal = Some(terminal)
  Ok(terminal)
}

///|
fn LocalSDKDeliveryTerminal::storage_contracts(
  self : LocalSDKDeliveryTerminal,
) -> Array[@publication.PublicationContract] {
  let contracts = []
  if self.receipt is Some(receipt) {
    contracts.push(receipt)
  }
  contracts.push(self.record)
  contracts
}

///|
/// Exact original streaming data owned by this terminal candidate.
pub fn LocalSDKDeliveryTerminal::original_streaming_head_row(
  self : LocalSDKDeliveryTerminal,
) -> @host.ClientJournalPhysicalRow {
  { key: self.head_key, revision: 0L, body: self.original_head, }
}

///|
/// The exact ordered keys needed before submitting the original terminal CAS.
/// The new contracts require absence. The current head requires its full body.
pub fn LocalSDKDeliveryTerminal::storage_targets(
  self : LocalSDKDeliveryTerminal,
) -> Array[(String, String, Int)] {
  let targets = self
    .storage_contracts()
    .map(contract => {
      (
        @publication.PUBLICATION_STORE_CONTRACT_NAMESPACE,
        @publication.publication_contract_identity(contract),
        0,
      )
    })
  targets.push(
    (
      @publication.PUBLICATION_STORE_DELIVERY_HEAD_NAMESPACE,
      self.head_key,
      self.original_head.length(),
    ),
  )
  targets
}

///|
/// Typed proposal for one same-Store transaction. The trusted physical caller
/// fences original scope/epoch/reader facts, applies these three CAS writes and
/// treats an attempted COMMIT failure as Unknown. This packet is never ACK.
pub fn[E] LocalSDKDeliveryTerminal::storage_mutations_from_store(
  self : LocalSDKDeliveryTerminal,
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, E],
  current : () -> Result[Unit, E],
) -> Result[
  Array[@host.ClientJournalPhysicalMutation],
  LocalSDKDeliveryTerminalIssue[E],
] {
  match current() {
    Err(issue) => return Err(Query(issue))
    Ok(_) => ()
  }
  let contracts = self.storage_contracts()
  for contract in contracts {
    let key = @publication.publication_contract_identity(contract)
    match read(@publication.PUBLICATION_STORE_CONTRACT_NAMESPACE, key) {
      Err(issue) => return Err(Query(issue))
      Ok(Some(_)) => return Err(UnresolvedOriginal)
      Ok(None) => ()
    }
  }
  match
    read(@publication.PUBLICATION_STORE_DELIVERY_HEAD_NAMESPACE, self.head_key) {
    Err(issue) => return Err(Query(issue))
    Ok(None) => return Err(MissingOriginal)
    Ok(Some(head)) =>
      if head.key != self.head_key ||
        head.revision != 0L ||
        head.body != self.original_head {
        return Err(ChangedOriginal)
      }
  }
  match current() {
    Err(issue) => return Err(Query(issue))
    Ok(_) => ()
  }
  Ok(
    self
    .storage_rows()
    .map(row => {
      let (namespace_name, key, expected_revision, body) = row
      { target: { namespace_name, key, }, expected_revision, body, }
    }),
  )
}

///|
fn LocalSDKDeliveryTerminal::storage_rows(
  self : LocalSDKDeliveryTerminal,
) -> Array[(String, String, Int64?, Bytes)] {
  @publication.publication_store_terminal_delivery_rows(
    self.first.attempt,
    self.record,
    self.receipt,
  )
}

///|
/// Retain the existing logical projection for callers still on this branch.
pub fn[E] LocalSDKDeliveryTerminal::storage_from_store(
  self : LocalSDKDeliveryTerminal,
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, E],
  current : () -> Result[Unit, E],
) -> Result[String, LocalSDKDeliveryTerminalIssue[E]] {
  let rows = match self.storage_mutations_from_store(read, current) {
    Ok(rows) => rows
    Err(issue) => return Err(issue)
  }
  try {
    let writer = @encode.writer(1048576, 64, 6)
    @encode.begin_array(writer)
    for row in rows {
      @encode.begin_object(writer)
      @encode.key(writer, "body")
      @encode.string_value(
        writer,
        @utf8.decode(row.body) catch {
          _ => raise @encode.OutputLimit
        },
      )
      @encode.key(writer, "key")
      @encode.string_value(writer, row.target.key)
      @encode.key(writer, "revision")
      match row.expected_revision {
        None => @encode.null_value(writer)
        Some(revision) =>
          @encode.decimal_number_value(writer, revision.to_string())
      }
      @encode.key(writer, "table")
      @encode.string_value(writer, row.target.namespace_name)
      @encode.end_object(writer)
    }
    @encode.end_array(writer)
    Ok(@encode.finish(writer))
  } catch {
    @encode.OutputLimit => Err(CapacityExceeded)
    _ => Err(EncodingFailure)
  }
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
  max_results : Int,
  staged : Array[@host.ClientJournalPhysicalStagedMutation],
  current : () -> Result[Unit, E],
) -> Result[Unit, LocalSDKDeliveryTerminalIssue[E]] {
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
  let count = if self.receipt is Some(_) { 3 } else { 2 }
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
      Ok(())
    Ok(_) => Err(ChangedOriginal)
  }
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
  max_results : Int,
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
  if saved.receipt.map(@publication.publication_contract_json) !=
    self.receipt.map(@publication.publication_contract_json) ||
    @publication.publication_contract_json(record) !=
    @publication.publication_contract_json(self.record) {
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
  max_results : Int,
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, E],
  current : () -> Result[Unit, E],
  cancelled? : Bool = false,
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
  max_results : Int,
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
