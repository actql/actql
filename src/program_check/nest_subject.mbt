///|
/// Distinct measurement sites in the canonical nest expansion.
#derive(Eq)
pub(all) enum NestResourceScope {
  ChildItems
  EmptyItems
  GroupedBytes
  AttachedBytes
}

///|
/// An authored nest occurrence, not an internal generated group occurrence.
pub struct NestResourceSource {
  operation : UnitOperationSource
  nest : @nest.CheckedNest
  priv owner : @context.ProgramSourceIdentity
}

///|
fn unit_nest_resource_source(
  unit : BuiltUnit,
  pipeline : @pipeline.CheckedPipeline,
  step : Int32,
) -> NestResourceSource? {
  guard unit_operation_source(unit, pipeline, step) is Some(operation) &&
    @pipeline.step_at(pipeline, step) is Some(checked) &&
    checked.operation is @pipeline.Nest(checked=nest, ..) else {
    return None
  }
  Some({
    operation,
    nest,
    owner: @context.expression_closure_identity(unit.expressions),
  })
}

///|
pub fn unit_nest_resource_source_at(
  program : CheckedProgram,
  stage : Int32,
  step : Int32,
) -> NestResourceSource? {
  program.units
  .get(stage)
  .bind(unit => unit_nest_resource_source(unit, unit.pipeline, step))
}

///|
pub fn nest_resource_subject(
  source : NestResourceSource,
  scope : NestResourceScope,
  max_work : Int32,
) -> String raise UnitBuildFailure {
  let budget = IdentityBudget::{ work: max_work, bytes: 0, nodes: 0, depth: 0, }
  nest_resource_subject_with_budget(source, scope, budget)
}

///|
fn nest_resource_subject_with_budget(
  source : NestResourceSource,
  scope : NestResourceScope,
  budget : IdentityBudget,
) -> String raise UnitBuildFailure {
  identity_charge(budget, 32)
  let prefix = unit_operation_subject(source.operation, budget)
  let suffix = match scope {
    ChildItems => "/nest/child-arrays/items"
    EmptyItems => "/nest/empty-array/items"
    GroupedBytes => "/nest/child-arrays/bytes"
    AttachedBytes => "/nest/attachment/bytes"
  }
  prefix + suffix
}

///|
// The selected restriction and the source must share the original checked
// occurrence. A matching Unit CID or bound number is not ownership evidence.
fn emit_nest_guard_witness(
  source : NestResourceSource,
  selected : @context.NestItemLimit,
  budget : IdentityBudget,
) -> @wire.WireWitness? raise UnitBuildFailure {
  let remaining = IdentityBudget::{ ..budget, }
  identity_charge(remaining, 1)
  let owner = @context.operation_requirements_expressions(
    @context.operation_resolution_requirements(selected.owner),
  )
  guard physical_equal(selected.operation, source.nest) &&
    physical_equal(selected.site.pipeline, source.operation.pipeline) &&
    selected.site.step == source.operation.source_ordinal &&
    physical_equal(@context.expression_closure_identity(owner), source.owner) else {
    raise ForeignOwner
  }
  let witness = match selected.guard_value {
    None => None
    Some(value) => {
      identity_charge(remaining, 64)
      let path = "$.steps[" +
        source.operation.source_ordinal.to_string() +
        "].nest.max_items"
      Some(
        emit_unit_guard_witness(
          source.operation.unit_definition_cid,
          path,
          "actql.guard.nested-array-items",
          "array_items",
          value,
          remaining,
        ),
      )
    }
  }
  budget.work = remaining.work
  budget.bytes = remaining.bytes
  budget.nodes = remaining.nodes
  witness
}
