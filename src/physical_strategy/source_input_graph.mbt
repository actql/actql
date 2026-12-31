///|
/// Select an original Source acquisition against the checked output demands
/// on its owning task. Only a checked capture task can deliver a Query output.
pub fn select_checked_source_acquisition_route(
  graph : CheckedDAG,
  stage : Int32,
  requests : @acquisition.PipelineRequests,
  source : Int32,
  remaining : Int32,
) -> (
  Result[
    @acquisition.SourceAcquisitionRoute,
    @acquisition.SourceAcquisitionRouteIssue,
  ],
  Int32,
) {
  guard graph.source_decisions is SourceDecisionsPending &&
    @context.program_identity_stage_requests(
      @checked.source_identity(graph.program),
      stage,
    )
    is Some(original) &&
    physical_equal(requests, original) else {
    return (
      Err(@acquisition.SourceInput(@acquisition.UnboundRequest)),
      remaining,
    )
  }
  let route = @acquisition.select_source_acquisition_route(
    requests, source, remaining,
  )
  match route {
    Ok(@acquisition.WholeInputRoute(input)) =>
      (route, remaining - @acquisition.source_acquisition_work(input))
    Ok(@acquisition.QueryRoute(query)) => {
      let remaining = remaining - @acquisition.query_acquisition_work(query)
      let capture = @acquisition.query_acquisition_capture(query)
      guard capture is @pipeline.Step(step) &&
        graph_stage_operation_task(graph, stage, step) is Some(task) else {
        return (
          Err(@acquisition.QueryShape(@acquisition.UnboundRequest)),
          remaining,
        )
      }
      if graph.data.length() > remaining {
        return (Err(@acquisition.QueryShape(@acquisition.WorkLimit)), remaining)
      }
      let remaining = remaining - graph.data.length()
      if graph.is_capture_task(task) &&
        !graph.data.any(edge => edge.producer == task && edge.target != capture) {
        return (route, remaining)
      }
      match
        @acquisition.derive_source_acquisition(requests, source, remaining) {
        Ok(input) =>
          (
            Ok(@acquisition.WholeInputRoute(input)),
            remaining - @acquisition.source_acquisition_work(input),
          )
        Err(issue) => (Err(@acquisition.SourceInput(issue)), remaining)
      }
    }
    Err(_) => (route, remaining)
  }
}

///|
/// The declaration remains in the checked Program and its adoption inventory.
/// A declaration can omit a physical read only if neither an authored use
/// nor the receiving Task's declared input contract needs it.
pub fn checked_direct_source_has_no_receiving_use(
  graph : CheckedDAG,
  check : @checked.SourceExecution,
) -> Bool {
  let subject = @checked.source_execution_subject(check)
  let identity = @checked.source_identity(graph.program)
  guard @checked.source_execution_kind(check) is @checked.CarrierResponse &&
    subject.request is @acquisition.Direct(mode, request) &&
    physical_equal(subject.owner, identity) &&
    @context.program_identity_stage_requests(identity, subject.stage)
    is Some(requests) &&
    @acquisition.pipeline_request_at(requests, subject.input)
    is Some(@acquisition.Direct(original_mode, original_request)) &&
    physical_equal(mode, original_mode) &&
    physical_equal(request, original_request) &&
    @acquisition.pipeline_use_count(
      @acquisition.pipeline_requests_uses(requests),
      subject.input,
    ) ==
    Some(0) &&
    @checked.unit_pipeline(graph.program, subject.stage) is Some(pipeline) &&
    @pipeline.lookup(
      pipeline,
      @acquisition.declaration(subject.source).input_name,
    )
    is Some(@pipeline.Input(input)) &&
    @checked.unit_input_completeness(graph.program, subject.stage, input)
    is Some({ binding: @checked.Source(original), .. }) &&
    physical_equal(original, check) &&
    graph.stage_tasks.get(subject.stage).bind(tasks => tasks.get(0))
    is Some(first) else {
    return false
  }
  // The original whole-Unit Task keeps every declared input at its
  // declaration index. Segmented Tasks use only authored operation operands.
  graph_task_input_origin_at(graph, first, input) !=
  Some(@execution.DeclaredInput(input))
}

///|
/// Bind complete Direct inputs to their original task/input coordinates. Task
/// numbering and all authored operations remain those of the checked graph.
/// A local generator can precede a receiving task without a captured prefix.
pub fn prepare_source_inputs_dag(
  original : CheckedDAG,
  acquisitions : Array[@acquisition.SourceAcquisition],
  captures~ : Array[(@acquisition.QueryAcquisition, Int32)] = [],
) -> Result[CheckedDAG, GraphIssue] {
  if !(original.source_decisions is SourceDecisionsPending) ||
    acquisitions.is_empty() {
    return Err(UnsupportedIncoming(0))
  }
  let targets = original.targets.copy()
  let supplied_slots = original.supplied_slots.copy()
  let seen = Array::make(original.captured_prefix, false)
  let identity = @checked.source_identity(original.program)
  for acquisition in acquisitions {
    let stage = @acquisition.declaration(
        @acquisition.mode_input(
          @acquisition.source_acquisition_mode(acquisition),
        ),
      ).stage_index
    guard @context.program_identity_stage_requests(identity, stage)
      is Some(requests) &&
      physical_equal(
        requests,
        @acquisition.source_acquisition_owner(acquisition),
      ) &&
      @acquisition.source_acquisition_input(acquisition)
      is @pipeline.Input(input) &&
      @checked.unit_pipeline(original.program, stage) is Some(pipeline) &&
      physical_equal(
        @acquisition.source_acquisition_pipeline(acquisition),
        pipeline,
      ) else {
      return Err(UnsupportedIncoming(stage))
    }
    let ports = stage_declared_source_ports(original, stage, input)
    if ports.is_empty() {
      return Err(UnsupportedIncoming(stage))
    }
    for port in ports {
      let task = port.consumer
      if supplied_slots.any(slot => {
          slot.consumer == task && slot.input == port.input
        }) ||
        original.data.any(edge => {
          edge.consumer == task && edge.input == port.input
        }) {
        return Err(UnsupportedIncoming(stage))
      }
      if task < original.captured_prefix {
        guard source_input_reactivated_task_target(original, task)
          is Some(target) else {
          return Err(UnsupportedIncoming(stage))
        }
        seen[task] = true
        targets[task] = Some(target)
      }
      supplied_slots.push(port)
    }
  }
  // Only a Query from this very checked Stage may discharge an unsupplied
  // acquisition task. A supplied Input never completes the receiving task.
  let mut capture_end = 0
  for (query, stage) in captures {
    guard @context.program_identity_stage_requests(identity, stage)
      is Some(requests) &&
      physical_equal(requests, @acquisition.query_acquisition_owner(query)) &&
      @acquisition.query_acquisition_capture(query) is @pipeline.Step(step) &&
      graph_stage_operation_task(original, stage, step) is Some(task) &&
      task >= capture_end &&
      task < original.captured_prefix &&
      !seen[task] &&
      physical_equal(
        @acquisition.query_acquisition_pipeline(query),
        @lower.pipeline(@lower.bound_preparation(original.owners[task])),
      ) else {
      return Err(UnsupportedIncoming(stage))
    }
    seen[task] = true
    capture_end = task + 1
  }
  if seen.any(value => !value) {
    return Err(UnsupportedIncoming(0))
  }
  Ok({
    ..original,
    captured_prefix: capture_end,
    targets,
    supplied_slots,
    source_decisions: SourceDecisionsUnboundProjection,
  })
}

///|
// A segmented captured prefix already targets its last physical operation.
// Whole Source acquisition only supplies its input and keeps that target.
fn source_input_reactivated_task_target(
  original : CheckedDAG,
  task : Int32,
) -> @pipeline.Target? {
  match original.targets[task] {
    Some(_) as target => target
    None =>
      @lower.preparation_output_target(
        @lower.bound_preparation(original.owners[task]),
      )
  }
}

///|
/// Compare the exact checked tasks and ports across execution views. Supplied
/// input loans and reactivated Source targets are checked at their own use.
pub fn graph_has_original_task_bindings(
  graph : CheckedDAG,
  original : CheckedDAG,
) -> Bool {
  physical_equal(graph.program, original.program) &&
  physical_equal(graph.owners, original.owners) &&
  physical_equal(graph.original_tasks, original.original_tasks) &&
  physical_equal(graph.stage_tasks, original.stage_tasks) &&
  physical_equal(graph.task_intervals, original.task_intervals) &&
  physical_equal(graph.input_layouts, original.input_layouts) &&
  physical_equal(graph.task_outputs, original.task_outputs) &&
  physical_equal(graph.data, original.data) &&
  physical_equal(graph.control, original.control) &&
  physical_equal(graph.task_inputs, original.task_inputs) &&
  physical_equal(graph.operations, original.operations) &&
  physical_equal(graph.numeric, original.numeric) &&
  physical_equal(graph.results, original.results) &&
  graph.original_task_count == original.original_task_count &&
  graph.targets.length() == original.targets.length()
}

///|
/// This private physical view preserves all checked task/operation identities.
pub fn source_inputs_dag_matches_original(
  graph : CheckedDAG,
  original : CheckedDAG,
) -> Bool {
  if !(graph.captured_prefix <= original.captured_prefix &&
    graph.source_free_root == original.source_free_root &&
    graph_has_original_task_bindings(graph, original) &&
    (
      (
        graph.source_decisions is SourceDecisionsReady(_) &&
        physical_equal(graph.supplied_slots, original.supplied_slots)
      ) ||
      graph.supplied_slots_count() > original.supplied_slots_count()
    )) {
    return false
  }
  if original.bound_source_decisions() is Ok(expected) {
    guard graph.bound_source_decisions() is Ok(actual) &&
      physical_equal(expected, actual) else {
      return false
    }
  }
  for task in 0..<original.targets.length() {
    let expected = if task < original.captured_prefix &&
      !graph.is_capture_task(task) {
      source_input_reactivated_task_target(original, task)
    } else {
      graph_task_target(original, task)
    }
    if graph_task_target(graph, task) != expected {
      return false
    }
  }
  true
}
