///|
/// An owned group resource scope, retaining ordinary versus window grouping.
pub struct GroupAggregateSource {
  operation : UnitOperationSource
  call : @relation.CheckedAggregate
  scope : String
}

///|
fn unit_group_aggregate_source(
  unit : BuiltUnit,
  pipeline : @pipeline.CheckedPipeline,
  step : Int32,
  aggregate : Int32,
) -> GroupAggregateSource? {
  guard unit_operation_source(unit, pipeline, step) is Some(location) &&
    @pipeline.step_at(pipeline, step) is Some(checked) else {
    return None
  }
  let operation = match checked.operation {
    @pipeline.Unary(op) | @pipeline.WindowGroup(op) => op
    _ => return None
  }
  guard @relation.operation(operation) == @relation.Group &&
    @relation.group(operation) is Some(group) &&
    @relation.aggregate_at(group, aggregate) is Some(call) else {
    return None
  }
  let scope = match @relation.aggregate_function(call) {
    ArrayAgg => "items"
    StringAgg => "bytes"
    _ => return None
  }
  Some({ operation: location, call, scope, })
}

///|
pub fn unit_group_aggregate_source_at(
  program : CheckedProgram,
  stage : Int32,
  step : Int32,
  aggregate : Int32,
) -> GroupAggregateSource? {
  program.units
  .get(stage)
  .bind(unit => {
    unit_group_aggregate_source(unit, unit.pipeline, step, aggregate)
  })
}

///|
pub fn group_aggregate_subject(
  source : GroupAggregateSource,
  max_work : Int32,
) -> String raise UnitBuildFailure {
  let budget = IdentityBudget::{ work: max_work, bytes: 0, nodes: 0, depth: 0, }
  group_aggregate_subject_with_budget(source, budget)
}

///|
fn group_aggregate_subject_with_budget(
  source : GroupAggregateSource,
  budget : IdentityBudget,
) -> String raise UnitBuildFailure {
  let name = @relation.aggregate_name(source.call)
  // Charge both escaping passes at their worst-case lengths before allocating.
  for _ in 0..<4 {
    identity_charge(budget, name.length())
  }
  identity_charge(budget, 32)
  let prefix = unit_operation_subject(source.operation, budget)
  let token = name.replace(old="~", new="~0").replace(old="/", new="~1")
  prefix +
  "/" +
  group_collection(source) +
  "/aggregates/" +
  token +
  "/" +
  source.scope
}

///|
fn group_collection(
  source : GroupAggregateSource,
) -> String raise UnitBuildFailure {
  guard @pipeline.step_at(
      source.operation.pipeline,
      source.operation.source_ordinal,
    )
    is Some(step) else {
    raise ForeignOwner
  }
  match step.operation {
    @pipeline.Unary(op) if @relation.operation(op) == @relation.Group => "group"
    @pipeline.WindowGroup(op) if @relation.operation(op) == @relation.Group =>
      "window_group"
    _ => raise ForeignOwner
  }
}
