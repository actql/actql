///|
pub enum GroupArrayLimitIssue {
  InvalidLimits
  InvalidRequirement
  UnresolvedGuard
  MissingHostCeiling
  BudgetExceeded
  ForeignEvidence
}

///|
struct GroupArrayLimit {
  input_law : String
  owner : ProgramOperationResolutionIndex
  requirement : Int32
  call : @relation.CheckedAggregate
  name : String
  host : @policy.Ceiling
  guard_value : Int64?
  guard_resolution : OperationScalarResolution?
  candidates : Array[@capacity.TargetMembership]
  maximum : Int64
  work : Int32
}

///|
pub fn group_array_limit_maximum(value : GroupArrayLimit) -> Int64 {
  value.maximum
}

///|
pub fn group_array_limit_owner(
  value : GroupArrayLimit,
) -> ProgramOperationResolutionIndex {
  value.owner
}

///|
pub fn group_array_limit_requirement(value : GroupArrayLimit) -> Int32 {
  value.requirement
}

///|
pub fn group_array_limit_call(
  value : GroupArrayLimit,
) -> @relation.CheckedAggregate {
  value.call
}

///|
pub fn group_array_limit_name(value : GroupArrayLimit) -> String {
  value.name
}

///|
pub fn group_array_limit_host(value : GroupArrayLimit) -> @policy.Ceiling {
  value.host
}

///|
pub fn group_array_limit_guard(value : GroupArrayLimit) -> Int64? {
  value.guard_value
}

///|
pub fn group_array_limit_guard_resolution(
  value : GroupArrayLimit,
) -> OperationScalarResolution? {
  value.guard_resolution
}

///|
pub fn group_array_limit_input_law(value : GroupArrayLimit) -> String {
  value.input_law
}

///|
pub fn group_array_limit_candidate_count(value : GroupArrayLimit) -> Int32 {
  value.candidates.length()
}

///|
pub fn group_array_limit_candidate_at(
  value : GroupArrayLimit,
  index : Int32,
) -> @capacity.TargetMembership? {
  value.candidates.get(index)
}

///|
pub fn group_array_limit_work(value : GroupArrayLimit) -> Int32 {
  value.work
}

///|
pub fn select_group_array_limit(
  owner : ProgramOperationResolutionIndex,
  requirement : Int32,
  max_work : Int32,
  max_candidates : Int32,
) -> Result[GroupArrayLimit, GroupArrayLimitIssue] {
  select_array_limit(owner, requirement, max_work, max_candidates, GroupLimit)
}

///|
pub fn select_analytic_array_limit(
  owner : ProgramOperationResolutionIndex,
  requirement : Int32,
  max_work : Int32,
  max_candidates : Int32,
) -> Result[GroupArrayLimit, GroupArrayLimitIssue] {
  select_array_limit(
    owner,
    requirement,
    max_work,
    max_candidates,
    AnalyticLimit,
  )
}

///|
fn select_array_limit(
  owner : ProgramOperationResolutionIndex,
  requirement : Int32,
  max_work : Int32,
  max_candidates : Int32,
  scope : AggregateLimitScope,
) -> Result[GroupArrayLimit, GroupArrayLimitIssue] {
  if max_work < 0 || max_candidates < 1 {
    return Err(InvalidLimits)
  }
  guard owner.work < max_work else { return Err(BudgetExceeded) }
  guard select_aggregate_limit_site(owner, requirement, scope) is Some(selected) &&
    @relation.aggregate_function(selected.call) is @relation.ArrayAgg else {
    return Err(InvalidRequirement)
  }
  let { site, input, call, .. } = selected
  let stages = owner.requirements.stages
  let closure = stages.contexts[site.stage].context.capacity
  let policy = @capacity.application_closure_policy(closure)
  guard @policy.ceiling(policy, "max_aggregate_array_items") is Some(host) else {
    return Err(MissingHostCeiling)
  }
  let (guard_value, guard_resolution, guard_work) = match
    resolve_aggregate_limit_guard(
      owner,
      requirement,
      selected,
      @relation.aggregate_item_limit(call),
      scope,
      owner.work + 1,
      max_work,
    ) {
    Ok(resolved) => resolved
    Err(GuardBudgetExceeded) => return Err(BudgetExceeded)
    Err(GuardUnresolved) => return Err(UnresolvedGuard)
  }
  let mut work = guard_work
  let mut maximum = @policy.ceiling_value(host)
  let mut count = 1
  if guard_value is Some(value) {
    if count == max_candidates {
      return Err(BudgetExceeded)
    }
    count += 1
    maximum = Int64::min(maximum, value)
  }
  let (candidates, used) = match
    collect_target_row_candidates(
      closure,
      site.pipeline,
      input,
      Some(site.producer_visit),
      max_work - work,
      max_candidates - count,
    ) {
    Ok(found) => found
    Err(CandidateBudget) => return Err(BudgetExceeded)
    Err(_) => return Err(ForeignEvidence)
  }
  work += used
  for candidate in candidates {
    maximum = Int64::min(
      maximum,
      @step_bounds.target_rows_value(
        @capacity.target_membership_rows(candidate),
      ),
    )
  }
  Ok({
    input_law: if scope is AnalyticLimit {
      "actql.bound.analytic-array-input"
    } else {
      "actql.bound.array-aggregate-input"
    },
    owner,
    requirement,
    call,
    name: @relation.aggregate_name(call),
    host,
    guard_value,
    guard_resolution,
    candidates,
    maximum,
    work,
  })
}
