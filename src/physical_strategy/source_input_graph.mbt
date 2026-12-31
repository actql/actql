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
/// Physical view of the same checked computation after whole Source input
/// acquisition. The original root still executes all authored operations;
/// no capture Step or completed task is fabricated. The initial implementation
/// accepts one original direct Source input, independently of Query shape.
pub fn prepare_source_input_dag(
  original : CheckedDAG,
  acquisition : @acquisition.SourceAcquisition,
) -> Result[CheckedDAG, GraphIssue] {
  guard original.source_decisions is SourceDecisionsPending &&
    original.captured_prefix == 1 &&
    !original.source_free_root &&
    !original.owners.is_empty() &&
    original.original_tasks[0] == 0 &&
    original.stage_tasks[0] == [0] &&
    original.task_extents[0] is Stage &&
    original.input_counts[0] == 1 &&
    @acquisition.source_acquisition_input(acquisition) is @pipeline.Input(0) &&
    physical_equal(
      @acquisition.source_acquisition_pipeline(acquisition),
      @lower.pipeline(@lower.bound_preparation(original.owners[0])),
    ) &&
    @context.program_identity_stage_requests(
      @checked.source_identity(original.program),
      0,
    )
    is Some(requests) &&
    physical_equal(requests, @acquisition.source_acquisition_owner(acquisition)) &&
    @acquisition.pipeline_requests_count(requests) == 1 &&
    @acquisition.source_acquisition_source_index(acquisition) == 0 &&
    !original.data.any(edge => edge.consumer == 0) &&
    !original.supplied_slots.any(slot => slot.consumer == 0) else {
    return Err(UnsupportedIncoming(0))
  }
  guard @lower.preparation_output_target(
      @lower.bound_preparation(original.owners[0]),
    )
    is Some(target) else {
    return Err(UnsupportedIncoming(0))
  }
  let targets = original.targets.copy()
  targets[0] = Some(target)
  let supplied_slots = original.supplied_slots.copy()
  supplied_slots.push({
    consumer: 0,
    input: 0,
    source_input: 0,
    operation_input: None,
  })
  let graph = { ..original, captured_prefix: 0, targets, supplied_slots, }
  if !graph_ordered_inputs_complete(graph) {
    return Err(UnsupportedIncoming(0))
  }
  Ok(graph)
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
      graph_stage_operation_task(original, stage, 0) is Some(task) &&
      task >= 0 &&
      task < original.owners.length() &&
      physical_equal(
        @acquisition.source_acquisition_pipeline(acquisition),
        @lower.pipeline(@lower.bound_preparation(original.owners[task])),
      ) &&
      !(original.task_extents[task] is Step(_)) &&
      !supplied_slots.any(slot => slot.consumer == task && slot.input == input) &&
      !original.data.any(edge => edge.consumer == task && edge.input == input) else {
      return Err(UnsupportedIncoming(stage))
    }
    if task < original.captured_prefix {
      guard source_input_reactivated_task_target(original, task) is Some(target) else {
        return Err(UnsupportedIncoming(stage))
      }
      seen[task] = true
      targets[task] = Some(target)
    } else {
      // A later Source occurrence supplies its actual receiving port. It may
      // not widen a selected task target or manufacture an earlier completion.
      guard @lower.preparation_output_target(
          @lower.bound_preparation(original.owners[task]),
        )
        is Some(target) &&
        original.targets[task] == Some(target) else {
        return Err(UnsupportedIncoming(stage))
      }
    }
    supplied_slots.push({
      consumer: task,
      input,
      source_input: input,
      operation_input: None,
    })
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
  Ok({ ..original, captured_prefix: capture_end, targets, supplied_slots, })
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
  physical_equal(graph.task_extents, original.task_extents) &&
  physical_equal(graph.data, original.data) &&
  physical_equal(graph.control, original.control) &&
  physical_equal(graph.input_counts, original.input_counts) &&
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
    graph.supplied_slots.length() > original.supplied_slots.length()) {
    return false
  }
  for task in 0..<original.targets.length() {
    let expected = if task < original.captured_prefix &&
      !graph.is_capture_task(task) {
      source_input_reactivated_task_target(original, task)
    } else {
      original.targets[task]
    }
    if graph.targets[task] != expected {
      return false
    }
  }
  true
}
