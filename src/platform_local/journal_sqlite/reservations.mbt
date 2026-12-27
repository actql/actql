///|
fn LocalJournalSqlite::write_one_usage(
  self : LocalJournalSqlite,
  sql : String,
  parameters : Array[@sqlite.SqlValue],
) -> Result[Unit, LocalJournalSqliteIssue] {
  self.with_statement(sql, parameters, statement => {
    guard statement.execute() else { return Err(self.statement_issue()) }
    self
    .changed_rows()
    .bind(changes => {
      if @arithmetic.journal_usage_write_confirmed(changes) {
        Ok(())
      } else {
        Err(OriginalChanged)
      }
    })
  })
}

///|
fn LocalJournalSqlite::read_store_reservations(
  self : LocalJournalSqlite,
) -> Result[Int64, LocalJournalSqliteIssue] {
  self.with_statement(@batch.SQLITE_READ_STORE_USAGE, [@sqlite.Int64(1L)], statement => {
    self
    .step_row(statement)
    .bind(found => {
      guard found &&
        statement.column(0) is @sqlite.Int64(count) &&
        count >= 0L &&
        statement.column(1) is @sqlite.Null &&
        statement.column(2) is @sqlite.Null else {
        return Err(RowUnavailable)
      }
      Ok(count)
    })
  })
}

///|
fn LocalJournalSqlite::read_namespace_usage(
  self : LocalJournalSqlite,
  namespace_name : String,
) -> Result[(Int64, Int64, Int64), LocalJournalSqliteIssue] {
  self.with_statement(
    @batch.SQLITE_READ_CAPACITY_USAGE,
    [journal_text(namespace_name)],
    statement => {
      self
      .step_row(statement)
      .bind(found => {
        if !found {
          return Ok((0L, 0L, 0L))
        }
        guard statement.column(0) is @sqlite.Int64(count) &&
          count > 0L &&
          statement.column(1) is @sqlite.Int64(bytes) &&
          bytes >= 0L &&
          statement.column(2) is @sqlite.Int64(objects) &&
          objects >= 0L else {
          return Err(RowUnavailable)
        }
        Ok((count, bytes, objects))
      })
    },
  )
}

///|
pub fn LocalJournalSqlite::capacity_usage(
  self : LocalJournalSqlite,
  namespace_name : String,
) -> Result[@host.ClientJournalPhysicalCapacity, LocalJournalSqliteIssue] {
  self
  .read_namespace_usage(namespace_name)
  .map(totals => { reserved_bytes: totals.1, reserved_objects: totals.2, })
}

///|
fn LocalJournalSqlite::read_reservation(
  self : LocalJournalSqlite,
  key : @host.ClientJournalPhysicalKey,
) -> Result[(Int64, Int64)?, LocalJournalSqliteIssue] {
  self.with_statement(
    @batch.SQLITE_READ_RESERVATION,
    [journal_text(key.namespace_name), journal_text(key.key)],
    statement => {
      self
      .step_row(statement)
      .bind(found => {
        if !found {
          return Ok(None)
        }
        guard statement.column(0) is @sqlite.Int64(bytes) &&
          bytes >= 0L &&
          statement.column(1) is @sqlite.Int64(objects) &&
          objects >= 0L else {
          return Err(RowUnavailable)
        }
        Ok(Some((bytes, objects)))
      })
    },
  )
}

///|
pub fn LocalJournalSqlite::read_capacity(
  self : LocalJournalSqlite,
  key : @host.ClientJournalPhysicalKey,
) -> Result[@host.ClientJournalPhysicalCapacity?, LocalJournalSqliteIssue] {
  self
  .read_reservation(key)
  .map(original => {
    original.map(amount => {
      reserved_bytes: amount.0,
      reserved_objects: amount.1,
    })
  })
}

///|
fn LocalJournalSqlite::has_reservation_in_range(
  self : Self,
  namespace_name : String,
  lower : String,
  upper : String,
) -> Result[Bool, LocalJournalSqliteIssue] {
  self.with_statement(
    @batch.SQLITE_HAS_RESERVATION_IN_RANGE,
    [journal_text(namespace_name), journal_text(lower), journal_text(upper)],
    statement => self.step_row(statement),
  )
}

///|
fn LocalJournalSqlite::write_reservation(
  self : LocalJournalSqlite,
  key : @host.ClientJournalPhysicalKey,
  previous : (Int64, Int64)?,
  next : (Int64, Int64)?,
) -> Result[Unit, LocalJournalSqliteIssue] {
  let operands = [journal_text(key.namespace_name), journal_text(key.key)]
  if previous is Some((bytes, objects)) {
    operands.push(@sqlite.Int64(bytes))
    operands.push(@sqlite.Int64(objects))
  }
  if next is Some((bytes, objects)) {
    operands.push(@sqlite.Int64(bytes))
    operands.push(@sqlite.Int64(objects))
  }
  let sql = match (previous, next) {
    (None, Some(_)) => @batch.SQLITE_INSERT_RESERVATION
    (Some(_), Some(_)) => @batch.SQLITE_REPLACE_RESERVATION
    (Some(_), None) => @batch.SQLITE_DELETE_RESERVATION
    (None, None) => return Err(OriginalChanged)
  }
  self.write_one_usage(sql, operands)
}

///|
fn LocalJournalSqlite::write_namespace_usage(
  self : LocalJournalSqlite,
  namespace_name : String,
  previous : (Int64, Int64, Int64),
  next : (Int64, Int64, Int64),
) -> Result[Unit, LocalJournalSqliteIssue] {
  let namespace_operand = journal_text(namespace_name)
  let old = [
    @sqlite.Int64(previous.0),
    @sqlite.Int64(previous.1),
    @sqlite.Int64(previous.2),
  ]
  let successor = [
    @sqlite.Int64(next.0),
    @sqlite.Int64(next.1),
    @sqlite.Int64(next.2),
  ]
  match @arithmetic.journal_namespace_usage_write(previous.0, next.0) {
    @arithmetic.InsertNamespaceUsage =>
      self.write_one_usage(
        @batch.SQLITE_INSERT_CAPACITY_USAGE,
        [namespace_operand, ..successor],
      )
    @arithmetic.ReplaceNamespaceUsage =>
      self.write_one_usage(
        @batch.SQLITE_REPLACE_CAPACITY_USAGE,
        [namespace_operand, ..old, ..successor],
      )
    @arithmetic.RemoveNamespaceUsage =>
      self.write_one_usage(
        @batch.SQLITE_DELETE_CAPACITY_USAGE,
        [namespace_operand, ..old],
      )
  }
}

///|
/// Advance the selected reservation and counts in the caller's Write. The
/// caller still owns rollback if any of the exact updates is refused.
fn LocalJournalSqlite::change_reservation(
  self : LocalJournalSqlite,
  key : @host.ClientJournalPhysicalKey,
  previous : (Int64, Int64)?,
  next : (Int64, Int64)?,
  namespace_limit : (Int64, Int64)?,
  store_limit : Int64,
  store_peer~ : String? = None,
) -> Result[Unit, LocalJournalSqliteIssue] {
  self
  .read_namespace_usage(key.namespace_name)
  .bind(original => {
    let successor = match
      @arithmetic.journal_reservation_totals_after(original, previous, next) {
      Ok(totals) => totals
      Err(@arithmetic.DifferentTotals) => return Err(OriginalChanged)
      Err(@arithmetic.TotalsOverflow) => return Err(CapacityExceeded)
    }
    if namespace_limit is Some(limit) {
      let peer = match store_peer {
        None => (0L, 0L)
        Some(namespace_name) =>
          match self.read_namespace_usage(namespace_name) {
            Ok((_, bytes, objects)) => (bytes, objects)
            Err(issue) => return Err(issue)
          }
      }
      if !@arithmetic.journal_reservation_fits(
          peer,
          (successor.1, successor.2),
          limit,
        ) {
        return Err(CapacityExceeded)
      }
    }
    let delta = successor.0 - original.0
    let shared_replacement = namespace_limit is Some(_) && previous is Some(_)
    let count = if delta != 0L || shared_replacement {
      match self.read_store_reservations() {
        Ok(count) if count >= original.0 => count
        Ok(_) => return Err(OriginalChanged)
        Err(issue) => return Err(issue)
      }
    } else {
      0L
    }
    if (delta > 0L || shared_replacement) &&
      !@arithmetic.journal_reservation_fits(
        (count, 0L),
        (delta, 0L),
        (store_limit, 0L),
      ) {
      return Err(CapacityExceeded)
    }
    self
    .write_reservation(key, previous, next)
    .bind(_ => {
      self.write_namespace_usage(key.namespace_name, original, successor)
    })
    .bind(_ => {
      if delta == 0L {
        return Ok(())
      }
      self.write_one_usage(@batch.SQLITE_REPLACE_STORE_USAGE, [
        @sqlite.Int64(1L),
        @sqlite.Int64(count),
        @sqlite.Null,
        @sqlite.Null,
        @sqlite.Int64(count + delta),
        @sqlite.Null,
        @sqlite.Null,
      ])
    })
  })
}

///|
pub fn LocalJournalSqlite::reserve_capacity(
  self : LocalJournalSqlite,
  key : @host.ClientJournalPhysicalKey,
  amount : @host.ClientJournalPhysicalCapacity,
  maximum : @host.ClientJournalPhysicalCapacity,
  store_limit : Int64,
) -> Result[Bool, LocalJournalSqliteIssue] {
  guard self.in_write else { return Err(WriteUnavailable) }
  let requested = (amount.reserved_bytes, amount.reserved_objects)
  let limit = (maximum.reserved_bytes, maximum.reserved_objects)
  guard @arithmetic.journal_reservation_fits((0L, 0L), requested, limit) else {
    return Err(CapacityExceeded)
  }
  self
  .read_reservation(key)
  .bind(previous => {
    match @arithmetic.journal_reservation_insert(previous, requested) {
      @arithmetic.Apply =>
        self
        .change_reservation(
          key,
          None,
          Some(requested),
          Some(limit),
          store_limit,
          store_peer=if key.namespace_name == "publication_payload" {
            Some("model_evidence_custody")
          } else {
            None
          },
        )
        .map(_ => true)
      @arithmetic.DifferentOriginal => Err(OriginalChanged)
      @arithmetic.AlreadySatisfied =>
        self
        .read_namespace_usage(key.namespace_name)
        .bind(totals => {
          guard @arithmetic.journal_reservation_totals_after(
              totals, previous, previous,
            )
            is Ok(_) else {
            return Err(OriginalChanged)
          }
          self
          .read_store_reservations()
          .bind(count => {
            if count >= totals.0 {
              Ok(false)
            } else {
              Err(OriginalChanged)
            }
          })
        })
    }
  })
}

///|
pub fn LocalJournalSqlite::release_exact_capacity(
  self : LocalJournalSqlite,
  key : @host.ClientJournalPhysicalKey,
  amount : @host.ClientJournalPhysicalCapacity,
) -> Result[Bool, LocalJournalSqliteIssue] {
  guard self.in_write else { return Err(WriteUnavailable) }
  let requested = (amount.reserved_bytes, amount.reserved_objects)
  self
  .read_reservation(key)
  .bind(previous => {
    match @arithmetic.journal_reservation_remove(previous, requested) {
      @arithmetic.Apply =>
        self.change_reservation(key, previous, None, None, 0L).map(_ => true)
      @arithmetic.DifferentOriginal => Err(OriginalChanged)
      @arithmetic.AlreadySatisfied => Ok(false)
    }
  })
}

///|
pub fn LocalJournalSqlite::grow_capacity(
  self : LocalJournalSqlite,
  scope : @host.ClientJournalPhysicalCapacityScope,
  key : @host.ClientJournalPhysicalKey,
  previous : @host.ClientJournalPhysicalCapacity,
  amount : @host.ClientJournalPhysicalCapacity,
  maximum : @host.ClientJournalPhysicalCapacity,
  store_limit : Int64,
) -> Result[Unit, LocalJournalSqliteIssue] {
  guard self.in_write else { return Err(WriteUnavailable) }
  let expected = (previous.reserved_bytes, previous.reserved_objects)
  let delta = (amount.reserved_bytes, amount.reserved_objects)
  let limit = (maximum.reserved_bytes, maximum.reserved_objects)
  guard delta.0 > 0L &&
    (scope is @host.SharedNamespace || delta.1 > 0L) &&
    @arithmetic.journal_reservation_fits(expected, delta, limit) else {
    return Err(CapacityExceeded)
  }
  let next = (expected.0 + delta.0, expected.1 + delta.1)
  self
  .read_reservation(key)
  .bind(original => {
    let namespace_limit = match scope {
      @host.SharedNamespace => {
        let required = if expected == (0L, 0L) { None } else { Some(expected) }
        guard original == required else { return Err(OriginalChanged) }
        Some((maximum.reserved_bytes, maximum.reserved_objects))
      }
      @host.PerKey => {
        guard original == Some(expected) ||
          (original is None && expected == (0L, 0L)) else {
          return Err(OriginalChanged)
        }
        None
      }
    }
    self.change_reservation(
      key,
      original,
      Some(next),
      namespace_limit,
      store_limit,
      store_peer=if scope is @host.SharedNamespace &&
        key.namespace_name == "model_evidence_custody" &&
        key.key == "store" {
        Some("publication_payload")
      } else {
        None
      },
    )
  })
}
