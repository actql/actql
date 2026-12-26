///|
pub fn Library::open_original_local_store_database_with_custody(
  _self : Library,
  _original : NativeStoreOperationOriginal,
  _path : String,
  _max_body_bytes : Int64,
  existing~ : Bool = false,
) -> Result[Database, NativeSqliteOpenFailure] {
  ignore(existing)
  Err({ original_issue: UnsupportedTarget, database: None, })
}

///|
pub fn NativeStoreOperationOriginal::enter_inspection_sql(
  _self : NativeStoreOperationOriginal,
  _library : Library,
  cleanup~ : Bool,
) -> Result[Unit, NativeSqliteIssue] {
  ignore(cleanup)
  Err(UnsupportedTarget)
}

///|
pub fn NativeStoreOperationOriginal::inspection_read_current(
  _self : NativeStoreOperationOriginal,
  _library : Library,
  cleanup~ : Bool,
) -> Result[Unit, NativeSqliteIssue] {
  ignore(cleanup)
  Err(UnsupportedTarget)
}

///|
pub fn NativeStoreOperationOriginal::leave_inspection_sql(
  _self : NativeStoreOperationOriginal,
) -> Result[Unit, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Library::open_original_remote_database_with_custody(
  _self : Library,
  _original : NativeStoreOperationOriginal,
  _path : String,
  _max_body_bytes : Int64,
  existing~ : Bool = false,
) -> Result[Database, NativeSqliteOpenFailure] {
  ignore(existing)
  Err({ original_issue: UnsupportedTarget, database: None, })
}

///|
pub fn NativeSqliteOpenFailure::borrow_original_database_cleanup(
  _self : NativeSqliteOpenFailure,
  _original : NativeStoreOperationOriginal,
) -> Result[Database?, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
fn Database::legacy_matches_original_store_operation(
  _self : Database,
  _original : NativeStoreOperationOriginal,
) -> Bool {
  false
}

///|
fn Database::legacy_bind_original_store_operation(
  _self : Database,
  _original : NativeStoreOperationOriginal,
) -> Result[Unit, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
fn Database::legacy_return_borrowed_store_operation(
  _self : Database,
  _original : NativeStoreOperationOriginal,
) -> Result[Unit, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn publication_construction_block_bound(
  _slots : Int32,
  _nodes : Int32,
  _bytes : Int32,
) -> Int64 {
  -1L
}

///|
fn[T] Database::with_legacy_store_sql(
  _self : Database,
  _cleanup_allowed : Bool,
  _call : () -> Result[T, NativeSqliteIssue],
) -> Result[T, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}
