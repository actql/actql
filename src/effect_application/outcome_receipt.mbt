///|
#derive(Debug)
pub(all) enum EffectRowReceiptCommitIssue {
  ForeignClaim
  ForeignReceipt
  InvalidTransition
}

///|
/// Select a terminal row transition only from the exact saved response and
/// admitted Preview row. The physical adapter must retain the response and
/// receipt first, then atomically CAS the returned Ledger entry into the
/// durable head. Exact replay returns the same already-terminal entry.
pub fn issue_effect_row_receipt_terminal_entry(
  preview : @publication.EffectPreviewIdentity,
  member_index : Int32,
  row_index : Int32,
  scope : LogicalRequestScope,
  locator : LogicalItemLocator,
  key : EffectDispatchKey,
  canonical_request_cid : String,
  current : EffectLedgerEntry,
  history : Array[EffectLedgerEntry],
  dispatch_entry_cid : String,
  credential_use_cid : String,
  response_bytes : Bytes,
  http_status_code : Int32,
  receipt_wire : String,
  max_response_bytes : Int32,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[EffectLedgerEntry, EffectRowReceiptCommitIssue] {
  let receipt = match
    @publication.admit_effect_row_outcome_receipt(
      preview, member_index, row_index, dispatch_entry_cid, credential_use_cid, response_bytes,
      http_status_code, receipt_wire, max_response_bytes, max_wire_bytes, max_nodes,
      max_depth,
    ) {
    Ok(value) => value
    Err(_) => return Err(ForeignReceipt)
  }
  issue_effect_row_receipt_terminal_entry_admitted(
    preview, member_index, row_index, scope, locator, key, canonical_request_cid,
    current, history, dispatch_entry_cid, receipt, max_wire_bytes, max_nodes, max_depth,
  )
}

///|
/// The response fact was established from the same Store-owned batch within
/// this invocation. No response bytes are rescanned for each row.
pub fn issue_effect_row_receipt_terminal_entry_from_response(
  preview : @publication.EffectPreviewIdentity,
  member_index : Int32,
  row_index : Int32,
  scope : LogicalRequestScope,
  locator : LogicalItemLocator,
  key : EffectDispatchKey,
  canonical_request_cid : String,
  current : EffectLedgerEntry,
  history : Array[EffectLedgerEntry],
  dispatch_entry_cid : String,
  response : @publication.EffectSavedResponseEvidence,
  receipt_wire : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  ledger_limits~ : (Int32, Int32, Int32)? = None,
) -> Result[EffectLedgerEntry, EffectRowReceiptCommitIssue] {
  let receipt = match
    @publication.admit_effect_row_outcome_receipt_from_response(
      preview, member_index, row_index, dispatch_entry_cid, response, receipt_wire,
      max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(_) => return Err(ForeignReceipt)
  }
  let (ledger_bytes, ledger_nodes, ledger_depth) = ledger_limits.unwrap_or(
    (max_wire_bytes, max_nodes, max_depth),
  )
  issue_effect_row_receipt_terminal_entry_admitted(
    preview, member_index, row_index, scope, locator, key, canonical_request_cid,
    current, history, dispatch_entry_cid, receipt, ledger_bytes, ledger_nodes, ledger_depth,
  )
}

///|
pub(all) enum EffectRowReceiptEvidence {
  HttpOutcome(@publication.EffectSavedResponseEvidence, String)
  FileOutcome(@publication.EffectFileOperationReceipt)
}

///|
/// Issue the receipt and transition together from one admitted response and
/// its provider's projection. No encoded receipt crosses the Host boundary.
pub fn issue_effect_row_receipt_and_terminal_entry(
  preview : @publication.EffectPreviewIdentity,
  member_index : Int32,
  row_index : Int32,
  scope : LogicalRequestScope,
  locator : LogicalItemLocator,
  key : EffectDispatchKey,
  current : EffectLedgerEntry,
  history : Array[EffectLedgerEntry],
  dispatch : EffectLedgerEntry,
  evidence : EffectRowReceiptEvidence,
  receipt_limits : (Int32, Int32, Int32),
  ledger_limits : (Int32, Int32, Int32),
) -> Result[
  (@publication.PublicationContract, EffectLedgerEntry),
  EffectRowReceiptCommitIssue,
] {
  let (bytes, nodes, depth) = receipt_limits
  let issued = match evidence {
    HttpOutcome(response, outcome_wire) =>
      @publication.issue_effect_row_outcome_receipt_from_response(
        preview,
        member_index,
        row_index,
        dispatch.cid,
        response,
        outcome_wire,
        bytes,
        nodes,
        depth,
      )
    FileOutcome(response) => {
      guard response.operation.canonical_request_cid ==
        dispatch.canonical_request_cid else {
        return Err(ForeignReceipt)
      }
      @publication.issue_effect_row_outcome_receipt_from_file(
        preview,
        member_index,
        row_index,
        dispatch.cid,
        response,
        bytes,
        nodes,
        depth,
      )
    }
  }
  guard issued is Ok(receipt) else { return Err(ForeignReceipt) }
  let (bytes, nodes, depth) = ledger_limits
  issue_effect_row_receipt_terminal_entry_admitted(
    preview,
    member_index,
    row_index,
    scope,
    locator,
    key,
    dispatch.canonical_request_cid,
    current,
    history,
    dispatch.cid,
    receipt,
    bytes,
    nodes,
    depth,
  ).map(entry => (receipt, entry))
}

///|
/// Verify terminal history using the dispatch already admitted against the
/// original Preview row and the receipt already matched to the saved response.
pub fn verify_admitted_effect_row_terminal_history(
  dispatch : EffectLedgerEntry,
  current : EffectLedgerEntry,
  history : Array[EffectLedgerEntry],
  receipt : @publication.PublicationContract,
) -> Result[Unit, EffectRowReceiptCommitIssue] {
  guard current.has_definite_receipt() &&
    @publication.effect_row_outcome_receipt_terminal_state(receipt)
    is Some(state) else {
    return Err(ForeignReceipt)
  }
  let receipt_cid = @publication.publication_contract_identity(receipt)
  require_effect_row_receipt_history(current, history, dispatch.cid).bind(_ => {
    if effect_terminal_entry_matches_receipt(current, state, receipt_cid) {
      Ok(())
    } else {
      Err(InvalidTransition)
    }
  })
}

///|
fn effect_terminal_entry_matches_receipt(
  current : EffectLedgerEntry,
  state : String,
  receipt_cid : String,
) -> Bool {
  current.outcome_receipt_cid == Some(receipt_cid) &&
  ledger_state_text(current.state) == state
}

///|
fn issue_effect_row_receipt_terminal_entry_admitted(
  preview : @publication.EffectPreviewIdentity,
  member_index : Int32,
  row_index : Int32,
  scope : LogicalRequestScope,
  locator : LogicalItemLocator,
  key : EffectDispatchKey,
  canonical_request_cid : String,
  current : EffectLedgerEntry,
  history : Array[EffectLedgerEntry],
  dispatch_entry_cid : String,
  receipt : @publication.PublicationContract,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[EffectLedgerEntry, EffectRowReceiptCommitIssue] {
  guard @publication.effect_preview_member_kind(preview, member_index)
    is Some(effect_kind) &&
    @publication.effect_preview_ordered_row_identity(
      preview, member_index, row_index,
    )
    is Some(row_cid) else {
    return Err(ForeignClaim)
  }
  if admit_effect_single_row(
      preview, member_index, row_index, effect_kind, scope, row_cid, locator, key,
    )
    is Err(_) ||
    current.logical_request_scope_cid != logical_request_scope_cid(scope) ||
    current.logical_item_locator_cid != locator.cid ||
    current.dispatch_key_cid != key.cid ||
    current.effect_preview_cid !=
    @publication.effect_preview_semantic_identity(preview) ||
    current.canonical_request_cid != canonical_request_cid {
    return Err(ForeignClaim)
  }
  guard @publication.effect_row_outcome_receipt_terminal_state(receipt)
    is Some(state) else {
    return Err(ForeignReceipt)
  }
  let receipt_cid = @publication.publication_contract_identity(receipt)
  match
    require_effect_row_receipt_history(current, history, dispatch_entry_cid) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  if current.state == Applied ||
    current.state == Accepted ||
    current.state == Failed {
    if effect_terminal_entry_matches_receipt(current, state, receipt_cid) {
      return Ok(current)
    }
    return Err(InvalidTransition)
  }
  match
    issue_next_effect_ledger_entry(
      current,
      state,
      Some(receipt_cid),
      max_wire_bytes,
      max_nodes,
      max_depth,
    ) {
    Ok(value) => Ok(value)
    Err(_) => Err(InvalidTransition)
  }
}

///|
fn require_effect_row_receipt_history(
  current : EffectLedgerEntry,
  history : Array[EffectLedgerEntry],
  dispatch_entry_cid : String,
) -> Result[Unit, EffectRowReceiptCommitIssue] {
  if history.is_empty() || history[history.length() - 1].cid != current.cid {
    return Err(ForeignClaim)
  }
  let mut previous : EffectLedgerEntry? = None
  let mut dispatch_seen = false
  for entry in history {
    if !effect_ledger_entry_follows(previous, entry) {
      return Err(ForeignClaim)
    }
    if entry.cid == dispatch_entry_cid {
      if entry.state != Dispatching || dispatch_seen {
        return Err(ForeignClaim)
      }
      dispatch_seen = true
    } else if dispatch_seen &&
      entry.state != Unknown &&
      !(entry.cid == current.cid && current.has_definite_receipt()) {
      return Err(ForeignClaim)
    }
    previous = Some(entry)
  }
  if !dispatch_seen {
    return Err(ForeignClaim)
  }
  Ok(())
}

///|
/// The same Ledger terminal reduction consumes a re-admitted original local
/// operation receipt. Its backend first confirms atomic mutation/receipt
/// custody; neither this projection nor a current target value proves COMMIT.
pub fn issue_effect_row_receipt_terminal_entry_from_local(
  preview : @publication.EffectPreviewIdentity,
  member_index : Int32,
  row_index : Int32,
  scope : LogicalRequestScope,
  locator : LogicalItemLocator,
  key : EffectDispatchKey,
  canonical_request_cid : String,
  current : EffectLedgerEntry,
  history : Array[EffectLedgerEntry],
  dispatch_entry_cid : String,
  response : @publication.EffectLocalOperationReceipt,
  receipt_wire : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[EffectLedgerEntry, EffectRowReceiptCommitIssue] {
  if response.operation.canonical_request_cid != canonical_request_cid {
    return Err(ForeignReceipt)
  }
  let receipt = match
    @publication.admit_effect_row_outcome_receipt_from_local(
      preview, member_index, row_index, dispatch_entry_cid, response, receipt_wire,
      max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(_) => return Err(ForeignReceipt)
  }
  issue_effect_row_receipt_terminal_entry_admitted(
    preview, member_index, row_index, scope, locator, key, canonical_request_cid,
    current, history, dispatch_entry_cid, receipt, max_wire_bytes, max_nodes, max_depth,
  )
}

///|
/// File replacement evidence uses the same terminal Ledger reducer.
pub fn issue_effect_row_receipt_terminal_entry_from_file(
  preview : @publication.EffectPreviewIdentity,
  member_index : Int32,
  row_index : Int32,
  scope : LogicalRequestScope,
  locator : LogicalItemLocator,
  key : EffectDispatchKey,
  canonical_request_cid : String,
  current : EffectLedgerEntry,
  history : Array[EffectLedgerEntry],
  dispatch_entry_cid : String,
  response : @publication.EffectFileOperationReceipt,
  receipt_wire : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  ledger_limits~ : (Int32, Int32, Int32)? = None,
) -> Result[EffectLedgerEntry, EffectRowReceiptCommitIssue] {
  if response.operation.canonical_request_cid != canonical_request_cid {
    return Err(ForeignReceipt)
  }
  let receipt = match
    @publication.admit_effect_row_outcome_receipt_from_file(
      preview, member_index, row_index, dispatch_entry_cid, response, receipt_wire,
      max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(_) => return Err(ForeignReceipt)
  }
  let (ledger_bytes, ledger_nodes, ledger_depth) = ledger_limits.unwrap_or(
    (max_wire_bytes, max_nodes, max_depth),
  )
  issue_effect_row_receipt_terminal_entry_admitted(
    preview, member_index, row_index, scope, locator, key, canonical_request_cid,
    current, history, dispatch_entry_cid, receipt, ledger_bytes, ledger_nodes, ledger_depth,
  )
}

///|
/// Apply or reconcile the same acknowledged STORE operation through the
/// existing terminal Ledger reducer.
pub fn issue_effect_row_receipt_terminal_entry_from_store(
  preview : @publication.EffectPreviewIdentity,
  member_index : Int32,
  row_index : Int32,
  scope : LogicalRequestScope,
  locator : LogicalItemLocator,
  key : EffectDispatchKey,
  canonical_request_cid : String,
  current : EffectLedgerEntry,
  history : Array[EffectLedgerEntry],
  dispatch_entry_cid : String,
  response : @publication.EffectStoreOperationReceipt,
  receipt_wire : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[EffectLedgerEntry, EffectRowReceiptCommitIssue] {
  guard response.operation.canonical_request_cid == canonical_request_cid &&
    @publication.issue_effect_row_outcome_receipt_from_store(
      preview, member_index, row_index, dispatch_entry_cid, response, max_wire_bytes,
      max_nodes, max_depth,
    )
    is Ok(receipt) &&
    @publication.publication_contract_json(receipt) == receipt_wire else {
    return Err(ForeignReceipt)
  }
  issue_effect_row_receipt_terminal_entry_admitted(
    preview, member_index, row_index, scope, locator, key, canonical_request_cid,
    current, history, dispatch_entry_cid, receipt, max_wire_bytes, max_nodes, max_depth,
  )
}
