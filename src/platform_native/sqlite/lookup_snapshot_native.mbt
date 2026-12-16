///|
#borrow(database)
extern "C" fn lookup_claim_ffi(database : LegacyDatabase) -> Int64 = "actql_native_sqlite_lookup_claim"

///|
#borrow(database)
extern "C" fn lookup_start_ffi(
  database : LegacyDatabase,
  generation : Int64,
) -> Int32 = "actql_native_sqlite_lookup_start"

///|
#borrow(database)
extern "C" fn lookup_current_ffi(
  database : LegacyDatabase,
  generation : Int64,
) -> Bool = "actql_native_sqlite_lookup_current"

///|
#borrow(database)
extern "C" fn lookup_stop_ffi(
  database : LegacyDatabase,
  generation : Int64,
) -> Int32 = "actql_native_sqlite_lookup_stop"

///|
#borrow(database)
extern "C" fn lookup_stopped_current_ffi(
  database : LegacyDatabase,
  generation : Int64,
) -> Bool = "actql_native_sqlite_lookup_stopped_current"

///|
fn NativeLookupRead::start_legacy_lookup(
  self : NativeLookupRead,
  record_generation : (Int64) -> Unit,
) -> Result[NativeLookupReadAcquisition, NativeSqliteIssue] {
  let child = self
  let self = child.database
  let acquired = self.with_original_store_sql(true, fn() {
    let generation = lookup_claim_ffi(self.legacy_handle())
    if generation <= 0L {
      return Err(
        Physical("original fenced Database cannot lend a read snapshot"),
      )
    }
    record_generation(generation)
    let code = lookup_start_ffi(self.legacy_handle(), generation)
    if code == 0 && lookup_current_ffi(self.legacy_handle(), generation) {
      child.ready = true
      Ok(ReadyLookupRead(child))
    } else {
      Ok(PendingLookupRead(child, operation_issue(self, code)))
    }
  })
  match acquired {
    Err(issue) if child.legacy_generation > 0L => {
      child.ready = false
      Ok(PendingLookupRead(child, issue))
    }
    result => result
  }
}

///|
fn NativeLookupRead::legacy_lookup_current(
  self : NativeLookupRead,
  generation : Int64,
) -> Bool {
  lookup_current_ffi(self.database.legacy_handle(), generation)
}

///|
fn NativeLookupRead::legacy_lookup_stopped_current(
  self : NativeLookupRead,
  generation : Int64,
) -> Bool {
  lookup_stopped_current_ffi(self.database.legacy_handle(), generation)
}

///|
fn NativeLookupRead::stop_legacy_lookup(
  self : NativeLookupRead,
  generation : Int64,
) -> Result[Unit, NativeSqliteIssue] {
  let code = lookup_stop_ffi(self.database.legacy_handle(), generation)
  if code != 0 {
    return Err(operation_issue(self.database, code))
  }
  self.retired = true
  Ok(())
}
