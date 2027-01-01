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
    if edge.operation_input is Some((consumer, 0)) &&
      graph_task_owner(graph, edge.consumer) is Some(owner) &&
      @lower.node_at(@lower.bound_preparation(owner), consumer) is Some(node) &&
      @lower.payload(node) is @lower.Infer(_) &&
      @graph.checked_operand_provenance(graph, edge.consumer, consumer, 0)
      is Ok(provenance) &&
      provenance
      .result_imports()
      .iter()
      .any(imported => imported.receiver.consumer != edge.consumer) {
      return graph_task_count(graph)
    }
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
    @graph.graph_data_producer_target_matches(graph, edge) &&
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
    graph_task_interval(run.graph, consumer) is Some(interval) &&
    operation_input.0 >= interval.first &&
    operation_input.0 < interval.end else {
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
/// Count the distinct resident tasks of this actual Unit. Carrier splitting
/// may place several checked steps on one physical task; it is one map entry.
pub fn captured_model_unit_result_proof_task_slots(
  run : CapturedDAG,
  unit : Int32,
) -> Int32? {
  let graph = run.graph
  guard !run.stopped && graph.stage_tasks_iter_at(unit) is Some(tasks) else {
    return None
  }
  let mut previous = -1
  let mut count = 0
  for task in tasks {
    if task < previous {
      return None
    }
    if task != previous && !graph.is_capture_task(task) {
      count += 1
    }
    previous = task
  }
  Some(count)
}

///|
fn captured_model_unit_outputs_match_committed_result(
  run : CapturedDAG,
  unit : Int32,
  result : Int32,
  originals : Array[(Int32, @execution.CompletedOutput)],
) -> Bool {
  guard captured_model_unit_result_proof_task_slots(run, unit) is Some(slots) else {
    return false
  }
  captured_model_unit_outputs_fit_committed_result(
    run, unit, result, originals, slots,
  )
}

///|
// The positive entries index the supplied Model outputs. A reached Model
// boundary is negative; a reached local operation is zero. That lets the
// same bounded walk check both inputs of a JOIN without following a Model's
// own input a second time.
fn captured_model_unit_outputs_fit_committed_result(
  run : CapturedDAG,
  unit : Int32,
  result : Int32,
  originals : Array[(Int32, @execution.CompletedOutput)],
  slots : Int32,
) -> Bool {
  let graph = run.graph
  guard !run.stopped &&
    originals.length() <= slots &&
    graph_task_unit_index(graph, result) == Some(unit) &&
    run.done[result] &&
    run.lifetimes[result].live else {
    return false
  }
  let visited : Map[Int32, Int32] = Map([])
  for index, (task, _) in originals {
    guard !visited.contains(task) &&
      graph_task_unit_index(graph, task) == Some(unit) &&
      !graph.is_capture_task(task) else {
      return false
    }
    visited[task] = index + 1
  }
  let check = (task, index) => {
    let output = originals[index - 1].1
    run.done[task] &&
    run.lifetimes[task].live &&
    captured_recorded_output_matches(run, task, output) &&
    @execution.completed_output_available(output)
  }
  if visited.get(result) is Some(index) {
    guard check(result, index) else { return false }
    visited[result] = -index
  } else {
    guard visited.length() < slots else { return false }
    visited[result] = 0
    let mut found = false
    // Checked graph builders emit all edges for a consumer together in
    // increasing consumer order. Every producer precedes its consumer.
    let mut previous_consumer = @graph.graph_task_count(graph)
    for index = @graph.graph_data_count(graph) - 1
        index >= 0
        index = index - 1 {
      let edge = @graph.graph_data_at(graph, index).unwrap()
      guard edge.consumer <= previous_consumer else { return false }
      previous_consumer = edge.consumer
      if visited.get(edge.consumer) != Some(0) ||
        graph_task_unit_index(graph, edge.producer) != Some(unit) ||
        graph.is_capture_task(edge.producer) {
        continue
      }
      guard captured_completed_edge_matches(run, index) is Some(_) else {
        return false
      }
      match visited.get(edge.producer) {
        Some(origin) if origin > 0 => {
          guard check(edge.producer, origin) else { return false }
          visited[edge.producer] = -origin
          found = true
        }
        Some(_) => ()
        None => {
          guard visited.length() < slots else { return false }
          visited[edge.producer] = 0
        }
      }
    }
    if !found {
      return false
    }
  }
  for index, (task, output) in originals {
    if visited.get(task) == Some(-index - 1) &&
      (
        !run.lifetimes[task].live ||
        !captured_recorded_output_matches(run, task, output)
      ) {
      return false
    }
  }
  !run.stopped && run.lifetimes[result].live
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
  captured_completion_reaches_task(
    run,
    Map([(task, max_depth)]),
    original,
    last,
    Set([]),
    Ref(max_work),
  ) &&
  captured_recorded_output_matches(run, original, output)
}

///|
fn captured_completion_reaches_task(
  run : CapturedDAG,
  reached : Map[Int32, Int32],
  original : Int32,
  last : Int32,
  examined : Set[Int32],
  work : Ref[Int32],
) -> Bool {
  if reached.contains(original) {
    return true
  }
  for index = last; index >= 0 && work.val > 0; index = index - 1 {
    if examined.contains(index) {
      continue
    }
    work.val -= 1
    let edge = @graph.graph_data_at(run.graph, index).unwrap()
    guard reached.get(edge.consumer) is Some(remaining) &&
      remaining > 0 &&
      edge.producer >= original &&
      captured_completed_edge_matches(run, index) is Some(_) else {
      continue
    }
    if edge.producer == original {
      return true
    }
    let remaining = remaining - 1
    if reached.get(edge.producer).unwrap_or(0) < remaining {
      reached[edge.producer] = remaining
    }
  }
  false
}

///|
/// The predecessor has already committed this Result input. The consuming
/// task either owns its checked staged input or has committed it in turn.
/// The caller must still verify the exact Artifact and committed Reader.
pub fn captured_result_input_reaches_task(
  run : CapturedDAG,
  original : @graph.CheckedOperandProvenance,
  import_edge : Int32,
  consumer : Int32,
  max_depth : Int32,
  max_work : Int32,
) -> Bool {
  guard !run.stopped &&
    run.failure is None &&
    max_depth > 0 &&
    max_work > 0 &&
    original.receiving_edges(run.graph, consumer) is Some(receiving) &&
    original.result_imports().iter().any(port => port.edge_index == import_edge) &&
    captured_completed_edge_matches(run, import_edge) is Some(edge) &&
    edge.consumer < consumer &&
    run.done[edge.consumer] else {
    return false
  }
  let work = Ref(max_work)
  let reached = Map([])
  let examined = Set([])
  let mut last = -1
  for position = receiving.length() - 1; position >= 0; position = position - 1 {
    let index = receiving[position]
    guard work.val > 0 else { return false }
    work.val -= 1
    examined.insert(index)
    let original_edge = match captured_operand_state(run, consumer, index) {
      Some((edge, Prepared(read) | Loaned(read))) =>
        if captured_recorded_occurrence_matches(
            run,
            edge.producer,
            @execution.producer_read_source_occurrence(read),
          ) {
          Some(edge)
        } else {
          None
        }
      Some((edge, Committed)) =>
        captured_completed_edge_matches(run, index).filter(original => {
          original.consumer == edge.consumer
        })
      None => None
    }
    if original_edge is Some(next) && next.producer >= edge.consumer {
      reached[next.producer] = max_depth - 1
      last = Int32::max(last, index - 1)
    }
  }
  captured_completion_reaches_task(
    run,
    reached,
    edge.consumer,
    last,
    examined,
    work,
  )
}

///|
// The live branches borrow the receiving slot already owned by this Run.
// A committed branch is historical evidence only and never revives a Read.
priv enum CapturedOperandState {
  Prepared(@execution.ProducerRead)
  Loaned(@execution.ProducerRead)
  Committed
}

///|
fn captured_operand_state(
  run : CapturedDAG,
  consumer : Int32,
  index : Int32,
) -> (DataEdge, CapturedOperandState)? {
  guard !run.stopped &&
    run.failure is None &&
    captured_original_dependency_edge(run, index) is Some(edge) &&
    edge.consumer == consumer else {
    return None
  }
  if run.done[consumer] {
    return Some((edge, Committed))
  }
  guard run.lifetimes[consumer].live &&
    run.inputs[consumer].get(edge.input) is Some(Some(read)) else {
    return None
  }
  match run.running {
    Some((active, execution)) if active == consumer && !execution.disposed => {
      if execution.admitted_managed_inputs is Some(inputs) {
        guard inputs.get(edge.input) is Some(binding) &&
          @execution.managed_input_binding_has_original_reader(binding, read) else {
          return None
        }
      }
      Some((edge, Loaned(read)))
    }
    None if next_captured_task(run) == Some(consumer) =>
      Some((edge, Prepared(read)))
    _ => None
  }
}

///|
/// Match the output actually delivered to this checked operand. A completion
/// at the same Unit and Step from a separate execution cannot replace it.
pub fn captured_operand_completion_matches(
  run : CapturedDAG,
  original : @graph.CheckedOperandProvenance,
  consumer : Int32,
  output : @execution.CompletedOutput,
) -> Bool {
  guard original.operand_edge(run.graph, consumer) is Some(index) &&
    captured_operand_state(run, consumer, index) is Some((edge, state)) else {
    return false
  }
  match state {
    Prepared(read) | Loaned(read) =>
      @execution.completed_output_occurrences_same(
        @execution.completed_output_original_occurrence(output),
        @execution.producer_read_source_occurrence(read),
      )
    Committed =>
      captured_completed_edge_matches(run, index) is Some(_) &&
      captured_recorded_output_matches(run, edge.producer, output)
  }
}

///|
/// Prove consumption at an upstream receiver of this original Model output.
/// A Unit declaration or a materialized output cannot certify a read by itself.
fn captured_model_output_consumed_result_import(
  run : CapturedDAG,
  graph : CheckedDAG,
  model_task : Int32,
  output : @execution.CompletedOutput,
  import_edge : Int32,
  original_port : @ports.ResultPort,
  max_depth : Int32,
  max_work : Int32,
) -> Bool {
  guard !run.stopped &&
    run.failure is None &&
    max_depth > 0 &&
    max_work > 0 &&
    @graph.graph_has_original_task_bindings(run.graph, graph) &&
    run.done.get(model_task) == Some(true) &&
    captured_recorded_output_matches(run, model_task, output) &&
    @graph.graph_task_unit_index(run.graph, model_task) is Some(unit) &&
    @graph.graph_result_input_port(run.graph, import_edge) is Ok(Some(port)) &&
    physical_equal(port, original_port) &&
    captured_completed_edge_matches(run, import_edge) is Some(edge) &&
    edge.consumer < model_task &&
    run.done[edge.consumer] &&
    @graph.graph_task_unit_index(run.graph, edge.consumer) == Some(unit) else {
    return false
  }
  captured_completion_reaches_task(
    run,
    Map([(model_task, max_depth)]),
    edge.consumer,
    @graph.graph_data_count(run.graph) - 1,
    Set([]),
    Ref(max_work),
  )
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
