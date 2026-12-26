///|
#borrow(database)
extern "C" fn database_enter_store_sql_ffi(
  database : LegacyDatabase,
  cleanup_allowed : Int32,
) -> Int32 = "actql_native_sqlite_database_enter_store_sql"

///|
#borrow(database)
extern "C" fn database_leave_store_sql_ffi(database : LegacyDatabase) -> Int32 = "actql_native_sqlite_database_leave_store_sql"

///|
fn[T] Database::with_legacy_store_sql(
  self : Database,
  cleanup_allowed : Bool,
  call : () -> Result[T, NativeSqliteIssue],
) -> Result[T, NativeSqliteIssue] {
  let before = database_enter_store_sql_ffi(
    self.legacy_handle(),
    if cleanup_allowed {
      1
    } else {
      0
    },
  )
  if before != 0 {
    return Err(OperationRoutingBefore(before))
  }
  let result = call()
  let after = database_leave_store_sql_ffi(self.legacy_handle())
  if after != 0 {
    return Err(
      OperationRoutingAfter(
        match result {
          Ok(_) => None
          Err(issue) => Some(issue)
        },
        after,
      ),
    )
  }
  result
}

///|
#borrow(library, original, path)
extern "C" fn open_original_store_database_ffi(
  library : Library,
  original : @operation_ports.ScopedStoreOperation,
  path : Bytes,
  length : Int32,
  max_body_bytes : Int64,
  existing : Int32,
  busy_timeout_ms : Int32,
) -> LegacyDatabase = "actql_native_sqlite_open_original_store_database"

///|
#borrow(original)
extern "C" fn store_operation_finish_open_ffi(
  original : @operation_ports.ScopedStoreOperation,
) -> Int32 = "actql_native_sqlite_store_operation_finish_open"

///|
#borrow(original, library)
extern "C" fn store_operation_enter_inspection_ffi(
  original : @operation_ports.ScopedStoreOperation,
  library : Library,
  cleanup : Int32,
) -> Int32 = "actql_native_sqlite_store_operation_enter_inspection"

///|
#borrow(original, library)
extern "C" fn store_operation_inspection_read_current_ffi(
  original : @operation_ports.ScopedStoreOperation,
  library : Library,
  cleanup : Int32,
) -> Int32 = "actql_native_sqlite_store_operation_inspection_read_current"

///|
#borrow(original)
extern "C" fn store_operation_leave_inspection_ffi(
  original : @operation_ports.ScopedStoreOperation,
) -> Int32 = "actql_native_sqlite_store_operation_leave_inspection"

///|
/// Borrow the exact Store operation's pre-open SQLite scope for the isolated
/// format copy. Cleanup must return through the same original route.
pub fn NativeStoreOperationOriginal::enter_inspection_sql(
  self : NativeStoreOperationOriginal,
  library : Library,
  cleanup~ : Bool,
) -> Result[Unit, NativeSqliteIssue] {
  guard self is Scoped(original, _) else { return Err(UnsupportedTarget) }
  match
    store_operation_enter_inspection_ffi(
      original,
      library,
      if cleanup {
        1
      } else {
        0
      },
    ) {
    0 => Ok(())
    code => Err(OperationRoutingBefore(code))
  }
}

///|
/// Check that the actual original Read still owns the preflight copy.
pub fn NativeStoreOperationOriginal::inspection_read_current(
  self : NativeStoreOperationOriginal,
  library : Library,
  cleanup~ : Bool,
) -> Result[Unit, NativeSqliteIssue] {
  guard self is Scoped(original, _) else { return Err(UnsupportedTarget) }
  match
    store_operation_inspection_read_current_ffi(
      original,
      library,
      if cleanup {
        1
      } else {
        0
      },
    ) {
    0 => Ok(())
    code => Err(OperationRoutingBefore(code))
  }
}

///|
pub fn NativeStoreOperationOriginal::leave_inspection_sql(
  self : NativeStoreOperationOriginal,
) -> Result[Unit, NativeSqliteIssue] {
  guard self is Scoped(original, _) else { return Err(UnsupportedTarget) }
  match store_operation_leave_inspection_ffi(original) {
    0 => Ok(())
    code => Err(OperationRoutingAfter(None, code))
  }
}

///|
#borrow(database)
extern "C" fn database_has_store_operation_ffi(
  database : LegacyDatabase,
) -> Bool = "actql_native_sqlite_database_has_store_operation"

///|
#borrow(database)
extern "C" fn database_fence_original_store_ffi(
  database : LegacyDatabase,
) -> Unit = "actql_native_sqlite_database_fence_original_store"

///|
/// Fixed coordinator original and one Database only. The failed-open carrier
/// retains the actual Database even if its return scope cannot be confirmed.
pub fn Library::open_original_local_store_database_with_custody(
  self : Library,
  original : NativeStoreOperationOriginal,
  path : String,
  max_body_bytes : Int64,
  existing~ : Bool = false,
) -> Result[Database, NativeSqliteOpenFailure] {
  if max_body_bytes < 0L {
    return Err({ original_issue: InvalidLimit, database: None, })
  }
  guard original is Scoped(original, _) else {
    return Err({ original_issue: UnsupportedTarget, database: None, })
  }
  let encoded = @utf8.encode(path)
  let database = Legacy(
    open_original_store_database_ffi(
      self,
      original,
      encoded,
      encoded.length(),
      max_body_bytes,
      if existing {
        1
      } else {
        0
      },
      @batch.NATIVE_BUSY_TIMEOUT_MS,
    ),
  )
  capture_original_database_open(original, database)
}

///|
#borrow(database)
extern "C" fn original_database_acquired_ffi(database : LegacyDatabase) -> Bool = "actql_native_sqlite_database_acquired"

///|
fn capture_original_database_open(
  original : @operation_ports.ScopedStoreOperation,
  database : Database,
) -> Result[Database, NativeSqliteOpenFailure] {
  let result = if original_database_acquired_ffi(database.legacy_handle()) {
    sqlite_open_result_with_custody(database)
  } else {
    Err({ original_issue: OperationRoutingBefore(-1), database: None, })
  }
  let after = store_operation_finish_open_ffi(original)
  if after != 0 {
    return match result {
      Ok(value) =>
        Err({
          original_issue: OperationRoutingAfter(None, after),
          database: Some(value),
        })
      Err(failure) =>
        Err({
          original_issue: OperationRoutingAfter(Some(failure.issue()), after),
          database: failure.database,
        })
    }
  }
  result
}

///|
#borrow(library, original, path)
extern "C" fn open_original_remote_database_ffi(
  library : Library,
  original : @operation_ports.ScopedStoreOperation,
  path : Bytes,
  length : Int32,
  max_body_bytes : Int64,
  existing : Int32,
  busy_timeout_ms : Int32,
) -> LegacyDatabase = "actql_native_sqlite_open_original_remote_database"

///|
/// The trusted Remote coordinator supplies its same original Library/scope.
/// Generic schema/PRAGMA/open-existing policy is unchanged. No Local WAL,
/// replacement Database, physical supplier or permission is selected here.
pub fn Library::open_original_remote_database_with_custody(
  self : Library,
  original : NativeStoreOperationOriginal,
  path : String,
  max_body_bytes : Int64,
  existing~ : Bool = false,
) -> Result[Database, NativeSqliteOpenFailure] {
  if max_body_bytes < 0L {
    return Err({ original_issue: InvalidLimit, database: None, })
  }
  guard original is Scoped(original, _) else {
    return Err({ original_issue: UnsupportedTarget, database: None, })
  }
  let encoded = @utf8.encode(path)
  capture_original_database_open(
    original,
    Legacy(
      open_original_remote_database_ffi(
        self,
        original,
        encoded,
        encoded.length(),
        max_body_bytes,
        if existing {
          1
        } else {
          0
        },
        @batch.NATIVE_BUSY_TIMEOUT_MS,
      ),
    ),
  )
}

///|
#borrow(original)
extern "C" fn original_has_no_database_ffi(
  original : @operation_ports.ScopedStoreOperation,
) -> Bool = "actql_native_sqlite_store_operation_has_no_database"

///|
/// Retain the SAME failed Database DATA before retry_cleanup can acknowledge
/// its physical close. The fixed caller holds this alias through the original
/// scope return, then drops it before Library close. This is no cleanup ACK.
pub fn NativeSqliteOpenFailure::borrow_original_database_cleanup(
  self : NativeSqliteOpenFailure,
  original : NativeStoreOperationOriginal,
) -> Result[Database?, NativeSqliteIssue] {
  guard original is Scoped(original, _) else { return Err(UnsupportedTarget) }
  match self.database {
    Some(database) =>
      if database_matches_store_operation_ffi(
          database.legacy_handle(),
          original,
        ) {
        Ok(Some(database))
      } else {
        Err(OperationRoutingBefore(-1))
      }
    None =>
      if original_has_no_database_ffi(original) {
        Ok(None)
      } else {
        Err(OperationRoutingBefore(-1))
      }
  }
}

///|
#borrow(database, original)
extern "C" fn database_matches_store_operation_ffi(
  database : LegacyDatabase,
  original : @operation_ports.ScopedStoreOperation,
) -> Bool = "actql_native_sqlite_database_matches_store_operation"

///|
fn Database::legacy_matches_original_store_operation(
  self : Database,
  original : NativeStoreOperationOriginal,
) -> Bool {
  guard original is Scoped(original, _) else { return false }
  database_matches_store_operation_ffi(self.legacy_handle(), original)
}

///|
#borrow(database, original)
extern "C" fn bind_database_store_operation_ffi(
  database : LegacyDatabase,
  original : @operation_ports.ScopedStoreOperation,
) -> Int32 = "actql_native_sqlite_bind_database_store_operation"

///|
fn Database::legacy_bind_original_store_operation(
  self : Database,
  original : NativeStoreOperationOriginal,
) -> Result[Unit, NativeSqliteIssue] {
  guard original is Scoped(original, _) else { return Err(UnsupportedTarget) }
  scoped_store_reply(
    bind_database_store_operation_ffi(self.legacy_handle(), original),
  )
}

///|
#borrow(database, original)
extern "C" fn return_database_store_operation_ffi(
  database : LegacyDatabase,
  original : @operation_ports.ScopedStoreOperation,
) -> Int32 = "actql_native_sqlite_return_database_store_operation"

///|
fn Database::legacy_return_borrowed_store_operation(
  self : Database,
  original : NativeStoreOperationOriginal,
) -> Result[Unit, NativeSqliteIssue] {
  guard original is Scoped(original, _) else { return Err(UnsupportedTarget) }
  scoped_store_reply(
    return_database_store_operation_ffi(self.legacy_handle(), original),
  )
}

///|
pub fn publication_construction_block_bound(
  slots : Int32,
  nodes : Int32,
  bytes : Int32,
) -> Int64 {
  @scoped_operation.publication_construction_block_bound(slots, nodes, bytes)
}
