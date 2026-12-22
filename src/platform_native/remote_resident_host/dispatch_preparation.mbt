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
  let original_graph = resident_source_owner_graph(prepared)
  let original_first = @strategy.graph_captured_prefix(original_graph)
  let original_count = @strategy.graph_task_count(original_graph)
  // A single trusted profile applies uniformly; otherwise each original
  // Compute task must have its own profile, with none silently ignored.
  if generated.length() != original_count ||
    (
      configuration.estimates.length() != 1 &&
      configuration.estimates.length() != original_count - original_first
    ) {
    return Err(UnsupportedGraph)
  }
  let selected : Array[@execution.GeneratedSequence] = []
  let estimates : Array[@standard.DispatchEstimateProfile] = []
  let first = @strategy.graph_captured_prefix(graph)
  for task in first..<@strategy.graph_task_count(graph) {
    guard @strategy.graph_task_original_index(graph, task) is Some(original) &&
      generated.get(original) is Some(sequence) else {
      return Err(UnsupportedGraph)
    }
    let estimate = if configuration.estimates.length() == 1 {
      configuration.estimates.get(0)
    } else {
      configuration.estimates.get(original - original_first)
    }
    guard estimate is Some(profile) else { return Err(UnsupportedGraph) }
    selected.push(sequence)
    estimates.push(profile)
  }
  let local_original = match installed {
    Some(plan) =>
      match @local.prepared_installed_duckdb_local_dispatch(plan) {
        Some(original) => Some(original)
        None => return Err(UnsupportedGraph)
      }
    None => None
  }
  @standard.prepare_declared_strategy_dispatch(
    graph,
    ledger,
    selected,
    configuration.dispatch,
    local_original~,
  )
  .map(value => (value, estimates))
  .map_err(issue => Dispatch(issue))
}
