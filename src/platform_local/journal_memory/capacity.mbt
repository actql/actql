///|
fn amount(value : @host.ClientJournalPhysicalCapacity) -> (Int64, Int64) {
  (value.reserved_bytes, value.reserved_objects)
}

///|
fn capacity(value : (Int64, Int64)) -> @host.ClientJournalPhysicalCapacity {
  { reserved_bytes: value.0, reserved_objects: value.1, }
}

///|
fn State::usage(self : State, namespace_name : String) -> (Int64, Int64, Int64) {
  self.totals.get(namespace_name).unwrap_or((0L, 0L, 0L))
}

///|
/// A reservation and both of its aggregate charges share the row transaction.
fn Connection::set_capacity(
  self : Connection,
  state : State,
  key : RowKey,
  next : (Int64, Int64)?,
  maximum : (Int64, Int64)?,
) -> Result[Unit, @sqlite.NativeSqliteIssue] {
  let prior = state.reservations.get(key)
  let old_totals = state.usage(key.namespace_name)
  let totals = match
    @arithmetic.journal_reservation_totals_after(old_totals, prior, next) {
    Ok(totals) => totals
    Err(DifferentTotals) => return Err(Collision)
    Err(TotalsOverflow) => return Err(CapacityExceeded)
  }
  if maximum is Some(bound) {
    let mut used = (totals.1, totals.2)
    guard @arithmetic.journal_reservation_fits((0L, 0L), used, bound) else {
      return Err(CapacityExceeded)
    }
    for name in @host.client_store_capacity_peers(key.namespace_name) {
      let (_, bytes, objects) = state.usage(name)
      guard @arithmetic.journal_reservation_fits(used, (bytes, objects), bound) else {
        return Err(CapacityExceeded)
      }
      used = (used.0 + bytes, used.1 + objects)
    }
  }
  if next is Some(_) &&
    (prior is None || maximum is Some(_)) &&
    !@arithmetic.journal_reservation_fits(
      (state.reservations.length().to_int64(), 0L),
      (totals.0 - old_totals.0, 0L),
      (@batch.LOCAL_SQLITE_ORDINARY_RESERVATION_LIMIT.to_int64(), 0L),
    ) {
    return Err(CapacityExceeded)
  }
  self.transaction = Some({
    ..state,
    reservations: match next {
      Some(value) => state.reservations.insert(key, value)
      None => state.reservations.remove(key)
    },
    totals: if totals.0 == 0L {
      state.totals.remove(key.namespace_name)
    } else {
      state.totals.insert(key.namespace_name, totals)
    },
  })
  Ok(())
}

///|
fn Connection::reserve(
  self : Connection,
  key : @host.ClientJournalPhysicalKey,
  value : @host.ClientJournalPhysicalCapacity,
  maximum : @host.ClientJournalPhysicalCapacity,
) -> Result[Bool, @sqlite.NativeSqliteIssue] {
  self
  .write()
  .bind(state => {
    let wanted = amount(value)
    let limit = amount(maximum)
    guard @arithmetic.journal_reservation_fits((0L, 0L), wanted, limit) else {
      return Err(CapacityExceeded)
    }
    let key = row_key(key.namespace_name, key.key)
    match
      @arithmetic.journal_reservation_insert(
        state.reservations.get(key),
        wanted,
      ) {
      AlreadySatisfied => Ok(false)
      DifferentOriginal => Err(Collision)
      Apply =>
        self.set_capacity(state, key, Some(wanted), Some(limit)).map(_ => true)
    }
  })
}

///|
fn Connection::release(
  self : Connection,
  key : @host.ClientJournalPhysicalKey,
  value : @host.ClientJournalPhysicalCapacity,
) -> Result[Bool, @sqlite.NativeSqliteIssue] {
  self
  .write()
  .bind(state => {
    let key = row_key(key.namespace_name, key.key)
    match
      @arithmetic.journal_reservation_remove(
        state.reservations.get(key),
        amount(value),
      ) {
      AlreadySatisfied => Ok(false)
      DifferentOriginal => Err(Collision)
      Apply => self.set_capacity(state, key, None, None).map(_ => true)
    }
  })
}

///|
fn Connection::grow(
  self : Connection,
  scope : @host.ClientJournalPhysicalCapacityScope,
  key : @host.ClientJournalPhysicalKey,
  previous : @host.ClientJournalPhysicalCapacity,
  increase : @host.ClientJournalPhysicalCapacity,
  maximum : @host.ClientJournalPhysicalCapacity,
) -> Result[Unit, @sqlite.NativeSqliteIssue] {
  self
  .write()
  .bind(state => {
    let expected = amount(previous)
    let delta = amount(increase)
    let limit = amount(maximum)
    guard delta.0 > 0L &&
      (scope is SharedNamespace || delta.1 > 0L) &&
      @arithmetic.journal_reservation_fits(expected, delta, limit) else {
      return Err(CapacityExceeded)
    }
    let key = row_key(key.namespace_name, key.key)
    let original = state.reservations.get(key)
    let bound = match scope {
      SharedNamespace => {
        let required = if expected == (0L, 0L) { None } else { Some(expected) }
        guard original == required else { return Err(Collision) }
        Some(limit)
      }
      PerKey => {
        guard original.unwrap_or((0L, 0L)) == expected else {
          return Err(Collision)
        }
        None
      }
    }
    self.set_capacity(
      state,
      key,
      Some((expected.0 + delta.0, expected.1 + delta.1)),
      bound,
    )
  })
}

///|
fn Connection::claim(
  self : Connection,
  key : @host.ClientJournalPhysicalKey,
  maximum : Int64,
) -> Result[(Int64, Bool), @sqlite.NativeSqliteIssue] {
  self
  .write()
  .bind(state => {
    if state.claims.get(key) is Some(original) {
      return Ok((original, false))
    }
    let last = state.last_ordinal.get(key.namespace_name).unwrap_or(0L)
    guard @arithmetic.journal_next_claim_ordinal(last, maximum) is Some(ordinal) else {
      return Err(CapacityExceeded)
    }
    self.transaction = Some({
      ..state,
      claims: state.claims.insert(key, ordinal),
      last_ordinal: state.last_ordinal.insert(key.namespace_name, ordinal),
    })
    Ok((ordinal, true))
  })
}
