///|
pub using @estimates {
  type TaskEstimateQuantities,
  managed_task_estimate_quantities,
}

///|
/// An installed dispatcher may adopt its own estimate table once, before
/// the original Run has any strategy history.
pub fn[T, E] dispatch_estimate_installation_current(
  installed : T,
  original : T,
  configuration : E?,
  run : @strategy.CapturedDAG,
) -> Bool {
  configuration is None &&
  physical_equal(installed, original) &&
  @strategy.strategy_history_count(run) == 0
}
