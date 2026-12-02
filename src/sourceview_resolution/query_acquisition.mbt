///|
#derive(Eq, Debug)
pub(all) enum QueryAcquisitionIssue {
  InvalidLimits
  WorkLimit
  UnsupportedShape
  UnboundRequest
}

///|
/// A semantic scan/filter/select boundary, never a backend completion claim.
struct QueryAcquisition {
  owner : PipelineRequests
  pipeline : @pipeline.CheckedPipeline
  source_index : Int32
  input : @pipeline.Target
  filter_index : Int32
  select_index : Int32
  filter : @relation.CheckedOperation
  select : @relation.CheckedOperation
  query_time_required : Bool
  query_time : @publication.QueryEvaluationTime?
  work : Int32
}

///|
/// Derive an exclusive scan -> filter -> select chain. Shared source or filter
/// outputs are deliberately outside this increment; consumers of select remain
/// outside capture. No registry, placement, cost or future observation is input.
pub fn derive_query_acquisition(
  requests : PipelineRequests,
  source_index : Int32,
  max_work : Int32,
) -> Result[QueryAcquisition, QueryAcquisitionIssue] {
  derive_query_acquisition_context(
    requests,
    source_index,
    max_work,
    None,
    false,
  )
}

///|
/// Structural compilation retains the declared dependency without reading a
/// clock or discharging it. Physical material admission still refuses it.
pub fn derive_query_acquisition_shape(
  requests : PipelineRequests,
  source_index : Int32,
  max_work : Int32,
) -> Result[QueryAcquisition, QueryAcquisitionIssue] {
  derive_query_acquisition_context(requests, source_index, max_work, None, true)
}

///|
/// The enclosing checked Program/Run owner must bind this same original to
/// its request before calling. This entry accepts no Timestamp or clock port.
pub fn derive_query_acquisition_with_query_time(
  requests : PipelineRequests,
  source_index : Int32,
  max_work : Int32,
  query_time : @publication.QueryEvaluationTime,
) -> Result[QueryAcquisition, QueryAcquisitionIssue] {
  derive_query_acquisition_context(
    requests,
    source_index,
    max_work,
    Some(query_time),
    false,
  )
}

///|
fn derive_query_acquisition_context(
  requests : PipelineRequests,
  source_index : Int32,
  max_work : Int32,
  query_time : @publication.QueryEvaluationTime?,
  structural : Bool,
) -> Result[QueryAcquisition, QueryAcquisitionIssue] {
  match
    inspect_query_acquisition_context(
      requests, source_index, max_work, query_time, structural,
    ) {
    Ok(Some(value)) => Ok(value)
    Ok(None) => Err(UnsupportedShape)
    Err(issue) => Err(issue)
  }
}

///|
fn inspect_query_acquisition_context(
  requests : PipelineRequests,
  source_index : Int32,
  max_work : Int32,
  query_time : @publication.QueryEvaluationTime?,
  structural : Bool,
  remaining_out~ : Ref[Int32]? = None,
) -> Result[QueryAcquisition?, QueryAcquisitionIssue] {
  if max_work < 0 {
    return Err(InvalidLimits)
  }
  let mut remaining = max_work
  if remaining == 0 {
    return Err(WorkLimit)
  }
  remaining -= 1
  guard pipeline_request_at(requests, source_index)
    is Some(Direct(mode, request)) else {
    if remaining_out is Some(output) {
      output.val = remaining
    }
    return Ok(None)
  }
  // A finite snapshot read mode is not a requirement for snapshot isolation or
  // a provider snapshot token. Changes/checkpoint semantics are outside scope.
  if @environment.read_mode_kind(mode_contract(mode)) !=
    @environment.SnapshotMode ||
    mode_checkpoint(mode) is Some(_) {
    if remaining_out is Some(output) {
      output.val = remaining
    }
    return Ok(None)
  }
  if request.host_bindings != 0 {
    return Err(UnboundRequest)
  }
  let uses = requests.uses
  guard pipeline_use_count(uses, source_index) == Some(1) &&
    pipeline_use_at(uses, source_index, 0) is Some(StepInput(filter_index, _)) else {
    if remaining_out is Some(output) {
      output.val = remaining
    }
    return Ok(None)
  }
  let stage = uses.attachment.stage
  let pipeline = @collection.pipeline(@stages.collection(stage))
  guard @pipeline.step_at(pipeline, filter_index) is Some(filter_step) &&
    filter_step.input is Some(input) &&
    input is @pipeline.Input(_) &&
    filter_step.operation is @pipeline.Unary(filter) &&
    @relation.operation(filter) == @relation.Filter else {
    if remaining_out is Some(output) {
      output.val = remaining
    }
    return Ok(None)
  }
  let mut selection : (Int32, @relation.CheckedOperation)? = None
  // Inspect every edge, including off-chain consumers, before allocating a unit.
  for i in 0..<@pipeline.step_count(pipeline) {
    if remaining == 0 {
      return Err(WorkLimit)
    }
    remaining -= 1
    let step = @pipeline.step_at(pipeline, i).unwrap()
    for j in 0..<@pipeline.input_occurrence_count(step) {
      if remaining == 0 {
        return Err(WorkLimit)
      }
      remaining -= 1
      let edge = @pipeline.input_occurrence_at(step, j).unwrap()
      if edge.target == @pipeline.Step(filter_index) {
        guard selection is None &&
          step.operation is @pipeline.Unary(select) &&
          @relation.operation(select) == @relation.Select else {
          if remaining_out is Some(output) {
            output.val = remaining
          }
          return Ok(None)
        }
        selection = Some((i, select))
      }
    }
  }
  let results = @stage_results.stage_at(
    uses.results,
    @stages.stage_index(stage),
  ).unwrap()
  for i in 0..<@results.count(results) {
    if remaining == 0 {
      return Err(WorkLimit)
    }
    remaining -= 1
    if @results.target(@results.result_at(results, i).unwrap()) ==
      @pipeline.Step(filter_index) {
      if remaining_out is Some(output) {
        output.val = remaining
      }
      return Ok(None)
    }
  }
  guard selection is Some((select_index, select)) else {
    if remaining_out is Some(output) {
      output.val = remaining
    }
    return Ok(None)
  }
  let mut query_time_required = false
  for operation in [filter, select] {
    for index in 0..<@relation.binding_count(operation) {
      if remaining == 0 {
        return Err(WorkLimit)
      }
      remaining -= 1
      guard @relation.binding_expression_at(operation, index)
        is Some(expression) else {
        return Err(UnsupportedShape)
      }
      query_time_required = query_time_required ||
        @typing.requires_query_time(expression)
    }
  }
  if query_time_required && query_time is None && !structural {
    return Err(UnboundRequest)
  }
  Ok(
    Some({
      owner: requests,
      pipeline,
      source_index,
      input,
      filter_index,
      select_index,
      filter,
      select,
      query_time_required,
      query_time,
      work: max_work - remaining,
    }),
  )
}

///|
pub fn query_acquisition_query_time_required(value : QueryAcquisition) -> Bool {
  value.query_time_required
}

///|
pub fn query_acquisition_query_time(
  value : QueryAcquisition,
) -> @publication.QueryEvaluationTime? {
  value.query_time
}

///|
pub fn query_acquisition_owner(v : QueryAcquisition) -> PipelineRequests {
  v.owner
}

///|
pub fn query_acquisition_pipeline(
  v : QueryAcquisition,
) -> @pipeline.CheckedPipeline {
  v.pipeline
}

///|
pub fn query_acquisition_source_index(v : QueryAcquisition) -> Int32 {
  v.source_index
}

///|
pub fn query_acquisition_input(v : QueryAcquisition) -> @pipeline.Target {
  v.input
}

///|
/// The completed select output, not the provider response, is the capture port.
pub fn query_acquisition_capture(v : QueryAcquisition) -> @pipeline.Target {
  @pipeline.Step(v.select_index)
}

///|
pub fn query_acquisition_filter_index(v : QueryAcquisition) -> Int32 {
  v.filter_index
}

///|
pub fn query_acquisition_filter(
  v : QueryAcquisition,
) -> @relation.CheckedOperation {
  v.filter
}

///|
pub fn query_acquisition_select(
  v : QueryAcquisition,
) -> @relation.CheckedOperation {
  v.select
}

///|
pub fn query_acquisition_work(v : QueryAcquisition) -> Int32 {
  v.work
}

///|
/// These obligations are retained, not discharged by deriving the boundary.
#derive(Eq, Debug)
pub(all) enum QueryAcquisitionRequirement {
  SourceAuthorityAndPolicy
  WholeScanAdmission
  CheckedExpressionDemand
  OutputContract
  LogicalLimits
  PhysicalLimits
  CompleteSourceCoverage
  ImmutableProcessCapture
}

///|
pub fn query_acquisition_requirement_count(_v : QueryAcquisition) -> Int32 {
  8
}

///|
pub fn query_acquisition_requirement_at(
  _v : QueryAcquisition,
  index : Int32,
) -> QueryAcquisitionRequirement? {
  match index {
    0 => Some(SourceAuthorityAndPolicy)
    1 => Some(WholeScanAdmission)
    2 => Some(CheckedExpressionDemand)
    3 => Some(OutputContract)
    4 => Some(LogicalLimits)
    5 => Some(PhysicalLimits)
    6 => Some(CompleteSourceCoverage)
    7 => Some(ImmutableProcessCapture)
    _ => None
  }
}

///|
pub fn query_acquisition_contract_cid() -> String {
  "sha256:160f77d834848dcfe4249f6b204d915ce21275c78b7f7042edba8d0b4bd2156f"
}
