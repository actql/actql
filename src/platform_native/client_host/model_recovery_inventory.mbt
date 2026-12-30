///|
/// The original attempt's point locator for restoring Unknown or replaying a
/// saved settlement. Pending is evidence of Entry even if no response exists.
pub(all) enum NativeRecoveredModelSlot {
  Untouched
  Pending(NativeRecoveredModelAttempt)
  Settled(NativeRecoveredModelAttempt)
}

///|
pub struct NativeRecoveredModelAttempt {
  cid : String
  has_ordinal : Bool
}

///|
pub struct NativeModelRecoveryInventory {
  inventory : @model.ModelCallRecoveryInventory
  slots : FixedArray[NativeRecoveredModelSlot]
}

///|
fn read_initial_model_run_scope(
  definition_cid : String,
  reads : NativeClientJournalReadAccess,
) -> Result[String?, NativeClientRunJournalIssue] {
  let key = initial_model_run_ordinal_key(definition_cid)
  match
    (reads.read_bounded)(
      key.namespace_name,
      key.key,
      @model.MODEL_SCOPE_INDEX_CID_BYTES.to_int64(),
    ) {
    Err(@sqlite.NotFound) => Ok(None)
    Err(issue) => Err(Physical(issue))
    Ok(row) =>
      @model.read_model_call_recovery_ordinal(row.revision, row.body)
      .map(scope => Some(scope))
      .map_err(_ => CustodyLost)
  }
}

///|
/// Every physical call commits its original Entry with an ordinal and a
/// capacity record. An empty ordinal range and absent capacity must agree.
fn model_scope_has_no_saved_entry(
  definition_cid : String,
  scope_cid : String,
  rows : @sqlite.NativeStoreRead,
  fund : (Int64) -> Bool,
) -> Result[Bool, NativeClientRunJournalIssue] {
  let (_, scopes) = match
    read_native_model_captured_input_scope_index(
      (table, key, limit) => rows.read_with_body_limit(table, key, limit),
      definition_cid,
      (bytes, _, _) => {
        if fund(bytes.to_int64()) {
          Ok(())
        } else {
          Err(CapacityExceeded)
        }
      },
    ) {
    Ok(Some(index)) => index
    Ok(None) => return Ok(false)
    Err(issue) => return Err(issue)
  }
  guard scopes.any(scope => scope.scope_cid == scope_cid) else {
    return Err(CustodyLost)
  }
  match rows.read_capacity("client_model_call_originals", scope_cid) {
    Ok(_) => return Ok(false)
    Err(@sqlite.NotFound) => ()
    Err(issue) => return Err(Physical(issue))
  }
  let prefix = scope_cid + ":"
  match rows.observe_scan_body_extent("client_model_call_ordinals", prefix) {
    Ok((key, _)) => Ok(!key.has_prefix(prefix))
    Err(@sqlite.NotFound) => Ok(true)
    Err(issue) => Err(Physical(issue))
  }
}

///|
/// Receive the original Read that selected the approved Run and fixed input.
/// Capacity and attempt keys are observed in that same snapshot.
fn read_native_model_recovery_inventory(
  scope : @publication.BoundModelInvocationScope,
  authority_cid : String?,
  queries : NativeLocalJournalReadQueries,
  operations : NativeClientJournalOperationAccess,
  maximum : Int64,
  fund : (Int32, Int32, Int32) -> Bool,
) -> Result[NativeModelRecoveryInventory, NativeClientRunJournalIssue] {
  inspect_native_model_recovery_inventory(
    scope, authority_cid, queries, operations, maximum, fund,
  ).bind(result => {
    match result {
      VerifiedInventory(inventory) => Ok(inventory)
      UnresolvedSurplus => Err(CustodyLost)
    }
  })
}

///|
fn inspect_native_model_recovery_inventory(
  scope : @publication.BoundModelInvocationScope,
  authority_cid : String?,
  queries : NativeLocalJournalReadQueries,
  operations : NativeClientJournalOperationAccess,
  maximum : Int64,
  fund : (Int32, Int32, Int32) -> Bool,
) -> Result[
  @model.ModelCallRecoveryInspection[NativeModelRecoveryInventory],
  NativeClientRunJournalIssue,
] {
  let scope_cid = @publication.model_invocation_scope_cid(scope)
  let count = @publication.model_invocation_scope_slot_count(scope)
  // The empty slot vector still has its one container node.
  guard authority_cid.map(@publication.valid_contract_cid).unwrap_or(true) &&
    maximum > 0L &&
    maximum < 2147483519L &&
    fund(count, count.max(1), 2) &&
    fund(16384, 256, 8) else {
    return Err(CustodyLost)
  }
  let (_, definition_cid, _) = @publication.model_invocation_scope_run(scope)
  let initial_ordinal_bytes = match
    read_initial_model_run_scope(definition_cid, operations.reads) {
    Ok(Some(original)) if original == scope_cid =>
      @model.MODEL_SCOPE_INDEX_CID_BYTES.to_int64()
    Ok(_) => 0L
    Err(issue) => return Err(issue)
  }
  let quota = match
    (operations.read_capacity)("client_model_call_originals", scope_cid) {
    Ok(value) if value.reserved_bytes > initial_ordinal_bytes =>
      Some(
        (value.reserved_bytes - initial_ordinal_bytes, value.reserved_objects),
      )
    Ok(_) => return Err(CustodyLost)
    Err(@sqlite.NotFound) if initial_ordinal_bytes == 0L => None
    Err(@sqlite.NotFound) => return Err(CustodyLost)
    Err(issue) => return Err(Physical(issue))
  }
  let slots : FixedArray[NativeRecoveredModelSlot] = FixedArray::make(
    count,
    Untouched,
  )
  let mut failure = None
  let result = @model.inspect_model_call_recovery(count, quota, slot => {
    let observed = read_native_model_scope_recovery_slot(
      scope,
      slot,
      authority_cid,
      maximum,
      queries,
      operations.reads,
    )
    match observed {
      Err(issue) => {
        failure = Some(issue)
        Err(@model.ForeignOriginal)
      }
      Ok((value, observed_bytes)) => {
        slots[slot] = value
        let state = match value {
          Untouched => None
          Pending(_) => Some(false)
          Settled(_) => Some(true)
        }
        Ok((state, observed_bytes))
      }
    }
  })
  match result {
    Ok(VerifiedInventory(inventory)) =>
      Ok(VerifiedInventory({ inventory, slots, }))
    Ok(UnresolvedSurplus) => Ok(UnresolvedSurplus)
    Err(_) => Err(failure.unwrap_or(CustodyLost))
  }
}

///|
fn read_native_model_scope_recovery_slot(
  scope : @publication.BoundModelInvocationScope,
  slot : Int32,
  authority_cid : String?,
  maximum : Int64,
  queries : NativeLocalJournalReadQueries,
  reads : NativeClientJournalReadAccess,
) -> Result[(NativeRecoveredModelSlot, Int64), NativeClientRunJournalIssue] {
  let target = @model.model_call_entry_journal_ordinal_key(scope, slot)
  let ordinal = match
    (reads.read_bounded)(
      target.namespace_name,
      target.key,
      @model.MODEL_SCOPE_INDEX_CID_BYTES.to_int64(),
    ) {
    Ok(row) => Some(row)
    Err(@sqlite.NotFound) => None
    Err(issue) => return Err(Physical(issue))
  }
  let key = match authority_cid {
    Some(authority) => {
      guard @model.model_recovery_attempt(scope, slot, authority) is Ok(attempt) else {
        return Err(CustodyLost)
      }
      @publication.run_evidence_value_identity(attempt)
    }
    None => {
      // The initial send commits its Entry and ordinal together. The
      // enclosing prefix/capacity check proves that an absent ordinal has
      // no unaccounted Entry. An absent row alone proves nothing.
      guard ordinal is Some(row) else { return Ok((Untouched, 0L)) }
      guard @model.read_model_call_recovery_ordinal(row.revision, row.body)
        is Ok(attempt) else {
        return Err(CustodyLost)
      }
      attempt
    }
  }
  read_native_model_recovery_slot(
    key,
    maximum,
    point => queries.physical_header(@host.ReadKey(point)),
    ordinal=Some(() => Ok(ordinal)),
  )
}

///|
fn read_native_model_recovery_slot(
  key : String,
  maximum : Int64,
  header : (@host.ClientJournalPhysicalKey) -> Result[
    @host.ClientJournalPhysicalHeader?,
    @sqlite.NativeSqliteIssue,
  ],
  ordinal~ : (() -> Result[
    @sqlite.NativeJournalValue?,
    NativeClientRunJournalIssue,
  ])? = None,
) -> Result[(NativeRecoveredModelSlot, Int64), NativeClientRunJournalIssue] {
  let extent = match ordinal {
    Some(read) =>
      match read() {
        Ok(Some(row)) if @model.read_model_call_recovery_ordinal(
            row.revision,
            row.body,
          )
          is Ok(original) &&
          original == key => Some(row.body.length().to_int64())
        Ok(Some(_)) => return Err(CustodyLost)
        Ok(None) => None
        Err(issue) => return Err(issue)
      }
    None => None
  }
  let attempt = { cid: key, has_ordinal: extent is Some(_), }
  let settlement_maximum = if extent is Some(_) {
    maximum.min(@model.MODEL_CALL_SETTLEMENT_INDEX_BYTES.to_int64())
  } else {
    maximum
  }
  @model.read_model_call_recovery_points(
    key,
    maximum,
    settlement_maximum,
    extent is Some(_),
    point => {
      header(point).map_err(issue => {
        NativeClientRunJournalIssue::Physical(issue)
      })
    },
    CustodyLost,
  ).map(observed => {
    let (state, bytes) = observed
    let slot = match state {
      None => Untouched
      Some(false) => Pending(attempt)
      Some(true) => Settled(attempt)
    }
    (slot, bytes + extent.unwrap_or(0L))
  })
}
