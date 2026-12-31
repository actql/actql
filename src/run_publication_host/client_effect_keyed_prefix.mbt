///|
fn client_keyed_source_captures_match(
  run : @strategy.CapturedDAG,
  graph : @strategy.CheckedDAG,
  sources : Array[@query.CapturedInputSource],
) -> Bool {
  guard sources.length() > 1 &&
    sources.length() == @strategy.graph_captured_prefix(graph) else {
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
fn client_source_keyed_composed_prefix_current(
  original : ClientComposedKeyedOriginal,
  run : @strategy.CapturedDAG,
  lookup_index : Int32,
) -> Bool {
  let graph = @strategy.captured_dag_graph(run)
  guard graph.bound_source_decisions() is Ok(decisions) &&
    decisions.at(lookup_index) is Some(lookup) &&
    physical_equal(lookup.original, client_keyed_acquisition_check(original.keyed)) &&
    decisions.lookup_left_acquisitions(lookup_index) is Some(left) &&
    left.length() == original.sources.length() &&
    physical_equal(
      @strategy.captured_dag_ledger(run),
      client_composed_keyed_original_ledger(original),
    ) else {
    return false
  }
  for index, acquisition in left {
    guard decisions.at(acquisition) is Some(decision) else { return false }
    let source = original.sources[index]
    let matches = match decision.delivery {
      @strategy_view.Completed(port, _) =>
        @strategy.captured_task_source_matches(run, port.task, source)
      @strategy_view.Supply(ports) |
      @strategy_view.OrderedCandidate({ supply: ports, .. }) =>
        ports.any(port => {
          @strategy.captured_source_input_original_matches(
            run,
            port.consumer,
            port.input,
            source,
            after_completion=@strategy.captured_task_completed(run, port.consumer),
          )
        })
      @strategy_view.Lookup(_, _, _) => false
    }
    if !matches {
      return false
    }
  }
  client_keyed_composed_prefix_available(original, run)
}

///|
fn client_keyed_composed_prefix_available(
  original : ClientComposedKeyedOriginal,
  run : @strategy.CapturedDAG,
) -> Bool {
  client_composed_keyed_original_prefix_available(original) &&
  client_composed_keyed_original_output(original) is Some(_) &&
  @row_host.dag_row_captured_inputs_available(
    original.captures,
    @strategy.captured_dag_ledger(run),
  )
}

///|
pub fn prepare_client_effect_keyed_prefix_inputs(
  parent : ClientEffectKeyedOriginal,
  host : @strategy.CapturedEffectRunDAG,
  sequence : @execution.GeneratedSequence,
  max_entries : Int32,
  max_name_bytes : Int32,
  borrow_managed~ : @strategy.CapturedManagedRelationRead?,
) -> Result[
  Array[(Int32, Int32, @execution.ProducerRead)],
  ClientKeyedRequestIssue,
] {
  let run = @strategy.captured_effect_run_dag(host)
  let graph = client_effect_program_view(parent.prepared).graph
  let physical = @strategy.captured_dag_graph(run)
  guard client_effect_keyed_original_available(parent) &&
    !parent.started &&
    @strategy.captured_effect_run_matches_preparation(host, run, graph) &&
    (
      physical_equal(physical, graph) ||
      @strategy.source_inputs_dag_matches_original(physical, graph)
    ) &&
    @strategy_view.graph_keyed_source_plan_input(physical) is Some(slot) &&
    physical_equal(@strategy.captured_dag_ledger(run), parent.ledger) else {
    return Err(ForeignLeft)
  }
  prepare_keyed_prefix_inputs(
    parent.keyed,
    run,
    slot,
    sequence,
    max_entries,
    max_name_bytes,
    borrow_managed~,
  ).bind(inputs => {
    if client_effect_keyed_original_available(parent) {
      Ok(inputs)
    } else {
      Err(ForeignLeft)
    }
  })
}

///|
pub fn prepare_client_source_keyed_prefix_inputs(
  keyed : ClientKeyedAcquisition,
  run : @strategy.CapturedDAG,
  lookup : Int32,
  sequence : @execution.GeneratedSequence,
  max_entries : Int32,
  max_name_bytes : Int32,
  borrow_managed~ : @strategy.CapturedManagedRelationRead?,
) -> Result[
  Array[(Int32, Int32, @execution.ProducerRead)],
  ClientKeyedRequestIssue,
] {
  let graph = @strategy.captured_dag_graph(run)
  guard keyed.program is KeyedPure(prepared) &&
    @strategy_view.graph_has_original_task_bindings(graph, prepared.graph) &&
    graph.bound_source_decisions() is Ok(decisions) &&
    decisions.at(lookup) is Some(decision) &&
    physical_equal(decision.original, keyed.check) &&
    decision.delivery is @strategy_view.Lookup(slot, _, _) else {
    return Err(ForeignLeft)
  }
  prepare_keyed_prefix_inputs(
    keyed, run, slot, sequence, max_entries, max_name_bytes, borrow_managed~,
  )
}

///|
fn prepare_keyed_prefix_inputs(
  keyed : ClientKeyedAcquisition,
  run : @strategy.CapturedDAG,
  slot : @strategy_view.LocalInputSlot,
  sequence : @execution.GeneratedSequence,
  max_entries : Int32,
  max_name_bytes : Int32,
  borrow_managed~ : @strategy.CapturedManagedRelationRead?,
) -> Result[
  Array[(Int32, Int32, @execution.ProducerRead)],
  ClientKeyedRequestIssue,
] {
  let graph = @strategy.captured_dag_graph(run)
  guard client_keyed_acquisition_coordinates(keyed) is Some((_, task, join)) &&
    slot.consumer == task &&
    @strategy.graph_task_owner(graph, task) is Some(owner) &&
    physical_equal(owner, keyed.owner) &&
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
            @strategy.captured_task_input(
              run,
              task,
              max_entries,
              max_name_bytes,
              input_index=input,
              borrow_managed~,
            ) {
            Ok(value) => value
            Err(_) => return Err(ForeignLeft)
          }
          inputs.push((step, port, read))
        }
        _ => return Err(ForeignLeft)
      }
    }
  }
  guard !inputs.is_empty() else { return Err(ForeignLeft) }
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
  let run = @strategy.captured_effect_run_dag(host)
  let graph = client_effect_program_view(parent.prepared).graph
  guard !parent.started &&
    client_effect_keyed_original_available(parent) &&
    @strategy.captured_effect_run_matches_preparation(host, run, graph) &&
    @resources.original_borrowed_reservation_available(
      parent.identity,
      parent.ledger,
      prefix,
    ) else {
    return Err(ForeignLeft)
  }
  prepare_client_source_keyed_prefix_left(
    SourceEffectOrigin(parent),
    parent.compiled,
    parent.definition,
    parent.keyed,
    Some(host),
    run,
    rows,
    sequence,
    inputs,
    output,
    prefix,
    prefix_work,
    max_entries,
    max_name_bytes,
  )
}

///|
pub fn prepare_client_query_keyed_prefix_left(
  prepared : PreparedClientProgram,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  keyed : ClientKeyedAcquisition,
  run : @strategy.CapturedDAG,
  lookup_index : Int32,
  rows : Array[@row_host.RowCapturedInput],
  sequence : @execution.GeneratedSequence,
  inputs : Array[(Int32, Int32, @execution.ProducerRead)],
  output : @execution.CompletedOutput,
  prefix : @resources.Reservation,
  prefix_work : Int64,
  max_entries : Int32,
  max_name_bytes : Int32,
) -> Result[ClientKeyedLeftRead, ClientKeyedRequestIssue] {
  guard client_compiled_run_matches(compiled, prepared) &&
    check_client_compiled_run_definition(compiled, definition) is Ok(_) &&
    client_keyed_acquisition_matches_program(keyed, prepared) &&
    @resources.reservation_available(@strategy.captured_dag_ledger(run), prefix) else {
    return Err(ForeignLeft)
  }
  prepare_client_source_keyed_prefix_left(
    SourceReadOrigin(prepared, run, lookup_index),
    compiled,
    definition,
    keyed,
    None,
    run,
    rows,
    sequence,
    inputs,
    output,
    prefix,
    prefix_work,
    max_entries,
    max_name_bytes,
  )
}

///|
fn prepare_client_source_keyed_prefix_left(
  origin : ClientComposedKeyedOrigin,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  keyed : ClientKeyedAcquisition,
  host : @strategy.CapturedEffectRunDAG?,
  run : @strategy.CapturedDAG,
  rows : Array[@row_host.RowCapturedInput],
  sequence : @execution.GeneratedSequence,
  inputs : Array[(Int32, Int32, @execution.ProducerRead)],
  output : @execution.CompletedOutput,
  prefix : @resources.Reservation,
  prefix_work : Int64,
  max_entries : Int32,
  max_name_bytes : Int32,
) -> Result[ClientKeyedLeftRead, ClientKeyedRequestIssue] {
  let sources = rows.filter_map(@row_host.row_captured_input_source)
  guard sources.length() == rows.length() &&
    prefix_work >= 0L &&
    client_keyed_acquisition_coordinates(keyed) is Some((_, task, join)) &&
    @row_host.borrow_dag_row_captured_inputs(
      rows,
      @strategy.captured_dag_ledger(run),
      max_entries,
    )
    is Some(captures) &&
    inputs.all(input => {
      @strategy.captured_keyed_prefix_input_matches(
        run,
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
    origin,
    compiled,
    definition,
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
    host,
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
