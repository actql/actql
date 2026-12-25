///|
// Borrow only the clock value from the exact signed operation. The existing
// emitters and signing admission still own the decision, paired evidence,
// current Account and use, and the preimage comparison.
fn NativeLocalSavedEffectReview::initial_effect_signing_time(
  self : NativeLocalSavedEffectReview,
  checkpoint_cid : String,
) -> Result[String?, NativeLocalSavedEffectResolutionIssue] {
  let request = self.selected.request
  self.capture
  .with_original_journal_queries((host, queries) => {
    let operations = queries.operation_access()
    let original = operations.reads
    let reads : NativeClientJournalReadAccess = {
      ..original,
      read: (table, key) => {
        match table {
          "client_local_grant_originals"
          | "client_local_signing_result_originals"
          | "client_local_signing_candidate_originals" =>
            (original.read_bounded)(
              table,
              key,
              NATIVE_GRANT_RESERVATION_MIN_BYTES,
            )
          _ => (original.read)(table, key)
        }
      },
    }
    let operations = { ..operations, reads, }
    queries.with_original_journal_snapshot(reads, () => {
      host
      .read_initial_effect_signing_time_locked(
        request,
        "reviewer/" + checkpoint_cid,
        None,
        "decided_at",
        operations,
      )
      .bind(time => {
        if time is Some(_) {
          Ok(time)
        } else {
          host.read_initial_effect_signing_time_locked(
            request,
            "approval/" + checkpoint_cid,
            Some("compatibility_approval"),
            "approved_at",
            operations,
          )
        }
      })
      .map_err(issue => Journal(issue))
    })
  })
  .map_err(issue => SavedResolutionOriginal(issue))
}

///|
fn NativeLocalHostConnection::read_initial_effect_signing_time_locked(
  self : NativeLocalHostConnection,
  request : @host.ClientRequestIdentity,
  operation_id : String,
  parent : String?,
  field : String,
  operations : NativeClientJournalOperationAccess,
) -> Result[String?, NativeClientRunJournalIssue] {
  let key = match
    local_grant_original_key(self.epoch.crypto, request, operation_id) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let reads = Some(operations.reads)
  let row = match
    read_client_journal_value(
      self.database,
      "client_local_grant_originals",
      key,
      reads,
    ) {
    Ok(value) => value
    Err(@sqlite.NotFound) => return Ok(None)
    Err(issue) => return Err(Physical(issue))
  }
  let original = match
    read_local_grant_original(self.epoch.crypto, {
      key,
      body: row.body,
      revision: row.revision,
    }) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let history = match
    local_initial_signing_original_history_locked(self, original, operations~) {
    Ok(value) if value.observed_outcome() == @credential_resource.Succeeded =>
      value
    _ => return Err(CustodyLost)
  }
  let (_, candidate) = match
    read_local_signing_result_in_original_snapshot(
      self,
      original,
      history.original_use(),
      reads,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard candidate is Some(wire) else { return Err(CustodyLost) }
  let units = wire.length()
  let limits = native_checkpoint_limits()
  guard units > 0 &&
    units <= limits.max_wire_bytes &&
    native_effect_ledger_entry_admission_quote(
      Int32::min(limits.max_wire_bytes, units * 3),
      { ..limits, max_nodes: Int32::min(units, limits.max_nodes), },
    )
    is Some((retained, execution, raw)) &&
    operations.reads.before_metadata_construction is Some(fund) else {
    return Err(CapacityExceeded)
  }
  fund(retained, execution, raw)
  .bind(_ => read_saved_effect_signing_time(wire, parent, field))
  .map(value => Some(value))
}

///|
fn read_saved_effect_signing_time(
  wire : String,
  parent : String?,
  field : String,
) -> Result[String, NativeClientRunJournalIssue] {
  guard checkpoint_cursor(wire) is Some(cursor) &&
    @decode.open_object(cursor) is Ok(object) else {
    return Err(CustodyLost)
  }
  let body = match parent {
    None => object
    Some(name) => {
      guard @decode.lookup(object, name) is Some(nested) &&
        @decode.open_object(nested) is Ok(nested) else {
        return Err(CustodyLost)
      }
      nested
    }
  }
  guard @decode.lookup(body, field) is Some(value) &&
    @decode.text(value) is Ok(value) else {
    return Err(CustodyLost)
  }
  Ok(value)
}
