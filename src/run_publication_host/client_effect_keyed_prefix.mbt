///|
fn client_effect_keyed_composed_host_matches(
  parent : ClientEffectKeyedOriginal,
  host : @strategy.CapturedEffectRunDAG,
  sources : Array[@query.CapturedInputSource],
) -> Bool {
  let run = @strategy.captured_effect_run_dag(host)
  let graph = client_effect_program_view(parent.prepared).graph
  guard sources.length() > 1 &&
    sources.length() == @strategy.graph_captured_prefix(graph) &&
    @strategy.captured_effect_run_matches_preparation(host, run, graph) &&
    physical_equal(@strategy.captured_dag_ledger(run), parent.ledger) else {
    return false
  }
  for task, source in sources {
    if @query.captured_source_original_input_read(source) is Some(read) {
      guard @strategy.source_input_dag_retains_completed_read_at(
        run, read, task,
      ) else {
        return false
      }
    } else if !@strategy.captured_task_source_original_matches(
        run, task, source,
      ) {
      return false
    }
  }
  true
}

///|
pub fn prepare_client_effect_keyed_prefix_inputs(
  parent : ClientEffectKeyedOriginal,
  host : @strategy.CapturedEffectRunDAG,
  sequence : @execution.GeneratedSequence,
  max_entries : Int32,
  max_name_bytes : Int32,
  borrow_managed~ : @strategy.CapturedManagedRelationRead? = None,
) -> Result[
  Array[(Int32, Int32, @execution.ProducerRead)],
  ClientKeyedRequestIssue,
] {
  let keyed = parent.keyed
  let run = @strategy.captured_effect_run_dag(host)
  let graph = client_effect_program_view(parent.prepared).graph
  guard client_effect_keyed_original_available(parent) &&
    !parent.started &&
    @strategy.captured_effect_run_matches_preparation(host, run, graph) &&
    physical_equal(@strategy.captured_dag_ledger(run), parent.ledger) &&
    client_keyed_acquisition_coordinates(keyed) is Some((_, task, join)) &&
    @strategy_view.graph_keyed_effect_plan_input(graph) is Some(slot) &&
    slot.consumer == task &&
    @strategy.next_captured_task(run) == Some(task) &&
    physical_equal(@execution.generated_sequence_owner(sequence), keyed.owner) &&
    @lower.node_at(@lower.bound_preparation(keyed.owner), join) is Some(node) &&
    @lower.node_input_target(node, 0) is Some(@pipeline.Step(left)) &&
    @execution.generated_sequence_step_index_at(
      sequence,
      @execution.generated_sequence_step_count(sequence) - 1,
    ) ==
    Some(left) else {
    return Err(ForeignLeft)
  }
  let inputs = []
  for position in 0..<@execution.generated_sequence_step_count(sequence) {
    let step = @execution.generated_sequence_step_index_at(sequence, position).unwrap()
    let node = @lower.node_at(@lower.bound_preparation(keyed.owner), step).unwrap()
    for port in 0..<@lower.node_input_count(node) {
      match @lower.node_input_target(node, port) {
        Some(@pipeline.Step(previous)) if previous < step => ()
        Some(@pipeline.Input(input)) if input != slot.input => {
          let read = match
            borrow_composed_keyed_edge_input(
              host,
              task,
              input,
              max_entries,
              max_name_bytes,
              borrow_managed~,
            ) {
            Ok(value) => value
            Err(issue) => return Err(issue)
          }
          inputs.push((step, port, read))
        }
        _ => return Err(ForeignLeft)
      }
    }
  }
  guard !inputs.is_empty() && client_effect_keyed_original_available(parent) else {
    return Err(ForeignLeft)
  }
  Ok(inputs)
}

///|
pub fn prepare_client_effect_keyed_prefix_left(
  parent : ClientEffectKeyedOriginal,
  host : @strategy.CapturedEffectRunDAG,
  rows : Array[@row_host.RowCapturedInput],
  sequence : @execution.GeneratedSequence,
  inputs : Array[(Int32, Int32, @execution.ProducerRead)],
  output : @execution.CompletedOutput,
  prefix : @resources.Reservation,
  prefix_work : Int64,
  max_entries : Int32,
  max_name_bytes : Int32,
) -> Result[ClientKeyedLeftRead, ClientKeyedRequestIssue] {
  let keyed = parent.keyed
  let sources = rows.filter_map(@row_host.row_captured_input_source)
  guard sources.length() == rows.length() &&
    !parent.started &&
    prefix_work >= 0L &&
    client_effect_keyed_original_available(parent) &&
    client_effect_keyed_composed_host_matches(parent, host, sources) &&
    @resources.original_borrowed_reservation_available(
      parent.identity,
      parent.ledger,
      prefix,
    ) &&
    client_keyed_acquisition_coordinates(keyed) is Some((_, task, join)) &&
    @row_host.borrow_row_captured_input_originals(
      rows,
      parent.ledger,
      max_entries,
    )
    is Some(captures) &&
    inputs.all(input => {
      @strategy.captured_effect_keyed_prefix_input_matches(
        host,
        task,
        input.0,
        input.1,
        input.2,
      )
    }) &&
    @execution.retain_completed_segment_inputs(
      output, sequence, inputs, max_entries,
    )
    is Some(completed) &&
    @execution.bind_completed_operation_input(
      keyed.owner,
      join,
      0,
      keyed.owner,
      output,
    )
    is Ok(bound) else {
    return Err(ForeignLeft)
  }
  let read = match
    @execution.prepare_producer_read(
      keyed.owner,
      bound,
      max_entries,
      max_name_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Read(issue))
  }
  let original : ClientComposedKeyedOriginal = {
    origin: SourceEffectOrigin(parent),
    compiled: parent.compiled,
    definition: parent.definition,
    keyed,
    sources,
    captures,
    sequence,
    inputs,
    completed: Some(completed),
    direct_output: None,
    prefix: Some(prefix),
    prefix_work,
    producers: NoProducers,
    host: Some(host),
    host_sources: [],
  }
  guard client_composed_keyed_original_current(original) else {
    return Err(ForeignLeft)
  }
  Ok({
    acquisition: keyed,
    source: None,
    composed: Some(original),
    read,
    requests: 0L,
    attempts: 0L,
    request_bytes: 0L,
    response_bytes: 0L,
    decoded_bytes: 0L,
    started_ms: None,
    observed_ms: 0L,
    lookup_issue: None,
    assembly_started: false,
  })
}
