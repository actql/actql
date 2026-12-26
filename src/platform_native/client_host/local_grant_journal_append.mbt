///|
// Storage in the same original Host/Journal Owner. The enclosing variant-specific
// opaque caller still supplies its independently current operation fence; this
// private function neither acquires issuer authority nor creates a transaction.
fn append_local_owned_grant_original_locked(
  grant_host : NativeLocalHostConnection,
  grant_crypto : @crypto.Library,
  original : NativeLocalGrantOriginal,
  current : () -> Result[Unit, NativeClientRunJournalIssue],
  target~ : NativeLocalPreparationOriginalTarget? = None,
  host_prepared~ : NativeLocalPreparedHostAnswer? = None,
  resolution_proof~ : @checkpoint.PreparedResolutionProof? = None,
  retained_run~ : NativeClientRunRecord? = None,
  selected_issuer~ : NativeLocalCredentialIssuerBinding? = None,
  capture~ : NativeLocalJournalCapture? = None,
  scoped_resume~ : Bool = false,
  audited_initial_signing~ : NativeLocalGrantCustody? = None,
  operations~ : NativeClientJournalOperationAccess,
) -> Result[Unit, NativeClientRunJournalIssue] {
  let reads = Some(operations.reads)
  if (original.grant is PreparationGrant(_)) != (target is Some(_)) {
    return Err(ChangedIntent)
  }
  let (issued_count, issued_revision) = if audited_initial_signing
    is Some(custody) &&
    original.grant is SigningGrant(_) &&
    original.initial_issue is Some(_) {
    (custody.issued_count, custody.issued_revision)
  } else if scoped_resume && original.grant is ResumeGrant(_) {
    match grant_host.local_grant_issuance(reads) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
  } else {
    match
      grant_host.local_grant_custody(
        grant_crypto,
        retained_run~,
        selected_issuer~,
        capture~,
        appending=Some(original),
        operations~,
      ) {
      Ok(value) => (value.issued_count, value.issued_revision)
      Err(issue) => return Err(issue)
    }
  }
  let debit = match
    grant_host.read_local_grant_debit_locked(original, issued_count, operations) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if original.grant is SigningGrant(_) {
    match
      grant_host.same_signing_operation_locked(
        original,
        resolution_proof~,
        reads~,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  let key = match
    local_grant_original_key(
      grant_crypto,
      original.request,
      original.operation_id,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let reservation_scope = debit.scope
  let scoped = debit.scoped
    .map(value => value.1)
    .unwrap_or(native_empty_grant_balance())
  let entries = scoped.originals
  let bytes = scoped.bytes
  let max_objects = grant_host.journal.max_records.to_int64()
  let max_bytes = max_objects * NATIVE_GRANT_RESERVATION_MIN_BYTES
  // Existing custody was checked above. Reserve the first bucket before
  // encoding the grant and retire it with the transaction if encoding fails.
  if entries == 0 {
    match
      reserve_client_journal_capacity(
        grant_host.database,
        "client_local_grant_originals",
        reservation_scope,
        NATIVE_GRANT_RESERVATION_MIN_BYTES,
        1L,
        max_bytes,
        max_objects,
        operations,
      ) {
      Ok(true) => ()
      Ok(false) | Err(@sqlite.Collision) => return Err(CustodyLost)
      Err(@sqlite.CapacityExceeded) => return Err(CapacityExceeded)
      Err(issue) => return Err(Physical(issue))
    }
  }
  let packet = match local_grant_original_packet(original) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let prepared_packet = match host_prepared {
    None => None
    Some(prepared) =>
      match local_host_prepared_packet(grant_host, original, prepared) {
        Ok(value) => Some(value)
        Err(issue) => return Err(issue)
      }
  }
  // The typed Host grant must retain exactly one complete preparation.
  if (local_host_preparation_kind(original) is Some(_)) !=
    (prepared_packet is Some(_)) {
    return Err(ChangedIntent)
  }
  let target_packet = match target {
    Some(value) =>
      match local_preparation_target_record(grant_host, original, value) {
        Ok(body) => Some(body)
        Err(issue) => return Err(issue)
      }
    None => None
  }
  match
    read_client_journal_value(
      grant_host.database,
      "client_local_grant_originals",
      key,
      reads,
    ) {
    Ok(row) if row.revision == 0L && row.body == packet => {
      if entries == 0L {
        return Err(CustodyLost)
      }
      if target_packet is Some(body) {
        match
          read_client_journal_value(
            grant_host.database,
            "client_local_preparation_target_originals",
            key,
            reads,
          ) {
          Ok(saved) if saved.revision == 0L && saved.body == body => ()
          Ok(_) => return Err(ChangedIntent)
          Err(@sqlite.NotFound) => return Err(CustodyLost)
          Err(issue) => return Err(Physical(issue))
        }
      }
      if prepared_packet is Some(body) {
        match local_initial_host_prepared_locked(grant_host, original, reads~) {
          Ok(saved) if saved == body => ()
          Ok(_) => return Err(ChangedIntent)
          Err(issue) => return Err(issue)
        }
      }
      return current()
    }
    Ok(_) => return Err(ChangedIntent)
    Err(@sqlite.NotFound) => ()
    Err(issue) => return Err(Physical(issue))
  }
  let appended_bytes = packet.length() +
    target_packet.map(body => body.length()).unwrap_or(0) +
    prepared_packet.map(body => body.length()).unwrap_or(0)
  let next_bytes = bytes + appended_bytes.to_int64()
  if !local_journal_related_append_available(
      issued_count,
      grant_host.journal.max_records,
    ) ||
    (
      !(original.grant is ResumeGrant(_)) &&
      (entries >= 64L || next_bytes > NATIVE_GRANT_RESERVATION_MIN_BYTES)
    ) {
    return Err(CapacityExceeded)
  }
  // Recheck actual authority and the typed original fence after finite
  // encoding and physical reads, immediately before the immutable append.
  match current() {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let previous_size = native_grant_reservation_bytes(bytes)
  let desired_size = native_grant_reservation_bytes(next_bytes)
  if desired_size > previous_size {
    match
      (operations.grow_capacity)(
        false,
        "client_local_grant_originals",
        reservation_scope,
        { reserved_bytes: previous_size, reserved_objects: 1L, },
        desired_size - previous_size,
        0L,
        max_bytes,
        max_objects,
      ) {
      Ok(_) => ()
      Err(@sqlite.CapacityExceeded) => return Err(CapacityExceeded)
      Err(@sqlite.Collision) => return Err(CustodyLost)
      Err(issue) => return Err(Physical(issue))
    }
  }
  match
    insert_client_journal_value(
      grant_host.database,
      "client_local_grant_originals",
      key,
      packet,
      operations,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Physical(issue))
  }
  if target_packet is Some(body) {
    match
      insert_client_journal_value(
        grant_host.database,
        "client_local_preparation_target_originals",
        key,
        body,
        operations,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(Physical(issue))
    }
  }
  if prepared_packet is Some(body) {
    match
      insert_client_journal_value(
        grant_host.database,
        "client_local_host_attestation_prepared_originals",
        local_initial_host_prepared_key(original),
        body,
        operations,
      ) {
      Ok(0L) => ()
      Ok(_) => return Err(CustodyLost)
      Err(issue) => return Err(Physical(issue))
    }
  }
  compare_exchange_client_journal_value(
    grant_host.database,
    "client_local_grant_custody",
    "issued",
    issued_revision,
    @utf8.encode((issued_count + 1).to_string()),
    operations,
  )
  .map_err(issue => NativeClientRunJournalIssue::Physical(issue))
  .bind(_ => {
    let companions = (if target_packet is Some(_) { 1L } else { 0L }) +
      (if prepared_packet is Some(_) { 1L } else { 0L })
    grant_host.commit_local_grant_debit_locked(
      debit,
      1L,
      companions,
      appended_bytes.to_int64(),
      operations,
    )
  })
}
