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
  operations~ : NativeClientJournalOperationAccess,
) -> Result[Unit, NativeClientRunJournalIssue] {
  let reads = Some(operations.reads)
  if (original.grant is PreparationGrant(_)) != (target is Some(_)) {
    return Err(ChangedIntent)
  }
  let (count, revision, runs) = match
    grant_host.local_grant_custody(
      grant_crypto,
      retained_run~,
      selected_issuer~,
      capture~,
      operations~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  // A changed explicit operation cannot mint another allowance for the same
  // original preparation observation. Saved/entered/unknown use recovery
  // retains the first original grant, even if no response has been found.
  if original.grant is PreparationGrant(preparation) {
    let scope = @credential.local_preparation_credential_grant_scope(
      preparation,
    )
    let mut cursor = ""
    let mut checked = 0
    while true {
      let row = match
        scan_client_journal_value(
          grant_host.database,
          "client_local_grant_originals",
          cursor,
          reads,
        ) {
        Ok(value) => value
        Err(@sqlite.NotFound) => break
        Err(issue) => return Err(Physical(issue))
      }
      checked += 1
      if checked > count {
        return Err(CustodyLost)
      }
      let prior = match read_local_grant_original(grant_crypto, row) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      if prior.grant is PreparationGrant(previous) {
        let saved = @credential.local_preparation_credential_grant_scope(
          previous,
        )
        if saved.submission_scope_cid == scope.submission_scope_cid &&
          saved.operation_occurrence_cid == scope.operation_occurrence_cid &&
          saved.request_cid == scope.request_cid &&
          prior.operation_id != original.operation_id {
          return Err(Checkpoint(NeedsOriginalContinuation))
        }
      }
      cursor = row.key
    }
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
  let reservation_scope = local_original_grant_reservation_scope(original)
  let (entries, bytes) = runs.get(reservation_scope).unwrap_or((0, 0L))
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
      count,
      grant_host.journal.max_records,
    ) ||
    (
      !(original.grant is ResumeGrant(_)) &&
      (entries >= 64 || next_bytes > NATIVE_GRANT_RESERVATION_MIN_BYTES)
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
        "client_local_signing_candidate_originals",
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
    revision,
    @utf8.encode((count + 1).to_string()),
    operations,
  )
  .map(_ => ())
  .map_err(issue => Physical(issue))
}
