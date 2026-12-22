///|
/// The authorized Run state projected for passive observation.
pub(all) struct RunOwnerObservation {
  status : RunOutcomeStatus
  revision : Int64
  physical_stop_confirmed : Bool
}

///|
pub fn RunOwnerObservation::key(self : Self) -> String? {
  run_observation_key_for_status(
    self.status,
    self.revision,
    None,
    if self.physical_stop_confirmed {
      Some(true)
    } else {
      None
    },
  )
}

///|
pub fn RunOwnerObservation::outcome(self : Self) -> String {
  self.status.observation_name()
}

///|
fn RunOutcomeStatus::observation_name(self : Self) -> String {
  match self {
    Preparing => "preparing"
    Running => "running"
    WaitingCheckpoint => "waiting_checkpoint"
    Resuming => "resuming"
    NeedsReconciliation => "needs_reconciliation"
    Succeeded => "succeeded"
    Failed => "failed"
    Cancelled => "cancelled"
  }
}

///|
/// A bounded projection key for an already verified Run observation. This is
/// not an execution identity, transition permission, or terminal-state check.
/// Observation time is deliberately absent: polling does not create a fact.
pub fn run_observation_key(
  outcome : String,
  revision : Int64,
  cleanup_pending : Bool?,
  physical_stop : Bool?,
) -> String? {
  guard read_run_outcome_status(outcome) is Some(status) else { return None }
  run_observation_key_for_status(
    status, revision, cleanup_pending, physical_stop,
  )
}

///|
fn run_observation_key_for_status(
  status : RunOutcomeStatus,
  revision : Int64,
  cleanup_pending : Bool?,
  physical_stop : Bool?,
) -> String? {
  if revision < 0L || revision > 9007199254740991L {
    return None
  }
  let name = status.observation_name()
  let cleanup = match cleanup_pending {
    None => "?"
    Some(false) => "0"
    Some(true) => "1"
  }
  let stopped = match physical_stop {
    None => "?"
    Some(false) => "0"
    Some(true) => "1"
  }
  Some(name + ";" + revision.to_string() + ";" + cleanup + ";" + stopped)
}
