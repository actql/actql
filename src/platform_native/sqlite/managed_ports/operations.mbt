///|
/// Physical operations to the already-owned pinned connection and Store
/// receiver. These callbacks do not authorize, acquire or close a new owner.
pub(all) struct ManagedStorePorts {
  route : (Int32) -> Int32
  read_current : () -> Bool
  pending : () -> Bool
  cleanup_only : () -> Bool
  close_original : () -> Bool
  prepare_publication : (Int64, Int64, Int64, Bool) -> Int32
  prepare_delivery : (Int32) -> Int32
  prepare_workspace : (Int32, Int32, Int32, Int32) -> Int32
}
