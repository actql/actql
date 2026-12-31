///|
#derive(Eq, Debug)
pub(all) enum SourceAcquisitionIssue {
  InvalidLimits
  WorkLimit
  UnsupportedMode
  UnboundRequest
  MissingInput
}

///|
/// The original bounded Source input, before any authored computation. This
/// boundary does not derive the narrower scan/filter/select Query profile or
/// establish coverage, authority, resource backing or completed observation.
struct SourceAcquisition {
  owner : PipelineRequests
  pipeline : @pipeline.CheckedPipeline
  source_index : Int32
  input : @pipeline.Target
  mode : DirectMode
  request : ParameterizedRequest
  work : Int32
}

///|
/// Retain the same checked request and its actual input position. Consumers
/// may select, sort, branch or publish that input directly; none is executed
/// here. Changes/checkpoint and unbound Host requests need their own lane.
pub fn derive_source_acquisition(
  requests : PipelineRequests,
  source_index : Int32,
  max_work : Int32,
) -> Result[SourceAcquisition, SourceAcquisitionIssue] {
  if max_work < 0 {
    return Err(InvalidLimits)
  }
  if max_work == 0 {
    return Err(WorkLimit)
  }
  let mut remaining = max_work - 1
  guard pipeline_request_at(requests, source_index)
    is Some(Direct(mode, request)) else {
    return Err(UnsupportedMode)
  }
  if @environment.read_mode_kind(mode_contract(mode)) !=
    @environment.SnapshotMode ||
    !@environment.read_mode_bounded(mode_contract(mode)) ||
    mode_checkpoint(mode) is Some(_) {
    return Err(UnsupportedMode)
  }
  if request.host_bindings != 0 {
    return Err(UnboundRequest)
  }
  let pipeline = @collection.pipeline(
    @stages.collection(requests.uses.attachment.stage),
  )
  let name = declaration(mode_input(mode)).input_name
  for index in 0..<@pipeline.input_count(pipeline) {
    let (candidate, _) = @pipeline.input_at(pipeline, index).unwrap()
    // Charge both original name extents before comparing their contents.
    for cost in [1, name.length(), candidate.length()] {
      if cost > remaining {
        return Err(WorkLimit)
      }
      remaining -= cost
    }
    if candidate == name {
      return Ok({
        owner: requests,
        pipeline,
        source_index,
        input: @pipeline.Input(index),
        mode,
        request,
        work: max_work - remaining,
      })
    }
  }
  Err(MissingInput)
}

///|
pub fn source_acquisition_owner(value : SourceAcquisition) -> PipelineRequests {
  value.owner
}

///|
pub fn source_acquisition_pipeline(
  value : SourceAcquisition,
) -> @pipeline.CheckedPipeline {
  value.pipeline
}

///|
pub fn source_acquisition_source_index(value : SourceAcquisition) -> Int32 {
  value.source_index
}

///|
pub fn source_acquisition_input(value : SourceAcquisition) -> @pipeline.Target {
  value.input
}

///|
pub fn source_acquisition_mode(value : SourceAcquisition) -> DirectMode {
  value.mode
}

///|
/// This is the same bound typed request. Its existing canonical wire encoder
/// remains the only encoder, called under the receiving owner's reservation.
pub fn source_acquisition_request(
  value : SourceAcquisition,
) -> ParameterizedRequest {
  value.request
}

///|
pub fn source_acquisition_work(value : SourceAcquisition) -> Int32 {
  value.work
}

///|
/// Follow the unique consumer of a Source through its checked unary steps.
/// A shared input or an intermediate Result ends the prefix at that target.
/// This only discovers a boundary. It does not authorize moving an operation.
pub fn source_acquisition_unary_steps(
  value : SourceAcquisition,
  max_work : Int32,
) -> Result[Array[Int32], SourceAcquisitionIssue] {
  source_acquisition_unary_chain(value, max_work).map(chain => chain.steps)
}

///|
pub(all) enum SourceUnaryBoundary {
  EndOfSourceChain
  SharedSourceTarget
  SourceHostOperation
}

///|
pub struct SourceUnaryChain {
  steps : Array[Int32]
  boundary : SourceUnaryBoundary
}

///|
/// Report the reason at the exact target that stopped the unique chain.
pub fn source_acquisition_unary_chain(
  value : SourceAcquisition,
  max_work : Int32,
) -> Result[SourceUnaryChain, SourceAcquisitionIssue] {
  source_unary_chain(
    value.owner,
    value.source_index,
    value.pipeline,
    value.input,
    max_work,
  )
}

///|
fn source_unary_chain(
  requests : PipelineRequests,
  source_index : Int32,
  pipeline : @pipeline.CheckedPipeline,
  input : @pipeline.Target,
  max_work : Int32,
) -> Result[SourceUnaryChain, SourceAcquisitionIssue] {
  if max_work < 0 {
    return Err(InvalidLimits)
  }
  let uses = requests.uses
  let count = pipeline_use_count(uses, source_index).unwrap_or(0)
  if count > 1 {
    return Ok({ steps: [], boundary: SharedSourceTarget, })
  }
  guard count == 1 &&
    pipeline_use_at(uses, source_index, 0) is Some(StepInput(first, Primary)) else {
    let boundary = match pipeline_use_at(uses, source_index, 0) {
      Some(ResultInput(_)) | None => EndOfSourceChain
      _ => SourceHostOperation
    }
    return Ok({ steps: [], boundary, })
  }
  let count = @pipeline.step_count(pipeline)
  if count > max_work {
    return Err(WorkLimit)
  }
  // -1 ends the chain, -2 shares the output between consumers or a Result.
  let next = Array::make(count, -1)
  let mut remaining = max_work - count
  for i in 0..<count {
    let step = @pipeline.step_at(pipeline, i).unwrap()
    let inputs = @pipeline.input_occurrence_count(step)
    if inputs > remaining {
      return Err(WorkLimit)
    }
    remaining -= inputs
    for j in 0..<inputs {
      let input = @pipeline.input_occurrence_at(step, j).unwrap()
      if input.target is @pipeline.Step(index) {
        next[index] = if next[index] == -1 { i } else { -2 }
      }
    }
  }
  let results = @stage_results.stage_at(
    uses.results,
    @stages.stage_index(uses.attachment.stage),
  ).unwrap()
  let result_count = @results.count(results)
  if result_count > remaining {
    return Err(WorkLimit)
  }
  remaining -= result_count
  for i in 0..<result_count {
    if @results.target(@results.result_at(results, i).unwrap())
      is @pipeline.Step(index) &&
      next[index] != -1 {
      next[index] = -2
    }
  }
  let prefix = []
  let mut target = input
  let mut index = first
  while index >= 0 {
    let step = @pipeline.step_at(pipeline, index).unwrap()
    guard step.input == Some(target) &&
      @pipeline.input_occurrence_count(step) == 1 &&
      step.operation is @pipeline.Unary(operation) &&
      @relation.operation(operation) is (Select | Filter | Sort | Take) else {
      break
    }
    if remaining == 0 {
      return Err(WorkLimit)
    }
    remaining -= 1
    prefix.push(index)
    target = @pipeline.Step(index)
    index = next[index]
  }
  let boundary = if index == -2 {
    SharedSourceTarget
  } else if index >= 0 {
    SourceHostOperation
  } else {
    EndOfSourceChain
  }
  Ok({ steps: prefix, boundary, })
}
