///|
#derive(Eq, Debug)
pub(all) enum RunWaitIssue {
  InvalidState
  InvalidSince
}

///|
#derive(Eq, Debug)
pub(all) enum RunWaitUntil {
  Stable
  Final
}

///|
/// Observe only the existing Run projection. Readiness grants no authority,
/// starts no work and acknowledges no cancellation or physical cleanup.
pub fn run_wait_ready(
  wire : String,
  since : Int64?,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[Bool, RunWaitIssue] {
  run_wait_ready_until(wire, since, Stable, max_bytes, max_nodes, max_depth)
}

///|
/// The final variant follows the original Run outcome through waiting phases.
/// It acknowledges no physical close, Result availability or current authority.
/// The original default readiness and its wire/ABI remain unchanged above.
pub fn run_wait_ready_until(
  wire : String,
  since : Int64?,
  until : RunWaitUntil,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[Bool, RunWaitIssue] {
  if since is Some(revision) && !valid_observation_revision(revision) {
    return Err(InvalidSince)
  }
  decode_run_wait_state(wire, max_bytes, max_nodes, max_depth).bind(state => {
    state.wait_ready(since, until)
  })
}

///|
pub fn decode_run_wait_state(
  wire : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[RunStateWire, RunWaitIssue] {
  let value = match
    parse_contract_wire(wire, max_bytes, max_nodes, max_depth, data_keys=true) {
    Ok(value) => value
    Err(_) => return Err(InvalidState)
  }
  guard admit_run_state_wire(value, max_bytes, max_nodes, max_depth)
    is Some(state) else {
    return Err(InvalidState)
  }
  Ok(state)
}

///|
/// Correlate a returned observation against the same readiness rule as its
/// Host. The Client uses Stable for the public wait contract.
pub fn RunStateWire::wait_ready(
  self : RunStateWire,
  since : Int64?,
  until : RunWaitUntil,
) -> Result[Bool, RunWaitIssue] {
  let RunRevision(revision) = self.order.revision
  if since is Some(prior) && prior > revision {
    return Err(InvalidSince)
  }
  let newer = match since {
    None => true
    Some(prior) => revision > prior
  }
  let reached = match until {
    Stable => generated_run_wait_stable(self.status_text)
    Final =>
      match self.status {
        Succeeded | Failed | Cancelled => true
        Preparing
        | Running
        | WaitingCheckpoint
        | Resuming
        | NeedsReconciliation => false
      }
  }
  Ok(reached && newer)
}
