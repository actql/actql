///|
// The committed task certifies that every checked input was validated at
// completion. Retained imports have an output occurrence but certify no edge.
priv struct CapturedTaskCompletion {
  committed_inputs : Int32?
  original : @execution.CompletedOutputOccurrence?
}

///|
/// Select the checked tasks whose completion receipts can be used after a
/// producer is reclaimed. The count also sizes the owning control quote.
pub fn captured_task_completion_history_count(graph : CheckedDAG) -> Int32 {
  if graph_program_has_effects(graph) {
    return graph_task_count(graph)
  }
  for edge in graph.data_iter() {
    guard edge.target is @pipeline.Step(step) &&
      graph_task_owner(graph, edge.producer) is Some(owner) &&
      @lower.node_at(@lower.bound_preparation(owner), step) is Some(node) else {
      continue
    }
    if @lower.payload(node) is @lower.Infer(_) {
      return graph_task_count(graph)
    }
  }
  0
}

///|
let pending_captured_task_completion : CapturedTaskCompletion = {
  committed_inputs: None,
  original: None,
}

///|
fn captured_completed_edge_matches(
  run : CapturedDAG,
  index : Int32,
) -> DataEdge? {
  guard captured_original_dependency_edge(run, index) is Some(edge) &&
    (if run.running is Some((active, _)) && active == edge.consumer {
      edge.input < run.inputs[edge.consumer].length()
    } else {
      run.done[edge.consumer] &&
      run.lifetimes[edge.consumer].completion is Some(completion) &&
      completion.committed_inputs is Some(count) &&
      edge.input < count
    }) else {
    return None
  }
  Some(edge)
}

///|
fn captured_original_dependency_edge(
  run : CapturedDAG,
  index : Int32,
) -> DataEdge? {
  let graph = run.graph
  guard @graph.graph_data_at(graph, index) is Some(edge) &&
    edge.producer >= 0 &&
    edge.producer < edge.consumer &&
    run.done[edge.producer] &&
    @graph.graph_task_target(graph, edge.producer) == Some(edge.target) &&
    edge.input >= 0 else {
    return None
  }
  if @graph.graph_task_unit_index(graph, edge.producer) ==
    @graph.graph_task_unit_index(graph, edge.consumer) {
    return Some(edge)
  }
  guard @graph.graph_result_input_port(graph, index) is Ok(Some(port)) &&
    @ports.port_target(port) == edge.target else {
    return None
  }
  Some(edge)
}

///|
/// Prove that a receiving operation uses the exact committed Model output.
/// Before activation this requires a read already lent by this same DAG.
/// The upstream walk follows only checked committed edges, including both JOIN inputs.
pub fn captured_operation_input_matches_model(
  run : CapturedDAG,
  graph : CheckedDAG,
  consumer : Int32,
  operation_input : (Int32, Int32),
  producer : @execution.CompletedOutputOccurrence,
  model_task : Int32,
  model_output : @execution.CompletedOutput,
  max_depth : Int32,
  max_work : Int32,
) -> Bool {
  guard @graph.graph_has_original_task_bindings(run.graph, graph) &&
    !run.stopped &&
    run.failure is None &&
    model_task >= 0 &&
    model_task < consumer &&
    max_depth > 0 &&
    max_work > 0 &&
    graph_task_selected_step(run.graph, consumer) == Some(operation_input.0) else {
    return false
  }
  let active = match run.running {
    Some((task, _)) if task == consumer => true
    None if next_captured_task(run) == Some(consumer) => false
    _ => return false
  }
  let last = @graph.graph_data_count(run.graph) - 1
  let mut work = max_work
  for index = last; index >= 0 && work > 0; index = index - 1 {
    work -= 1
    guard captured_original_dependency_edge(run, index) is Some(edge) &&
      edge.consumer == consumer &&
      edge.operation_input == Some(operation_input) &&
      run.inputs[consumer].get(edge.input) is Some(lent) &&
      captured_recorded_occurrence_matches(run, edge.producer, producer) else {
      continue
    }
    if !active {
      guard lent is Some(read) &&
        @execution.completed_output_occurrences_same(
          @execution.producer_read_source_occurrence(read),
          producer,
        ) else {
        return false
      }
    }
    return captured_completion_derives_from(
      run,
      edge.producer,
      model_task,
      model_output,
      index - 1,
      max_depth - 1,
      work,
    )
  }
  false
}

///|
fn captured_completion_derives_from(
  run : CapturedDAG,
  task : Int32,
  original : Int32,
  output : @execution.CompletedOutput,
  last : Int32,
  max_depth : Int32,
  max_work : Int32,
) -> Bool {
  if task == original {
    return captured_recorded_output_matches(run, original, output)
  }
  let reached : Map[Int32, Int32] = Map([(task, max_depth)])
  let mut work = max_work
  for index = last; index >= 0 && work > 0; index = index - 1 {
    work -= 1
    let edge = @graph.graph_data_at(run.graph, index).unwrap()
    guard reached.get(edge.consumer) is Some(remaining) &&
      remaining > 0 &&
      edge.producer >= original &&
      captured_completed_edge_matches(run, index) is Some(_) else {
      continue
    }
    if edge.producer == original {
      return captured_recorded_output_matches(run, original, output)
    }
    let remaining = remaining - 1
    if reached.get(edge.producer).unwrap_or(0) < remaining {
      reached[edge.producer] = remaining
    }
  }
  false
}

///|
fn captured_recorded_output_matches(
  run : CapturedDAG,
  task : Int32,
  output : @execution.CompletedOutput,
) -> Bool {
  captured_recorded_occurrence_matches(
    run,
    task,
    @execution.completed_output_original_occurrence(output),
  )
}

///|
fn captured_recorded_occurrence_matches(
  run : CapturedDAG,
  task : Int32,
  actual : @execution.CompletedOutputOccurrence,
) -> Bool {
  run.lifetimes[task].completion is Some(record) &&
  record.original is Some(occurrence) &&
  @execution.completed_output_occurrences_same(occurrence, actual)
}
