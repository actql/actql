///|
pub(all) enum ClientCombinedReconciliationIssue {
  CombinedReconciliationNotCurrent
  CombinedReconciliationRunState(@publication.RunStateWireIssue)
}

///|
fn decode_combined_reconciliation_state(
  wire : String,
) -> @publication.RunStateWire? {
  let value = @json.parse(wire, reject_duplicate_keys=true) catch {
    _ => return None
  }
  match @publication.decode_run_state_wire(value) {
    Ok(state) => Some(state)
    Err(_) => None
  }
}

///|
/// Use the same Saved Run and observation supplied by this Journal Read.
/// Unknown Effect outcomes can only select the already recorded dispatches.
pub fn select_client_combined_reconciliation(
  saved : ClientLocalSavedRunOriginal,
  state : @publication.RunStateWire,
  current : () -> Bool,
) -> Result[
  @publication.RunReconciliationObservation,
  ClientCombinedReconciliationIssue,
] {
  guard current() else { return Err(CombinedReconciliationNotCurrent) }
  let (row, run) = saved.run()
  // Published and regular unpublished state use the Submission observation
  // order. A Checkpoint projection instead takes its order from the Run row.
  let revision = match
    (saved.snapshot.state_original, saved.snapshot.record.run_state_observation) {
    (Some(retained), Some((revision, _))) if retained.resolve() is Ok(original) &&
      decode_combined_reconciliation_state(original.state_wire())
      is Some(checked) &&
      checked.order().id == state.order().id &&
      checked.order().revision == state.order().revision &&
      checked.status == state.status => revision
    _ => {
      guard saved.checkpoint_status(
          project_control=state.order().control is Some(_),
        )
        is Ok(Some(wire)) &&
        decode_combined_reconciliation_state(wire) is Some(checked) &&
        checked.order().id == state.order().id &&
        checked.status == state.status else {
        return Err(CombinedReconciliationRunState(RunStateContractMismatch))
      }
      row.revision
    }
  }
  let selected = @publication.select_run_reconciliation_observation(
    state,
    run.definition,
    revision,
  ).map_err(issue => CombinedReconciliationRunState(issue))
  let observation = match selected {
    Ok(@publication.ObserveRecordedEffectOutcome) =>
      if saved
        .effect_ledger_entries()
        .any(entry => entry.state is (@effect.Dispatching | @effect.Unknown)) {
        selected
      } else {
        Ok(@publication.NoReconciliationObservation)
      }
    _ => selected
  }
  guard current() else { return Err(CombinedReconciliationNotCurrent) }
  observation
}
