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

///|
priv enum NativeReturnedUnsentModelAttempt {
  BeforeEntry(Int32, String)
  BeforeResumedEntry(Int32, String, String)
  AfterEntry(Int32, String)
}

///|
/// Model attempt custody selected before the original local children return.
/// The current writer still checks their saved census and physical return.
priv struct NativeReturnedWorkModelScopes {
  scopes : Array[@publication.BoundModelInvocationScope]
  entered : Array[(String, (Int32, String)?)]
  unsent : Map[String, NativeReturnedUnsentModelAttempt]
}

///|
fn capture_returned_work_model_scopes(
  start : NativeValuesWorkStart,
  works : Array[NativeClientMockModelWork],
  publisher : NativeLocalPublisherBinding,
) -> NativeReturnedWorkModelScopes? {
  let scopes = []
  let entered = []
  let unsent = Map([])
  match start {
    ResumedModelValuesStart(resumed) => {
      let (scope, preceding) = match resumed.owner {
        CheckpointOwner(claim) =>
          (claim.original.input.scope, claim.original.preceding)
        SettledOwner(original) =>
          (original.saved.input.scope, original.preceding)
      }
      scopes.push(scope)
      for previous in preceding {
        scopes.push(previous.input.scope)
      }
    }
    FirstValuesStart(_) | ResumedTargetReadValuesStart(_) => ()
  }
  for work in works {
    let refused = work.closed_http_dispatch_refusal()
    // An acknowledged Entry still has its persistence-attempt flag set.
    // The terminal Write must check that Entry and its settlement again.
    let entry_acknowledged = work.entry_recorded &&
      work.entry_attempt is Some(_)
    // The stopped dispatch proof already excludes every unknown outcome
    // except the missing outcome of its own proven unsent Entry.
    let unresolved = refused is None &&
      work.active is Some(active) &&
      @infer.unknown_calls(active)
    guard publisher.authority.capture is Some(capture) &&
      physical_equal(work.capture, capture) &&
      physical_equal(work.definition, publisher.definition) &&
      @host.client_request_identity_relation(work.request, publisher.request)
      is @host.SameRequest &&
      (!work.entry_recording || entry_acknowledged || refused is Some(_)) &&
      work.entry_issue is None &&
      !unresolved else {
      return None
    }
    match work.scope {
      Some(scope) => {
        let cid = @publication.model_invocation_scope_cid(scope)
        if !scopes.any(original => {
            @publication.model_invocation_scope_cid(original) == cid
          }) {
          scopes.push(scope)
        }
        if work.has_new_model_entry {
          entered.push((cid, work.entry_attempt))
        }
        if refused is Some(_) {
          let proof = match
            (work.entry_refusal, work.entry, work.entry_attempt) {
            (Some(RawDenied(attempt)), Some(entry), None) =>
              match start {
                ResumedModelValuesStart({ owner: CheckpointOwner(claim), .. }) => {
                  guard work.claimed_model_resume() is Some(original) &&
                    physical_equal(original, claim) &&
                    work.resumption is Some(resumption) &&
                    resumption.input() is Some(input) &&
                    input.receipt.cid == claim.original.input.receipt.cid else {
                    return None
                  }
                  BeforeResumedEntry(entry.slot, attempt, input.receipt.cid)
                }
                FirstValuesStart(_) | ResumedTargetReadValuesStart(_) if work.resumption
                  is None => BeforeEntry(entry.slot, attempt)
                _ => return None
              }
            (None, _, Some((slot, attempt))) => AfterEntry(slot, attempt)
            _ => return None
          }
          guard !unsent.contains(cid) else { return None }
          unsent[cid] = proof
        }
      }
      None => if !work.has_no_new_dispatch() { return None }
    }
  }
  Some({ scopes, entered, unsent, })
}

///|
/// A resumed refusal also needs the saved input at the original scope.
fn NativeReturnedUnsentModelAttempt::confirm_absent_entry(
  self : Self,
  reads : NativeClientJournalReadAccess,
  scope : String,
  index : (Int64, Array[@model.ModelScopeIndexLocation])?,
) -> Result[Unit, NativeClientRunJournalIssue] {
  let (slot, attempt) = match self {
    BeforeEntry(slot, attempt) => (slot, attempt)
    BeforeResumedEntry(slot, attempt, input) => {
      guard index is Some((_, indexed)) else {
        return Err(Physical(@sqlite.NotFound))
      }
      guard indexed.any(location => {
        location.scope_cid == scope && location.input_cid == input
      }) else {
        return Err(CustodyLost)
      }
      (slot, attempt)
    }
    AfterEntry(_, _) => return Err(CustodyLost)
  }
  require_absent_model_attempt(reads, scope, attempt, slot~)
}

///|
priv enum NativeReturnedModelCensus {
  FinalReturnedModelCensus
  PreservedUnknownModelCensus
}

///|
/// The same writer checks the complete ordinal/capacity census. Re-read the
/// originals behind the settled indices. An inherited pending Entry prevents
/// terminal publication, even after the current Work has returned. Only the
/// original Work's unentered-transport proof can finalize a pending Entry.
fn NativeLocalJournalCapture::confirm_returned_work_model_scopes(
  self : Self,
  work : NativeReturnedWorkModelScopes,
  start : NativeValuesWorkStart,
  run : NativeClientRunRecord,
  publisher : NativeLocalPublisherBinding,
  queries : NativeLocalJournalReadQueries,
  operations : NativeClientJournalOperationAccess,
) -> Result[NativeReturnedModelCensus, NativeClientRunJournalIssue] {
  let (fund, _) = self.original_model_resume_read_funding()
  let definition_cid = @publication.publication_contract_identity(
    run.definition,
  )
  let index = match
    read_native_model_captured_input_scope_index(
      operations.reads.read_bounded,
      definition_cid,
      fund,
    ) {
    Ok(index) => index
    Err(issue) => return Err(issue)
  }
  let indexed = index.map(row => row.1).unwrap_or([])
  let scope_ids : Set[String] = Set([], capacity=work.scopes.length())
  for scope in work.scopes {
    scope_ids.insert(@publication.model_invocation_scope_cid(scope))
  }
  guard indexed.iter().all(location => scope_ids.contains(location.scope_cid)) else {
    return Err(CustodyLost)
  }
  let mut census = FinalReturnedModelCensus
  for scope in work.scopes {
    let (_, definition, _) = @publication.model_invocation_scope_run(scope)
    let cid = @publication.model_invocation_scope_cid(scope)
    guard definition == definition_cid else { return Err(CustodyLost) }
    let original = match
      read_native_model_recovery_inventory(
        scope,
        None,
        queries,
        operations,
        self.max_snapshot_bytes,
        (bytes, nodes, depth) => fund(bytes, nodes, depth) is Ok(_),
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if original.inventory.unresolved &&
      !work.unsent.contains(cid) &&
      start is ResumedModelValuesStart(resumed) &&
      resumed.owner is CheckpointOwner(claim) &&
      @publication.model_invocation_scope_cid(claim.original.input.scope) == cid {
      guard indexed.any(location => {
          location.scope_cid == cid &&
          location.input_cid == claim.original.input.receipt.cid
        }) &&
        claim.original.inventory.preserves_returned_work_entries(
          original,
          cid,
          work.entered,
        ) else {
        return Err(CustodyLost)
      }
      for slot, attempt in original.slots {
        let checked = match attempt {
          Untouched => Ok(())
          Pending(attempt) =>
            read_native_saved_model_row(
              operations.reads,
              "client_model_call_originals",
              attempt.cid,
              self.max_snapshot_bytes,
            ).bind(body => {
              read_native_saved_model_entry(
                run,
                operations.reads,
                body,
                attempt.cid,
                cid,
                slot,
                true,
                None,
                resumed_scope=Some(scope),
              ).map(_ => ())
            })
          Settled(attempt) =>
            recheck_model_settled_ordinal(
              run,
              publisher.store_binding,
              cid,
              slot,
              attempt.cid,
              self.max_snapshot_bytes,
              operations.reads,
            )
        }
        if checked is Err(issue) {
          return Err(issue)
        }
      }
      census = PreservedUnknownModelCensus
      continue
    }
    let pending = match work.unsent.get(cid) {
      Some(BeforeEntry(_, _) | BeforeResumedEntry(_, _, _) as refusal) => {
        match refusal.confirm_absent_entry(operations.reads, cid, index) {
          Ok(_) => ()
          Err(issue) => return Err(issue)
        }
        None
      }
      Some(AfterEntry(slot, attempt)) => {
        match
          confirm_unsettled_file_model_entry(
            run,
            scope,
            slot,
            attempt,
            self.max_snapshot_bytes,
            operations.reads,
            resumed_scope=Some(scope),
          ) {
          Ok(_) => ()
          Err(issue) => return Err(issue)
        }
        Some((slot, attempt))
      }
      None => None
    }
    guard original.is_final_for_returned_work(cid, work.entered, pending) else {
      return Err(CustodyLost)
    }
    match
      recheck_model_settlement_refusal_prefix(
        run,
        publisher.store_binding,
        cid,
        original.inventory.entered_slots,
        pending,
        self.max_snapshot_bytes,
        operations.reads,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  Ok(census)
}

///|
/// Every entry made by this Work must now be settled. Pending Entries
/// belonging to an earlier process are checked against the original claim.
fn NativeModelRecoveryInventory::preserves_returned_work_entries(
  self : Self,
  current : Self,
  scope : String,
  entered : Array[(String, (Int32, String)?)],
) -> Bool {
  self.preserves_pending_entries(current) &&
  current.slots
  .iter()
  .all(slot => {
    match slot {
      Untouched => true
      Pending(attempt) | Settled(attempt) => attempt.has_ordinal
    }
  }) &&
  entered
  .iter()
  .all(entry => {
    if entry.0 != scope {
      return true
    }
    guard entry.1 is Some((slot, cid)) &&
      current.slots.get(slot) is Some(Settled(attempt)) else {
      return false
    }
    attempt.cid == cid
  })
}

///|
fn NativeModelRecoveryInventory::is_final_for_returned_work(
  self : Self,
  scope : String,
  entered : Array[(String, (Int32, String)?)],
  pending : (Int32, String)?,
) -> Bool {
  let count = self.inventory.entered_slots
  guard self.inventory.unresolved == (pending is Some(_)) &&
    (
      pending is None ||
      (pending is Some((index, _)) && index >= 0 && index < count)
    ) &&
    count >= 0 &&
    count <= self.slots.length() &&
    self.inventory.slots == self.slots.length() else {
    return false
  }
  for index, slot in self.slots {
    if index < count {
      match (slot, pending) {
        (
          Pending({ has_ordinal: true, cid: attempt, }),
          Some((index_pending, expected)),
        ) if index == index_pending && attempt == expected => ()
        (Settled({ has_ordinal: true, .. }), _) if pending.map(pair => pair.0) !=
          Some(index) => ()
        _ => return false
      }
    } else if !(slot is Untouched) {
      return false
    }
  }
  entered
  .iter()
  .all(original => {
    original.0 != scope ||
    (match original.1 {
      None => count > 0
      Some((slot, expected)) =>
        slot >= 0 &&
        slot < count &&
        (
          (self.slots[slot] is Settled(attempt) && attempt.cid == expected) ||
          pending == Some((slot, expected))
        )
    })
  })
}
