///|
/// Two quantities for the same work. A known estimate prices the observed
/// shape. A caller without that evidence uses the original upper bound.
pub(all) struct CapacityEstimate[T] {
  upper_bound : T
  estimate : T?
}

///|
pub fn[T] CapacityEstimate::for_reservation(self : CapacityEstimate[T]) -> T {
  self.estimate.unwrap_or(self.upper_bound)
}
