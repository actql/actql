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
  authorize : async () -> Result[Bool, Cause]
  await_publication : async () -> Result[Unit, ClientWaitIssue[Cause]]
  observe_status : async () -> Result[State, Cause]
  state_wire : (State) -> Result[String, Cause]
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
    Err(cause) => return Err(WaitHostFailure(cause))
    Ok(false) => return Err(RunStateAccessDenied)
    Ok(true) => ()
  }
  if (ports.await_publication)() is Err(issue) {
    return Err(issue)
  }
  let state = match (ports.observe_status)() {
    Err(cause) => return Err(WaitHostFailure(cause))
    Ok(value) => value
  }
  if (ports.interrupted)() is Some(issue) {
    return Err(issue)
  }
  let wire = match (ports.state_wire)(state) {
    Err(cause) => return Err(WaitHostFailure(cause))
    Ok(value) => value
  }
  match @publication.run_wait_ready(wire, since, 100000, 10000, 64) {
    Ok(true) => Ok(state)
    Ok(false) => Err(RunStateObservationUnavailable)
    Err(InvalidSince) => Err(InvalidWaitRevision)
    Err(InvalidState) => Err(InvalidRunWaitState)
  }
}
