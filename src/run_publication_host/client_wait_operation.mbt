///|
pub(all) enum ClientWaitIssue[Cause] {
  InvalidWaitCondition
  InvalidWaitRevision
  InvalidRunWaitState
  WaitAborted
  WaitTimeout
  RunStateAccessDenied
  RunStateObservationUnavailable
  WaitHostFailure(Cause)
}

///|
pub(all) struct ClientWaitPorts[State, Cause] {
  interrupted : () -> ClientWaitIssue[Cause]?
  authorize : async () -> Result[Bool, ClientWaitIssue[Cause]]
  await_publication : async () -> Result[Unit, ClientWaitIssue[Cause]]
  await_change : async () -> Result[Unit, ClientWaitIssue[Cause]]
  observe_status : async () -> Result[State, ClientWaitIssue[Cause]]
  state_wire : (State) -> Result[String, Cause]
}

///|
/// Fallback observation interval when neither process owns a notification for
/// the Run. The caller supplies the physical timer and releases its Read first.
pub const CLIENT_WAIT_OBSERVATION_INTERVAL_MS : Int32 = 100

///|
/// Classify the physical interruption without changing the Run.
pub fn[Cause] client_wait_interruption(
  reason : String,
) -> ClientWaitIssue[Cause] {
  if reason == "TimeoutError" {
    WaitTimeout
  } else {
    WaitAborted
  }
}

///|
/// Check the observation boundary on each side of the original Read. An
/// unready observation returns its Read before the caller's physical wait.
pub async fn[State, Issue] client_poll_run_until(
  observe : async () -> Result[State?, Issue],
  ready : (State) -> Result[Bool, Issue],
  await_change : async () -> Result[Unit, Issue],
  current : () -> Result[Unit, Issue],
) -> Result[State, Issue] {
  while true {
    if current() is Err(issue) {
      return Err(issue)
    }
    let state = match observe() {
      Err(issue) => return Err(issue)
      Ok(value) => value
    }
    if current() is Err(issue) {
      return Err(issue)
    }
    if state is Some(value) {
      match ready(value) {
        Err(issue) => return Err(issue)
        Ok(true) => return Ok(value)
        Ok(false) => ()
      }
    }
    if await_change() is Err(issue) {
      return Err(issue)
    }
  }
  abort("unreachable run observation")
}

///|
/// Await the Host's publication hint, then use its normal status observation.
/// Publication settlement alone does not authorize a returned state.
pub async fn[State, Cause] client_wait_run(
  until : Result[String?, Unit],
  requested_revision : () -> Result[Int64?, Unit],
  ports : ClientWaitPorts[State, Cause],
) -> Result[State, ClientWaitIssue[Cause]] {
  if !(until is Ok(None) || until is Ok(Some("terminal"))) {
    return Err(InvalidWaitCondition)
  }
  guard requested_revision() is Ok(since) else {
    return Err(InvalidWaitRevision)
  }
  if since is Some(revision) && revision < 0L {
    return Err(InvalidWaitRevision)
  }
  if (ports.interrupted)() is Some(issue) {
    return Err(issue)
  }
  match (ports.authorize)() {
    Err(issue) => return Err(issue)
    Ok(false) => return Err(RunStateAccessDenied)
    Ok(true) => ()
  }
  if (ports.await_publication)() is Err(issue) {
    return Err(issue)
  }
  client_poll_run_until(
    () => (ports.observe_status)().map(value => Some(value)),
    state => {
      let wire = match (ports.state_wire)(state) {
        Err(cause) => return Err(WaitHostFailure(cause))
        Ok(value) => value
      }
      match @publication.run_wait_ready(wire, since, 100000, 10000, 64) {
        Ok(ready) => Ok(ready)
        Err(InvalidSince) => Err(InvalidWaitRevision)
        Err(InvalidState) => Err(InvalidRunWaitState)
      }
    },
    ports.await_change,
    () => {
      match (ports.interrupted)() {
        Some(issue) => Err(issue)
        None => Ok(())
      }
    },
  )
}
