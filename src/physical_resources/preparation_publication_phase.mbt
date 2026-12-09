///|
/// Byte quantities observed at the original ledger balance refusal.
#derive(Eq, Debug)
pub(all) struct PublicationByteRefusal {
  dimension : LedgerIssue
  requested : Int64
  available : Int64
  limit : Int64
}

///|
/// Publication extends the SAME adopted reservation through its original live
/// body borrow. The generic preparation input and raw capacity never return
/// to the caller. This is not a new grant, borrower or retirement owner.
pub fn[P] reserve_preparation_publication_phase(
  holder : PreparationBodyBorrow[P],
  body : P,
  retained_peak : Int64,
  execution_peak : Int64,
  refusal? : Ref[PublicationByteRefusal?],
) -> Result[Unit, PreparationCapacityIssue] {
  (holder.reserve_phase_original)(
    body,
    retained_peak,
    execution_peak,
    Publication(refusal),
  )
}

///|
/// End only returned synchronous publication scratch on the SAME live body.
/// Retained bytes, work, holders and reservation identity are unchanged. The
/// caller must retain every output and exclude still-live/failed child scratch.
pub fn[P] reconcile_preparation_publication_execution(
  holder : PreparationBodyBorrow[P],
  body : P,
  execution_bytes : Int64,
) -> Result[Unit, PreparationCapacityIssue] {
  (holder.reserve_phase_original)(
    body,
    0L,
    execution_bytes,
    ReturnedPublicationScratch,
  )
}

///|
fn[I, P] reconcile_original_preparation_publication_execution(
  borrowed : PreparationCapacityBorrow[I, P],
  body : P,
  execution : Int64,
) -> Result[Unit, PreparationCapacityIssue] {
  if borrowed.returned {
    return Err(BorrowReturned)
  }
  let owner = borrowed.owner
  guard borrowed.body is Some(original) &&
    physical_equal(original, body) &&
    owner.body is Some(current_body) &&
    physical_equal(current_body, body) else {
    return Err(ForeignOriginal)
  }
  if owner.phase != Run ||
    owner.borrowers <= 0 ||
    (
      owner.active_phase_work is Some(_) &&
      !preparation_run_publication_work_returned(owner)
    ) {
    return Err(WorkActive)
  }
  let token = owner.reservation.reservation
  if execution < 0L || execution > token.execution {
    return Err(InvalidExtent)
  }
  // One original current callback, while the existing transition latch blocks
  // grow/retirement/reentry. A consumed selected borrower cannot be replaced
  // by another live slot before this success-only mutation.
  owner.phase = Transferring
  let outcome : Result[Unit, PreparationCapacityIssue] = match
    reservation_check(owner.ledger, token) {
    Err(issue) => Err(Resource(issue))
    Ok(_) =>
      if borrowed.returned {
        Err(BorrowReturned)
      } else if owner.phase != Transferring ||
        owner.borrowers <= 0 ||
        !(borrowed.body is Some(original) && physical_equal(original, body)) ||
        !(owner.body is Some(original) && physical_equal(original, body)) ||
        !physical_equal(owner.reservation.reservation, token) {
        Err(ForeignOriginal)
      } else {
        match check_imported_child_admission_current(owner.ledger) {
          Err(issue) => Err(Resource(issue))
          Ok(_) =>
            if owner.ledger.original_inventory is Some(inventory) &&
              inventory.closing {
              Err(Resource(ClosedReservation))
            } else {
              resize_capacity_reservation_current(
                owner.ledger,
                owner.reservation,
                token.retention,
                execution,
              ).map_err(issue => PreparationCapacityIssue::Resource(issue))
            }
        }
      }
  }
  if owner.phase == Transferring {
    owner.phase = Run
  }
  outcome
}

///|
// Closed callers share the same original running body and transition latch.
// Native preflight acquires backing only; the Journal's later canonical resize
// remains the sole logical debit. No current proof escapes this boundary.
fn[I, P] reserve_original_preparation_running_phase(
  borrowed : PreparationCapacityBorrow[I, P],
  body : P,
  retained_peak : Int64,
  execution_peak : Int64,
  purpose : PreparationBodyGrowth,
) -> Result[Unit, PreparationCapacityIssue] {
  let backing_only = match purpose {
    NativeWorkBacking => true
    Publication(_) | NativeWork => false
    _ => return Err(ForeignOriginal)
  }
  if borrowed.returned {
    return Err(BorrowReturned)
  }
  let owner = borrowed.owner
  guard borrowed.body is Some(original) &&
    physical_equal(original, body) &&
    owner.body is Some(original_body) &&
    physical_equal(original_body, body) else {
    return Err(ForeignOriginal)
  }
  if owner.phase != Run ||
    owner.borrowers <= 0 ||
    (
      owner.active_phase_work is Some(_) &&
      !preparation_run_publication_work_returned(owner)
    ) {
    return Err(WorkActive)
  }
  let token = owner.reservation.reservation
  if retained_peak < token.retention || execution_peak < token.execution {
    return Err(InvalidExtent)
  }
  if backing_only && !preparation_capacity_usage_isolated(owner, owner.ledger) {
    return Err(WorkActive)
  }
  // The existing transition latch blocks retirement, new borrowers, and a
  // reentrant publication grow before imported currentness is invoked.
  owner.phase = Transferring
  let outcome = if backing_only {
    prepare_capacity_reservation_backing(
      owner.ledger,
      owner.reservation,
      retained_peak,
      execution_peak,
    )
  } else {
    let refusal = match purpose {
      Publication(refusal) => refusal
      _ => None
    }
    resize_capacity_reservation(
      owner.ledger,
      owner.reservation,
      retained_peak,
      execution_peak,
      refusal?,
    )
  }
  owner.phase = Run
  match outcome {
    Err(issue) => Err(Resource(issue))
    Ok(_) =>
      // A currentness callback can return an existing borrower. Do not
      // authorize construction after this selected custody was returned,
      // even while another slot remains live. Original stopping precedence
      // and the admitted debit remain with the ordinary retirement path.
      if owner.ledger.imported_child is Some(origin) && origin.stopping {
        Err(Resource(ClosedReservation))
      } else if borrowed.returned {
        Err(BorrowReturned)
      } else if owner.borrowers <= 0 {
        Err(WorkActive)
      } else if backing_only &&
        !preparation_capacity_usage_isolated(owner, owner.ledger) {
        Err(WorkActive)
      } else {
        Ok(())
      }
  }
}
