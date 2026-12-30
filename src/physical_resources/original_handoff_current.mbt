///|
/// Observe only this existing consumer's handed-off lifetime. The Model may
/// have spent work/quantities or acquired further resources, so its current
/// aggregate is not the initial read snapshot. The original bootstrap, input
/// tokens and exact read reservation must still be live and unchanged, except
/// for the same producer's completed output or the same bound preparation's
/// monotone byte-only bootstrap growth. These observations grant no ACK.
/// This is not a new read claim, restored Ledger or dispatch permission.
pub fn[T] funded_read_consumer_handed_off_origin(
  value : FundedReadConsumer[T],
) -> T? {
  if value.claim is Some(claim) && claim.children is Some(_) {
    return original_read_child_origin(claim, value, true)
  }
  guard value.claim is Some(claim) &&
    claim.phase is ConsumerHandedOff(current) &&
    physical_equal(current, value) &&
    check_original_resources_mutable(claim.descriptor.ledger) is Ok(_) &&
    capacity_reservation_open(claim.read) &&
    capacity_reservation_open(claim.descriptor.bootstrap) &&
    original_reservation_snapshot(claim.read.reservation) == claim.read_state &&
    original_tokens_match(
      claim.descriptor,
      completed_outputs=true,
      // Only this already-handed-off original may follow its adopted body's
      // publication grow. Standalone/unbound/retiring censuses stay exact.
      // The existing matcher still checks the same opaque bootstrap token,
      // monotone byte extents and every other original charge/lifetime field.
      bootstrap_growth=original_read_adopted_bootstrap(claim),
    ) else {
    return None
  }
  Some(claim.descriptor.origin)
}

///|
fn[T] original_read_adopted_bootstrap(claim : FundedReadClaim[T]) -> Bool {
  let { ledger, bootstrap, .. } = claim.descriptor
  guard ledger.original_inventory is Some(inventory) else { return false }
  (
    inventory.binding == PreparationBound ||
    inventory.binding == PreparationBoundSpent
  ) &&
  physical_equal(inventory.identity.ledger, ledger) &&
  physical_equal(inventory.identity.bootstrap, bootstrap) &&
  physical_equal(inventory.bootstrap, bootstrap)
}
