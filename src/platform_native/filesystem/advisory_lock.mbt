///|
/// Only an unconfigured advisory port permits continuing without an original
/// Lock. A configured port's refusal is retained, along with any rejected
/// Lock that still needs cleanup.
pub fn Root::acquire_available_lock_with_custody(
  self : Root,
  name : String,
) -> Result[Lock?, NativeLockOpenFailure] {
  match self.acquire_lock_with_custody(name) {
    Ok(lock) => Ok(Some(lock))
    Err(failure) if failure.advisory_port_absent => Ok(None)
    Err(failure) => Err(failure)
  }
}
