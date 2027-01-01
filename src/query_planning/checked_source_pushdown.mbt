///|
pub using @query {
  type SourcePushdownLimits,
  type SourcePushdownAssessment,
  type CheckedSourcePushdown,
  type CheckedOrderedSourceTake,
  type SourceDecisionStop,
  type SourceQueryPlacement,
  type CompletedPrefix,
  type FilterSelectReceiptIssue,
  type PushdownRequirement,
  type SourcePushdownCapability,
  type QuerySourceEvidenceFacts,
  apply_source_pushdown,
  assess_source_pushdown,
  checked_filter_select_receipt,
  checked_ordered_source_take,
  checked_source_pushdown_steps,
  query_receipt_completed_prefix,
  selected_source_evidence_facts,
  source_request_declares_query_receipt,
  query_evidence_contract_identity,
}

///|
pub fn assess_checked_source_pushdown(
  route : @acquisition.SourceAcquisitionRoute,
  owner : @lower.BoundPrepared,
  capability : SourcePushdownCapability?,
  limits : SourcePushdownLimits,
) -> Result[CheckedSourcePushdown, QueryPlanningIssue] {
  @query.assess_checked_source_pushdown(route, owner, capability, limits).map_err(
    source_pushdown_planning_issue,
  )
}

///|
pub fn prepare_checked_pushdown_kernel(
  owner : @lower.BoundPrepared,
  step : Int32,
  limits : SourcePushdownLimits,
) -> Result[@lower.PreparedKernel?, QueryPlanningIssue] {
  @query.prepare_checked_pushdown_kernel(owner, step, limits).map_err(
    source_pushdown_planning_issue,
  )
}

///|
fn source_pushdown_planning_issue(
  issue : @query.SourcePushdownIssue,
) -> QueryPlanningIssue {
  match issue {
    InvalidLimits => InvalidLimits
    PlanningLimit => PlanningLimit
    ForeignSource => ForeignQuery(0)
    ForeignCapability => ForeignCapability(0)
  }
}
