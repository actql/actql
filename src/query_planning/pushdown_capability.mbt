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
/// For LimitRows, Exact requires whole-input validation and an independently
/// verified count of all matching rows from the same provider read. The
/// returned page or limited result cannot establish that count.
pub(all) struct SourcePushdownCapability {
  declaration : @environment.SourcePushdown?
  assess : (PushdownRequirement) -> @environment.PushdownDecision
}

///|
/// Classify the checked operations of one Source in their original order.
/// The caller supplies only operations whose operands are bound to this
/// Source. A residual or prefilter keeps the original Host operator. Later
/// operators cannot run ahead of that boundary as part of this prefix.
pub fn assess_source_pushdown(
  capability : SourcePushdownCapability?,
  requirements : ArrayView[PushdownRequirement],
) -> Array[@environment.PushdownDecision] {
  let decisions = Array(capacity=requirements.length())
  let mut earlier_residual = false
  for requirement in requirements {
    let decision = assess_source_pushdown_requirement(
      capability, requirement, earlier_residual,
    )
    if !(decision is @environment.Exact) {
      earlier_residual = true
    }
    decisions.push(decision)
  }
  decisions
}

///|
/// Apply the selected provider's translation only after the Host approves the
/// declared operation and its effect on the remaining checked operations.
pub fn[T] apply_source_pushdown(
  original : T,
  declaration : @environment.SourcePushdown?,
  requirement : PushdownRequirement,
  render : (PushdownRequirement) -> Result[
    (T, @environment.PushdownDecision),
    @environment.PushdownResidualReason,
  ],
  earlier_residual~ : Bool = false,
) -> (T, @environment.PushdownDecision) {
  let mut translated = original
  let capability : SourcePushdownCapability = {
    declaration,
    assess: checked => {
      match render(checked) {
        Ok((plan, decision)) => {
          translated = plan
          decision
        }
        Err(reason) => Residual(reason)
      }
    },
  }
  let decision = assess_source_pushdown_requirement(
    Some(capability),
    requirement,
    earlier_residual,
  )
  match decision {
    Exact | Prefilter => (translated, decision)
    Residual(_) => (original, decision)
  }
}

///|
fn assess_source_pushdown_requirement(
  capability : SourcePushdownCapability?,
  requirement : PushdownRequirement,
  earlier_residual : Bool,
) -> @environment.PushdownDecision {
  let operation : @environment.PushdownOperation = match requirement {
    ProjectColumns(_) => Projection
    FilterExpression(_) => Filter
    OrderKeys(_) => OrderBy
    LimitRows(..) => Limit
  }
  assess_source_pushdown_operation(
    capability,
    operation,
    Some(requirement),
    earlier_residual,
  )
}

///|
fn assess_source_pushdown_operation(
  capability : SourcePushdownCapability?,
  operation : @environment.PushdownOperation,
  requirement : PushdownRequirement?,
  earlier_residual : Bool,
) -> @environment.PushdownDecision {
  guard capability is Some(capability) else {
    return Residual(ImplementationUnavailable)
  }
  guard @environment.source_declares_pushdown(capability.declaration, operation) else {
    return Residual(OperationUndeclared)
  }
  if earlier_residual {
    return Residual(EarlierResidual)
  }
  guard requirement is Some(requirement) else {
    return Residual(SemanticMismatch)
  }
  match (capability.assess)(requirement) {
    Prefilter =>
      if requirement is FilterExpression(expression) &&
        @lower.expression_source_prefilter_preserves_failures(expression) {
        Prefilter
      } else {
        Residual(SemanticMismatch)
      }
    decision => decision
  }
}
