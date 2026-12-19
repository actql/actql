///|
/// Grow an exclusive in-process child from its Host's already charged
/// backing. The issuer uses this only for a logical region with no mapped
/// extent to extend. The existing child reservation applies its own limits.
pub fn[P, C, R] grow_backed_in_process_child_window(
  projection : BackedExecutionLiveProjection[P, C, R],
  runtime : R,
  bytes : Int64,
) -> Result[Unit, LedgerIssue] {
  guard backed_live_projection_original(projection, runtime) is Ok(access) &&
    access.region is Some(region) &&
    access.ticket is Some(ticket) &&
    region.capacity is Some(capacity) &&
    region.allocation is Some(allocation) &&
    ticket.current_window is Some(window) &&
    ticket.access == ExclusiveWrite &&
    region.children.length() == 1 &&
    region.working is None &&
    window.val == allocation.bytes else {
    return Err(ForeignOwner)
  }
  if access.closing ||
    region.closing ||
    capacity.closing ||
    capacity.growth is Some(_) {
    return Err(ClosedReservation)
  }
  if bytes <= window.val {
    return Ok(())
  }
  let additional = bytes - window.val
  if additional > capacity.capacity - capacity.allocated {
    return Err(ExecutionLimit)
  }
  capacity.allocated += additional
  allocation.bytes = bytes
  window.val = bytes
  Ok(())
}

///|
/// The in-process issuer calls this after constructor scratch has been
/// returned on the original child ledger. Keep the charged live bytes and the
/// entry envelope while returning only their unused backing to the same Host.
pub fn[P, C] reconcile_backed_in_process_child_window_after_cleanup(
  region : BackedExecutionRegion[P, C],
  provider : P,
  child : C,
  ticket : BackedExecutionDelegation[P, C],
  frame : ImportedChildLedger,
) -> Result[Unit, BackedExecutionIssue] {
  match
    check_backed_execution_delegation_current(region, provider, child, ticket) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard region.capacity is Some(capacity) &&
    region.allocation is Some(allocation) &&
    ticket.current_window is Some(window) &&
    frame.origin.current_window is Some(original) &&
    physical_equal(original, window) &&
    frame.ledger is Some(ledger) &&
    ticket.access == ExclusiveWrite &&
    region.children.length() == 1 &&
    region.working is None &&
    window.val == allocation.bytes else {
    return Err(ForeignOriginal)
  }
  if region.closing ||
    capacity.closing ||
    capacity.growth is Some(_) ||
    frame.origin.stopping ||
    frame.origin.acquiring_window {
    return Err(RegionClosing)
  }
  // A live outgoing loan also occupies capacity here. Keep the full window
  // until that loan reports and returns its own bytes.
  let usage = ledger.usage
  if usage.live_delegations != 0 {
    return Err(CleanupPending)
  }
  if !backed_usage_valid(ticket, usage) {
    return Err(InvalidExtent)
  }
  let before = window.val
  let after = Int64::max(
    ticket.extent.payload_length,
    usage.held_bytes +
    usage.reserved_retention_bytes +
    usage.reserved_execution_bytes,
  )
  if after == before {
    return Ok(())
  }
  // Keep the observed retention peak when it will no longer fit in the
  // current window. The existing final report still carries this history.
  ticket.peak_retention = usage.peak_retention_bytes
  capacity.allocated -= before - after
  allocation.bytes = after
  window.val = after
  Ok(())
}

///|
/// The existing trusted physical owner calls ONLY after actual acquisition of
/// this pending parent growth. Its receipt supplies usable bytes, excluding
/// control/receipt overhead. Discontiguous Native suffixes remain charged in
/// the original control allocation: the mapped extent/address never expands.
///
/// Complete that SAME growth and publish the SAME child's backed window in
/// one closed current cut. Only a later canonical Read resize can grant use.
/// Failure/Unknown retains the pending growth, old window and physical duties.
pub fn[P, C, R] complete_backed_original_child_window_after_acquisition(
  projection : BackedExecutionLiveProjection[P, C, R],
  runtime : R,
  growth : SharedCapacityGrowth,
  acquired_payload_bytes : Int64,
) -> Result[Unit, BackedExecutionIssue] {
  let access = match backed_live_projection_original(projection, runtime) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  if access.closing || (access.child_origin is Some(origin) && origin.stopping) {
    return Err(RegionClosing)
  }
  guard access.region is Some(region) && access.ticket is Some(ticket) else {
    return Err(Retired)
  }
  complete_backed_execution_window_current(
    region, ticket, growth, acquired_payload_bytes,
  )
}

///|
// Same owner after its original-current fence. No callback or reusable current
// proof escapes between this validation and pending-growth/window publication.
fn[P, C] complete_backed_execution_window_current(
  region : BackedExecutionRegion[P, C],
  ticket : BackedExecutionDelegation[P, C],
  growth : SharedCapacityGrowth,
  acquired_payload_bytes : Int64,
) -> Result[Unit, BackedExecutionIssue] {
  // No callback follows this original-current check before publication.
  guard region.capacity is Some(capacity) &&
    ticket.current_window is Some(window) &&
    region.working is None &&
    ticket.access == ExclusiveWrite &&
    region.children.length() == 1 &&
    physical_equal(growth.owner, capacity) else {
    return Err(ForeignOriginal)
  }
  if region.closing ||
    capacity.closing ||
    (ticket.read_use is Some(read_use) && read_use.closing) {
    return Err(RegionClosing)
  }
  let before = window.val
  if acquired_payload_bytes <= 0L ||
    acquired_payload_bytes > growth.control_additional ||
    acquired_payload_bytes > 9223372036854775807L - before {
    return Err(InvalidExtent)
  }
  match check_shared_capacity_growth_current(growth) {
    Err(issue) => return Err(Resource(issue))
    Ok(_) => ()
  }
  // Existing completion state, not another receipt/ACK or resource issuer.
  // The new physical pool carries no arbitrary retained/execution partition.
  growth.owner.growth = None
  window.val = before + acquired_payload_bytes
  Ok(())
}
