///|
/// A terminal proposal for the exact streaming attempt and payload encoder.
/// The Node sink has physically finished before this entry is invoked;
/// returning these mutations is not acknowledgement of their COMMIT.
pub fn[E] prepare_local_node_values_sdk_success(
  delivery : LocalNodeValuesSDKDelivery,
  payload : LocalNodeValuesSDKPayload,
  observed_at : String,
) -> Result[
  (LocalSDKDeliveryTerminal, Array[@host.ClientJournalPhysicalMutation]),
  LocalSDKDeliveryTerminalIssue[E],
] {
  let encoder = payload.encoding
  guard delivery.progress.can_prepare_payload_terminal() &&
    delivery.progress.payload_encoding() is Some(original) &&
    physical_equal(original, encoder) &&
    encoder.terminal is None else {
    return Err(UnresolvedOriginal)
  }
  let (receipt, record) = match
    encoder.prepare_successful_delivery_contracts(
      observed_at,
      delivery.max_bytes,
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
  Ok((terminal, terminal.storage_mutations()))
}

///|
/// Resolve uncertainty by observing the exact successor in a fresh
/// Read on the same Store. This observation owns neither a sink nor a writer.
pub fn[E] observe_local_node_values_sdk_terminal(
  delivery : LocalNodeValuesSDKDelivery,
  payload : LocalNodeValuesSDKPayload,
  terminal : LocalSDKDeliveryTerminal,
  read : (String, String, Int32) -> Result[@host.ClientJournalPhysicalRow?, E],
) -> Result[Unit, LocalSDKDeliveryTerminalIssue[E]] {
  guard delivery.progress.payload_encoding() is Some(encoding) &&
    physical_equal(encoding, payload.encoding) &&
    delivery.progress.payload_terminal() is Some(original) &&
    physical_equal(terminal, original) else {
    return Err(ChangedOriginal)
  }
  terminal.observe_staged_successor_rows(read)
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
  let (confirmed, tail) = match encoder {
    None => (0L, None)
    Some(encoder) =>
      match encoder.sink.observe_failure(observation) {
        Ok(progress) => progress
        Err(issue) => return Err(Encoding(Sink(issue)))
      }
  }
  guard confirmed >= 0L && confirmed <= delivery.max_bytes else {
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
      confirmed,
      exposure,
      tail.map(value => value.to_int64()),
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
  Ok((terminal, terminal.storage_mutations()))
}

///|
/// An uncertain terminal can only reconcile by reading the exact successor.
/// Same-store custody is independent of the public read permission.
pub fn[E] observe_local_node_values_sdk_failure(
  delivery : LocalNodeValuesSDKDelivery,
  terminal : LocalSDKDeliveryTerminal,
  read : (String, String, Int32) -> Result[@host.ClientJournalPhysicalRow?, E],
) -> Result[Unit, LocalSDKDeliveryTerminalIssue[E]] {
  guard delivery.progress.payload_terminal() is Some(original) &&
    physical_equal(terminal, original) &&
    physical_equal(terminal.first, delivery.progress.first) &&
    terminal.disposition != Succeeded else {
    return Err(ChangedOriginal)
  }
  terminal.observe_staged_successor_rows(read)
}
