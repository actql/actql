///|
#derive(Eq, Debug)
pub(all) enum PipelineIssue {
  InvalidLimits
  WorkLimit
  ForeignStage
  ForeignInput(String)
}

///|
priv struct PipelineEntry {
  input : ResolvedInput
  carrier : @environment.SourceViewCarrier
}

///|
struct PipelineInputs {
  resolved : Resolved
  stages : Array[Array[PipelineEntry]]
  work : Int32
}

///|
struct PipelineAttachment {
  inputs : PipelineInputs
  stage : @stages.CollectedStage
  work : Int32
}

///|
/// Retain original declarations and selected Catalog contracts. Facts,
/// read permissions, request closure and producer obligations are not inferred.
pub fn prepare_pipeline_inputs(
  resolved : Resolved,
  max_work : Int32,
) -> Result[PipelineInputs, PipelineIssue] {
  prepare_pipeline_inputs_owned(resolved, max_work).0
}

///|
/// The SAME original registration reader, with only its newly charged work.
/// Completed resolution remains in pipeline_inputs_work but is not consumed
/// again by this observation. Failed charges are not reported as performed.
/// The result-only entrance uses this same pair, never another reader/Ref.
pub fn observe_prepare_pipeline_inputs(
  resolved : Resolved,
  max_work : Int32,
) -> (Result[PipelineInputs, PipelineIssue], Int32) {
  prepare_pipeline_inputs_owned(resolved, max_work)
}

///|
/// Additional common result/work pair only. Both entrances share this frame;
/// original arrays/carriers/input and constructor backing remain separate.
pub fn pipeline_preparation_observation_control_extent() -> @shape.CollectionConstructionExtent {
  @shape.int_work_result_pair_construction_extent()
}

///|
fn new_pipeline_preparation_work(
  inherited : Int32,
  maximum : Int32,
  remaining : Int32,
) -> Int32 {
  if inherited <= maximum {
    maximum - inherited - remaining
  } else {
    0
  }
}

///|
/// Maximum NEW registration work on this same Resolved. The original work
/// projection owns subtraction of the completed prefix; it is not recharged.
pub fn pipeline_preparation_work_bound(
  resolved : Resolved,
  maximum : Int32,
) -> Int32 {
  if maximum < 0 {
    0
  } else {
    new_pipeline_preparation_work(resolved.work, maximum, 0)
  }
}

///|
// The original ordered prefix belongs to this constructor. Semantic execution
// and its construction quotation borrow the same three costs, not a second
// Catalogue/Source reader or a new work rule.
fn pipeline_preparation_prefix_costs(
  resolved : Resolved,
  stages : Int32,
) -> Array[Int32] {
  [resolved.work, stages, resolved.entries.length()]
}

///|
fn prepare_pipeline_inputs_owned(
  resolved : Resolved,
  max_work : Int32,
) -> (Result[PipelineInputs, PipelineIssue], Int32) {
  if max_work < 0 {
    return (Err(InvalidLimits), 0)
  }
  let source = @inputs.source(resolved.owner.inputs)
  let n = @stages.stage_count(source)
  let mut remaining = max_work
  for cost in pipeline_preparation_prefix_costs(resolved, n) {
    if cost > remaining {
      return (
        Err(WorkLimit),
        new_pipeline_preparation_work(resolved.work, max_work, remaining),
      )
    }
    remaining -= cost
  }
  let stages : Array[Array[PipelineEntry]] = Array::makei(n, _ => [])
  let carriers = @environment.source_request_carriers(resolved.owner.catalog)
  for input in resolved.entries {
    let declaration = input.declaration
    if declaration.input_name.length() > remaining {
      return (
        Err(WorkLimit),
        new_pipeline_preparation_work(resolved.work, max_work, remaining),
      )
    }
    remaining -= declaration.input_name.length()
    let carrier = @environment.source_view_carrier(
      carriers,
      @environment.source_request_member(input.selected.contract),
    ).unwrap()
    stages[declaration.stage_index].push({ input, carrier, })
  }
  (
    Ok({ resolved, stages, work: max_work - remaining, }),
    new_pipeline_preparation_work(resolved.work, max_work, remaining),
  )
}

///|
pub fn pipeline_resolution(v : PipelineInputs) -> Resolved {
  v.resolved
}

///|
pub fn pipeline_catalog_references(
  v : PipelineInputs,
) -> @environment.CatalogReferences {
  request_catalog_references(v.resolved.owner.catalog)
}

///|
pub fn pipeline_environment(v : PipelineInputs) -> @environment.WireEnvironment {
  @environment.contract_registry_environment(
    @environment.catalog_registry(
      @environment.reference_contents(pipeline_catalog_references(v)),
    ),
  )
}

///|
pub fn pipeline_inputs_work(v : PipelineInputs) -> Int32 {
  v.work
}

///|
pub fn pipeline_input_count(v : PipelineInputs, stage_index : Int32) -> Int32? {
  v.stages.get(stage_index).map(xs => xs.length())
}

///|
pub fn pipeline_input_source(
  v : PipelineInputs,
  stage_index : Int32,
  index : Int32,
) -> ResolvedInput? {
  match v.stages.get(stage_index) {
    None => None
    Some(xs) => xs.get(index).map(e => e.input)
  }
}

///|
pub fn pipeline_input_at(
  v : PipelineInputs,
  stage_index : Int32,
  index : Int32,
) -> (String, @pipeline.InputContract)? {
  let xs = match v.stages.get(stage_index) {
    None => return None
    Some(xs) => xs
  }
  xs
  .get(index)
  .map(e => {
    (
      e.input.declaration.input_name,
      @pipeline.SourceViewInput(
        @stages.stage_at(@inputs.source(v.resolved.owner.inputs), stage_index).unwrap(),
        e.input.declaration.input_name,
        e.input.declaration.source,
        e.carrier,
      ),
    )
  })
}

///|
/// Require the original declaration and Catalog owner, not a same-shaped replacement
/// or unadmitted candidate-key/ranking/producer evidence.
pub fn attach_pipeline_inputs(
  inputs : PipelineInputs,
  stage : @stages.CollectedStage,
  max_work : Int32,
) -> Result[PipelineAttachment, PipelineIssue] {
  if max_work < 0 {
    return Err(InvalidLimits)
  }
  if !physical_equal(
      @inputs.source(inputs.resolved.owner.inputs),
      @stages.source(stage),
    ) {
    return Err(ForeignStage)
  }
  let index = @stages.stage_index(stage)
  let entries = inputs.stages[index]
  let pipeline = @collection.pipeline(@stages.collection(stage))
  let n = @pipeline.input_count(pipeline)
  let mut remaining = max_work
  for cost in [inputs.work, @stages.collection_work(stage), n, entries.length()] {
    if cost > remaining {
      return Err(WorkLimit)
    }
    remaining -= cost
  }
  let registered : Map[String, Int32] = Map([])
  for i in 0..<n {
    let name = @pipeline.input_at(pipeline, i).unwrap().0
    if name.length() > remaining {
      return Err(WorkLimit)
    }
    remaining -= name.length()
    registered[name] = i
  }
  for entry in entries {
    let name = entry.input.declaration.input_name
    if name.length() > remaining {
      return Err(WorkLimit)
    }
    remaining -= name.length()
    let actual = match registered.get(name) {
      None => return Err(ForeignInput(name))
      Some(i) => @pipeline.input_contract_at(pipeline, i).unwrap()
    }
    guard actual
      is @pipeline.SourceViewInput(original, declared, declaration, owner) &&
      declared == name &&
      physical_equal(
        original,
        @stages.stage_at(@stages.source(stage), index).unwrap(),
      ) &&
      @decode.tree_index(entry.input.declaration.source, declaration) ==
      @decode.tree_index(
        entry.input.declaration.source,
        entry.input.declaration.source,
      ) &&
      physical_equal(entry.carrier, owner) else {
      return Err(ForeignInput(name))
    }
  }
  Ok({ inputs, stage, work: max_work - remaining, })
}

///|
pub fn attached_pipeline_inputs(v : PipelineAttachment) -> PipelineInputs {
  v.inputs
}

///|
pub fn attached_pipeline_stage(
  v : PipelineAttachment,
) -> @stages.CollectedStage {
  v.stage
}

///|
pub fn pipeline_attachment_work(v : PipelineAttachment) -> Int32 {
  v.work
}
