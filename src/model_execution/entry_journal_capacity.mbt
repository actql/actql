///|
/// Exact capacity successors for the selected Entry. The Host stages these
/// against its original reservation and totals before inserting the Entry.
pub struct ModelCallEntryJournalCapacity {
  scope : (Int64, Int64)
  namespace_totals : (Int64, Int64, Int64)
  store_reservations : Int64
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
/// Every preceding slot has its original Entry. A resumed scope may still
/// have an unresolved Entry, which contributes one row rather than two.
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
    plan.projection.body.length().to_int64() +
    plan.ordinal.body.length().to_int64(),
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
      plan.resumed,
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
      })
    Err(_) => Err(ForeignOriginal)
  }
}

///|
fn admit_entry_capacity_predecessor(
  slot : Int32,
  phase : Int64,
  previous : (Int64, Int64)?,
  resumed : Bool,
  preceding_slot : ((Int32) -> Result[Bool, ModelCallEntryJournalIssue])?,
) -> Result[(Int64, Int64), ModelCallEntryJournalIssue] {
  let mut expected = slot.to_int64() * 2L + phase
  if resumed {
    guard preceding_slot is Some(observe) else { return Err(ForeignOriginal) }
    for prior in 0..<slot {
      match observe(prior) {
        Ok(true) => ()
        Ok(false) => expected -= 1L
        Err(issue) => return Err(issue)
      }
    }
  }
  let before = previous.unwrap_or((0L, 0L))
  guard before.1 == expected &&
    (if expected == 0L { previous is None } else { before.0 > 0L }) else {
    return Err(ForeignOriginal)
  }
  Ok(before)
}
