///|
#derive(Debug)
pub(all) enum EffectPreviewApplyIdentityIssue {
  Preview(@publication.EffectPreviewIdentityIssue)
  KeyInventoryMismatch
  ForeignKeyScope(Int32, Int32)
  ForeignKeyPreview(Int32, Int32)
  RowKeyMismatch(Int32, Int32)
}

///|
/// Match the Preview's dispatch order to the original change positions.
pub fn effect_preview_source_indexes(
  changes : Array[String],
  order : Array[String],
) -> Array[Int32]? {
  if changes.length() != order.length() {
    return None
  }
  let positions : Map[String, Int32] = Map([])
  for index, row in changes {
    positions[row] = index
  }
  if positions.length() != changes.length() {
    return None
  }
  let indexes = []
  for row in order {
    guard positions.get(row) is Some(index) else { return None }
    positions.remove(row)
    indexes.push(index)
  }
  Some(indexes)
}

///|
/// The expected keys must be derived from checked row or item identities,
/// not copied from the transported Preview. This checks the excluded
/// physical bindings without adding them to the semantic CID preimage.
pub fn admit_effect_preview_apply_identity(
  preview_wire : String,
  expected_run_identity_cid : String,
  expected_authoring_context_cid : String,
  scope : LogicalRequestScope,
  expected_keys : Array[Array[EffectDispatchKey]],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[@publication.EffectPreviewIdentity, EffectPreviewApplyIdentityIssue] {
  let identity = match
    @publication.admit_effect_preview_identity(
      preview_wire, expected_run_identity_cid, expected_authoring_context_cid, max_wire_bytes,
      max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Preview(issue))
  }
  match
    check_admitted_effect_preview_apply_keys(identity, scope, expected_keys) {
    Ok(_) => Ok(identity)
    Err(issue) => Err(issue)
  }
}

///|
/// Check derived row keys against the already admitted private Preview. This
/// retains its exact owner; no transported body is reparsed or renewed.
pub fn check_admitted_effect_preview_apply_keys(
  identity : @publication.EffectPreviewIdentity,
  scope : LogicalRequestScope,
  expected_keys : Array[Array[EffectDispatchKey]],
) -> Result[Unit, EffectPreviewApplyIdentityIssue] {
  let preview_cid = @publication.effect_preview_semantic_identity(identity)
  if expected_keys.length() !=
    @publication.effect_preview_member_count(identity) {
    return Err(KeyInventoryMismatch)
  }
  for member_index in 0..<expected_keys.length() {
    let expected_rows = expected_keys[member_index]
    let row_count = match
      @publication.effect_preview_row_count(identity, member_index) {
      Some(value) => value
      None => return Err(KeyInventoryMismatch)
    }
    if expected_rows.length() != row_count {
      return Err(KeyInventoryMismatch)
    }
    for row_index in 0..<row_count {
      let key = expected_rows[row_index]
      if key.logical_request_scope_cid != logical_request_scope_cid(scope) {
        return Err(ForeignKeyScope(member_index, row_index))
      }
      if key.effect_preview_cid != preview_cid {
        return Err(ForeignKeyPreview(member_index, row_index))
      }
      if @publication.effect_preview_row_key(identity, member_index, row_index) !=
        Some(key.cid) {
        return Err(RowKeyMismatch(member_index, row_index))
      }
    }
  }
  Ok(())
}

///|
/// Select only from an already admitted semantic row. A singleton Command
/// retains its established key/locator bytes. Multiple Command rows may share
/// one physical target, so their verified complete row CIDs distinguish them.
/// The target projection remains separate and unchanged for plan verification.
pub fn prepare_effect_preview_row_dispatch_key(
  preview : @publication.EffectPreviewIdentity,
  scope : LogicalRequestScope,
  member_index : Int32,
  row_index : Int32,
  max_key_bytes : Int32,
  max_key_nodes : Int32,
  max_key_depth : Int32,
) -> Result[EffectDispatchKey, EffectIdentityIssue] {
  guard @publication.effect_preview_row_identity(
      preview, member_index, row_index,
    )
    is Some(row) &&
    @publication.effect_preview_member_kind(preview, member_index) is Some(kind) &&
    @publication.effect_preview_row_count(preview, member_index) is Some(count) else {
    return Err(InvalidRowKey)
  }
  prepare_effect_verified_row_dispatch_key(
    scope,
    @publication.effect_preview_semantic_identity(preview),
    row,
    @publication.effect_preview_row_correlation_wire(
      preview, member_index, row_index,
    ),
    kind == "command" && count > 1,
    max_key_bytes,
    max_key_nodes,
    max_key_depth,
  )
}

///|
// Both callers obtain the row identity/correlation from the same admitted
// Preview. Recovery already has its verified ordered row, so it need not
// rebuild a physical-row search or encode a second correlation String.
fn prepare_effect_verified_row_dispatch_key(
  scope : LogicalRequestScope,
  preview_cid : String,
  row : String,
  original_correlation : String?,
  multirow_command : Bool,
  max_key_bytes : Int32,
  max_key_nodes : Int32,
  max_key_depth : Int32,
) -> Result[EffectDispatchKey, EffectIdentityIssue] {
  let correlation = if multirow_command {
    // Reject before allocating the owned 73-unit canonical String. The
    // existing key constructor retains its original selected codec checks.
    if max_key_bytes < 73 {
      return Err(InvalidRowKey)
    }
    "\"" + row + "\""
  } else {
    match original_correlation {
      Some(value) => value
      None => return Err(InvalidRowKey)
    }
  }
  prepare_effect_dispatch_key(
    scope, preview_cid, correlation, max_key_bytes, max_key_nodes, max_key_depth,
  )
}

///|
// Borrow the issued key's exact correlation during locator admission. This
// avoids allocating another encoded row-CID String for every apply/recovery.
fn effect_preview_dispatch_correlation_matches(
  preview : @publication.EffectPreviewIdentity,
  member_index : Int32,
  row_index : Int32,
  wire : String,
) -> Bool {
  if @publication.effect_preview_member_kind(preview, member_index) ==
    Some("command") &&
    @publication.effect_preview_row_count(preview, member_index).unwrap_or(0) >
    1 {
    guard @publication.effect_preview_row_identity(
        preview, member_index, row_index,
      )
      is Some(row) &&
      wire.length() == row.length() + 2 &&
      wire[0] == '"' &&
      wire[wire.length() - 1] == '"' else {
      return false
    }
    for index in 0..<row.length() {
      if wire[index + 1] != row[index] {
        return false
      }
    }
    true
  } else {
    @publication.effect_preview_row_correlation_wire(
      preview, member_index, row_index,
    ) ==
    Some(wire)
  }
}

///|
/// New text owned by each multirow Command key. The original key parser/hash
/// keeps its existing bounded envelope; only this new retained correlation and
/// concatenation overlap are additional. These constants are geometry DATA.
pub fn effect_command_dispatch_correlation_retained_units() -> Int64 {
  73L
}

///|
pub fn effect_command_dispatch_correlation_workspace_units() -> Int64 {
  72L
}

///|
#derive(Debug)
pub(all) enum EffectPreviewRecoveryKeysIssue {
  InvalidLimits
  CapacityExceeded
  MissingRow(Int32, Int32)
  Dispatch(Int32, Int32, EffectIdentityIssue)
  Mismatch(EffectPreviewApplyIdentityIssue)
}

///|
/// Recover opaque row keys from the admitted Preview and exact request scope.
/// No transported key or prior process owner is accepted as authority.
pub fn recover_effect_preview_apply_keys(
  preview : @publication.EffectPreviewIdentity,
  scope : LogicalRequestScope,
  max_members : Int32,
  max_rows : Int32,
  max_work : Int32,
  max_key_bytes : Int32,
  max_key_nodes : Int32,
  max_key_depth : Int32,
) -> Result[Array[Array[EffectDispatchKey]], EffectPreviewRecoveryKeysIssue] {
  if max_members < 1 || max_members > 1000 || max_rows < 1 || max_work < 1 {
    return Err(InvalidLimits)
  }
  let count = @publication.effect_preview_member_count(preview)
  if count < 1 || count > max_members || count > max_work {
    return Err(CapacityExceeded)
  }
  let keys : Array[Array[EffectDispatchKey]] = []
  let mut remaining_rows = max_rows
  let mut remaining_work = max_work - count
  for member_index in 0..<count {
    let row_count = match
      @publication.effect_preview_row_count(preview, member_index) {
      Some(value) => value
      None => return Err(MissingRow(member_index, 0))
    }
    if row_count > remaining_rows || row_count > remaining_work {
      return Err(CapacityExceeded)
    }
    remaining_rows -= row_count
    remaining_work -= row_count
    let member_keys : Array[EffectDispatchKey] = []
    for row_index in 0..<row_count {
      let key = match
        prepare_effect_preview_row_dispatch_key(
          preview, scope, member_index, row_index, max_key_bytes, max_key_nodes,
          max_key_depth,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Dispatch(member_index, row_index, issue))
      }
      member_keys.push(key)
    }
    keys.push(member_keys)
  }
  match check_admitted_effect_preview_apply_keys(preview, scope, keys) {
    Ok(_) => Ok(keys)
    Err(issue) => Err(Mismatch(issue))
  }
}

///|
#derive(Eq, Debug)
pub(all) enum EffectCollectionBatchIssue {
  InvalidLimits
  InvalidMember
  ForeignKind
  ForeignPolicy
  InvalidSlice
  CapacityExceeded
  ForeignRow(Int32)
  ForeignKey(Int32)
  ForeignLocator(Int32)
}

///|
/// Bind one physical send to the admitted Preview's stable row order and
/// derived keys. This does not replace whole-set preflight or authorization.
fn admit_effect_member_slice(
  preview : @publication.EffectPreviewIdentity,
  member_index : Int32,
  first_row : Int32,
  effect_kind : String,
  collection : Bool,
  scope : LogicalRequestScope,
  row_cids : Array[String],
  locators : Array[LogicalItemLocator],
  keys : Array[EffectDispatchKey],
  max_rows : Int32,
  max_work : Int32,
) -> Result[Unit, EffectCollectionBatchIssue] {
  if max_rows < 1 || max_rows > 200 || max_work < 1 {
    return Err(InvalidLimits)
  }
  let count = row_cids.length()
  if count < 1 ||
    count > max_rows ||
    locators.length() != count ||
    keys.length() != count {
    return Err(InvalidSlice)
  }
  let effect_id = match
    @publication.effect_preview_member_effect_id(preview, member_index) {
    Some(value) => value
    None => return Err(InvalidMember)
  }
  if @publication.effect_preview_member_kind(preview, member_index) !=
    Some(effect_kind) {
    return Err(ForeignKind)
  }
  if collection &&
    @publication.effect_preview_member_failure_policy(preview, member_index) !=
    Some("continue") {
    return Err(ForeignPolicy)
  }
  let total = @publication.effect_preview_row_count(preview, member_index).unwrap()
  if first_row < 0 || first_row > total || count > total - first_row {
    return Err(InvalidSlice)
  }
  if count > max_work - 1 {
    return Err(CapacityExceeded)
  }
  let preview_cid = @publication.effect_preview_semantic_identity(preview)
  for offset in 0..<count {
    let expected = @publication.effect_preview_ordered_row_identity(
      preview,
      member_index,
      first_row + offset,
    ).unwrap()
    if row_cids[offset] != expected {
      return Err(ForeignRow(offset))
    }
    let index = @publication.effect_preview_row_index(
      preview, member_index, expected,
    ).unwrap()
    if keys[offset].logical_request_scope_cid !=
      logical_request_scope_cid(scope) ||
      keys[offset].effect_preview_cid != preview_cid ||
      @publication.effect_preview_row_key(preview, member_index, index) !=
      Some(keys[offset].cid) {
      return Err(ForeignKey(offset))
    }
    let locator = locators[offset]
    if locator.logical_request_scope_cid != logical_request_scope_cid(scope) ||
      locator.effect_id != effect_id ||
      !effect_preview_dispatch_correlation_matches(
        preview,
        member_index,
        index,
        locator.item_correlation_wire,
      ) ||
      keys[offset].row_or_item_key_wire != locator.item_correlation_wire {
      return Err(ForeignLocator(offset))
    }
    if offset > 0 &&
      !effect_batch_rows_share_member(
        locators[0],
        keys[0],
        locator,
        keys[offset],
      ) {
      return Err(ForeignLocator(offset))
    }
  }
  Ok(())
}

///|
/// Collections may batch only rows from one `continue` member.
pub fn admit_effect_collection_batch(
  preview : @publication.EffectPreviewIdentity,
  member_index : Int32,
  first_row : Int32,
  effect_kind : String,
  scope : LogicalRequestScope,
  row_cids : Array[String],
  locators : Array[LogicalItemLocator],
  keys : Array[EffectDispatchKey],
  max_rows : Int32,
  max_work : Int32,
) -> Result[Unit, EffectCollectionBatchIssue] {
  admit_effect_member_slice(
    preview, member_index, first_row, effect_kind, true, scope, row_cids, locators,
    keys, max_rows, max_work,
  )
}

///|
/// Ordered halt and continue both use one-row REST dispatch when admitted.
pub fn admit_effect_single_row(
  preview : @publication.EffectPreviewIdentity,
  member_index : Int32,
  row_index : Int32,
  effect_kind : String,
  scope : LogicalRequestScope,
  row_cid : String,
  locator : LogicalItemLocator,
  key : EffectDispatchKey,
) -> Result[Unit, EffectCollectionBatchIssue] {
  admit_effect_member_slice(
    preview,
    member_index,
    row_index,
    effect_kind,
    false,
    scope,
    [row_cid],
    [locator],
    [key],
    1,
    2,
  )
}
