///|
/// Verified predecessor rows owned by this one recovered invocation.
struct ModelRestoredEntryPrefix {
  mut next : Int32
  mut rows : Int64
}

///|
/// Exact capacity successors for the selected Entry. The Host stages these
/// against its original reservation and totals before inserting the Entry.
pub struct ModelCallEntryJournalCapacity {
  scope : (Int64, Int64)
  namespace_totals : (Int64, Int64, Int64)
  store_reservations : Int64
  verified_prefix : (ModelRestoredEntryPrefix, Int32, Int64)?
}

///|
/// Advance only after the same Store Write and its capacity have been observed.
pub fn ModelCallEntryJournalCapacity::acknowledge(self : Self) -> Unit {
  if self.verified_prefix is Some((prefix, next, rows)) && next > prefix.next {
    prefix.next = next
    prefix.rows = rows
  }
}

///|
/// The existing reservation key is the admitted invocation scope, not the
/// individual attempt. Entry and settlement share that one scope budget.
pub fn model_call_entry_journal_capacity_target(
  plan : ModelCallEntryJournalWrite,
) -> @publication_host.ClientJournalPhysicalKey {
  { namespace_name: plan.target.namespace_name, key: plan.meter_scope, }
}

///|
pub struct ModelCallRecoveryInventory {
  slots : Int32
  entered_slots : Int32
  unresolved : Bool
  observed_rows : Int64
}

///|
/// Decode the exact ordinal row selected on the original Journal Read. An
/// absent row is not proof of non-entry; the enclosing scope still needs
/// its verified attempt prefix and exact reservation.
pub fn read_model_call_recovery_ordinal(
  revision : Int64,
  body : Bytes,
) -> Result[String, ModelCallEntryJournalIssue] {
  guard revision == 0L && body.length() == MODEL_SCOPE_INDEX_CID_BYTES else {
    return Err(ForeignOriginal)
  }
  let attempt = @utf8.decode(body) catch { _ => return Err(ForeignOriginal) }
  if @publication.valid_contract_cid(attempt) {
    Ok(attempt)
  } else {
    Err(ForeignOriginal)
  }
}

///|
/// Observe the Entry and response for the same attempt on its original Read.
/// None means both points are absent. False keeps an entered attempt unresolved.
/// An ordinal already pointing at the attempt requires its Entry to exist.
pub fn[E] read_model_call_recovery_points(
  attempt_cid : String,
  max_entry_bytes : Int64,
  max_settlement_bytes : Int64,
  entry_required : Bool,
  read : (@publication_host.ClientJournalPhysicalKey) -> Result[
    @publication_host.ClientJournalPhysicalHeader?,
    E,
  ],
  invalid : E,
) -> Result[(Bool?, Int64), E] {
  let entry = read({
    namespace_name: "client_model_call_originals",
    key: attempt_cid,
  })
  let entry_bytes = match entry {
    Ok(None) if !entry_required => 0L
    Ok(Some(row)) if row.key == attempt_cid &&
      row.revision == 0L &&
      row.body_bytes > 0L &&
      row.body_bytes <= max_entry_bytes => row.body_bytes
    Ok(_) => return Err(invalid)
    Err(issue) => return Err(issue)
  }
  match
    read({ namespace_name: "client_model_call_settlements", key: attempt_cid, }) {
    Ok(None) if entry_bytes == 0L => Ok((None, 0L))
    Ok(None) => Ok((Some(false), entry_bytes))
    Ok(Some(row)) if entry_bytes > 0L &&
      row.key == attempt_cid &&
      row.revision == 0L &&
      row.body_bytes > 0L &&
      row.body_bytes <= max_settlement_bytes &&
      row.body_bytes <= 9223372036854775807L - entry_bytes =>
      Ok((Some(true), entry_bytes + row.body_bytes))
    Ok(_) => Err(invalid)
    Err(issue) => Err(issue)
  }
}

///|
/// Verify the original Scope's reservation and the recorded call prefix in
/// the same snapshot. The adapter reports the charged extent of each call.
pub fn model_call_recovery_inventory(
  count : Int32,
  reservation : (Int64, Int64)?,
  observe_slot : (Int32) -> Result[(Bool?, Int64), ModelCallEntryJournalIssue],
) -> Result[ModelCallRecoveryInventory, ModelCallEntryJournalIssue] {
  inspect_model_call_recovery(count, reservation, observe_slot).bind(value => {
    match value {
      VerifiedInventory(inventory) => Ok(inventory)
      UnresolvedSurplus => Err(ForeignOriginal)
    }
  })
}

///|
pub(all) enum ModelCallRecoveryInspection[T] {
  VerifiedInventory(T)
  UnresolvedSurplus
}

///|
pub fn inspect_model_call_recovery(
  count : Int32,
  reservation : (Int64, Int64)?,
  observe_slot : (Int32) -> Result[(Bool?, Int64), ModelCallEntryJournalIssue],
) -> Result[
  ModelCallRecoveryInspection[ModelCallRecoveryInventory],
  ModelCallEntryJournalIssue,
] {
  let (reserved_bytes, reserved_rows) = match reservation {
    None => (0L, 0L)
    Some((bytes, rows)) if bytes > 0L && rows > 0L => (bytes, rows)
    Some(_) => return Err(ForeignOriginal)
  }
  guard count >= 0 && reserved_rows <= count.to_int64() * 2L else {
    return Err(ForeignOriginal)
  }
  let mut entered_slots = 0
  let mut observed = 0L
  let mut remaining_bytes = reserved_bytes
  let mut unresolved = false
  for slot in 0..<count {
    match observe_slot(slot) {
      Ok((None, 0L)) => ()
      Ok((Some(settled), bytes)) => {
        if slot != entered_slots || bytes <= 0L || bytes > remaining_bytes {
          return Err(ForeignOriginal)
        }
        entered_slots += 1
        observed += if settled { 2L } else { 1L }
        remaining_bytes -= bytes
        unresolved = unresolved || !settled
      }
      Ok(_) => return Err(ForeignOriginal)
      Err(issue) => return Err(issue)
    }
  }
  // A complete point scan can account for every byte and still have
  // surplus reserved rows alongside an unanswered Entry. No inventory
  // (and therefore no send mask) may be issued for this scope.
  if unresolved && remaining_bytes == 0L && observed < reserved_rows {
    return Ok(UnresolvedSurplus)
  }
  if observed != reserved_rows || remaining_bytes != 0L {
    return Err(ForeignOriginal)
  }
  Ok(
    VerifiedInventory({
      slots: count,
      entered_slots,
      unresolved,
      observed_rows: observed,
    }),
  )
}

///|
/// A candidate has no durable Entry in this verified prefix. The original
/// Entry Write still has to admit the call before physical dispatch.
pub fn ModelCallRecoveryInventory::send_mask(self : Self) -> FixedArray[Bool] {
  FixedArray::makei(self.slots, slot => slot >= self.entered_slots)
}

///|
/// A recovered prefix contributes exactly the original Entry and settlement
/// rows. Every newly executed predecessor contributes both rows.
pub fn model_call_predecessor_rows(
  slot : Int32,
  settling : Bool,
  recovered : ModelCallRecoveryInventory?,
) -> Int64? {
  guard slot >= 0 else { return None }
  let phase = if settling { 1L } else { 0L }
  match recovered {
    None => Some(slot.to_int64() * 2L + phase)
    Some(prefix) if slot >= prefix.entered_slots && slot < prefix.slots =>
      Some(
        prefix.observed_rows +
        (slot - prefix.entered_slots).to_int64() * 2L +
        phase,
      )
    Some(_) => None
  }
}

///|
/// A preceding unanswered Entry contributes one row to the same reservation.
/// The original Write checks the prefix whenever execution restored an unknown Entry.
pub fn model_call_entry_journal_capacity_successor(
  plan : ModelCallEntryJournalWrite,
  previous : (Int64, Int64)?,
  namespace_totals : (Int64, Int64, Int64),
  store_reservations : Int64,
  maximum_scope_bytes : Int64,
  maximum_reservations : Int64,
  preceding_slot~ : ((Int32) -> Result[Bool, ModelCallEntryJournalIssue])? = None,
) -> Result[ModelCallEntryJournalCapacity, ModelCallEntryJournalIssue] {
  model_call_journal_capacity_successor(
    plan,
    plan.body.length().to_int64() + plan.ordinal.body.length().to_int64(),
    0L,
    previous,
    namespace_totals,
    store_reservations,
    maximum_scope_bytes,
    maximum_reservations,
    preceding_slot,
  )
}

///|
/// A settlement follows its own Entry in the existing invocation reservation.
/// The caller binds the extent to the immutable settlement bytes it will insert.
pub fn model_call_settlement_journal_capacity_successor(
  entry : ModelCallEntryJournalWrite,
  settlement_bytes : Int64,
  previous : (Int64, Int64)?,
  namespace_totals : (Int64, Int64, Int64),
  store_reservations : Int64,
  maximum_scope_bytes : Int64,
  maximum_reservations : Int64,
  preceding_slot~ : ((Int32) -> Result[Bool, ModelCallEntryJournalIssue])? = None,
) -> Result[ModelCallEntryJournalCapacity, ModelCallEntryJournalIssue] {
  model_call_journal_capacity_successor(
    entry, settlement_bytes, 1L, previous, namespace_totals, store_reservations,
    maximum_scope_bytes, maximum_reservations, preceding_slot,
  )
}

///|
fn model_call_journal_capacity_successor(
  plan : ModelCallEntryJournalWrite,
  wire_bytes : Int64,
  phase : Int64,
  previous : (Int64, Int64)?,
  namespace_totals : (Int64, Int64, Int64),
  store_reservations : Int64,
  maximum_scope_bytes : Int64,
  maximum_reservations : Int64,
  preceding_slot : ((Int32) -> Result[Bool, ModelCallEntryJournalIssue])?,
) -> Result[ModelCallEntryJournalCapacity, ModelCallEntryJournalIssue] {
  let count = plan.count.to_int64()
  let slot = plan.slot.to_int64()
  guard slot >= 0L && slot < count && wire_bytes > 0L else {
    return Err(ForeignOriginal)
  }
  guard namespace_totals.0 <= store_reservations else {
    return Err(ForeignOriginal)
  }
  let before = match
    admit_entry_capacity_predecessor(
      plan.slot,
      phase,
      previous,
      plan.restored_prefix,
      preceding_slot,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let debit = (wire_bytes, 1L)
  let new_scope = if previous is None { 1L } else { 0L }
  guard @journal_capacity.journal_reservation_fits(
      before,
      debit,
      (maximum_scope_bytes, count * 2L),
    ) &&
    @journal_capacity.journal_reservation_fits(
      (store_reservations, 0L),
      (new_scope, 0L),
      (maximum_reservations, 0L),
    ) else {
    return Err(Limit)
  }
  let scope = (before.0 + debit.0, before.1 + debit.1)
  match
    @journal_capacity.journal_reservation_totals_after(
      namespace_totals,
      previous,
      Some(scope),
    ) {
    Ok(namespace_totals) =>
      Ok({
        scope,
        namespace_totals,
        store_reservations: store_reservations + new_scope,
        verified_prefix: plan.restored_prefix.map(prefix => {
          (prefix, plan.slot, before.1 - phase)
        }),
      })
    Err(_) => Err(ForeignOriginal)
  }
}

///|
fn admit_entry_capacity_predecessor(
  slot : Int32,
  phase : Int64,
  previous : (Int64, Int64)?,
  restored_prefix : ModelRestoredEntryPrefix?,
  preceding_slot : ((Int32) -> Result[Bool, ModelCallEntryJournalIssue])?,
) -> Result[(Int64, Int64), ModelCallEntryJournalIssue] {
  let mut expected = slot.to_int64() * 2L + phase
  let before = previous.unwrap_or((0L, 0L))
  if restored_prefix is Some(prefix) {
    guard preceding_slot is Some(observe) && prefix.next <= slot else {
      return Err(ForeignOriginal)
    }
    expected = prefix.rows + phase
    for prior in prefix.next..<slot {
      match observe(prior) {
        Ok(true) => expected += 2L
        Ok(false) => expected += 1L
        Err(issue) => return Err(issue)
      }
    }
  }
  guard before.1 == expected &&
    (if expected == 0L { previous is None } else { before.0 > 0L }) else {
    return Err(ForeignOriginal)
  }
  Ok(before)
}
