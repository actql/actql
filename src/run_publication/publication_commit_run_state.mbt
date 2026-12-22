///|
#derive(Eq, Debug)
pub(all) enum ObservedPublicationRunStateIssue {
  Commit(PublicationCommitIssue)
  Projection(DeliveryIssuanceIssue)
  State(RunStateIssue)
}

///|
/// Project the original completed computation after full stored-chain validation.
/// This is a read-only Run observation, not Store ACK, cleanup, read authority or
/// a new publication. The trusted Host separately fences the actual same Store,
/// six physical facts, current publisher and current Run-read Account permission.
/// Result availability remains unknown until its independent read/retention
/// Owners observe current facts; a committed index alone cannot mark it available.
pub fn PublicationCommitPreparation::observed_run_state_wire(
  preparation : PublicationCommitPreparation,
  view : PublicationCommitReadView,
  observed_at : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, ObservedPublicationRunStateIssue] {
  match preparation.finish_observed_commit(view) {
    Ok(_) => ()
    Err(issue) => return Err(Commit(issue))
  }
  preparation.prepare_committed_run_state_wire(
    view, observed_at, max_wire_bytes, max_nodes, max_depth,
  )
}

///|
/// Prepare the Run body to be stored with this validated publication in one
/// Write. A committed observation still requires the Store's acknowledgement.
pub fn PublicationCommitPreparation::prepare_committed_run_state_wire(
  preparation : PublicationCommitPreparation,
  view : PublicationCommitReadView,
  observed_at : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, ObservedPublicationRunStateIssue] {
  let inputs = match preparation.read_view_inputs(view) {
    Ok(inputs) => inputs
    Err(issue) => return Err(Commit(issue))
  }
  committed_run_state_wire_from_original(
    inputs.computation,
    observed_at,
    max_wire_bytes,
    max_nodes,
    max_depth,
  )
}

///|
/// The same checked publication supplies the terminal state and the rows held
/// by the current Store Write. Nothing here acknowledges that Write.
pub fn CommittedPublicationConfirmation::prepare_run_state(
  self : Self,
  observed_at : String,
) -> Result[
  (PublicationContract, PublicationContract, String),
  ObservedPublicationRunStateIssue,
] {
  let computation = self.inputs.computation
  committed_run_state_wire_from_original(
    computation, observed_at, 65536, 8192, 64,
  ).map(wire => (computation.run_definition, computation.manifest, wire))
}

///|
pub fn CommittedPublicationConfirmation::publication_request(
  self : Self,
) -> PublicationContract {
  self.inputs.request
}

///|
fn committed_run_state_wire_from_original(
  computation : ComputationEvidenceInputs,
  observed_at : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, ObservedPublicationRunStateIssue] {
  committed_run_state_projection_wire(
    computation.run_definition,
    computation.manifest,
    observed_at,
    max_wire_bytes,
    max_nodes,
    max_depth,
  )
}

///|
/// Project the succeeded envelope from the original Run and Result manifest.
/// This does not grant publication or acknowledge a Store Write.
pub fn committed_run_state_projection_wire(
  definition : PublicationContract,
  manifest : PublicationContract,
  observed_at : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, ObservedPublicationRunStateIssue] {
  let run_id = match run_definition_run_id(definition) {
    Ok(value) => value
    Err(issue) => return Err(Projection(issue))
  }
  let names = match manifest_result_names(manifest) {
    Ok(value) => value
    Err(issue) => return Err(Projection(issue))
  }
  let observations = names.map(name => {
    name,
    state: ResultAvailabilityState::Unknown,
    reason: ResultAvailabilityReason::VerificationPending,
  })
  issue_succeeded_run_state(
    run_id,
    observed_at,
    names,
    observations,
    names.map(_ => observed_at),
    max_wire_bytes,
    max_nodes,
    max_depth,
  ).map_err(issue => State(issue))
}
