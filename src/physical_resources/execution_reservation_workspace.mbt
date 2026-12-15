///|
/// Grow only byte backing of the SAME physical reservation before its next
/// constructor. The original consumer supplies the complete simultaneous
/// extent. No attempt, transfer, quantity, slot or cleanup duty is reissued.
pub fn grow_execution_reservation_capacity(
  ledger : Ledger,
  reservation : Reservation,
  retained : Int64,
  execution : Int64,
) -> Result[Unit, LedgerIssue] {
  if retained < 0L || execution < 0L {
    return Err(InvalidCharge)
  }
  match reservation_check(ledger, reservation) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  grow_execution_reservation_capacity_current(
    ledger, reservation, retained, execution,
  )
}

///|
// Shared only inside an already closed original/current Resource call. No
// callback or reusable current proof may escape between its fence and resize.
fn grow_execution_reservation_capacity_current(
  ledger : Ledger,
  reservation : Reservation,
  retained : Int64,
  execution : Int64,
) -> Result[Unit, LedgerIssue] {
  match
    validate_execution_reservation_growth_current(
      ledger, reservation, retained, execution,
    ) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  resize_reservation_bytes_current(ledger, reservation, retained, execution)
}

///|
/// Fund the exact next demand and, if the same ledger has ample backing,
/// some of the following transfer rows. Choose the spare only after the
/// original current observation, inside the same resize as the exact demand.
pub fn grow_execution_reservation_capacity_with_spare(
  ledger : Ledger,
  reservation : Reservation,
  retained : Int64,
  execution : Int64,
  preferred_spare : Int64,
) -> Result[Int64, LedgerIssue] {
  if retained < 0L || execution < 0L || preferred_spare < 0L {
    return Err(InvalidCharge)
  }
  match reservation_check(ledger, reservation) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  match
    validate_execution_reservation_growth_current(
      ledger, reservation, retained, execution,
    ) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let spare = execution_reservation_spare_current(
    ledger, reservation, retained, execution, preferred_spare,
  )
  resize_reservation_bytes_current(
    ledger,
    reservation,
    retained,
    execution + spare,
  ).map(_ => spare)
}

///|
// Leave room for competing reservations. Do not acquire a new external
// backing window speculatively: the exact demand still goes through the
// ordinary resize when the existing window cannot cover the optional bytes.
fn execution_reservation_spare_current(
  ledger : Ledger,
  reservation : Reservation,
  retained : Int64,
  execution : Int64,
  preferred_spare : Int64,
) -> Int64 {
  let usage = ledger.usage
  let execution_needed = execution - reservation.execution
  let execution_available = ledger.limits.execution_bytes -
    usage.reserved_execution_bytes
  if execution_needed > execution_available / 2L ||
    preferred_spare > execution_available / 2L - execution_needed {
    return 0L
  }
  let retained_after = usage.held_bytes + usage.reserved_retention_bytes
  let retained_needed = retained - reservation.retention
  if retained_needed > ledger.limits.retained_bytes - retained_after {
    return 0L
  }
  let retained_after = retained_after + retained_needed
  let execution_after = usage.reserved_execution_bytes +
    execution_needed +
    preferred_spare
  if ledger.imported_child is Some(origin) {
    if origin.current_window is Some(window) &&
      (
        retained_after > window.val ||
        execution_after > window.val - retained_after
      ) {
      return 0L
    }
    if origin.working is Some((working, prefix_retained, prefix_execution)) &&
      (
        retained_after > working.retained - prefix_retained ||
        execution_after > working.execution - prefix_execution
      ) {
      return 0L
    }
  }
  preferred_spare
}

///|
fn validate_execution_reservation_growth_current(
  ledger : Ledger,
  reservation : Reservation,
  retained : Int64,
  execution : Int64,
) -> Result[Unit, LedgerIssue] {
  match reservation_check_current(ledger, reservation) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if imported_child_fixed_capacity(ledger, reservation) {
    return Err(ChildFundingUnavailable)
  }
  if reservation.cleanup_pending ||
    retained < reservation.retention ||
    execution < reservation.execution ||
    (
      ledger.original_inventory is Some(inventory) &&
      physical_equal(inventory.bootstrap.reservation, reservation)
    ) {
    return Err(InvalidCharge)
  }
  Ok(())
}

///|
/// Return unused prefunding on the same live reservation. Compute the delta
/// after the current observation, which may have resized this reservation.
pub fn return_unused_execution_reservation_spare(
  ledger : Ledger,
  reservation : Reservation,
  spare : Int64,
) -> Result[Unit, LedgerIssue] {
  match reservation_check(ledger, reservation) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if spare <= 0L || spare > reservation.execution {
    return Err(InvalidCharge)
  }
  reduce_execution_reservation_capacity_current(
    ledger,
    reservation,
    reservation.retention,
    reservation.execution - spare,
  )
}

///|
/// Reduce only the execution-byte remainder of this original reservation.
/// The caller must already have retired the workspace being returned. This
/// does not acknowledge physical cleanup, close the reservation, return an
/// attempt, or change transfer, retention, quantities and consumed history.
/// An absolute remainder makes repeating the same return idempotent.
pub fn reduce_execution_reservation(
  ledger : Ledger,
  reservation : Reservation,
  remaining_execution : Int64,
) -> Result[Unit, LedgerIssue] {
  match reservation_check(ledger, reservation) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  reduce_execution_reservation_current(ledger, reservation, remaining_execution)
}

///|
/// Return unused byte workspace after its original consumer has dropped the
/// completed construction scratch. Retained bodies and live holdings must
/// remain covered by the absolute remainders. This neither acknowledges
/// physical cleanup nor refunds attempts, transfers, quantities or token slots.
pub fn reduce_execution_reservation_capacity(
  ledger : Ledger,
  reservation : Reservation,
  remaining_retention : Int64,
  remaining_execution : Int64,
) -> Result[Unit, LedgerIssue] {
  match reservation_check(ledger, reservation) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  reduce_execution_reservation_capacity_current(
    ledger, reservation, remaining_retention, remaining_execution,
  )
}

///|
// Same closed original/current boundary used by managed response projection.
// Do not call another original current observer between this fence and disposal.
fn reduce_execution_reservation_current(
  ledger : Ledger,
  reservation : Reservation,
  remaining_execution : Int64,
) -> Result[Unit, LedgerIssue] {
  reduce_execution_reservation_capacity_current(
    ledger,
    reservation,
    reservation.retention,
    remaining_execution,
  )
}

///|
fn reduce_execution_reservation_capacity_current(
  ledger : Ledger,
  reservation : Reservation,
  remaining_retention : Int64,
  remaining_execution : Int64,
) -> Result[Unit, LedgerIssue] {
  match reservation_check_current(ledger, reservation) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  // Inspect restrictions after the same original current callback: it may
  // close the reservation or change its imported owner's current policy.
  if imported_child_fixed_capacity(ledger, reservation) {
    return Err(ChildFundingUnavailable)
  }
  if ledger.original_inventory is Some(inventory) &&
    physical_equal(inventory.bootstrap.reservation, reservation) {
    return Err(InvalidCharge)
  }
  if remaining_retention < 0L ||
    remaining_retention > reservation.retention ||
    remaining_execution < 0L ||
    remaining_execution > reservation.execution {
    return Err(InvalidCharge)
  }
  ledger.usage = {
    ..ledger.usage,
    reserved_retention_bytes: ledger.usage.reserved_retention_bytes -
    reservation.retention +
    remaining_retention,
    reserved_execution_bytes: ledger.usage.reserved_execution_bytes -
    reservation.execution +
    remaining_execution,
  }
  reservation.retention = remaining_retention
  reservation.execution = remaining_execution
  capacity_observation(
    ledger,
    4,
    reservation.serial,
    0L,
    remaining_execution,
    0L,
    0L,
  )
  Ok(())
}
