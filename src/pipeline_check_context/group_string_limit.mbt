///|
pub enum GroupStringLimitIssue {
  InvalidLimits
  InvalidRequirement
  UnresolvedGuard
  MissingFiniteBound(@decode.Cursor)
  BudgetExceeded
}

///|
struct GroupStringLimit {
  owner : ProgramOperationResolutionIndex
  requirement : Int32
  call : @relation.CheckedAggregate
  name : String
  host : @policy.Ceiling?
  guard_value : Int64?
  guard_resolution : OperationScalarResolution?
  maximum : Int64
  work : Int32
}

///|
pub fn group_string_limit_owner(
  v : GroupStringLimit,
) -> ProgramOperationResolutionIndex {
  v.owner
}

///|
pub fn group_string_limit_requirement(v : GroupStringLimit) -> Int32 {
  v.requirement
}

///|
pub fn group_string_limit_call(
  v : GroupStringLimit,
) -> @relation.CheckedAggregate {
  v.call
}

///|
pub fn group_string_limit_name(v : GroupStringLimit) -> String {
  v.name
}

///|
pub fn group_string_limit_host(v : GroupStringLimit) -> @policy.Ceiling? {
  v.host
}

///|
pub fn group_string_limit_guard(v : GroupStringLimit) -> Int64? {
  v.guard_value
}

///|
pub fn group_string_limit_guard_resolution(
  v : GroupStringLimit,
) -> OperationScalarResolution? {
  v.guard_resolution
}

///|
pub fn group_string_limit_maximum(v : GroupStringLimit) -> Int64 {
  v.maximum
}

///|
pub fn group_string_limit_work(v : GroupStringLimit) -> Int32 {
  v.work
}

///|
/// Select the exact Host/author ceilings; not a derived input-size proof or
/// completed enforcement. A row-count bound is not an output-string byte bound.
pub fn select_group_string_limit(
  owner : ProgramOperationResolutionIndex,
  requirement : Int32,
  max_work : Int32,
  max_candidates : Int32,
) -> Result[GroupStringLimit, GroupStringLimitIssue] {
  select_string_limit(owner, requirement, max_work, max_candidates, GroupLimit)
}

///|
/// Select per-frame string output bytes, not input rows or serialized JSON size.
pub fn select_analytic_string_limit(
  owner : ProgramOperationResolutionIndex,
  requirement : Int32,
  max_work : Int32,
  max_candidates : Int32,
) -> Result[GroupStringLimit, GroupStringLimitIssue] {
  select_string_limit(
    owner,
    requirement,
    max_work,
    max_candidates,
    AnalyticLimit,
  )
}

///|
fn select_string_limit(
  owner : ProgramOperationResolutionIndex,
  requirement : Int32,
  max_work : Int32,
  max_candidates : Int32,
  scope : AggregateLimitScope,
) -> Result[GroupStringLimit, GroupStringLimitIssue] {
  if max_work < 0 || max_candidates < 1 {
    return Err(InvalidLimits)
  }
  guard owner.work < max_work else { return Err(BudgetExceeded) }
  guard select_aggregate_limit_site(owner, requirement, scope) is Some(selected) &&
    @relation.aggregate_function(selected.call) is @relation.StringAgg else {
    return Err(InvalidRequirement)
  }
  let { site, call, .. } = selected
  let stages = owner.requirements.stages
  let closure = stages.contexts[site.stage].context.capacity
  let policy = @capacity.application_closure_policy(closure)
  let host = @policy.ceiling(policy, "max_aggregate_string_bytes")
  let (guard_value, guard_resolution, guard_work) = match
    resolve_aggregate_limit_guard(
      owner,
      requirement,
      selected,
      @relation.aggregate_byte_limit(call),
      scope,
      owner.work + 1,
      max_work,
    ) {
    Ok(resolved) => resolved
    Err(GuardBudgetExceeded) => return Err(BudgetExceeded)
    Err(GuardUnresolved) => return Err(UnresolvedGuard)
  }
  let work = guard_work
  let mut maximum = None
  let mut count = 0
  if host is Some(ceiling) {
    count += 1
    maximum = Some(@policy.ceiling_value(ceiling))
  }
  if guard_value is Some(value) {
    if count == max_candidates {
      return Err(BudgetExceeded)
    }
    count += 1
    maximum = Some(
      match maximum {
        Some(previous) => Int64::min(previous, value)
        None => value
      },
    )
  }
  guard maximum is Some(maximum) else {
    return Err(MissingFiniteBound(@relation.aggregate_source(call)))
  }
  Ok({
    owner,
    requirement,
    call,
    name: @relation.aggregate_name(call),
    host,
    guard_value,
    guard_resolution,
    maximum,
    work,
  })
}
