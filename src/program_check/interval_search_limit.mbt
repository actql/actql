///|
struct IntervalSearchLimit {
  source : UnitOperationSource
  selected : @context.IntervalSearchCheck
  proofs : Array[Array[ReidentifiedStep]]
  left_refs : Array[String]
  right_refs : Array[String]
  subject : String
  cid : String
}

///|
pub fn emit_interval_search_limit(
  v : IntervalSearchLimit,
  w : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  emit_temporal_search_limit_body(
    IntervalLimit,
    v.subject,
    @step_bounds.interval_search_upper(v.selected.product),
    v.left_refs,
    v.right_refs,
    w,
  )
}

///|
fn assemble_interval_search_limit(
  units : Array[BuiltUnit],
  source : UnitOperationSource,
  selected : @context.IntervalSearchCheck,
  budget : IdentityBudget,
  conversion~ : ProofConversion? = None,
) -> IntervalSearchLimit raise UnitBuildFailure {
  let evidence = reidentify_temporal_search_limit(
    units,
    source,
    CheckedInterval(selected),
    budget,
    conversion,
  )
  {
    source,
    selected,
    proofs: evidence.proofs,
    left_refs: evidence.left_refs,
    right_refs: evidence.right_refs,
    subject: evidence.subject,
    cid: evidence.cid,
  }
}

///|
fn prepare_program_interval_search_limits(
  units : Array[BuiltUnit],
  requirements : @context.StageRequirementClosure,
  budget : IdentityBudget,
  conversion~ : ProofConversion? = None,
) -> Array[Array[IntervalSearchLimit]] raise UnitBuildFailure {
  let remaining = IdentityBudget::{ ..budget, }
  identity_charge(remaining, units.length())
  let result = Array::makei(units.length(), _ => [])
  let closure = @context.stage_requirement_operations(requirements)
  let identity = @context.expression_closure_identity(
    @context.operation_requirements_expressions(
      @context.operation_resolution_requirements(
        @context.operation_closure_index(closure),
      ),
    ),
  )
  for stage, unit in units {
    identity_charge(remaining, 1)
    guard @context.program_identity_stage_at(identity, stage) is Some(expected) &&
      physical_equal(expected, unit.source) else {
      raise ForeignOwner
    }
  }
  guard units.length() == @context.program_identity_stage_count(identity) else {
    raise ForeignOwner
  }
  let seen : Map[(Int32, Int32), Bool] = Map([])
  for i in 0..<@context.operation_closure_count(closure) {
    identity_charge(remaining, 1)
    guard @context.operation_closure_at(closure, i)
      is Some(ExecutionCheck(IntervalSearch(selected))) &&
      selected.rule == @context.EnforceSingleVisitSearch else {
      continue
    }
    let site = selected.site
    guard units.get(site.stage) is Some(unit) else { raise ForeignOwner }
    if !physical_equal(unit.pipeline, site.pipeline) {
      continue
    }
    let key = (site.stage, site.step)
    if seen.contains(key) {
      raise ForeignOwner
    }
    seen[key] = true
    guard unit_operation_source(unit, site.pipeline, site.step) is Some(source) else {
      raise ForeignOwner
    }
    let limit = assemble_interval_search_limit(
      units,
      source,
      selected,
      remaining,
      conversion~,
    )
    identity_charge(remaining, 1)
    result[site.stage].push(limit)
  }
  budget.work = remaining.work
  budget.bytes = remaining.bytes
  budget.nodes = remaining.nodes
  result
}

///|
pub fn unit_interval_search_limit_count(
  p : CheckedProgram,
  stage : Int32,
) -> Int32? {
  p.interval_search_limits.get(stage).map(a => a.length())
}

///|
pub fn unit_interval_search_limit_at(
  p : CheckedProgram,
  stage : Int32,
  index : Int32,
) -> IntervalSearchLimit? {
  p.interval_search_limits.get(stage).bind(a => a.get(index))
}

///|
pub fn interval_search_limit_cid(v : IntervalSearchLimit) -> String {
  v.cid
}

///|
pub fn interval_search_limit_source(
  v : IntervalSearchLimit,
) -> UnitOperationSource {
  v.source
}

///|
pub fn interval_search_limit_selection(
  v : IntervalSearchLimit,
) -> @context.IntervalSearchCheck {
  v.selected
}

///|
pub fn interval_search_limit_proof_count(
  v : IntervalSearchLimit,
  side : Int32,
) -> Int32 {
  v.proofs.get(side).map(a => a.length()).unwrap_or(0)
}

///|
pub fn interval_search_limit_proof_at(
  v : IntervalSearchLimit,
  side : Int32,
  index : Int32,
) -> ReidentifiedStep? {
  v.proofs.get(side).bind(a => a.get(index))
}
