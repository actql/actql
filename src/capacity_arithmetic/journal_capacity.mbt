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

///|
pub(all) enum JournalReservationTotalsIssue {
  DifferentTotals
  TotalsOverflow
}

///|
pub(all) enum JournalNamespaceUsageWrite {
  InsertNamespaceUsage
  ReplaceNamespaceUsage
  RemoveNamespaceUsage
}

///|
pub fn journal_namespace_usage_write(
  previous_count : Int64,
  next_count : Int64,
) -> JournalNamespaceUsageWrite {
  if previous_count == 0L {
    InsertNamespaceUsage
  } else if next_count == 0L {
    RemoveNamespaceUsage
  } else {
    ReplaceNamespaceUsage
  }
}

///|
/// A usage row advances only after exactly one target matched the original.
pub fn journal_usage_write_confirmed(changed : Int64) -> Bool {
  changed == 1L
}

///|
/// Advance the exact namespace inventory by one selected reservation change.
/// A zero amount still occupies one position. The empty namespace is (0,0,0).
pub fn journal_reservation_totals_after(
  original : (Int64, Int64, Int64),
  previous : (Int64, Int64)?,
  next : (Int64, Int64)?,
) -> Result[(Int64, Int64, Int64), JournalReservationTotalsIssue] {
  let (observed_count, observed_bytes, observed_objects) = original
  let (removed_bytes, removed_objects) = previous.unwrap_or((0L, 0L))
  let (added_bytes, added_objects) = next.unwrap_or((0L, 0L))
  let removed_count = if previous is Some(_) { 1L } else { 0L }
  let added_count = if next is Some(_) { 1L } else { 0L }
  if removed_bytes < 0L ||
    removed_objects < 0L ||
    observed_count < removed_count ||
    observed_bytes < removed_bytes ||
    observed_objects < removed_objects {
    return Err(DifferentTotals)
  }
  let remaining = (
    observed_count - removed_count,
    observed_bytes - removed_bytes,
    observed_objects - removed_objects,
  )
  if remaining.0 == 0L && (remaining.1 != 0L || remaining.2 != 0L) {
    return Err(DifferentTotals)
  }
  let limit = 9223372036854775807L
  if remaining.0 > limit - added_count ||
    !journal_reservation_fits(
      (remaining.1, remaining.2),
      (added_bytes, added_objects),
      (limit, limit),
    ) {
    return Err(TotalsOverflow)
  }
  Ok(
    (
      remaining.0 + added_count,
      remaining.1 + added_bytes,
      remaining.2 + added_objects,
    ),
  )
}
