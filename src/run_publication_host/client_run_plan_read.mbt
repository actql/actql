///|
pub(all) struct ClientSavedRunPlan[Evidence] {
  original : Evidence
  compiled_plan_wire : String
  plan_view_wire : String
}

///|
pub(all) enum ClientRunPlanReadIssue[Cause] {
  RunObservationAccessDenied
  ClientOperationUnavailable
  InvalidClientHostRunPlanView
  RunPlanHostFailure(Cause)
}

///|
pub(all) struct ClientRunPlanReadPorts[Original, Evidence, View, Cause] {
  authorize : async () -> Result[Bool, Cause]
  require_live : () -> Result[Unit, Cause]
  lookup : () -> Result[Original?, Cause]
  evidence : (Original) -> Result[ClientSavedRunPlan[Evidence]?, Cause]
  read : (Original, Evidence) -> Result[String, Cause]
  project : (String, String) -> Result[View, Cause]
  valid : (View) -> Result[Bool, Cause]
  serialize : (View) -> Result[String, Cause]
}

///|
async fn[Original, Evidence, View, Cause] authorize_saved_run_plan(
  ports : ClientRunPlanReadPorts[Original, Evidence, View, Cause],
) -> Result[Unit, ClientRunPlanReadIssue[Cause]] {
  match (ports.authorize)() {
    Ok(true) =>
      (ports.require_live)().map_err(cause => RunPlanHostFailure(cause))
    Ok(false) => Err(RunObservationAccessDenied)
    Err(cause) => Err(RunPlanHostFailure(cause))
  }
}

///|
/// Read the original compiler view and recheck the same stored evidence after
/// the second authorization. A missing plan has no replacement projection.
pub async fn[Original, Evidence, View, Cause] client_read_saved_run_plan(
  max_wire_bytes : Int32,
  ports : ClientRunPlanReadPorts[Original, Evidence, View, Cause],
) -> Result[View, ClientRunPlanReadIssue[Cause]] {
  if authorize_saved_run_plan(ports) is Err(issue) {
    return Err(issue)
  }
  let original = match (ports.lookup)() {
    Ok(Some(original)) => original
    Ok(None) => return Err(RunObservationAccessDenied)
    Err(cause) => return Err(RunPlanHostFailure(cause))
  }
  let saved = match (ports.evidence)(original) {
    Ok(Some(saved)) => saved
    Ok(None) => return Err(ClientOperationUnavailable)
    Err(cause) => return Err(RunPlanHostFailure(cause))
  }
  let wire = match (ports.read)(original, saved.original) {
    Ok(wire) => wire
    Err(cause) => return Err(RunPlanHostFailure(cause))
  }
  if wire != saved.plan_view_wire {
    return Err(InvalidClientHostRunPlanView)
  }
  let view = match (ports.project)("actql-run-plan-view/0.1", wire) {
    Ok(view) => view
    Err(cause) => return Err(RunPlanHostFailure(cause))
  }
  match (ports.valid)(view) {
    Ok(true) => ()
    Ok(false) => return Err(InvalidClientHostRunPlanView)
    Err(cause) => return Err(RunPlanHostFailure(cause))
  }
  let compact_wire = match (ports.serialize)(view) {
    Ok(wire) => wire
    Err(cause) => return Err(RunPlanHostFailure(cause))
  }
  if @scalar.utf8_length_within(compact_wire, max_wire_bytes) is None {
    return Err(InvalidClientHostRunPlanView)
  }
  if authorize_saved_run_plan(ports) is Err(issue) {
    return Err(issue)
  }
  let current = match (ports.lookup)() {
    Ok(Some(current)) => current
    Ok(None) => return Err(InvalidClientHostRunPlanView)
    Err(cause) => return Err(RunPlanHostFailure(cause))
  }
  match (ports.evidence)(current) {
    Ok(Some(evidence)) if evidence.compiled_plan_wire ==
      saved.compiled_plan_wire &&
      evidence.plan_view_wire == saved.plan_view_wire => Ok(view)
    Ok(_) => Err(InvalidClientHostRunPlanView)
    Err(cause) => Err(RunPlanHostFailure(cause))
  }
}
