///|
// Prepare the actual Local and Native modules against the selected immutable
// graph before acquiring a Source or borrowing a retained destination. The
// existing caller owns its original Ledger and full generated sequence array;
// this is configuration DATA, not another Run, permission or cleanup owner.
fn prepare_resident_compute_dispatch(
  prepared : ResidentSourceOwner,
  graph : @strategy.CheckedDAG,
  configuration : ResidentSourceComputeConfiguration,
  ledger : @resources.Ledger,
  generated : Array[@execution.GeneratedSequence],
  installed~ : @local.ClientInstalledManagedCapturePlan? = None,
) -> Result[
  (
    @standard.StrategyDispatchPreparation,
    Array[@standard.DispatchEstimateProfile],
  ),
  ResidentSourceComputeIssue,
] {
  let local_original = match installed {
    Some(plan) =>
      match @local.prepared_installed_local_dispatch(plan) {
        Some(original) => Some(original)
        None => return Err(UnsupportedGraph)
      }
    None => None
  }
  @duckdb_native.prepare_native_standard_compute_dispatch(
    resident_source_owner_graph(prepared),
    graph,
    ledger,
    generated[:],
    configuration.dispatch,
    configuration.estimates,
    local_original~,
  ).map_err(issue => {
    match issue {
      InvalidSelection => UnsupportedGraph
      Dispatch(original) => Dispatch(original)
      _ => Compute(issue)
    }
  })
}
