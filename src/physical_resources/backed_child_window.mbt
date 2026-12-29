///|
// Check the same original acquired window before a canonical reservation.
// Only the original physical owner may add real backing.
fn fund_imported_child_window_current(
  ledger : Ledger,
  retained : Int64,
  execution : Int64,
) -> Result[Unit, LedgerIssue] {
  guard ledger.imported_child is Some(origin) &&
    origin.current_window is Some(window) else {
    return Ok(())
  }
  let backed_bytes = window.val
  guard origin.ledger is Some(original) && physical_equal(original, ledger) else {
    return Err(ForeignOwner)
  }
  if retained > backed_bytes || execution > backed_bytes - retained {
    acquire_imported_child_window_current(
      ledger, origin, window, retained, execution,
    )
  } else {
    Ok(())
  }
}

///|
// Only this nominal original's installed physical owner may acquire backing.
// Its successful callback is not a grant: the same current/window/policy cut
// must still cover the exact canonical simultaneous demand before mutation.
fn acquire_imported_child_window_current(
  ledger : Ledger,
  origin : ImportedChildLedgerOrigin,
  window : Ref[Int64],
  retained : Int64,
  execution : Int64,
) -> Result[Unit, LedgerIssue] {
  if origin.unavailable || origin.acquiring_window {
    return Err(ChildFundingUnavailable)
  }
  if origin.stopping {
    return Err(ClosedReservation)
  }
  if retained < 0L || execution < 0L {
    return Err(InvalidCharge)
  }
  if retained > ledger.limits.retained_bytes {
    return Err(RetentionLimit)
  }
  if execution > ledger.limits.execution_bytes {
    capacity_observation(
      ledger,
      15,
      -1,
      execution,
      0L,
      ledger.limits.execution_bytes,
      ledger.usage.reserved_execution_bytes,
    )
    return Err(ExecutionLimit)
  }
  guard origin.acquire_window is Some(acquire) else {
    return Err(RetentionLimit)
  }
  let before = ledger.usage
  origin.acquiring_window = true
  let result = match acquire(retained, execution) {
    Err(issue) => {
      if issue is ExecutionLimit {
        capacity_observation(
          ledger,
          16,
          -1,
          execution,
          0L,
          ledger.limits.execution_bytes,
          ledger.usage.reserved_execution_bytes,
        )
      }
      Err(issue)
    }
    Ok(_) =>
      match refresh_imported_child_current(origin) {
        Err(issue) => Err(issue)
        Ok(_) =>
          if origin.stopping {
            Err(ClosedReservation)
          } else if !(ledger.imported_child is Some(original_origin) &&
            physical_equal(original_origin, origin) &&
            origin.ledger is Some(original_ledger) &&
            physical_equal(original_ledger, ledger) &&
            origin.current_window is Some(original_window) &&
            physical_equal(original_window, window)) ||
            ledger.usage != before {
            Err(ForeignOwner)
          } else if retained > ledger.limits.retained_bytes {
            Err(RetentionLimit)
          } else if execution > ledger.limits.execution_bytes {
            capacity_observation(
              ledger,
              15,
              -1,
              execution,
              0L,
              ledger.limits.execution_bytes,
              ledger.usage.reserved_execution_bytes,
            )
            Err(ExecutionLimit)
          } else if retained > window.val || execution > window.val - retained {
            Err(RetentionLimit)
          } else {
            Ok(())
          }
      }
  }
  origin.acquiring_window = false
  result
}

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
