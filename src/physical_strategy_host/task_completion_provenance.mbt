///|
// The committed task certifies that every checked input was validated at
// completion. Retained imports have an output occurrence but certify no edge.
priv struct CapturedTaskCompletion {
  committed_inputs : Int32?
  original : @execution.CompletedOutputOccurrence?
}

///|
fn captured_completed_edge_matches(
  run : CapturedDAG,
  index : Int32,
) -> DataEdge? {
  let graph = run.graph
  guard @graph.graph_data_at(graph, index) is Some(edge) &&
    edge.producer >= 0 &&
    edge.producer < edge.consumer &&
    run.done[edge.producer] &&
    @graph.graph_task_target(graph, edge.producer) == Some(edge.target) &&
    (if run.running is Some((active, _)) && active == edge.consumer {
      edge.input < run.inputs[edge.consumer].length()
    } else {
      run.done[edge.consumer] &&
      run.lifetimes[edge.consumer].completion is Some(completion) &&
      completion.committed_inputs is Some(count) &&
      edge.input < count
    }) &&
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
/// Prove that the active Content input uses the exact committed Model output.
/// The live scheduler owns the receipt for each traversed producer. Visits
/// follow checked ports in reverse topological order, including both JOIN inputs.
pub fn captured_content_producer_matches_model(
  run : CapturedDAG,
  graph : CheckedDAG,
  consumer : Int32,
  step : Int32,
  producer : @execution.CompletedOutputOccurrence,
  model_task : Int32,
  model_output : @execution.CompletedOutput,
  max_depth : Int32,
  max_work : Int32,
) -> Bool {
  guard @graph.graph_has_original_task_bindings(run.graph, graph) &&
    !run.stopped &&
    run.failure is None &&
    run.running is Some((active, _)) &&
    active == consumer &&
    model_task >= 0 &&
    model_task < consumer &&
    max_depth > 0 &&
    max_work > 0 &&
    graph_task_selected_step(run.graph, consumer) == Some(step) else {
    return false
  }
  let last = @graph.graph_data_count(run.graph) - 1
  let mut work = max_work
  for index = last; index >= 0 && work > 0; index = index - 1 {
    work -= 1
    guard captured_completed_edge_matches(run, index) is Some(edge) &&
      edge.consumer == consumer &&
      edge.operation_input == Some((step, 0)) &&
      captured_recorded_occurrence_matches(run, edge.producer, producer) else {
      continue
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
