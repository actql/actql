///|
#derive(Debug)
pub(all) enum EffectApplyReceiptBindingIssue {
  Receipt(PublicationContractIssue)
  InvalidMember
  ForeignPreview
  ForeignRun
  ForeignMember
  RowPartitionMismatch
}

///|
fn effect_receipt_rows(
  value : @json.CanonicalValue,
) -> @json.FrozenArray[@json.CanonicalValue]? {
  match @json.object_field(value, "rows") {
    Some(@json.Array(frozen)) => Some(frozen)
    _ => None
  }
}

///|
fn effect_receipt_row_at(
  rows : @json.FrozenArray[@json.CanonicalValue],
  index : Int32,
  row_cid : String,
  read~ : (@json.FrozenArray[@json.CanonicalValue], Int32) -> @json.CanonicalValue? = @json.array_at,
) -> @json.CanonicalValue? {
  guard read(rows, index) is Some(row) &&
    evidence_string(row, "row_preview_cid") == Some(row_cid) &&
    @json.object_field(row, "row_index") is Some(@json.Number(position)) &&
    position == index.to_double() else {
    return None
  }
  Some(row)
}

///|
fn effect_receipt_attempt_sequence(row : @json.CanonicalValue) -> Int64? {
  match @json.object_field(row, "attempt_sequence") {
    Some(@json.Number(value)) => Some(value.to_int64())
    _ => None
  }
}

///|
/// Read a row of an ordered member receipt by its Preview ordinal. The
/// returned values are state, dispatch, ledger head, outcome, and attempt.
pub fn effect_apply_receipt_ordered_row(
  receipt : PublicationContract,
  index : Int32,
  row_cid : String,
) -> (String, String?, String?, String?, Int64?)? {
  guard receipt.name == "effect_apply_receipt" &&
    effect_receipt_rows(receipt.value) is Some(rows) &&
    effect_receipt_row_at(rows, index, row_cid) is Some(row) &&
    evidence_string(row, "state") is Some(state) else {
    return None
  }
  Some(
    (
      state,
      evidence_string(row, "dispatch_entry_cid"),
      evidence_string(row, "ledger_head_cid"),
      evidence_string(row, "outcome_receipt_cid"),
      effect_receipt_attempt_sequence(row),
    ),
  )
}

///|
fn effect_apply_receipt_find_row(
  receipt : PublicationContract,
  row_cid : String,
  read~ : (@json.FrozenArray[@json.CanonicalValue], Int32) -> @json.CanonicalValue? = @json.array_at,
) -> @json.CanonicalValue? {
  guard receipt.name == "effect_apply_receipt" &&
    effect_receipt_rows(receipt.value) is Some(rows) else {
    return None
  }
  for index in 0..<@json.array_count(rows) {
    let row = read(rows, index).unwrap()
    if evidence_string(row, "row_preview_cid") == Some(row_cid) {
      return Some(row)
    }
  }
  None
}

///|
pub fn effect_apply_receipt_row_field(
  receipt : PublicationContract,
  row_cid : String,
  field : String,
) -> String? {
  effect_apply_receipt_find_row(receipt, row_cid).bind(row => {
    evidence_string(row, field)
  })
}

///|
pub fn effect_apply_receipt_row_state(
  receipt : PublicationContract,
  row_cid : String,
) -> String? {
  effect_apply_receipt_row_field(receipt, row_cid, "state")
}

///|
pub fn effect_apply_receipt_row_attempt_sequence(
  receipt : PublicationContract,
  row_cid : String,
) -> Int64? {
  effect_apply_receipt_find_row(receipt, row_cid).bind(
    effect_receipt_attempt_sequence,
  )
}

///|
fn effect_apply_receipt_consistent(
  value : @json.CanonicalValue,
  insert_cid~ : (Set[String], String) -> Bool = Set::insert_and_check,
) -> Bool {
  guard effect_receipt_rows(value) is Some(rows) else { return false }
  let seen : Set[String] = Set([])
  let batch_states : Map[String, (Bool, Bool)] = Map([])
  let mut success = false
  let mut accepted = false
  let mut unknown = false
  let mut failure = false
  let mut dispatched = false
  for index in 0..<@json.array_count(rows) {
    let row = @json.array_at(rows, index).unwrap()
    guard @json.object_field(row, "row_preview_cid") is Some(@json.String(cid)) &&
      @json.object_field(row, "state") is Some(@json.String(state)) else {
      return false
    }
    if !insert_cid(seen, cid) {
      return false
    }
    if @json.object_field(row, "batch_result_cid")
      is Some(@json.String(batch_cid)) {
      let (had_success, had_rollback) = batch_states
        .get(batch_cid)
        .unwrap_or((false, false))
      let has_success = had_success || state == "applied" || state == "accepted"
      let has_rollback = had_rollback || state == "rolled_back"
      if has_success && has_rollback {
        return false
      }
      batch_states[batch_cid] = (has_success, has_rollback)
    }
    match state {
      "applied" => {
        success = true
        dispatched = true
      }
      "accepted" => {
        success = true
        accepted = true
        dispatched = true
      }
      "unknown" => {
        unknown = true
        dispatched = true
      }
      "failed" | "rolled_back" => {
        failure = true
        dispatched = true
      }
      "unattempted" => failure = true
      _ => return false
    }
  }
  let status = match @json.object_field(value, "status") {
    Some(@json.String(text)) => text
    _ => return false
  }
  let stale = @json.object_field(value, "stale_error_cid") is Some(_)
  match status {
    "stale_preview" => stale && !dispatched && !success
    "unknown_outcome" => !stale && unknown
    "applied" => !stale && !unknown && !failure && !accepted
    "accepted" => !stale && !unknown && !failure && accepted
    "partial_failure" => !stale && !unknown && failure && success
    "failed" => !stale && !unknown && failure && !success
    _ => false
  }
}

///|
/// A closed, self-addressed receipt must partition exactly the rows of one
/// admitted Preview member. Shape and identity do not establish physical
/// outcome evidence; the Host must admit each terminal row fact separately.
pub fn admit_effect_apply_receipt_for_member(
  preview : EffectPreviewIdentity,
  member_index : Int32,
  receipt_wire : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[PublicationContract, EffectApplyReceiptBindingIssue] {
  let expected_rows = match preview.row_cids.get(member_index) {
    Some(rows) => rows
    None => return Err(InvalidMember)
  }
  let receipt = match
    admit_publication_contract(
      "effect_apply_receipt", receipt_wire, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Receipt(issue))
  }
  if contract_string(receipt, "effect_preview_cid") !=
    Some(preview.semantic_cid) {
    return Err(ForeignPreview)
  }
  if contract_string(receipt, "run_identity_cid") !=
    Some(preview.run_identity_cid) {
    return Err(ForeignRun)
  }
  if contract_string(receipt, "effect_member_preview_cid") !=
    preview.member_cids.get(member_index) {
    return Err(ForeignMember)
  }
  let rows = match effect_receipt_rows(receipt.value) {
    Some(rows) => rows
    None => return Err(RowPartitionMismatch)
  }
  let count = @json.array_count(rows)
  if count != expected_rows.length() {
    return Err(RowPartitionMismatch)
  }
  for index in 0..<count {
    guard effect_preview_ordered_row_identity(preview, member_index, index)
      is Some(expected_cid) &&
      effect_receipt_row_at(rows, index, expected_cid) is Some(_) else {
      return Err(RowPartitionMismatch)
    }
  }
  Ok(receipt)
}
