///|
struct TraversalLimit {
  source : UnitOperationSource
  selected : @context.TraversalLimitsCheck
  paths : @wire.LimitClaim
  output : @wire.LimitClaim
  proofs : Array[ReidentifiedStep]
}

///|
pub fn traversal_limit_source(v : TraversalLimit) -> UnitOperationSource {
  v.source
}

///|
pub fn traversal_limit_selection(
  v : TraversalLimit,
) -> @context.TraversalLimitsCheck {
  v.selected
}

///|
pub fn traversal_limit_claim(
  v : TraversalLimit,
  scope : @step_bounds.TraversalScope,
) -> @wire.LimitClaim {
  match scope {
    SearchPaths => v.paths
    OutputRows => v.output
  }
}

///|
pub fn traversal_limit_proof_count(v : TraversalLimit) -> Int32 {
  v.proofs.length()
}

///|
pub fn traversal_limit_proof_at(
  v : TraversalLimit,
  index : Int32,
) -> ReidentifiedStep? {
  v.proofs.get(index)
}

///|
fn assemble_traversal_limit(
  units : Array[BuiltUnit],
  source : UnitOperationSource,
  selected : @context.TraversalLimitsCheck,
  budget : IdentityBudget,
  conversion~ : ProofConversion? = None,
) -> TraversalLimit raise UnitBuildFailure {
  guard physical_equal(source.pipeline, selected.site.pipeline) &&
    source.source_ordinal == selected.site.step &&
    physical_equal(
      @step_bounds.traversal_limit_pipeline(selected.limits),
      source.pipeline,
    ) &&
    @step_bounds.traversal_limit_step(selected.limits) == source.source_ordinal else {
    raise ForeignOwner
  }
  let applications = @step_bounds.traversal_limit_program(selected.limits)
  let (operation_name, guard_law) = match selected.step.operation {
    @pipeline.Traverse(checked=operation, ..) =>
      if @graph.traverse_shortest(operation) is Some(_) {
        ("shortest_path", Some("actql.guard.shortest-output"))
      } else if @graph.traverse_is_reach(operation) {
        ("reach", Some("actql.guard.traverse-output"))
      } else {
        ("traverse", Some("actql.guard.traverse-output"))
      }
    _ => raise ForeignOwner
  }
  let guard_witness = match
    @step_bounds.traversal_limit_guard_value(selected.limits) {
    None => None
    Some(value) => {
      guard guard_law is Some(guard_law) else { raise ForeignOwner }
      let path = "$.steps[" +
        source.source_ordinal.to_string() +
        "]." +
        operation_name +
        ".max_output_rows"
      identity_charge(budget, path.length())
      Some(
        emit_unit_guard_witness(
          source.unit_definition_cid,
          path,
          guard_law,
          "rows",
          value,
          budget,
        ),
      )
    }
  }
  let (limits, proofs) = assemble_operation_capacity_limits(
    units,
    applications,
    unit_operation_subject(source, budget) + "/" + operation_name + "/",
    [
      (
        @step_bounds.traversal_limit_claim(
          selected.limits,
          @step_bounds.SearchPaths,
        ),
        "paths",
        "paths",
      ),
      (
        @step_bounds.traversal_limit_claim(
          selected.limits,
          @step_bounds.TraversalScope::OutputRows,
        ),
        "output",
        "rows",
      ),
    ],
    budget,
    output_guard=guard_witness,
    conversion~,
  )
  { source, selected, paths: limits[0], output: limits[1], proofs, }
}

///|
fn prepare_program_traversal_limits(
  units : Array[BuiltUnit],
  requirements : @context.StageRequirementClosure,
  budget : IdentityBudget,
  conversion~ : ProofConversion? = None,
) -> Array[Array[TraversalLimit]] raise UnitBuildFailure {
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
  let seen : Map[(Int32, Int32), Bool] = Map([])
  for index in 0..<@context.operation_closure_count(closure) {
    identity_charge(remaining, 1)
    guard @context.operation_closure_at(closure, index)
      is Some(ExecutionCheck(TraversalLimits(selected))) else {
      continue
    }
    let site = selected.site
    guard units.get(site.stage) is Some(unit) else { raise ForeignOwner }
    // Imported visits use the producer Unit's retained limit, not a consumer copy.
    if !physical_equal(unit.pipeline, site.pipeline) {
      continue
    }
    if seen.contains((site.stage, site.step)) {
      raise ForeignOwner
    }
    seen[(site.stage, site.step)] = true
    guard unit_operation_source(unit, site.pipeline, site.step) is Some(source) else {
      raise ForeignOwner
    }
    let limit = assemble_traversal_limit(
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
pub fn unit_traversal_limit_count(
  program : CheckedProgram,
  stage : Int32,
) -> Int32? {
  program.traversal_limits.get(stage).map(v => v.length())
}

///|
pub fn unit_traversal_limit_at(
  program : CheckedProgram,
  stage : Int32,
  index : Int32,
) -> TraversalLimit? {
  program.traversal_limits.get(stage).bind(v => v.get(index))
}
