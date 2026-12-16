///|
/// Only the original owner's release acknowledgement completes retirement.
/// A pending owner remains available for a later cleanup call.
pub fn client_compute_requires_release(confirmed : Bool) -> Bool {
  !confirmed
}

///|
/// Synchronous Local custody and an asynchronous consumer both request stop
/// before confirming release. A retry uses only the original cleanup port.
fn close_local_compute_scope(
  stop_requested : Bool,
  stop : () -> Unit,
  reclaim : () -> Bool,
) -> Bool {
  if !stop_requested {
    stop()
  }
  @strategy.reclaim_local_host_cleanup(reclaim)
}

///|
/// Complete a live consumption of an admitted Run before stopping it. The
/// original ownership ports remain valid after an execution or consumer fault.
/// Collect all three results in order without retrying Compute or consumption.
pub async fn[Value, Failure] finish_client_compute_scope(
  ready : Bool,
  consume : async () -> Result[Value, Failure] noraise,
  execution_failure : () -> Failure,
  stop : async () -> Result[Unit, Failure] noraise,
  reclaim : async () -> Result[Bool, Failure] noraise,
  pending_failure : () -> Failure,
) -> Result[Value, Array[Failure]] noraise {
  let result = if ready { consume() } else { Err(execution_failure()) }
  let errors : Array[Failure] = []
  if result is Err(issue) {
    errors.push(issue)
  }
  if stop() is Err(issue) {
    errors.push(issue)
  }
  match reclaim() {
    Ok(confirmed) =>
      if client_compute_requires_release(confirmed) {
        errors.push(pending_failure())
      }
    Err(issue) => errors.push(issue)
  }
  if errors.is_empty() && result is Ok(value) {
    Ok(value)
  } else {
    Err(errors)
  }
}
