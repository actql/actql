///|
pub(all) enum QueryPlanningIssue {
  InvalidLimits
  PlanningLimit
  NegativeQuantity
  ForeignQuery(Int32)
  ForeignCapability(Int32)
  AcquisitionUnsupported
  CapabilityClosed
  Cost(@cost.CostIssue)
}
