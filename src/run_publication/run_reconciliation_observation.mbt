///|
/// Select observations from a retained Run. None of these choices owns
/// submission, physical Compute, approval or an Effect dispatch.
#derive(Eq, Debug)
pub(all) enum RunReconciliationObservation {
  NoReconciliationObservation
  ObserveOriginalPhysicalStop
  ObserveRecordedEffectOutcome
}

///|
pub fn select_run_reconciliation_observation(
  state : RunStateWire,
  definition : PublicationContract,
  observed_revision : Int64,
) -> Result[RunReconciliationObservation, RunStateWireIssue] {
  guard run_definition_run_id(definition) is Ok(run_id) &&
    state.order.id == RunId(run_id) &&
    state.order.revision == RunRevision(observed_revision) else {
    return Err(RunStateContractMismatch)
  }
  if state.status != NeedsReconciliation {
    return Ok(NoReconciliationObservation)
  }
  guard @json.object_field(state.value, "next_action") is Some(action) else {
    return Err(MalformedRunState)
  }
  match contract_string_from_value(action, "kind") {
    Some("reconcile_run") => Ok(ObserveOriginalPhysicalStop)
    Some("reconcile") => Ok(ObserveRecordedEffectOutcome)
    _ => Err(MalformedRunState)
  }
}
