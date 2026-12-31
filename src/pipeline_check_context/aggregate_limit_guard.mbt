///|
priv enum AggregateLimitScope {
  GroupLimit
  AnalyticLimit
}

///|
priv enum AggregateGuardIssue {
  GuardBudgetExceeded
  GuardUnresolved
}

///|
fn aggregate_limit_call(
  operation : @relation.CheckedOperation,
  index : Int32,
  scope : AggregateLimitScope,
) -> @relation.CheckedAggregate? {
  if scope is AnalyticLimit {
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
fn resolve_aggregate_limit_guard(
  owner : ProgramOperationResolutionIndex,
  requirement : Int32,
  selected : AggregateLimitSite,
  limit : @relation.CountValue?,
  scope : AggregateLimitScope,
  used_work : Int32,
  max_work : Int32,
) -> Result[(Int64?, OperationScalarResolution?, Int32), AggregateGuardIssue] {
  let { site, operation, call, .. } = selected
  let mut work = used_work
  let mut guard_value = None
  let mut guard_resolution = None
  match limit {
    Some(@relation.Literal(value)) => guard_value = Some(value)
    Some(@relation.Parameter(name)) => {
      // Requirement sites are contiguous within this operation's obligation
      // group. Read the retained resolutions for that group, not every scalar
      // prepared elsewhere in the Program.
      let first = requirement - site.index
      for offset in 0..<@pipeline.operation_obligations_count(site.obligations) {
        if work >= max_work {
          return Err(GuardBudgetExceeded)
        }
        work += 1
        guard owner.states[first + offset] is Resolved(Scalar(resolution)) else {
          continue
        }
        if resolution.site.stage == site.stage &&
          resolution.site.producer_visit == site.producer_visit &&
          physical_equal(resolution.site.pipeline, site.pipeline) &&
          resolution.site.step == site.step &&
          aggregate_limit_call(operation, resolution.site.index, scope)
          is Some(aggregate) &&
          physical_equal(aggregate, call) {
          if resolution.site.requirement is @pipeline.RelationRequirement(p) &&
            p.kind is @relation.BoundInteger(name=bound_name, ..) {
            let cost = Int32::min(name.length(), bound_name.length()) + 1
            if cost > max_work - work {
              return Err(GuardBudgetExceeded)
            }
            work += cost
            if name != bound_name {
              continue
            }
            guard resolution.value is Integer(value) else {
              return Err(GuardUnresolved)
            }
            guard_value = Some(value)
            guard_resolution = Some(resolution)
          }
        }
      }
      if guard_value is None {
        return Err(GuardUnresolved)
      }
    }
    None => ()
  }
  Ok((guard_value, guard_resolution, work))
}

///|
priv struct AggregateLimitSite {
  site : OperationRequirementSite
  operation : @relation.CheckedOperation
  input : @pipeline.Target
  call : @relation.CheckedAggregate
}

///|
fn select_aggregate_limit_site(
  owner : ProgramOperationResolutionIndex,
  requirement : Int32,
  scope : AggregateLimitScope,
) -> AggregateLimitSite? {
  guard owner.requirements.entries.get(requirement) is Some(site) &&
    site.requirement is @pipeline.RelationRequirement(pending) &&
    pending.kind is @relation.AggregateEnvelope else {
    return None
  }
  guard @pipeline.step_at(site.pipeline, site.step) is Some(step) else {
    return None
  }
  let operation = match step.operation {
    @pipeline.Unary(op) => op
    @pipeline.WindowGroup(op) if scope is GroupLimit => op
    _ => return None
  }
  guard (if scope is AnalyticLimit {
      @relation.analytic(operation) is Some(_)
    } else {
      @relation.operation(operation) == @relation.Group
    }) &&
    step.input is Some(input) else {
    return None
  }
  guard aggregate_limit_call(operation, site.index, scope) is Some(call) else {
    return None
  }
  Some({ site, operation, input, call, })
}
