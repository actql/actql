///|
#cfg(not(target="js"))
type NativeStoreOperationOriginal

///|
#cfg(not(target="js"))
pub fn NativeStoreOperationOriginal::activate(
  _self : NativeStoreOperationOriginal,
) -> Result[Unit, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn NativeStoreOperationOriginal::enter_store(
  _self : NativeStoreOperationOriginal,
) -> Result[Unit, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn NativeStoreOperationOriginal::has_publication_constructor(
  _self : NativeStoreOperationOriginal,
) -> Result[Bool, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn NativeStoreOperationOriginal::prepare_publication_construction(
  _self : NativeStoreOperationOriginal,
  _retained : Int64,
  _execution : Int64,
  _contiguous : Int64,
  _retained_output : Bool,
) -> Result[Unit, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn NativeStoreOperationOriginal::has_delivery_constructor(
  _self : NativeStoreOperationOriginal,
) -> Result[Bool, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn NativeStoreOperationOriginal::prepare_delivery_window(
  _self : NativeStoreOperationOriginal,
  _target : Int32,
) -> Result[Unit, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn NativeStoreOperationOriginal::prepare_delivery_workspace(
  _self : NativeStoreOperationOriginal,
  _row : Int32,
  _frame : Int32,
  _schema_units : Int32,
  _nodes : Int32,
) -> Result[Unit, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn NativeStoreOperationOriginal::enter_cleanup(
  _self : NativeStoreOperationOriginal,
) -> Result[Unit, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn NativeStoreOperationOriginal::leave_store(
  _self : NativeStoreOperationOriginal,
) -> Result[Unit, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn NativeStoreOperationOriginal::close_checked(
  _self : NativeStoreOperationOriginal,
) -> Result[Unit, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NativeStoreOperationOriginal::primary_code(
  _self : NativeStoreOperationOriginal,
) -> Int32 {
  -1
}

///|
pub fn NativeStoreOperationOriginal::cleanup_code(
  _self : NativeStoreOperationOriginal,
) -> Int32 {
  -1
}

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
#cfg(not(target="js"))
pub fn NativeStoreOperationOriginal::enter_cleanup_work(
  _self : NativeStoreOperationOriginal,
) -> Result[Unit, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn NativeStoreOperationOriginal::pending_scope(
  _self : NativeStoreOperationOriginal,
) -> Result[Bool, NativeSqliteIssue] {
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
