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
  select_string_limit(owner, requirement, max_work, max_candidates, false)
}

///|
/// Select per-frame string output bytes, not input rows or serialized JSON size.
pub fn select_analytic_string_limit(
  owner : ProgramOperationResolutionIndex,
  requirement : Int32,
  max_work : Int32,
  max_candidates : Int32,
) -> Result[GroupStringLimit, GroupStringLimitIssue] {
  select_string_limit(owner, requirement, max_work, max_candidates, true)
}

///|
fn aggregate_limit_call(
  operation : @relation.CheckedOperation,
  index : Int32,
  analytic : Bool,
) -> @relation.CheckedAggregate? {
  if analytic {
    guard @relation.analytic(operation) is Some(body) &&
      @relation.analytic_call_for_validation(body, index) is Some(call) &&
      call.function is @relation.Aggregate(aggregate) else {
      return None
    }
    Some(aggregate)
  } else {
    guard @relation.group(operation) is Some(group) else { return None }
    @relation.aggregate_for_validation(group, index)
  }
}

///|
fn select_string_limit(
  owner : ProgramOperationResolutionIndex,
  requirement : Int32,
  max_work : Int32,
  max_candidates : Int32,
  analytic : Bool,
) -> Result[GroupStringLimit, GroupStringLimitIssue] {
  if max_work < 0 || max_candidates < 1 {
    return Err(InvalidLimits)
  }
  let mut work = owner.work
  let spend = fn() -> Bool {
    if work >= max_work {
      return false
    }
    work += 1
    true
  }
  guard spend() else { return Err(BudgetExceeded) }
  guard owner.requirements.entries.get(requirement) is Some(site) &&
    site.requirement is @pipeline.RelationRequirement(pending) &&
    pending.kind is @relation.AggregateEnvelope else {
    return Err(InvalidRequirement)
  }
  guard @pipeline.step_at(site.pipeline, site.step) is Some(step) else {
    return Err(InvalidRequirement)
  }
  let operation = match step.operation {
    @pipeline.Unary(op) => op
    @pipeline.WindowGroup(op) if !analytic => op
    _ => return Err(InvalidRequirement)
  }
  guard (if analytic {
      @relation.analytic(operation) is Some(_)
    } else {
      @relation.operation(operation) == @relation.Group
    }) &&
    step.input is Some(_) else {
    return Err(InvalidRequirement)
  }
  guard aggregate_limit_call(operation, site.index, analytic) is Some(call) &&
    @relation.aggregate_function(call) is @relation.StringAgg else {
    return Err(InvalidRequirement)
  }
  let stages = owner.requirements.stages
  let closure = stages.contexts[site.stage].context.capacity
  let policy = @capacity.application_closure_policy(closure)
  let host = @policy.ceiling(policy, "max_aggregate_string_bytes")
  let mut guard_value = None
  let mut guard_resolution = None
  match @relation.aggregate_byte_limit(call) {
    Some(@relation.Literal(value)) => guard_value = Some(value)
    Some(@relation.Parameter(name)) => {
      // Use the owned resolution index over this operation's contiguous group.
      // Unrelated Program scalars do not participate in aggregate guards.
      let first = requirement - site.index
      for offset in 0..<@pipeline.operation_obligations_count(site.obligations) {
        guard spend() else { return Err(BudgetExceeded) }
        guard owner.states[first + offset] is Resolved(Scalar(resolution)) else {
          continue
        }
        if resolution.site.stage == site.stage &&
          resolution.site.producer_visit == site.producer_visit &&
          physical_equal(resolution.site.pipeline, site.pipeline) &&
          resolution.site.step == site.step &&
          aggregate_limit_call(operation, resolution.site.index, analytic)
          is Some(aggregate) &&
          physical_equal(aggregate, call) {
          if resolution.site.requirement is @pipeline.RelationRequirement(p) &&
            p.kind is @relation.BoundInteger(name=bound_name, ..) {
            let cost = Int32::min(name.length(), bound_name.length()) + 1
            if cost > max_work - work {
              return Err(BudgetExceeded)
            }
            work += cost
            if name != bound_name {
              continue
            }
            guard resolution.value is Integer(value) else {
              return Err(UnresolvedGuard)
            }
            guard_value = Some(value)
            guard_resolution = Some(resolution)
          }
        }
      }
      if guard_value is None {
        return Err(UnresolvedGuard)
      }
    }
    None => ()
  }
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
