///|
/// The checked request for one operation at its original position. The order
/// evidence includes the compiler's treatment of ties. The count and offset
/// are logical query operands, independent of transport pagination.
pub(all) enum PushdownRequirement {
  ProjectColumns(ArrayView[@schema.FieldName])
  FilterExpression(@lower.Expression)
  OrderKeys(@pipeline.SortOrder)
  LimitRows(count~ : Int64, offset~ : Int64, order~ : @pipeline.LogicalOrder)
}

///|
/// Supplied by the selected implementation for this exact resource. The port
/// uses its existing Catalog and request semantics without performing I/O.
/// The planner accounts for declarations, ordering and residual operations
/// before it can turn any of these answers into a dispatch candidate.
pub(all) struct SourcePushdownCapability {
  declaration : @environment.SourcePushdown?
  assess : (PushdownRequirement) -> @environment.PushdownDecision
}
