///|
pub(all) struct ClientInspectEvidence {
  prepared : String
  authorization : String
}

///|
pub(all) struct ClientInspectOwner[State] {
  kind : String
  name : String
  snapshot : State?
}

///|
pub(all) struct ClientInspectRevision {
  kind : String
  scope_cid : String
  stream_cid : String
  snapshot_cid : String?
}

///|
pub(all) struct ClientInspectObservations[State] {
  owners : FixedArray[ClientInspectOwner[State]]
  revisions : FixedArray[ClientInspectRevision]
}

///|
pub(all) struct ClientInspectSelection[Original, State] {
  original : Original
  evidence : ClientInspectEvidence
  state : State
  snapshot_cid : String
}

///|
pub(all) enum ClientInspectIssue[Cause] {
  RunObservationAccessDenied
  ClientOperationUnavailable
  InspectHostFailure(Cause)
}

///|
pub(all) struct ClientInspectPorts[Original, State, Cause] {
  authorize : async () -> Result[Bool, Cause]
  require_current : () -> Result[Unit, Cause]
  lookup : () -> Result[Original?, Cause]
  evidence : (Original) -> Result[ClientInspectEvidence?, Cause]
  observe : async () -> Result[ClientInspectObservations[State], Cause]
}

///|
/// Inspect borrows retained evidence and a current Run observation. Missing
/// evidence cannot be reconstructed with the current compilation or policy.
pub async fn[Original, State, Cause] client_inspect_saved_run(
  scope_cid : String,
  run_definition_cid : String,
  ports : ClientInspectPorts[Original, State, Cause],
) -> Result[ClientInspectSelection[Original, State], ClientInspectIssue[Cause]] {
  match (ports.authorize)() {
    Ok(true) => ()
    Ok(false) => return Err(RunObservationAccessDenied)
    Err(cause) => return Err(InspectHostFailure(cause))
  }
  if (ports.require_current)() is Err(cause) {
    return Err(InspectHostFailure(cause))
  }
  let original = match (ports.lookup)() {
    Ok(Some(original)) => original
    Ok(None) => return Err(RunObservationAccessDenied)
    Err(cause) => return Err(InspectHostFailure(cause))
  }
  let evidence = match (ports.evidence)(original) {
    Ok(Some(evidence)) => evidence
    Ok(None) => return Err(ClientOperationUnavailable)
    Err(cause) => return Err(InspectHostFailure(cause))
  }
  let observations = match (ports.observe)() {
    Ok(observations) => observations
    Err(cause) => return Err(InspectHostFailure(cause))
  }
  let state = for owner in observations.owners {
    if owner.kind == "observed" && owner.name == "run" {
      break owner.snapshot
    }
  } nobreak {
    None
  }
  let snapshot_cid = for revision in observations.revisions {
    if revision.kind == "run" &&
      revision.scope_cid == scope_cid &&
      revision.stream_cid == run_definition_cid {
      break revision.snapshot_cid
    }
  } nobreak {
    None
  }
  guard state is Some(state) && snapshot_cid is Some(snapshot_cid) else {
    return Err(ClientOperationUnavailable)
  }
  Ok({ original, evidence, state, snapshot_cid, })
}
