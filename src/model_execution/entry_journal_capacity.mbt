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
