///|
#derive(Debug)
pub(all) enum EffectSetApplyReceiptBindingIssue {
  SetReceipt(PublicationContractIssue)
  MemberReceipt(Int32, EffectApplyReceiptBindingIssue)
  MemberCountMismatch
  ForeignPreview
  ForeignMember(Int32)
  DuplicateMember(Int32)
  ForeignEffectId(Int32)
  ForeignMemberReceipt(Int32)
  MemberStateMismatch(Int32)
  SetStatusMismatch
}

///|
#derive(Debug)
pub(all) enum EffectSetApplyReceiptIssuanceIssue {
  InvalidInventory
  MemberReceipt(Int32, EffectApplyReceiptBindingIssue)
  Receipt(PublicationContractIssue)
  References(EffectSetApplyReceiptBindingIssue)
  Encoding
}

///|
fn effect_receipt_has_state(
  receipt : PublicationContract,
  state : String,
) -> Bool {
  let rows = effect_receipt_rows(receipt.value).unwrap()
  for index in 0..<@json.array_count(rows) {
    let row = @json.array_at(rows, index).unwrap()
    if @json.object_field(row, "state") is Some(@json.String(value)) &&
      value == state {
      return true
    }
  }
  false
}

///|
fn effect_receipt_member_state(receipt : PublicationContract) -> String {
  if effect_receipt_has_state(receipt, "unknown") {
    return "unknown"
  }
  if effect_receipt_has_state(receipt, "failed") {
    return "failed"
  }
  if effect_receipt_has_state(receipt, "unattempted") {
    if effect_receipt_has_state(receipt, "applied") ||
      effect_receipt_has_state(receipt, "accepted") {
      return "failed"
    }
    return "unattempted"
  }
  if effect_receipt_has_state(receipt, "rolled_back") {
    if effect_receipt_has_state(receipt, "applied") ||
      effect_receipt_has_state(receipt, "accepted") {
      return "failed"
    }
    return "rolled_back"
  }
  if effect_receipt_has_state(receipt, "accepted") {
    return "accepted"
  }
  "applied"
}

///|
fn effect_set_receipt_status(receipts : Array[PublicationContract]) -> String {
  let mut any_applied = false
  let mut any_accepted = false
  let mut any_unknown = false
  let mut any_failed = false
  for receipt in receipts {
    any_applied = any_applied || effect_receipt_has_state(receipt, "applied")
    any_accepted = any_accepted || effect_receipt_has_state(receipt, "accepted")
    any_unknown = any_unknown || effect_receipt_has_state(receipt, "unknown")
    any_failed = any_failed ||
      effect_receipt_has_state(receipt, "failed") ||
      effect_receipt_has_state(receipt, "unattempted") ||
      effect_receipt_has_state(receipt, "rolled_back")
  }
  if any_unknown {
    "unknown_outcome"
  } else if any_failed {
    if any_applied || any_accepted {
      "partial_failure"
    } else {
      "failed"
    }
  } else if any_accepted {
    "accepted"
  } else {
    "applied"
  }
}

///|
/// Issue the complete set Receipt from one receipt per exact Preview member.
/// Replay observations are explicit physical facts; this function does not
/// infer them from row outcomes or grant apply/publication authority.
pub fn issue_effect_set_apply_receipt_from_members(
  preview : EffectPreviewIdentity,
  member_receipts : Array[PublicationContract],
  replayed : Array[Bool],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[PublicationContract, EffectSetApplyReceiptIssuanceIssue] {
  issue_effect_set_apply_receipt_from_members_view(
    preview,
    member_receipts,
    replayed[:],
    max_wire_bytes,
    max_nodes,
    max_depth,
  )
}

///|
pub fn issue_effect_set_apply_receipt_from_members_view(
  preview : EffectPreviewIdentity,
  member_receipts : Array[PublicationContract],
  replayed : ArrayView[Bool],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[PublicationContract, EffectSetApplyReceiptIssuanceIssue] {
  issue_effect_set_apply_receipt_evidence(
    preview, member_receipts, replayed, max_wire_bytes, max_nodes, max_depth,
  ).map(value => value.receipt)
}

///|
/// Keep the admitted partition from issuance for the Run's next step.
pub fn issue_effect_set_apply_receipt_evidence(
  preview : EffectPreviewIdentity,
  member_receipts : Array[PublicationContract],
  replayed : ArrayView[Bool],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[EffectSetApplyReceiptEvidence, EffectSetApplyReceiptIssuanceIssue] {
  let count = effect_preview_member_count(preview)
  if count < 1 ||
    member_receipts.length() != count ||
    replayed.length() != count {
    return Err(InvalidInventory)
  }
  for index in 0..<count {
    match
      admit_effect_apply_receipt_for_member(
        preview,
        index,
        publication_contract_json(member_receipts[index]),
        max_wire_bytes,
        max_nodes,
        max_depth,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(MemberReceipt(index, issue))
    }
  }
  let writer = @encode.writer(max_wire_bytes, max_nodes, max_depth) catch {
    _ => return Err(Encoding)
  }
  try {
    @encode.begin_object(writer)
    @encode.key(writer, "version")
    @encode.string_value(writer, "actql-effect-set-apply-receipt/0.1")
    @encode.key(writer, "effect_preview_cid")
    @encode.string_value(writer, effect_preview_semantic_identity(preview))
    @encode.key(writer, "apply_policy")
    @encode.string_value(writer, "attempt_all")
    @encode.key(writer, "effects")
    @encode.begin_array(writer)
    for index in 0..<count {
      @encode.begin_object(writer)
      @encode.key(writer, "effect_id")
      @encode.string_value(
        writer,
        effect_preview_member_effect_id(preview, index).unwrap(),
      )
      @encode.key(writer, "effect_member_preview_cid")
      @encode.string_value(
        writer,
        effect_preview_member_identity(preview, index).unwrap(),
      )
      @encode.key(writer, "state")
      @encode.string_value(
        writer,
        effect_receipt_member_state(member_receipts[index]),
      )
      @encode.key(writer, "replayed")
      @encode.bool_value(writer, replayed[index])
      @encode.key(writer, "member_receipt_cid")
      @encode.string_value(writer, member_receipts[index].identity)
      @encode.end_object(writer)
    }
    @encode.end_array(writer)
    @encode.key(writer, "status")
    @encode.string_value(writer, effect_set_receipt_status(member_receipts))
    @encode.end_object(writer)
  } catch {
    _ => return Err(Encoding)
  }
  let body = @encode.finish(writer) catch { _ => return Err(Encoding) }
  let issued = match
    seal_publication_contract(
      "effect_set_apply_receipt", body, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Receipt(issue))
  }
  let wires = member_receipts.map(publication_contract_json)
  admit_effect_set_apply_receipt_evidence(
    preview,
    publication_contract_json(issued),
    wires,
    max_wire_bytes,
    max_nodes,
    max_depth,
  )
  .map(value => { ..value, receipt: issued, })
  .map_err(issue => References(issue))
}

///|
/// Admit the complete set-to-member receipt reference closure. This checks
/// identities and inventories, not the Site's physical outcome evidence or
/// the Host's authorization to commit the Effect Set.
pub fn admit_effect_set_apply_receipt_references(
  preview : EffectPreviewIdentity,
  set_wire : String,
  member_receipt_wires : Array[String],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[PublicationContract, EffectSetApplyReceiptBindingIssue] {
  admit_effect_set_apply_receipt_evidence(
    preview, set_wire, member_receipt_wires, max_wire_bytes, max_nodes, max_depth,
  ).map(value => value.receipt)
}

///|
#derive(Eq, Debug)
pub(all) enum EffectRunPublicationDisposition {
  Publishable
  NeedsReconciliation
  Failed
}

///|
/// Complete admitted member outcomes retained by the existing Receipt owner.
/// This DATA is not a dispatch, cancellation, publication or physical ACK.
pub struct EffectSetApplyReceiptEvidence {
  priv receipt : PublicationContract
  priv disposition : EffectRunPublicationDisposition
  priv all_unattempted : Bool
  priv member_wire_usage : (Int32, Int32, Int32)?
}

///|
/// Admit the full closure once and retain its actual row partition. A member
/// aggregate or failed disposition cannot stand in for the admitted rows.
pub fn admit_effect_set_apply_receipt_evidence(
  preview : EffectPreviewIdentity,
  set_wire : String,
  member_receipt_wires : Array[String],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[EffectSetApplyReceiptEvidence, EffectSetApplyReceiptBindingIssue] {
  admit_effect_set_apply_receipt_evidence_view(
    preview,
    set_wire,
    member_receipt_wires[:],
    max_wire_bytes,
    max_nodes,
    max_depth,
  )
}

///|
pub fn admit_effect_set_apply_receipt_evidence_view(
  preview : EffectPreviewIdentity,
  set_wire : String,
  member_receipt_wires : ArrayView[String],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[EffectSetApplyReceiptEvidence, EffectSetApplyReceiptBindingIssue] {
  let count = effect_preview_member_count(preview)
  if member_receipt_wires.length() != count {
    return Err(MemberCountMismatch)
  }
  let receipts : Array[PublicationContract] = []
  let mut member_wire_usage : (Int32, Int32, Int32)? = Some((0, 0, 0))
  let members : Map[String, Int32] = Map([])
  for index in 0..<count {
    let receipt = match
      admit_effect_apply_receipt_for_member(
        preview,
        index,
        member_receipt_wires[index],
        max_wire_bytes,
        max_nodes,
        max_depth,
      ) {
      Ok(value) => value
      Err(issue) => return Err(MemberReceipt(index, issue))
    }
    receipts.push(receipt)
    member_wire_usage = match (member_wire_usage, receipt.wire_usage) {
      (Some((b, n, d)), Some((bytes, nodes, depth))) =>
        Some((Int32::max(b, bytes), Int32::max(n, nodes), Int32::max(d, depth)))
      _ => None
    }
    let member_cid = effect_preview_member_identity(preview, index).unwrap()
    members[member_cid] = index
  }
  let set = match
    admit_publication_contract(
      "effect_set_apply_receipt", set_wire, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(SetReceipt(issue))
  }
  if contract_string(set, "effect_preview_cid") !=
    Some(effect_preview_semantic_identity(preview)) {
    return Err(ForeignPreview)
  }
  let effects = match @json.object_field(set.value, "effects") {
    Some(@json.Array(items)) => @json.array_values(items)
    _ => return Err(MemberCountMismatch)
  }
  if effects.length() != count {
    return Err(MemberCountMismatch)
  }
  let seen : Map[String, Bool] = Map([])
  for position in 0..<effects.length() {
    let item = effects[position]
    let member_cid = match
      @json.object_field(item, "effect_member_preview_cid") {
      Some(@json.String(value)) => value
      _ => return Err(ForeignMember(position))
    }
    let index = match members.get(member_cid) {
      Some(value) => value
      None => return Err(ForeignMember(position))
    }
    if seen.contains(member_cid) {
      return Err(DuplicateMember(position))
    }
    seen[member_cid] = true
    let effect_id = match @json.object_field(item, "effect_id") {
      Some(@json.String(value)) => value
      _ => return Err(ForeignEffectId(position))
    }
    if Some(effect_id) != effect_preview_member_effect_id(preview, index) {
      return Err(ForeignEffectId(position))
    }
    let receipt_cid = match @json.object_field(item, "member_receipt_cid") {
      Some(@json.String(value)) => value
      _ => return Err(ForeignMemberReceipt(position))
    }
    if receipt_cid != publication_contract_identity(receipts[index]) {
      return Err(ForeignMemberReceipt(position))
    }
    let state = match @json.object_field(item, "state") {
      Some(@json.String(value)) => value
      _ => return Err(MemberStateMismatch(position))
    }
    if state != effect_receipt_member_state(receipts[index]) {
      return Err(MemberStateMismatch(position))
    }
  }
  let expected_status = effect_set_receipt_status(receipts)
  if contract_string(set, "status") != Some(expected_status) {
    return Err(SetStatusMismatch)
  }
  let disposition = match contract_string(set, "status") {
    Some("applied") | Some("accepted") => Publishable
    Some("unknown_outcome") => NeedsReconciliation
    _ => Failed
  }
  let mut all_unattempted = true
  for receipt in receipts {
    let rows = effect_receipt_rows(receipt.value).unwrap()
    for index in 0..<@json.array_count(rows) {
      let row = @json.array_at(rows, index).unwrap()
      match @json.object_field(row, "state") {
        Some(@json.String("unattempted")) => ()
        _ => all_unattempted = false
      }
    }
  }
  Ok({ receipt: set, disposition, all_unattempted, member_wire_usage, })
}

///|
pub fn effect_set_apply_receipt_disposition(
  value : EffectSetApplyReceiptEvidence,
) -> Int32 {
  match value.disposition {
    Publishable => 0
    NeedsReconciliation => 1
    Failed => 2
  }
}

///|
pub fn effect_set_apply_receipt_publication_disposition(
  value : EffectSetApplyReceiptEvidence,
) -> EffectRunPublicationDisposition {
  value.disposition
}

///|
/// Bind an existing ordered Preview member array to the admitted Set. A
/// successful Set disposition alone cannot identify the original row receipts.
pub fn effect_set_apply_receipt_matches_members(
  value : EffectSetApplyReceiptEvidence,
  preview : EffectPreviewIdentity,
  members : Array[PublicationContract],
) -> Bool {
  guard members.length() == effect_preview_member_count(preview) &&
    contract_string(value.receipt, "effect_preview_cid") ==
    Some(effect_preview_semantic_identity(preview)) &&
    @json.object_field(value.receipt.value, "effects")
    is Some(@json.Array(items)) else {
    return false
  }
  let entries = @json.array_values(items)
  if entries.length() != members.length() {
    return false
  }
  for index, receipt in members {
    guard receipt.name == "effect_apply_receipt" &&
      effect_preview_member_identity(preview, index) is Some(member_cid) &&
      entries
      .iter()
      .any(entry => {
        evidence_string(entry, "effect_member_preview_cid") == Some(member_cid) &&
        evidence_string(entry, "member_receipt_cid") == Some(receipt.identity)
      }) else {
      return false
    }
  }
  true
}

///|
/// Presentation of the same admitted Set outcome. No parsing, row admission,
/// current permission or publication observation is performed by this getter.
pub fn effect_set_apply_receipt_run_status(
  value : EffectSetApplyReceiptEvidence,
) -> String {
  match value.disposition {
    Publishable => "succeeded"
    NeedsReconciliation => "needs_reconciliation"
    Failed => "failed"
  }
}

///|
/// Every actual admitted row is unattempted; no current authority or whole-Run
/// stop follows from this immutable partition. Empty row inventories are vacuous.
pub fn effect_set_apply_receipt_all_unattempted(
  value : EffectSetApplyReceiptEvidence,
) -> Bool {
  value.all_unattempted
}

///|
/// Derive the Run disposition from the complete admitted member inventory.
/// A final public success commit requires code 0. Unknown (1) and failed (2)
/// remain separate Run outcomes and cannot be relabeled by a Store write.
pub fn effect_set_receipt_run_disposition(
  preview : EffectPreviewIdentity,
  set_wire : String,
  member_receipt_wires : Array[String],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[Int32, EffectSetApplyReceiptBindingIssue] {
  admit_effect_set_apply_receipt_evidence(
    preview, set_wire, member_receipt_wires, max_wire_bytes, max_nodes, max_depth,
  ).map(effect_set_apply_receipt_disposition)
}

///|
/// Apply tighter wire limits to the same admitted Set and every member.
/// These maxima came from the original final writers; no wire is parsed,
/// hashed or retained again, and no permission or physical capacity is granted.
pub fn effect_set_apply_receipt_check_limits(
  value : EffectSetApplyReceiptEvidence,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[Unit, PublicationContractIssue] {
  match
    publication_contract_check_limits(
      value.receipt,
      max_wire_bytes,
      max_nodes,
      max_depth,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  guard value.member_wire_usage is Some((bytes, nodes, depth)) else {
    return Err(Encoding)
  }
  if bytes > max_wire_bytes || nodes > max_nodes || depth > max_depth {
    return Err(Encoding)
  }
  Ok(())
}
