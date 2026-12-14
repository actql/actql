///|
pub struct QueryLifetime {
  priv mut processing : Bool
  priv mut binding_open : Bool
  priv mut transport_bound : Bool
}

///|
pub fn QueryLifetime::new() -> QueryLifetime {
  { processing: true, binding_open: false, transport_bound: false, }
}

///|
pub fn QueryLifetime::opened(self : QueryLifetime) -> Unit {
  self.binding_open = true
}

///|
pub fn QueryLifetime::bound(self : QueryLifetime) -> Unit {
  self.transport_bound = true
}

///|
pub fn QueryLifetime::transport_stopped(
  self : QueryLifetime,
  close : () -> Bool,
) -> Bool {
  close() && !self.processing
}

///|
pub(all) struct QueryCleanupFailure {
  cause : @journal.HostError
  cleanup_failure : @journal.HostError?
  outcome : @query.HttpAcquisitionEnd
}

///|
pub(all) struct QueryCleanupPorts {
  interrupt : () -> Unit
  close : () -> Bool
  retire : () -> Unit
  remote_done : () -> Bool
  pending : (@journal.HostError?) -> @journal.HostError
}

///|
/// Keep the original refusal when clearing the query's physical resources.
/// A failed cleanup only becomes primary after a successful read.
pub fn[Value] QueryLifetime::finish(
  self : QueryLifetime,
  progress : @query.HttpReadProgress,
  execution : Result[Value, @journal.HostError],
  ports : QueryCleanupPorts,
) -> Result[Value, QueryCleanupFailure] {
  if execution is Err(_) {
    (ports.interrupt)()
  }
  self.processing = false
  let mut stopped = !self.binding_open
  let cleanup = @journal.attempt(() => {
    if self.transport_bound {
      (ports.retire)()
      stopped = true
    } else {
      if self.binding_open {
        stopped = (ports.close)()
      }
      (ports.retire)()
    }
  })
  let cleanup_failure = match cleanup {
    Ok(_) => None
    Err(cause) => Some(cause)
  }
  let cause = match execution {
    Err(cause) => cause
    Ok(value) =>
      match cleanup {
        Ok(_) if stopped => return Ok(value)
        _ => (ports.pending)(cleanup_failure)
      }
  }
  Err({
    cause,
    cleanup_failure,
    outcome: progress.end(stopped, (ports.remote_done)()),
  })
}
