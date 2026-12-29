///|
/// Authenticate the retained common receipt original. A terminal CID without
/// its exact body is lost custody, never permission to reconstruct success.
fn read_client_effect_receipt(
  database : @sqlite.Database,
  entry : @effect.EffectLedgerEntry,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[@publication.PublicationContract, NativeClientRunJournalIssue] {
  guard entry.outcome_receipt_cid is Some(cid) else { return Err(CustodyLost) }
  let stored = match
    read_client_journal_value(database, "client_effect_row_receipt", cid, reads) {
    Ok(value) if value.revision == 0L => value
    Err(issue) if !(issue is @sqlite.NotFound) => return Err(Physical(issue))
    _ => return Err(CustodyLost)
  }
  let wire = @utf8.decode(stored.body) catch { _ => return Err(CustodyLost) }
  let limits = native_client_effect_storage_profile.receipt
  match
    @publication.admit_publication_contract(
      "effect_row_outcome_receipt",
      wire,
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
    ) {
    Ok(value) if @publication.publication_contract_identity(value) == cid &&
      @publication.effect_row_outcome_receipt_terminal_state(value) ==
      Some(
        match @effect.effect_ledger_entry_state_code(entry) {
          2 => "applied"
          3 => "accepted"
          4 => "failed"
          _ => return Err(CustodyLost)
        },
      ) => Ok(value)
    _ => Err(CustodyLost)
  }
}

///|
/// Semantic Preview identity intentionally excludes the Run. Bind the actual
/// original Run and row before interpreting even an absent receipt. The common
/// single-row and dispatch Owners validate the typed item/key/request binding.
fn require_client_effect_receipt_binding(
  record : NativeClientRunRecord,
  dispatch : NativeClientEffectDispatchClaim,
  preview : @publication.EffectPreviewIdentity,
  member_index : Int32,
  row_index : Int32,
  locator : @effect.LogicalItemLocator,
  key : @effect.EffectDispatchKey,
  canonical_request_cid : String,
) -> Result[Unit, NativeClientRunJournalIssue] {
  guard record.checkpoint is Some(checkpoint) &&
    @publication.effect_preview_run_identity(preview) ==
    @publication.publication_contract_identity(record.definition) &&
    @publication.effect_preview_semantic_identity(preview) ==
    checkpoint.artifact.checkpoint.required_artifact_cid &&
    @publication.effect_preview_member_kind(preview, member_index) is Some(kind) &&
    @publication.effect_preview_ordered_row_identity(
      preview, member_index, row_index,
    )
    is Some(row) else {
    return Err(Checkpoint(InvalidMaterial))
  }
  let scope = @host.client_request_logical_scope(record.request)
  if @effect.admit_effect_single_row(
      preview, member_index, row_index, kind, scope, row, locator, key,
    )
    is Err(_) ||
    !@effect.effect_ledger_entry_admits_dispatch(
      dispatch.dispatching,
      scope,
      locator,
      key,
      canonical_request_cid,
    ) {
    return Err(Checkpoint(InvalidMaterial))
  }
  Ok(())
}

///|
/// Settle only a saved original response through the existing common row
/// receipt and Ledger Owners. No Provider, resume claim or new attempt occurs.
/// The receipt original and terminal history commit with the original Run's
/// independent witness in one transaction. Run/publication/cleanup terminality
/// is not derived from this row observation.
pub fn NativeClientRunJournal::record_effect_row_receipt(
  self : NativeClientRunJournal,
  dispatch : NativeClientEffectDispatchClaim,
  preview : @publication.EffectPreviewIdentity,
  member_index : Int32,
  row_index : Int32,
  locator : @effect.LogicalItemLocator,
  key : @effect.EffectDispatchKey,
  canonical_request_cid : String,
  outcome_wire : String,
  current : () -> Bool,
  max_response_bytes : Int32,
) -> Result[
  (@publication.PublicationContract, @effect.EffectLedgerEntry),
  NativeClientRunJournalIssue,
] {
  self.record_effect_row_receipt_with_operations(
    dispatch,
    preview,
    member_index,
    row_index,
    locator,
    key,
    canonical_request_cid,
    outcome_wire,
    current,
    max_response_bytes,
    standalone_journal_access(self.database),
  )
}

///|
fn NativeClientRunJournal::record_effect_row_receipt_with_operations(
  self : NativeClientRunJournal,
  dispatch : NativeClientEffectDispatchClaim,
  preview : @publication.EffectPreviewIdentity,
  member_index : Int32,
  row_index : Int32,
  locator : @effect.LogicalItemLocator,
  key : @effect.EffectDispatchKey,
  canonical_request_cid : String,
  outcome_wire : String,
  current : () -> Bool,
  max_response_bytes : Int32,
  operations : NativeClientJournalOperationAccess,
) -> Result[
  (@publication.PublicationContract, @effect.EffectLedgerEntry),
  NativeClientRunJournalIssue,
] {
  if !physical_equal(self.database, operations.reads.database) {
    return Err(CustodyLost)
  }
  let reads = Some(operations.reads)

  if !current() {
    return Err(AuthorizationDenied)
  }
  if max_response_bytes < 1 ||
    max_response_bytes > native_client_effect_storage_profile.response_bytes {
    return Err(CapacityExceeded)
  }
  self.with_effect_ledger_write(
    dispatch.ledger_tip,
    dispatch.dispatching.logical_item_locator_cid,
    operations,
    write => {
      let ledger_write = Some(write)
      let record = match
        self.require_effect_dispatch_locked(dispatch, reads~, ledger_write~) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let checkpoint = record.checkpoint.unwrap()
      match
        require_client_effect_receipt_binding(
          record, dispatch, preview, member_index, row_index, locator, key, canonical_request_cid,
        ) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
      guard write.progress is Some(progress) else { return Err(CustodyLost) }
      let dispatch_cid = @effect.effect_ledger_entry_cid(dispatch.dispatching)
      let response = match
        read_client_effect_response_record(
          self.database,
          dispatch.request,
          dispatch_cid,
          reads~,
        ) {
        Ok(Some(value)) if value.body.length() <= max_response_bytes => value
        Ok(Some(_)) => return Err(Physical(@sqlite.BodyTooLarge))
        Ok(None) if progress.response_pending(dispatch.dispatching) =>
          return Err(Checkpoint(NeedsOriginalContinuation))
        Ok(None) => return Err(CustodyLost)
        Err(issue) => return Err(issue)
      }
      guard progress.confirms_response(dispatch.dispatching, response.metadata) else {
        return Err(CustodyLost)
      }
      let bounds = native_client_effect_ledger_limits()
      let receipt = match
        issue_saved_effect_row_receipt(
          response, preview, member_index, row_index, dispatch_cid, outcome_wire,
          max_response_bytes, bounds,
        ) {
        Ok(value) => value
        Err(_) => return Err(Checkpoint(InvalidMaterial))
      }
      let history = progress.history(
        dispatch.dispatching.logical_item_locator_cid,
      )
      if history.is_empty() {
        return Err(CustodyLost)
      }
      let head = history[history.length() - 1]
      let terminal = match
        issue_saved_effect_terminal_entry(
          response,
          preview,
          member_index,
          row_index,
          @host.client_request_logical_scope(record.request),
          locator,
          key,
          canonical_request_cid,
          head,
          history,
          dispatch_cid,
          @publication.publication_contract_json(receipt),
          max_response_bytes,
          bounds,
        ) {
        Ok(value) => value
        Err(_) => return Err(Checkpoint(InvalidMaterial))
      }
      // Authority may change during caller observation. It confers neither
      // write permission nor authority to disclose another Run's saved bytes.
      if !current() {
        return Err(AuthorizationDenied)
      }
      if terminal.cid == head.cid {
        let saved = match
          read_client_effect_receipt(self.database, terminal, reads~) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        if @publication.publication_contract_json(saved) !=
          @publication.publication_contract_json(receipt) {
          return Err(CustodyLost)
        }
        return Ok((saved, terminal))
      }
      if !@host.client_effect_history_work_fits(
          checkpoint.effect_ledger.length().to_int64() + 1L,
        ) {
        return Err(CapacityExceeded)
      }
      let receipt_cid = @publication.publication_contract_identity(receipt)
      let bytes = @utf8.encode(@publication.publication_contract_json(receipt))
      match
        read_client_journal_value(
          self.database,
          "client_effect_row_receipt",
          receipt_cid,
          reads,
        ) {
        Err(@sqlite.NotFound) => ()
        Err(issue) => return Err(Physical(issue))
        // No unattached original is adopted into a new terminal transition.
        Ok(_) => return Err(CustodyLost)
      }
      match
        prepare_native_effect_ledger_progress(
          run_metadata_construction(self.database, reads),
          write.count,
          1,
          0,
        ) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
      guard progress.append_receipt(
          dispatch.dispatching,
          terminal,
          receipt,
          response.metadata,
        )
        is Some(entries) else {
        return Err(CustodyLost)
      }
      match
        insert_client_journal_value(
          self.database,
          "client_effect_row_receipt",
          receipt_cid,
          bytes,
          operations,
        ) {
        Ok(_) => ()
        Err(issue) => return Err(Physical(issue))
      }
      match read_client_effect_receipt(self.database, terminal, reads~) {
        Ok(original) if @publication.publication_contract_json(original) ==
          @publication.publication_contract_json(receipt) => ()
        Ok(_) => return Err(CustodyLost)
        Err(issue) => return Err(issue)
      }
      self
      .save_effect_ledger(
        record,
        { ..checkpoint, effect_ledger: entries, },
        operations~,
        ledger_write~,
      )
      .map(_ => (receipt, terminal))
    },
  )
}

///|
/// Re-admit an existing original terminal receipt under current evidence
/// authority. Missing evidence is never regenerated. This read cannot mutate
/// the Run, project another outcome, renew approval or invoke a Provider.
pub fn NativeClientRunJournal::effect_row_receipt(
  self : NativeClientRunJournal,
  dispatch : NativeClientEffectDispatchClaim,
  preview : @publication.EffectPreviewIdentity,
  member_index : Int32,
  row_index : Int32,
  locator : @effect.LogicalItemLocator,
  key : @effect.EffectDispatchKey,
  canonical_request_cid : String,
  current : () -> Bool,
  max_response_bytes : Int32,
) -> Result[
  (@publication.PublicationContract, @effect.EffectLedgerEntry)?,
  NativeClientRunJournalIssue,
] {
  self.read_effect_row_receipt(
    dispatch, preview, member_index, row_index, locator, key, canonical_request_cid,
    current, max_response_bytes,
  )
}

///|
fn NativeClientRunJournal::read_effect_row_receipt(
  self : NativeClientRunJournal,
  dispatch : NativeClientEffectDispatchClaim,
  preview : @publication.EffectPreviewIdentity,
  member_index : Int32,
  row_index : Int32,
  locator : @effect.LogicalItemLocator,
  key : @effect.EffectDispatchKey,
  canonical_request_cid : String,
  current : () -> Bool,
  max_response_bytes : Int32,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[
  (@publication.PublicationContract, @effect.EffectLedgerEntry)?,
  NativeClientRunJournalIssue,
] {
  if !current() {
    return Err(AuthorizationDenied)
  }
  if max_response_bytes < 1 ||
    max_response_bytes > native_client_effect_storage_profile.response_bytes {
    return Err(CapacityExceeded)
  }
  self.transaction_with_reads(
    () => {
      let record = match self.require_effect_dispatch_locked(dispatch, reads~) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let checkpoint = record.checkpoint.unwrap()
      match
        require_client_effect_receipt_binding(
          record, dispatch, preview, member_index, row_index, locator, key, canonical_request_cid,
        ) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
      let history = checkpoint.effect_ledger.filter(entry => {
        entry.logical_item_locator_cid ==
        dispatch.dispatching.logical_item_locator_cid
      })
      if history.is_empty() {
        return Err(CustodyLost)
      }
      let head = history[history.length() - 1]
      let state = @effect.effect_ledger_entry_state_code(head)
      if state == 1 || state == 5 {
        if !current() {
          return Err(AuthorizationDenied)
        }
        return Ok(None)
      }
      let receipt = match
        read_client_effect_receipt(self.database, head, reads~) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let response = match
        read_client_effect_response_record(
          self.database,
          dispatch.request,
          dispatch.dispatching.cid,
          reads~,
        ) {
        Ok(Some(value)) if value.body.length() <= max_response_bytes => value
        Ok(Some(_)) => return Err(Physical(@sqlite.BodyTooLarge))
        Err(issue) => return Err(issue)
        _ => return Err(CustodyLost)
      }
      let bounds = native_client_effect_ledger_limits()
      match
        require_saved_effect_terminal_response(
          record,
          head,
          dispatch.dispatching,
          key,
          response,
          preview,
          member_index,
          row_index,
          receipt,
          max_response_bytes,
          bounds,
        ) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
      match
        @effect.verify_admitted_effect_row_terminal_history(
          preview,
          member_index,
          row_index,
          @host.client_request_logical_scope(record.request),
          locator,
          key,
          canonical_request_cid,
          head,
          history,
          dispatch.dispatching.cid,
          receipt,
          (bounds.max_wire_bytes, bounds.max_nodes, bounds.max_depth),
        ) {
        Ok(value) if value.cid == head.cid => ()
        _ => return Err(Checkpoint(InvalidMaterial))
      }
      if !current() {
        return Err(AuthorizationDenied)
      }
      Ok(Some((receipt, head)))
    },
    reads~,
  )
}
