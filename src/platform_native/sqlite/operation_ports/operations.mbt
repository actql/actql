///|
/// Physical operations to the already-owned pinned connection and Store
/// receiver. These callbacks do not authorize, acquire or close a new owner.
pub(all) struct ManagedStorePorts {
  route : (Int32) -> Int32
  read_current : () -> Bool
  pending : () -> Bool
  cleanup_only : () -> Bool
  prepare_publication : (Int64, Int64, Int64, Bool) -> Int32
  prepare_delivery : (Int32) -> Int32
  prepare_workspace : (Int32, Int32, Int32, Int32) -> Int32
}

///|
/// The opaque C operation borrowed by scoped SQLite calls.
pub type ScopedStoreOperation

///|
/// Physical operations on one existing scoped Store original.
pub(all) struct ScopedStorePorts {
  activate : (ScopedStoreOperation) -> Int32
  enter : (ScopedStoreOperation, Int32) -> Int32
  enter_recovery : (ScopedStoreOperation) -> Int32
  leave : (ScopedStoreOperation) -> Int32
  close : (ScopedStoreOperation) -> Int32
  pending : (ScopedStoreOperation) -> Int32
  primary : (ScopedStoreOperation) -> Int32
  cleanup : (ScopedStoreOperation) -> Int32
  publication_constructor : (ScopedStoreOperation) -> Int32
  prepare_publication : (ScopedStoreOperation, Int64, Int64, Int64, Int32) -> Int32
  delivery_constructor : (ScopedStoreOperation) -> Int32
  prepare_delivery : (ScopedStoreOperation, Int32) -> Int32
  prepare_workspace : (ScopedStoreOperation, Int32, Int32, Int32, Int32) -> Int32
}
