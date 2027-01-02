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
    // Only Result data edges cross Units. Their consumers can borrow a new
    // view of the producer, so retain that producer's committed occurrence.
    if graph_task_unit_index(graph, edge.producer) !=
      graph_task_unit_index(graph, edge.consumer) {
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
/// One immutable Result Reader record per checked Result edge. Each record
/// holds the slot and producer Task, the checked port, the loan token, and
/// immutable occurrences for the view and its source.
pub fn captured_result_read_history_units(
  graph : CheckedDAG,
) -> @execution.PreparationRepresentationUnits? {
  let mut ports = 0L
  for index in 0..<@graph.graph_data_count(graph) {
    match @graph.graph_result_input_port(graph, index) {
      Ok(Some(_)) => ports += 1L
      Ok(None) => ()
      Err(_) => return None
    }
  }
  Some({
    record_headers: 4L * ports,
    reference_slots: 11L * ports,
    scalar_words: 2L * ports,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  })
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
    run.done[edge.consumer] &&
    run.lifetimes[edge.consumer].completion is Some(completion) &&
    completion.committed_inputs is Some(count) &&
    edge.input < count else {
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
  let last = @graph.graph_data_count(run.graph) - 1
  let mut work = max_work
  for index = last; index >= 0 && work > 0; index = index - 1 {
    work -= 1
    guard @graph.graph_data_at(run.graph, index) is Some(checked) &&
      checked.consumer == consumer &&
      checked.operation_input == Some(operation_input) &&
      captured_operand_state(run, consumer, index) is Some((edge, state)) &&
      captured_recorded_occurrence_matches(run, edge.producer, producer) else {
      continue
    }
    guard captured_live_operand_occurrence_matches(run, edge, state, producer) else {
      return false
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
    // The carrier builder can emit an unpartitioned downstream Unit's
    // imports before it emits this Unit's split receiver edges. The reverse
    // walk is ordered by consumer within this Unit.
    let mut previous_consumer = @graph.graph_task_count(graph)
    for index = @graph.graph_data_count(graph) - 1
        index >= 0
        index = index - 1 {
      let edge = @graph.graph_data_at(graph, index).unwrap()
      if graph_task_unit_index(graph, edge.consumer) != Some(unit) {
        continue
      }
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
    guard captured_operand_state(run, consumer, index) is Some((next, state)) &&
      next.producer >= edge.consumer else {
      continue
    }
    let original_edge = match state {
      Prepared(read) | LoanedReader(read) =>
        captured_recorded_occurrence_matches(
          run,
          next.producer,
          @execution.producer_read_source_occurrence(read),
        )
      LoanedRelation(_, loan) | LoanedCarrier(loan) =>
        captured_managed_operand_loan_live(run, next, loan)
      Committed => captured_completed_edge_matches(run, index) is Some(_)
    }
    if original_edge {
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
  LoanedReader(@execution.ProducerRead)
  LoanedRelation(
    @execution.CompletedOutputOccurrence,
    @execution.ManagedInputBinding,
  )
  LoanedCarrier(@execution.ManagedInputBinding)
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
  guard run.lifetimes[consumer].live else { return None }
  let staged = run.inputs[consumer].get(edge.input).bind(read => read)
  match run.running {
    Some((active, execution)) if active == consumer && !execution.disposed => {
      guard execution.admitted_managed_inputs is Some(inputs) else {
        return staged.map(read => (edge, LoanedReader(read)))
      }
      guard inputs.get(edge.input) is Some(binding) else { return None }
      // Registration already checked this Reader against the receiving slot.
      // An installed retention observation cannot call its availability hook.
      match @execution.managed_input_binding_backing(binding) {
        @execution.OrdinaryProducer(read) =>
          if staged is Some(current) && physical_equal(read, current) {
            Some((edge, LoanedReader(read)))
          } else {
            None
          }
        @execution.ManagedRelationProducer(_, original) =>
          if captured_recorded_occurrence_matches(run, edge.producer, original) {
            Some((edge, LoanedRelation(original, binding)))
          } else {
            None
          }
        @execution.ManagedCarrierProducer(_) =>
          Some((edge, LoanedCarrier(binding)))
        @execution.SuppliedProducer(_) => None
      }
    }
    None if next_captured_task(run) == Some(consumer) =>
      staged.map(read => (edge, Prepared(read)))
    _ => None
  }
}

///|
// Only a proof that uses a managed operand observes the admitted loan's live
// capability. Recheck the active registration after its availability hook.
fn captured_managed_operand_loan_live(
  run : CapturedDAG,
  edge : DataEdge,
  loan : @execution.ManagedInputBinding,
) -> Bool {
  let consumer = edge.consumer
  guard run.running is Some((active, execution)) &&
    active == consumer &&
    execution.admitted_managed_inputs is Some(inputs) else {
    return false
  }
  run.graph.owners_at(consumer) is Some(owner) &&
  graph_task_input_origin_at(run.graph, consumer, edge.input) is Some(origin) &&
  @execution.managed_input_binding_matches_task_input(loan, owner, origin) &&
  captured_task_execution_current(run, consumer, execution) &&
  !execution.disposed &&
  run.failure is None &&
  !run.done[consumer] &&
  run.lifetimes[consumer].live &&
  execution.admitted_managed_inputs is Some(current) &&
  physical_equal(current, inputs) &&
  current.get(edge.input) is Some(binding) &&
  physical_equal(binding, loan)
}

///|
fn captured_live_operand_occurrence_matches(
  run : CapturedDAG,
  edge : DataEdge,
  state : CapturedOperandState,
  occurrence : @execution.CompletedOutputOccurrence,
) -> Bool {
  match state {
    Prepared(read) | LoanedReader(read) =>
      @execution.completed_output_occurrences_same(
        @execution.producer_read_source_occurrence(read),
        occurrence,
      )
    LoanedRelation(original, loan) =>
      @execution.completed_output_occurrences_same(original, occurrence) &&
      captured_managed_operand_loan_live(run, edge, loan)
    LoanedCarrier(_) | Committed => false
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
  match @graph.graph_result_input_port(run.graph, index) {
    Err(_) => return false
    Ok(Some(port)) =>
      return captured_result_operand_matches(
        run, edge, index, port, state, output,
      )
    Ok(None) => ()
  }
  match state {
    Committed =>
      captured_completed_edge_matches(run, index) is Some(_) &&
      captured_recorded_output_matches(run, edge.producer, output)
    _ =>
      captured_live_operand_occurrence_matches(
        run,
        edge,
        state,
        @execution.completed_output_original_occurrence(output),
      )
  }
}

///|
fn captured_result_operand_matches(
  run : CapturedDAG,
  edge : DataEdge,
  index : Int32,
  port : @ports.ResultPort,
  state : CapturedOperandState,
  output : @execution.CompletedOutput,
) -> Bool {
  guard run.lifetimes[edge.consumer].result_reads is Some(bindings) &&
    bindings.iter().find_first(entry => entry.input == edge.input)
    is Some(saved) &&
    saved.producer_task == edge.producer &&
    physical_equal(saved.port, port) &&
    @execution.completed_output_occurrence_matches_original(saved.view, output) else {
    return false
  }
  match (saved.binding, state) {
    (OrdinaryResultRead(binding), Prepared(read) | LoanedReader(read)) =>
      physical_equal(@execution.producer_read_binding_identity(read), binding) &&
      @execution.producer_read_matches_lent_output(read, output, saved.producer)
    (ManagedResultRead(binding, _), LoanedRelation(producer, loan)) =>
      @execution.managed_input_binding_has_identity(loan, binding) &&
      @execution.completed_output_occurrences_same(producer, saved.producer) &&
      captured_managed_operand_loan_live(run, edge, loan)
    (OrdinaryResultRead(_), Committed) =>
      captured_completed_edge_matches(run, index) is Some(_) &&
      @execution.completed_output_matches_lent_result(
        output,
        saved.view,
        saved.producer,
      )
    (ManagedResultRead(_, _), Committed) =>
      captured_completed_edge_matches(run, index) is Some(_) &&
      captured_recorded_occurrence_matches(run, edge.producer, saved.producer)
    _ => false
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
