///|
pub(all) enum JournalReservationChange {
  Apply
  AlreadySatisfied
  DifferentOriginal
}

///|
/// Select an exact reservation against the original row before considering
/// namespace quota. A retained exact row is independent of other rows' use.
pub fn journal_reservation_insert(
  previous : (Int64, Int64)?,
  requested : (Int64, Int64),
) -> JournalReservationChange {
  match previous {
    None => Apply
    Some(value) if value == requested => AlreadySatisfied
    Some(_) => DifferentOriginal
  }
}

///|
pub fn journal_reservation_remove(
  previous : (Int64, Int64)?,
  requested : (Int64, Int64),
) -> JournalReservationChange {
  match previous {
    None => AlreadySatisfied
    Some(value) if value == requested => Apply
    Some(_) => DifferentOriginal
  }
}

///|
/// Use subtraction before addition at the signed 64-bit bound.
pub fn journal_reservation_fits(
  used : (Int64, Int64),
  requested : (Int64, Int64),
  maximum : (Int64, Int64),
) -> Bool {
  journal_capacity_fits(used.0, requested.0, maximum.0) &&
  journal_capacity_fits(used.1, requested.1, maximum.1)
}

///|
fn journal_capacity_fits(
  used : Int64,
  requested : Int64,
  maximum : Int64,
) -> Bool {
  used >= 0L &&
  requested >= 0L &&
  used <= maximum &&
  requested <= maximum - used
}

///|
pub(all) enum JournalKeyCapacityWrite {
  UpdateExact
  InsertInitial
}

///|
/// Try the exact update first. Only a zero original can be missing at
/// initialization, and an unsuccessful insert is still a collision.
pub fn[E] finish_journal_key_capacity_growth(
  previous : (Int64, Int64),
  write : (JournalKeyCapacityWrite) -> Result[Bool, E],
  collision : E,
) -> Result[Unit, E] {
  match write(UpdateExact) {
    Err(issue) => Err(issue)
    Ok(true) => Ok(())
    Ok(false) if previous == (0L, 0L) =>
      match write(InsertInitial) {
        Err(issue) => Err(issue)
        Ok(true) => Ok(())
        Ok(false) => Err(collision)
      }
    Ok(false) => Err(collision)
  }
}

///|
/// Select the first new ordinal from the observed namespace tail. A retained
/// claim must be resolved before asking for a new ordinal.
pub fn journal_next_claim_ordinal(tail : Int64, maximum : Int64) -> Int64? {
  if tail < 0L || tail >= maximum {
    None
  } else {
    Some(tail + 1L)
  }
}

///|
pub(all) enum JournalMutationFailure {
  BodyRefused
  CommitBusy
  CommitUncertain
}

///|
/// Even on a stopped connection, an unconfirmed COMMIT needs reconciliation.
pub fn journal_mutation_failure_confirmed(
  failure : JournalMutationFailure,
  transaction_stopped : Bool,
  cleanup_confirmed : Bool,
) -> Bool {
  transaction_stopped && cleanup_confirmed && !(failure is CommitUncertain)
}
