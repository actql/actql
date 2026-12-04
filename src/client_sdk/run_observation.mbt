///|
#derive(Eq)
pub(all) struct RunId(String)

///|
#derive(Eq, Compare)
pub(all) struct RunRevision(Int64)

///|
#derive(Eq, Compare)
pub(all) struct ControlRevision(Int64)

///|
#derive(Eq)
pub(all) enum ObservedPhysicalStop {
  Unknown
  Confirmed
}

///|
#derive(Eq)
pub(all) struct ObservedControl {
  revision : ControlRevision
  cancellation_requested : Bool
  physical_stop : ObservedPhysicalStop
}

///|
pub(all) struct ObservedRun {
  id : RunId
  revision : RunRevision
  control : ObservedControl?
}

///|
pub(all) struct RunStateDiscriminants {
  version : String
  status : String
}

///|
pub(all) struct RunStateProtocol {
  version : String
  statuses : FixedArray[String]
}

///|
pub(all) enum RunObservationReply {
  Decoded(ObservedRun)
  Rejected(RunStateDiscriminants?)
}

///|
#derive(Eq)
pub(all) enum RunObservationIssue {
  MalformedResponse
  ContractMismatch
  UnknownState
  StaleObservation
}

///|
/// The last accepted observation belongs to one SDK handle. It carries no
/// authority for a later exchange and never replaces a Host's observation.
pub struct RunObservation {
  mut latest : ObservedRun?
}

///|
pub fn RunObservation::new() -> RunObservation {
  { latest: None, }
}

///|
fn RunStateProtocol::reject(
  self : RunStateProtocol,
  header : RunStateDiscriminants?,
) -> RunObservationIssue {
  match header {
    None => MalformedResponse
    Some(header) =>
      if header.version.is_empty() || header.status.is_empty() {
        MalformedResponse
      } else if header.version != self.version {
        ContractMismatch
      } else if !self.statuses.contains(header.status) {
        UnknownState
      } else {
        MalformedResponse
      }
  }
}

///|
pub fn RunObservation::admit(
  self : RunObservation,
  protocol : RunStateProtocol,
  reply : RunObservationReply,
) -> Result[Unit, RunObservationIssue] {
  let run = match reply {
    Decoded(run) => run
    Rejected(header) => return Err(protocol.reject(header))
  }
  let mut control = run.control
  if self.latest is Some(previous) {
    if run.id != previous.id || run.revision < previous.revision {
      return Err(StaleObservation)
    }
    match (previous.control, run.control) {
      (Some(before), Some(after)) =>
        if after.revision < before.revision ||
          (after.revision == before.revision && after != before) {
          return Err(StaleObservation)
        }
      (Some(before), None) => control = Some(before)
      (None, Some(_)) | (None, None) => ()
    }
  }
  self.latest = Some({ ..run, control, })
  Ok(())
}
