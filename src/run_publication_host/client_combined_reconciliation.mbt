///|
pub(all) enum ClientCombinedReconciliationIssue {
  CombinedReconciliationNotCurrent
  CombinedReconciliationRunState(@publication.RunStateWireIssue)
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
  let selected = @publication.select_run_reconciliation_observation(
    state,
    run.definition,
    row.revision,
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
