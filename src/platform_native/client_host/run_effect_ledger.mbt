///|
fn native_client_effect_ledger_limits() -> @checkpoint.WireLimits {
  native_client_effect_storage_profile.ledger
}

///|
fn native_effect_companion_entry_limit() -> Int {
  let (items, transitions) = @host.native_client_checkpoint_companion_bounds()
  items * transitions
}

///|
fn effect_ledger_head(
  entries : Array[@effect.EffectLedgerEntry],
  locator_cid : String,
) -> @effect.EffectLedgerEntry? {
  let mut head = None
  for entry in entries {
    if @effect.effect_ledger_entry_locator_cid(entry) == locator_cid {
      head = Some(entry)
    }
  }
  head
}

///|
fn effect_ledger_custody_body(record : NativeClientRunRecord) -> Bytes? {
  effect_ledger_custody_writer(record)
  .to_option()
  .map(writer => @utf8.encode(writer.to_string()))
}

///|
/// Bounded independent physical custody, not another Ledger state machine.
/// The prefix and marks carry only original ASCII identities.
fn effect_ledger_custody_writer(
  record : NativeClientRunRecord,
  additional_units? : Int = 0,
  reserve? : ((Int64, Int64, Int64) -> Result[Unit, NativeClientRunJournalIssue])? = None,
) -> Result[StringBuilder, NativeClientRunJournalIssue] {
  guard record.checkpoint is Some(checkpoint) &&
    checkpoint.effect_ledger.length() <= native_effect_companion_entry_limit() else {
    return Err(CustodyLost)
  }
  let entries = checkpoint.effect_ledger.length()
  let units = 3 * (71 + 1) +
    entries * 71 +
    Int::max(entries - 1, 0) +
    additional_units
  if reserve is Some(before) {
    guard @execution.preparation_representation_cost({
        record_headers: 4L,
        reference_slots: 2L,
        scalar_words: 2L,
        owned_utf16_units: 2L * units.to_int64(),
        owned_wire_bytes: units.to_int64(),
      })
      is Some(working) else {
      return Err(CapacityExceeded)
    }
    let (header, unit, terminator, _, _) = @bootstrap.native_managed_value_layout()
    if header <= 0L || unit != 2L || terminator != unit {
      return Err(CapacityExceeded)
    }
    // The writer stays live during response/receipt lookups. Carry its
    // backing in the existing Read accumulator through those later quotes.
    match
      before(working, working, header + units.to_int64() * unit + terminator) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  let writer = StringBuilder(size_hint=2 * units)
  writer.write_string(checkpoint.artifact.checkpoint_cid)
  writer.write_string("\n")
  writer.write_string(
    @publication.publication_contract_identity(record.definition),
  )
  writer.write_string("\n")
  writer.write_string(@host.client_request_scope_cid(record.request))
  writer.write_string("\n")
  for index, entry in checkpoint.effect_ledger {
    if index != 0 {
      writer.write_string("\n")
    }
    writer.write_string(@effect.effect_ledger_entry_cid(entry))
  }
  Ok(writer)
}

///|
fn confirm_effect_ledger_custody(
  database : @sqlite.Database,
  record : NativeClientRunRecord,
  reads? : NativeClientJournalReadAccess? = None,
) -> Result[Unit, NativeClientRunJournalIssue] {
  let stored = read_client_journal_value(
    database,
    "client_effect_custody",
    @host.client_request_scope_cid(record.request),
    reads,
  )
  if record.checkpoint is None {
    return match stored {
      Err(@sqlite.NotFound) => Ok(())
      Err(issue) => Err(Physical(issue))
      Ok(_) => Err(CustodyLost)
    }
  }
  let (body, responses) = match
    effect_ledger_custody_with_responses(database, record, reads~) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match stored {
    Ok(saved) if saved.body == body &&
      record.checkpoint.unwrap().effect_ledger
      .filter(entry => @effect.effect_ledger_entry_state_code(entry) != 0)
      .length()
      .to_int64() +
      responses.to_int64() ==
      saved.revision => Ok(())
    Err(@sqlite.NotFound) => Err(CustodyLost)
    Err(issue) => Err(Physical(issue))
    _ => Err(CustodyLost)
  }
}

///|
fn NativeClientRunJournal::save_effect_ledger(
  self : NativeClientRunJournal,
  original : NativeClientRunRecord,
  entries : Array[@effect.EffectLedgerEntry],
  operations? : NativeClientJournalOperationAccess? = None,
) -> Result[NativeClientRunRecord, NativeClientRunJournalIssue] {
  let reads = operations.map(original => original.reads)

  match confirm_effect_ledger_custody(self.database, original, reads~) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  guard original.checkpoint is Some(checkpoint) else { return Err(CustodyLost) }
  let next = {
    ..original,
    checkpoint: Some({ ..checkpoint, effect_ledger: entries, }),
  }
  let (body, _) = match
    effect_ledger_custody_with_responses(self.database, next, reads~) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let key = @host.client_request_scope_cid(original.request)
  let witness = match
    read_client_journal_value(
      self.database,
      "client_effect_custody",
      key,
      reads,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Physical(issue))
  }
  let before = match self.read_run_before_save(original, reads) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  // This transaction changes effect custody and the Run, leaving the
  // admitted Submission's intent and reference untouched.
  self.invalidate_operation_run()
  self.observed_evidence_schema = None
  self.operation_prepared_binding = None
  match
    compare_exchange_client_journal_value(
      self.database,
      "client_effect_custody",
      key,
      witness.revision,
      body,
      operations,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Physical(issue))
  }
  self.save_observed_run(next, before, operations)
}

///|
/// Original dispatch custody, not Provider authorization. The checked Native
/// write owner must independently validate the actual request, Preview,
/// current target/credential authority and cancellation immediately before
/// physical sending. This handle may retain a sent row's unknown observation
/// after cancellation or lease expiry; it cannot issue another dispatch.
struct NativeClientEffectDispatchClaim {
  journal : NativeClientRunJournal
  request : @host.ClientRequestIdentity
  checkpoint_cid : String
  resolution_cid : String
  dispatching : @effect.EffectLedgerEntry
  file_store_response : (
    NativeClientEffectResumeClaim,
    NativeFileStoreResponseExtent,
  )?
}

///|
pub enum NativeClientEffectRowDispatchAction {
  DispatchRecorded(NativeClientEffectDispatchClaim)
  OriginalRowRetained(@effect.EffectLedgerEntry)
  NoSend
}

///|
/// The existing common Ledger decides whether this original row is unsent.
/// Its exact prepared/dispatching chain is committed with the original Run
/// revision under the current resume fence. Commit uncertainty returns no
/// dispatch handle. No outcome, terminality or cleanup is inferred here.
pub fn NativeClientRunJournal::record_effect_row_dispatch(
  self : NativeClientRunJournal,
  claim : NativeClientEffectResumeClaim,
  locator : @effect.LogicalItemLocator,
  key : @effect.EffectDispatchKey,
  basis : @effect.EffectLedgerBasis,
  current : () -> Bool,
  clock : () -> Int64,
) -> Result[NativeClientEffectRowDispatchAction, NativeClientRunJournalIssue] {
  self.record_effect_row_dispatch_with_operations(
    claim,
    locator,
    key,
    basis,
    current,
    clock,
    None,
  )
}

///|
fn NativeClientRunJournal::record_effect_row_dispatch_with_operations(
  self : NativeClientRunJournal,
  claim : NativeClientEffectResumeClaim,
  locator : @effect.LogicalItemLocator,
  key : @effect.EffectDispatchKey,
  basis : @effect.EffectLedgerBasis,
  current : () -> Bool,
  clock : () -> Int64,
  operations : NativeClientJournalOperationAccess?,
  file_store_response? : NativeFileStoreResponseExtent? = None,
) -> Result[NativeClientEffectRowDispatchAction, NativeClientRunJournalIssue] {
  if operations is Some(original) &&
    !physical_equal(self.database, original.reads.database) {
    return Err(CustodyLost)
  }
  let reads = operations.map(original => original.reads)

  if !current() {
    return Err(AuthorizationDenied)
  }
  // Before BEGIN the original authority reader can inspect the Checkpoint
  // through its regular entry. Only an already returned dispatch can use
  // the transaction-owned authority lookup.
  if file_store_response is Some(extent) {
    match
      prepare_native_file_store_dispatch_response(
        extent,
        run_metadata_construction(self.database, reads),
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  let at = clock()
  if !current() {
    return Err(AuthorizationDenied)
  }
  self.transaction_with_reads(
    () => {
      match self.effect_resume_fence_locked(claim, at, reads~) {
        Ok(Current) => ()
        Ok(SettlementOnly) => return Ok(NoSend)
        Ok(Stale) => return Err(Checkpoint(StaleRevision))
        Err(issue) => return Err(issue)
      }
      let record = match self.retained(claim.request, reads~) {
        Ok(Some(value)) => value
        Ok(None) => return Err(CustodyLost)
        Err(issue) => return Err(issue)
      }
      guard record.checkpoint is Some(checkpoint) else {
        return Err(CustodyLost)
      }
      let scope = @host.client_request_logical_scope(claim.request)
      let limits = native_client_effect_ledger_limits()
      let prepared = match
        @effect.issue_prepared_effect_ledger_entry(
          basis,
          limits.max_wire_bytes,
          limits.max_nodes,
          limits.max_depth,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Checkpoint(Ledger(issue)))
      }
      let dispatching = match
        @effect.issue_next_effect_ledger_entry(
          prepared,
          "dispatching",
          None,
          limits.max_wire_bytes,
          limits.max_nodes,
          limits.max_depth,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Checkpoint(Ledger(issue)))
      }
      if basis.effect_preview_cid !=
        checkpoint.artifact.checkpoint.required_artifact_cid ||
        !@effect.effect_ledger_entry_admits_dispatch(
          dispatching,
          scope,
          locator,
          key,
          basis.canonical_request_cid,
        ) {
        return Err(Checkpoint(InvalidMaterial))
      }
      let prior = effect_ledger_head(
        checkpoint.effect_ledger,
        @effect.logical_item_locator_cid(locator),
      )
      if prior is Some(entry) &&
        !@effect.effect_ledger_entry_matches_basis(entry, basis) {
        return Err(Checkpoint(InvalidMaterial))
      }
      let action = @effect.effect_row_recovery_action_from_entry(
        locator,
        basis.intent_fingerprint_cid,
        key,
        basis.canonical_request_cid,
        prior,
        false,
      )
      if action >= 3 && action <= 7 {
        return Ok(OriginalRowRetained(prior.unwrap()))
      }
      if action != 0 && action != 1 {
        return Err(Checkpoint(InvalidMaterial))
      }
      let (item_limit, _) = @host.native_client_checkpoint_companion_bounds()
      if action == 0 {
        let mut items = 0
        for entry in checkpoint.effect_ledger {
          if @effect.effect_ledger_entry_state_code(entry) == 0 {
            items += 1
          }
        }
        if items >= item_limit {
          return Err(CapacityExceeded)
        }
      }
      let prior = prior.unwrap_or(prepared)
      let dispatching = match
        @effect.issue_next_effect_ledger_entry(
          prior,
          "dispatching",
          None,
          limits.max_wire_bytes,
          limits.max_nodes,
          limits.max_depth,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Checkpoint(Ledger(issue)))
      }
      if !@effect.effect_ledger_entry_follows(Some(prior), dispatching) {
        return Err(Checkpoint(InvalidMaterial))
      }
      let reserve = run_metadata_construction(self.database, reads)
      match prepare_native_effect_ledger_successors(dispatching, reserve) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
      let entries = checkpoint.effect_ledger.copy()
      if action == 0 {
        entries.push(prior)
      }
      entries.push(dispatching)
      if entries.length() > native_effect_companion_entry_limit() {
        return Err(CapacityExceeded)
      }
      match self.save_effect_ledger(record, entries, operations~) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
      Ok(
        DispatchRecorded({
          journal: self,
          request: claim.request,
          checkpoint_cid: claim.checkpoint_cid,
          resolution_cid: claim.resolution_cid,
          dispatching,
          file_store_response: file_store_response.map(extent => (claim, extent)),
        }),
      )
    },
    reads~,
  )
}

///|
/// Preserve the original possibly-sent row's observation after authorization,
/// cancellation or lease changes. Only an opaque original dispatch handle can
/// do this. It cannot inspect another row, mark success or send/retry a call.
pub fn NativeClientRunJournal::record_effect_row_unknown(
  self : NativeClientRunJournal,
  dispatch : NativeClientEffectDispatchClaim,
) -> Result[@effect.EffectLedgerEntry, NativeClientRunJournalIssue] {
  self.record_effect_row_unknown_with_operations(dispatch, None)
}

///|
fn NativeClientRunJournal::record_effect_row_unknown_with_operations(
  self : Self,
  dispatch : NativeClientEffectDispatchClaim,
  operations : NativeClientJournalOperationAccess?,
) -> Result[@effect.EffectLedgerEntry, NativeClientRunJournalIssue] {
  if operations is Some(original) &&
    !physical_equal(self.database, original.reads.database) {
    return Err(CustodyLost)
  }
  let reads = operations.map(original => original.reads)
  if !physical_equal(self, dispatch.journal) {
    return Err(Checkpoint(InvalidMaterial))
  }
  self.transaction_with_reads(
    () => {
      let record = match self.retained(dispatch.request, reads~) {
        Ok(Some(value)) => value
        Ok(None) => return Err(CustodyLost)
        Err(issue) => return Err(issue)
      }
      guard record.checkpoint is Some(checkpoint) &&
        checkpoint.artifact.checkpoint_cid == dispatch.checkpoint_cid &&
        checkpoint.resolution_cid == Some(dispatch.resolution_cid) else {
        return Err(Checkpoint(InvalidMaterial))
      }
      let entries = checkpoint.effect_ledger
      if !entries.any(entry => {
          @effect.effect_ledger_entry_cid(entry) ==
          @effect.effect_ledger_entry_cid(dispatch.dispatching) &&
          @effect.effect_ledger_entry_wire(entry) ==
          @effect.effect_ledger_entry_wire(dispatch.dispatching)
        }) {
        return Err(CustodyLost)
      }
      let head = effect_ledger_head(
        entries,
        @effect.effect_ledger_entry_locator_cid(dispatch.dispatching),
      ).unwrap()
      // An identical observation is idempotent. Terminal receipt application
      // belongs to the common outcome Owner and cannot be overwritten here.
      if @effect.effect_ledger_entry_state_code(head) == 5 {
        return Ok(head)
      }
      let limits = native_client_effect_ledger_limits()
      let unknown = match
        @effect.issue_next_effect_ledger_entry(
          head,
          "unknown",
          None,
          limits.max_wire_bytes,
          limits.max_nodes,
          limits.max_depth,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Checkpoint(Ledger(issue)))
      }
      if entries.length() >= native_effect_companion_entry_limit() {
        return Err(CapacityExceeded)
      }
      let next = entries.copy()
      next.push(unknown)
      match self.save_effect_ledger(record, next, operations~) {
        Ok(_) => Ok(unknown)
        Err(issue) => Err(issue)
      }
    },
    reads~,
  )
}

///|
/// Lookup never opens a Provider or emits a replacement dispatch. The caller
/// supplies current Run disclosure authority, not a saved cursor/claim grant.
pub fn NativeClientRunJournal::lookup_effect_row(
  self : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  locator : @effect.LogicalItemLocator,
  current : () -> Bool,
) -> Result[@effect.EffectLedgerEntry?, NativeClientRunJournalIssue] {
  if !current() {
    return Err(AuthorizationDenied)
  }
  self.transaction(() => {
    let record = match self.retained(request) {
      Ok(Some(value)) => value
      Ok(None) => return Err(CustodyLost)
      Err(issue) => return Err(issue)
    }
    if locator.logical_request_scope_cid !=
      @host.client_request_scope_cid(request) {
      return Err(Checkpoint(InvalidMaterial))
    }
    guard record.checkpoint is Some(checkpoint) else { return Err(CustodyLost) }
    Ok(
      effect_ledger_head(
        checkpoint.effect_ledger,
        @effect.logical_item_locator_cid(locator),
      ),
    )
  })
}

///|
/// Restore observation custody for the exact original possibly-sent attempt.
/// A retained row is not a fresh dispatch claim. Current Run disclosure is
/// required; current write approval and lease ownership confer no additional
/// rights here. The restored handle can retain unknown observations, not send.
pub fn NativeClientRunJournal::restore_effect_row_observation(
  self : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  locator : @effect.LogicalItemLocator,
  current : () -> Bool,
) -> Result[NativeClientEffectDispatchClaim?, NativeClientRunJournalIssue] {
  if !current() {
    return Err(AuthorizationDenied)
  }
  self.transaction(() => {
    let record = match self.retained(request) {
      Ok(Some(value)) => value
      Ok(None) => return Err(CustodyLost)
      Err(issue) => return Err(issue)
    }
    if locator.logical_request_scope_cid !=
      @host.client_request_scope_cid(request) {
      return Err(Checkpoint(InvalidMaterial))
    }
    guard record.checkpoint is Some(checkpoint) &&
      checkpoint.resolution_cid is Some(resolution_cid) else {
      return Err(CustodyLost)
    }
    let locator_cid = @effect.logical_item_locator_cid(locator)
    guard effect_ledger_head(checkpoint.effect_ledger, locator_cid)
      is Some(head) else {
      // Missing head grants neither sending nor evidence of non-execution.
      return Ok(None)
    }
    let state = @effect.effect_ledger_entry_state_code(head)
    if state < 1 || state > 5 {
      return Err(Checkpoint(InvalidMaterial))
    }
    let original = checkpoint.effect_ledger.filter(entry => {
      @effect.effect_ledger_entry_locator_cid(entry) == locator_cid &&
      entry.attempt_sequence == head.attempt_sequence &&
      @effect.effect_ledger_entry_state_code(entry) == 1
    })
    if original.length() != 1 {
      return Err(CustodyLost)
    }
    Ok(
      Some({
        journal: self,
        request,
        checkpoint_cid: checkpoint.artifact.checkpoint_cid,
        resolution_cid,
        dispatching: original[0],
        file_store_response: None,
      }),
    )
  })
}

///|
/// A restored observation never carries the pre-funded live File STORE send.
pub fn NativeClientEffectDispatchClaim::funded_file_store_dispatch_cid(
  self : Self,
) -> String? {
  self.file_store_response.map(_ => self.dispatching.cid)
}
