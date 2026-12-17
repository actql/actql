///|
/// Own the physical lock returned by the selected Local backend. When the
/// installed platform has no advisory lock port, validate the same original
/// name before returning without a lock.
pub fn Root::acquire_available_lock_with_custody(
  self : Root,
  name : String,
) -> Result[Lock?, NativeLockOpenFailure] {
  match self.advisory_lock_name_check_without_port() {
    Some(check_name) => check_name(name).map(_ => None)
    None => self.acquire_lock_with_custody(name).map(lock => Some(lock))
  }
}
