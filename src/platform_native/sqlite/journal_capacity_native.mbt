///|
#borrow(database)
extern "C" fn journal_reservation_limit_ffi(database : LegacyDatabase) -> Int64 = "actql_native_sqlite_journal_reservation_limit"

///|
#borrow(database, table)
extern "C" fn read_journal_namespace_usage_ffi(
  database : LegacyDatabase,
  table : Bytes,
  length : Int32,
) -> Int32 = "actql_native_sqlite_read_journal_namespace_usage"

///|
#borrow(database)
extern "C" fn read_journal_capacity_store_ffi(
  database : LegacyDatabase,
) -> Int32 = "actql_native_sqlite_read_journal_capacity_store"

///|
#borrow(database, table, values, reply)
extern "C" fn insert_journal_namespace_usage_ffi(
  database : LegacyDatabase,
  table : Bytes,
  length : Int32,
  values : FixedArray[Int64],
  reply : FixedArray[Int64],
) -> Int32 = "actql_native_sqlite_insert_journal_namespace_usage"

///|
#borrow(database, table, values, reply)
extern "C" fn replace_journal_namespace_usage_ffi(
  database : LegacyDatabase,
  table : Bytes,
  length : Int32,
  values : FixedArray[Int64],
  reply : FixedArray[Int64],
) -> Int32 = "actql_native_sqlite_replace_journal_namespace_usage"

///|
#borrow(database, table, values, reply)
extern "C" fn remove_journal_namespace_usage_ffi(
  database : LegacyDatabase,
  table : Bytes,
  length : Int32,
  values : FixedArray[Int64],
  reply : FixedArray[Int64],
) -> Int32 = "actql_native_sqlite_remove_journal_namespace_usage"

///|
#borrow(database, reply)
extern "C" fn write_journal_capacity_store_ffi(
  database : LegacyDatabase,
  previous : Int64,
  next : Int64,
  reply : FixedArray[Int64],
) -> Int32 = "actql_native_sqlite_write_journal_capacity_store"

///|
const USAGE_SQLITE_DONE : Int32 = 101

///|
fn journal_usage_write_result(
  scope : Int32,
  reply : FixedArray[Int64],
) -> Result[Unit, Int32] {
  guard scope == 0 else { return Err(scope) }
  let status = reply[0].to_int()
  let finalized = reply[1].to_int()
  let failure = if status == 0 || status == USAGE_SQLITE_DONE {
    finalized
  } else {
    status
  }
  guard failure == 0 else { return Err(sqlite_capacity_reply_code(failure)) }
  guard @arithmetic.journal_usage_write_confirmed(reply[2]) else {
    return Err(2)
  }
  Ok(())
}

///|
fn Database::write_journal_namespace_usage(
  self : Database,
  table : Bytes,
  original : (Int64, Int64, Int64),
  updated : (Int64, Int64, Int64),
  reply : FixedArray[Int64],
) -> Result[Unit, Int32] {
  let scope = match
    @arithmetic.journal_namespace_usage_write(original.0, updated.0) {
    @arithmetic.InsertNamespaceUsage =>
      insert_journal_namespace_usage_ffi(
        self.legacy_handle(),
        table,
        table.length(),
        [updated.0, updated.1, updated.2],
        reply,
      )
    @arithmetic.ReplaceNamespaceUsage =>
      replace_journal_namespace_usage_ffi(
        self.legacy_handle(),
        table,
        table.length(),
        [original.0, original.1, original.2, updated.0, updated.1, updated.2],
        reply,
      )
    @arithmetic.RemoveNamespaceUsage =>
      remove_journal_namespace_usage_ffi(
        self.legacy_handle(),
        table,
        table.length(),
        [original.0, original.1, original.2],
        reply,
      )
  }
  journal_usage_write_result(scope, reply)
}

///|
fn Database::canonical_namespace_totals(
  self : Database,
  table : Bytes,
) -> Result[(Int64, Int64, Int64), Int32] {
  match
    read_journal_namespace_usage_ffi(
      self.legacy_handle(),
      table,
      table.length(),
    ) {
    0 => {
      let (bytes, objects) = self.capacity_result()
      Ok(
        (
          database_result_reservation_count_ffi(self.legacy_handle()),
          bytes,
          objects,
        ),
      )
    }
    code => Err(code)
  }
}

///|
fn Database::canonical_store_count(
  self : Database,
  namespace_count : Int64,
) -> Result[Int64, Int32] {
  let code = read_journal_capacity_store_ffi(self.legacy_handle())
  if code != 0 {
    return Err(code)
  }
  let count = database_result_reservation_count_ffi(self.legacy_handle())
  if count < namespace_count {
    Err(2)
  } else {
    Ok(count)
  }
}

///|
fn Database::confirm_canonical_journal_reservation(
  self : Database,
  table : Bytes,
  amount : (Int64, Int64),
) -> Result[Bool, Int32] {
  let original = match self.canonical_namespace_totals(table) {
    Ok(value) => value
    Err(code) => return Err(code)
  }
  if @arithmetic.journal_reservation_totals_after(
      original,
      Some(amount),
      Some(amount),
    )
    is Err(_) {
    return Err(2)
  }
  self.canonical_store_count(original.0).map(_ => false)
}

///|
fn Database::canonical_store_count_change(
  self : Database,
  namespace_count : Int64,
  delta : Int64,
  limit : Int64,
) -> Result[(Int64, Int64)?, Int32] {
  if delta == 0L {
    return Ok(None)
  }
  let count = match self.canonical_store_count(namespace_count) {
    Ok(value) => value
    Err(code) => return Err(code)
  }
  if delta > 0L &&
    !@arithmetic.journal_reservation_fits((count, 0L), (delta, 0L), (limit, 0L)) {
    return Err(6)
  }
  Ok(Some((count, count + delta)))
}

///|
/// Advance the selected reservation and both totals in the caller's original
/// Write. A physical refusal leaves the same rollback obligation with its owner.
fn Database::change_canonical_journal_reservation(
  self : Database,
  table : Bytes,
  previous : (Int64, Int64)?,
  next : (Int64, Int64)?,
  namespace_limit : (Int64, Int64)?,
  store_limit : Int64,
  write_reservation : () -> Int32,
) -> Result[Unit, Int32] {
  let original = match self.canonical_namespace_totals(table) {
    Ok(value) => value
    Err(code) => return Err(code)
  }
  let updated = match
    @arithmetic.journal_reservation_totals_after(original, previous, next) {
    Ok(updated) => updated
    Err(@arithmetic.DifferentTotals) => return Err(2)
    Err(@arithmetic.TotalsOverflow) => return Err(6)
  }
  if namespace_limit is Some(maximum) &&
    !@arithmetic.journal_reservation_fits(
      (0L, 0L),
      (updated.1, updated.2),
      maximum,
    ) {
    return Err(6)
  }
  let store = match
    self.canonical_store_count_change(
      original.0,
      updated.0 - original.0,
      store_limit,
    ) {
    Ok(value) => value
    Err(code) => return Err(code)
  }
  let wrote = write_reservation()
  if wrote != 0 {
    return Err(wrote)
  }
  let reply = FixedArray::make(3, 0L)
  if self.write_journal_namespace_usage(table, original, updated, reply)
    is Err(issue) {
    return Err(issue)
  }
  if store is Some((previous_count, next_count)) {
    let scope = write_journal_capacity_store_ffi(
      self.legacy_handle(),
      previous_count,
      next_count,
      reply,
    )
    return journal_usage_write_result(scope, reply)
  }
  Ok(())
}
