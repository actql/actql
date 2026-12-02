///|
/// A terminal proposal for the exact streaming attempt and payload encoder.
/// The Node sink has physically finished before this entry is invoked;
/// returning these mutations is not acknowledgement of their COMMIT.
pub fn[E] prepare_local_node_values_sdk_success(
  delivery : LocalNodeValuesSDKDelivery,
  payload : LocalNodeValuesSDKPayload,
  saved : @host.ClientLocalSavedRunOriginal,
  account : @authorization.AdmittedAccountConfiguration,
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  attempt_id : String,
  observed_at : String,
  max_results : Int,
  read : (String, String, Int) -> Result[@host.ClientJournalPhysicalRow?, E],
  current : () -> Result[Unit, E],
  custody_lost : E,
) -> Result[
  (LocalSDKDeliveryTerminal, Array[@host.ClientJournalPhysicalMutation]),
  LocalSDKDeliveryTerminalIssue[E],
] {
  prepare_node_values_sdk_success(
    delivery, payload, observed_at, read, current, read_current => {
      validate_local_node_values_sdk_payload_current(
        delivery, payload, saved, account, owner, view, attempt_id, observed_at,
        max_results, read_current, current, custody_lost,
      )
    },
  )
}

///|
/// Reuse the original selected materials only after the Host reopens both
/// stores and matches the funded first-write observations. The streaming
/// head used for the terminal CAS still comes from this Write.
pub fn[E] prepare_local_node_values_sdk_success_from_original(
  delivery : LocalNodeValuesSDKDelivery,
  payload : LocalNodeValuesSDKPayload,
  account : @authorization.AdmittedAccountConfiguration,
  attempt_id : String,
  observed_at : String,
  read : (String, String, Int) -> Result[@host.ClientJournalPhysicalRow?, E],
  current : () -> Result[Unit, E],
  custody_lost : E,
) -> Result[
  (LocalSDKDeliveryTerminal, Array[@host.ClientJournalPhysicalMutation]),
  LocalSDKDeliveryTerminalIssue[E],
] {
  prepare_node_values_sdk_success(
    delivery, payload, observed_at, read, current, read_current => {
      validate_local_node_values_sdk_payload_original_current(
        delivery, payload, account, attempt_id, observed_at,
        read_current, current, custody_lost,
      )
    },
  )
}

///|
fn[E] prepare_node_values_sdk_success(
  delivery : LocalNodeValuesSDKDelivery,
  payload : LocalNodeValuesSDKPayload,
  observed_at : String,
  read : (String, String, Int) -> Result[@host.ClientJournalPhysicalRow?, E],
  current : () -> Result[Unit, E],
  validate : ((String, String, Int) -> Result[@host.ClientJournalPhysicalRow?, E]) -> Result[
    Unit,
    LocalSDKReadPayloadCodecIssue[E],
  ],
) -> Result[
  (LocalSDKDeliveryTerminal, Array[@host.ClientJournalPhysicalMutation]),
  LocalSDKDeliveryTerminalIssue[E],
] {
  let encoder = payload.encoding
  let first = delivery.progress.first
  guard delivery.progress.can_prepare_payload_terminal() &&
    encoder.terminal is None else {
    return Err(UnresolvedOriginal)
  }
  let head_namespace = @publication.PUBLICATION_STORE_DELIVERY_HEAD_NAMESPACE
  let head_key = @publication.publication_contract_identity(first.attempt)
  let mut observed_head : @host.ClientJournalPhysicalRow? = None
  let read_current = (namespace_name, key, extent) => {
    let found = read(namespace_name, key, extent)
    if namespace_name == head_namespace &&
      key == head_key &&
      found is Ok(Some(row)) {
      observed_head = Some(row)
    }
    found
  }
  match validate(read_current) {
    Ok(_) => ()
    Err(issue) => return Err(Current(issue))
  }
  let (receipt, record) = match
    encoder.prepare_successful_delivery_contracts(
      observed_at,
      delivery.max_bytes.to_int64(),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let terminal = encoder.retain_delivery_terminal(
    Some(receipt),
    record,
    Succeeded,
  )
  guard delivery.progress.retain_payload_terminal(terminal) else {
    return Err(ChangedOriginal)
  }
  let mutations = terminal.storage_mutations_from_store(
    (namespace_name, key) => {
      if namespace_name == head_namespace && key == head_key {
        // The streaming head has already been read and validated within this
        // same original Write. Its complete row is the CAS preimage.
        Ok(observed_head)
      } else {
        read(namespace_name, key, 0)
      }
    },
    current,
  )
  mutations.map(rows => (terminal, rows))
}

///|
/// Resolve uncertainty by observing the exact successor in a fresh, authorized
/// Read on the same Store. This observation owns neither a sink nor a writer.
pub fn[E] observe_local_node_values_sdk_terminal(
  delivery : LocalNodeValuesSDKDelivery,
  payload : LocalNodeValuesSDKPayload,
  terminal : LocalSDKDeliveryTerminal,
  saved : @host.ClientLocalSavedRunOriginal,
  account : @authorization.AdmittedAccountConfiguration,
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  attempt_id : String,
  max_results : Int,
  read : (String, String, Int) -> Result[@host.ClientJournalPhysicalRow?, E],
  current : () -> Result[Unit, E],
  custody_lost : E,
) -> Result[Unit, LocalSDKDeliveryTerminalIssue[E]] {
  guard delivery.progress.payload_encoding() is Some(encoding) &&
    physical_equal(encoding, payload.encoding) &&
    delivery.progress.payload_terminal() is Some(original) &&
    physical_equal(terminal, original) else {
    return Err(ChangedOriginal)
  }
  match current() {
    Err(issue) => return Err(Query(issue))
    Ok(_) => ()
  }
  match
    validate_node_values_sdk_delivery_binding(
      delivery, saved, account, owner, view, attempt_id, max_results,
    ) {
    Err(issue) => return Err(Current(issue))
    Ok(_) => ()
  }
  let targets = terminal.staged_successor_targets()
  match
    terminal.observe_staged_successor_rows((namespace_name, key) => {
      for target in targets {
        if target.0 == namespace_name && target.1 == key {
          return read(namespace_name, key, target.2)
        }
      }
      Err(custody_lost)
    }) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  current().map_err(issue => Query(issue))
}

///|
pub fn local_node_values_sdk_success_receipt(
  terminal : LocalSDKDeliveryTerminal,
) -> @publication.PublicationContract? {
  terminal.proposal.receipt
}

///|
/// The original physical reader and sink stop before requesting this terminal.
/// The retained first attempt still owns this cleanup even if read access was
/// revoked. The physical caller supplies no account authority or data sink.
pub fn[E] prepare_local_node_values_sdk_failure(
  delivery : LocalNodeValuesSDKDelivery,
  payload : LocalNodeValuesSDKPayload?,
  cancelled : Bool,
  observation : @publication.DeliverySinkFailureObservation,
  observed_at : String,
  read : (String, String, Int) -> Result[@host.ClientJournalPhysicalRow?, E],
  current : () -> Result[Unit, E],
  custody_lost : E,
) -> Result[
  (LocalSDKDeliveryTerminal, Array[@host.ClientJournalPhysicalMutation]),
  LocalSDKDeliveryTerminalIssue[E],
] {
  let first = delivery.progress.first
  guard delivery.progress.can_prepare_payload_terminal() else {
    return Err(UnresolvedOriginal)
  }
  let encoder = match (delivery.progress.payload_encoding(), payload) {
    (None, None) if observation is @publication.NoOffer => None
    (Some(expected), Some(held)) if physical_equal(expected, held.encoding) &&
      held.encoding.terminal is None => Some(held.encoding)
    _ => return Err(ChangedOriginal)
  }
  match current() {
    Err(issue) => return Err(Query(issue))
    Ok(_) => ()
  }
  let head_namespace = @publication.PUBLICATION_STORE_DELIVERY_HEAD_NAMESPACE
  let head_key = @publication.publication_contract_identity(first.attempt)
  let targets = sdk_read_delivery_phase_rows(first)
  let mut observed_head : @host.ClientJournalPhysicalRow? = None
  match
    observe_sdk_delivery_rows(first, (namespace_name, key) => {
      for target in targets {
        if target.0 == namespace_name && target.1 == key {
          let row = read(namespace_name, key, target.2)
          if namespace_name == head_namespace &&
            key == head_key &&
            row is Ok(Some(value)) {
            observed_head = Some(value)
          }
          return row
        }
      }
      Err(custody_lost)
    }) {
    Err(issue) => return Err(Current(issue))
    Ok(_) => ()
  }
  match current() {
    Err(issue) => return Err(Query(issue))
    Ok(_) => ()
  }
  let (confirmed, tail) = match encoder {
    None => (0L, None)
    Some(encoder) =>
      match encoder.sink.observe_failure(observation) {
        Ok(progress) => progress
        Err(issue) => return Err(Encoding(Sink(issue)))
      }
  }
  guard confirmed >= 0L && confirmed <= delivery.max_bytes.to_int64() else {
    return Err(ChangedOriginal)
  }
  let exposure = if tail is None { "exact" } else { "unknown_additional" }
  let record = match
    @publication.issue_delivery_record(
      first.attempt,
      Some(first.streaming),
      @publication.delivery_failure_terminal_state(
        @publication.prepare_delivery_failure_terminal(cancelled),
      ),
      confirmed.to_int(),
      exposure,
      tail,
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
  let disposition : SDKDeliveryTerminalDisposition = if cancelled {
    Cancelled
  } else {
    Failed
  }
  let terminal = sdk_delivery_terminal(first, None, record, disposition)
  if encoder is Some(original) {
    original.terminal = Some(terminal)
  }
  guard delivery.progress.retain_payload_terminal(terminal) else {
    return Err(ChangedOriginal)
  }
  let rows = terminal.storage_mutations_from_store(
    (namespace_name, key) => {
      if namespace_name == head_namespace && key == head_key {
        Ok(observed_head)
      } else {
        read(namespace_name, key, 0)
      }
    },
    current,
  )
  rows.map(mutations => (terminal, mutations))
}

///|
/// An uncertain terminal can only reconcile by reading the exact successor.
/// Same-store custody is independent of the public read permission.
pub fn[E] observe_local_node_values_sdk_failure(
  delivery : LocalNodeValuesSDKDelivery,
  terminal : LocalSDKDeliveryTerminal,
  read : (String, String, Int) -> Result[@host.ClientJournalPhysicalRow?, E],
  current : () -> Result[Unit, E],
  custody_lost : E,
) -> Result[Unit, LocalSDKDeliveryTerminalIssue[E]] {
  guard delivery.progress.payload_terminal() is Some(original) &&
    physical_equal(terminal, original) &&
    physical_equal(terminal.first, delivery.progress.first) &&
    terminal.disposition != Succeeded else {
    return Err(ChangedOriginal)
  }
  match current() {
    Err(issue) => return Err(Query(issue))
    Ok(_) => ()
  }
  let targets = terminal.staged_successor_targets()
  match
    terminal.observe_staged_successor_rows((namespace_name, key) => {
      for target in targets {
        if target.0 == namespace_name && target.1 == key {
          return read(namespace_name, key, target.2)
        }
      }
      Err(custody_lost)
    }) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  current().map_err(issue => Query(issue))
}
