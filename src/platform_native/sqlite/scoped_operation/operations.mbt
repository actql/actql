///|
#borrow(original)
extern "C" fn store_operation_activate_ffi(
  original : @operation_ports.ScopedStoreOperation,
) -> Int32 = "actql_native_sqlite_store_operation_activate"

///|
#borrow(original)
extern "C" fn store_operation_enter_ffi(
  original : @operation_ports.ScopedStoreOperation,
  cleanup : Int32,
) -> Int32 = "actql_native_sqlite_store_operation_enter"

///|
#borrow(original)
extern "C" fn store_operation_enter_recovery_ffi(
  original : @operation_ports.ScopedStoreOperation,
) -> Int32 = "actql_native_sqlite_store_operation_enter_recovery"

///|
#borrow(original)
extern "C" fn store_operation_leave_ffi(
  original : @operation_ports.ScopedStoreOperation,
) -> Int32 = "actql_native_sqlite_store_operation_leave"

///|
#borrow(original)
extern "C" fn store_operation_close_ffi(
  original : @operation_ports.ScopedStoreOperation,
) -> Int32 = "actql_native_sqlite_store_operation_close"

///|
#borrow(original)
extern "C" fn store_operation_pending_scope_ffi(
  original : @operation_ports.ScopedStoreOperation,
) -> Int32 = "actql_native_sqlite_store_operation_pending_scope"

///|
#borrow(original)
extern "C" fn store_operation_primary_ffi(
  original : @operation_ports.ScopedStoreOperation,
) -> Int32 = "actql_native_sqlite_store_operation_primary"

///|
#borrow(original)
extern "C" fn store_operation_cleanup_ffi(
  original : @operation_ports.ScopedStoreOperation,
) -> Int32 = "actql_native_sqlite_store_operation_cleanup"

///|
#borrow(original)
extern "C" fn store_operation_publication_constructor_ffi(
  original : @operation_ports.ScopedStoreOperation,
) -> Int32 = "actql_native_sqlite_store_operation_publication_constructor"

///|
#borrow(original)
extern "C" fn store_operation_publication_construction_ffi(
  original : @operation_ports.ScopedStoreOperation,
  retained : Int64,
  execution : Int64,
  contiguous : Int64,
  retained_output : Int32,
) -> Int32 = "actql_native_sqlite_store_operation_prepare_publication_construction"

///|
#borrow(original)
extern "C" fn store_operation_delivery_constructor_ffi(
  original : @operation_ports.ScopedStoreOperation,
) -> Int32 = "actql_native_sqlite_store_operation_delivery_constructor"

///|
#borrow(original)
extern "C" fn store_operation_delivery_window_ffi(
  original : @operation_ports.ScopedStoreOperation,
  target : Int32,
) -> Int32 = "actql_native_sqlite_store_operation_prepare_delivery_window"

///|
#borrow(original)
extern "C" fn store_operation_delivery_workspace_ffi(
  original : @operation_ports.ScopedStoreOperation,
  row : Int32,
  frame : Int32,
  schema_units : Int32,
  nodes : Int32,
) -> Int32 = "actql_native_sqlite_store_operation_prepare_delivery_workspace"

///|
/// One set of synchronous C calls for the scoped provider.
pub let ports : @operation_ports.ScopedStorePorts = {
  activate: store_operation_activate_ffi,
  enter: store_operation_enter_ffi,
  enter_recovery: store_operation_enter_recovery_ffi,
  leave: store_operation_leave_ffi,
  close: store_operation_close_ffi,
  pending: store_operation_pending_scope_ffi,
  primary: store_operation_primary_ffi,
  cleanup: store_operation_cleanup_ffi,
  publication_constructor: store_operation_publication_constructor_ffi,
  prepare_publication: store_operation_publication_construction_ffi,
  delivery_constructor: store_operation_delivery_constructor_ffi,
  prepare_delivery: store_operation_delivery_window_ffi,
  prepare_workspace: store_operation_delivery_workspace_ffi,
}

///|
/// Actual Native allocator span for the closed publication codec.
pub extern "C" fn publication_construction_block_bound(
  slots : Int32,
  nodes : Int32,
  bytes : Int32,
) -> Int64 = "actql_native_sqlite_publication_construction_block"
