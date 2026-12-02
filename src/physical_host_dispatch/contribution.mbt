///|
/// Pure entrypoints from one installed Compute bundle. None constructs
/// completion evidence nor bypasses the driver's ownership/resource boundaries.
pub(all) struct ComputeContribution[C, E] {
  exclusions : (Int32) -> Array[(Int32, String, String)]?
  prepare : (
    C,
    Int32,
    @strategy.StrategyRevision,
    @connector.FixedComputeRequest,
  ) -> Result[DispatchWork, E]
  propose : (Unit, Int32, TaskEstimateQuantities) -> Result[
    Array[@strategy.TaskOffer],
    E,
  ]
}
