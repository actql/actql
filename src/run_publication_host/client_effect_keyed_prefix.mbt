///|
pub fn bound_client_keyed_source_port(
  keyed : ClientKeyedAcquisition,
  graph : @strategy_view.CheckedDAG,
) -> (Int32, @strategy_view.LocalInputSlot, @strategy_view.BoundSourceDecisions)? {
  guard client_keyed_acquisition_coordinates(keyed) is Some((_, task, _)) &&
    graph.bound_source_decisions() is Ok(decisions) else {
    return None
  }
  for
    (index, slot) in @strategy_view.graph_bound_source_lookup_ports(graph, task) {
    if decisions.at(index) is Some(decision) &&
      physical_equal(decision.original, keyed.check) {
      return Some((index, slot, decisions))
    }
  }
  None
}

///|
fn client_source_keyed_composed_prefix_current(
  original : ClientComposedKeyedOriginal,
  run : @strategy.CapturedDAG,
) -> Bool {
  guard bound_client_keyed_source_port(
      original.keyed,
      @strategy.captured_dag_graph(run),
    )
    is Some((lookup_index, _, decisions)) &&
    decisions.lookup_left_acquisitions(lookup_index) is Some(left) &&
    physical_equal(
      @strategy.captured_dag_ledger(run),
      client_composed_keyed_original_ledger(original),
    ) else {
    return false
  }
  if original.sources.length() != left.length() ||
    original.sources.length() !=
    @row_host.row_captured_inputs_count(original.captures) {
    return false
  }
  if original.origin is SourceReadOrigin(_, saved_run, saved_index, _) &&
    (!physical_equal(saved_run, run) || saved_index != lookup_index) {
    return false
  }
  for rank, acquisition in left {
    guard decisions.at(acquisition) is Some(decision) &&
      original.sources.get(rank) is Some(source) else {
      return false
    }
    if !client_bound_direct_source_matches(run, decision, source) {
      return false
    }
  }
  client_keyed_composed_prefix_available(original, run)
}

///|
// Both Lookup custody checks use the receiver slots from the bound delivery.
// The declared Source index and the downstream Model task are separate.
fn client_bound_direct_source_matches(
  run : @strategy.CapturedDAG,
  decision : @strategy_view.SourceDecision,
  source : @query.CapturedInputSource,
) -> Bool {
  match decision.delivery {
    @strategy_view.Completed(port, _) =>
      @strategy.captured_task_source_matches(run, port.task, source)
    @strategy_view.Supply(ports)
    | @strategy_view.OrderedCandidate({ supply: ports, .. }) =>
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
/// Borrow the checked left port and its original Direct lineage while the
/// receiving Effect Task waits for its bound Lookup.
pub fn prepare_client_effect_bound_keyed_left(
  parent : ClientEffectKeyedOriginal,
  host : @strategy.CapturedEffectRunDAG,
  captures : @row_host.RowCapturedInputs,
  sequence : @execution.GeneratedSequence,
  max_entries : Int32,
  max_name_bytes : Int32,
  borrow_managed : @strategy.CapturedManagedRelationRead?,
) -> Result[ClientKeyedLeftRead, ClientKeyedRequestIssue] {
  let run = @strategy.captured_effect_run_dag(host)
  let graph = client_effect_program_view(parent.prepared).graph
  guard client_effect_keyed_original_available(parent) &&
    !parent.started &&
    @strategy.captured_effect_run_matches_preparation(host, run, graph) &&
    bound_client_keyed_source_port(
      parent.keyed,
      @strategy.captured_dag_graph(run),
    )
    is Some((lookup, _, decisions)) &&
    decisions.lookup_left_acquisitions(lookup) is Some(left) &&
    physical_equal(@strategy.captured_dag_ledger(run), parent.ledger) else {
    return Err(ForeignLeft)
  }
  let count = @row_host.row_captured_inputs_count(captures)
  guard count == left.length() else { return Err(ForeignLeft) }
  let sources = Array(capacity=count)
  for index in 0..<count {
    guard @row_host.row_captured_inputs_source_at(captures, index)
      is Some(source) else {
      return Err(ForeignLeft)
    }
    sources.push(source)
  }
  prepare_bound_client_keyed_left(
    SourceEffectOrigin(parent),
    parent.compiled,
    parent.definition,
    parent.keyed,
    captures,
    sources,
    [],
    run,
    Some(host),
    slot => {
      guard decisions.direct_entry(slot) is Ok((acquisition, _)) else {
        return None
      }
      for rank, candidate in left {
        if candidate == acquisition {
          return sources.get(rank)
        }
      }
      None
    },
    sequence,
    max_entries,
    max_name_bytes,
    borrow_managed,
  )
}

///|
/// Lend the checked left port to the Pure Lookup on its original bound Run.
/// The captured task table owns computed predecessors through Lookup return.
pub fn prepare_client_query_bound_keyed_left(
  prepared : PreparedClientProgram,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  keyed : ClientKeyedAcquisition,
  run : @strategy.CapturedDAG,
  lookup_index : Int32,
  rows : Array[@row_host.RowCapturedInput],
  source_at : (Int32) -> @query.CapturedInputSource?,
  sequence : @execution.GeneratedSequence,
  max_entries : Int32,
  max_name_bytes : Int32,
  borrow_managed : @strategy.CapturedManagedRelationRead,
) -> Result[ClientKeyedLeftRead, ClientKeyedRequestIssue] {
  let graph = @strategy.captured_dag_graph(run)
  let ledger = @strategy.captured_dag_ledger(run)
  guard client_compiled_run_matches(compiled, prepared) &&
    check_client_compiled_run_definition(compiled, definition) is Ok(_) &&
    client_keyed_acquisition_matches_program(keyed, prepared) &&
    @strategy_view.graph_has_original_task_bindings(graph, prepared.graph) &&
    bound_client_keyed_source_port(keyed, graph) is Some((selected, _, _)) &&
    selected == lookup_index &&
    @row_host.borrow_dag_row_captured_inputs(rows, ledger, max_entries)
    is Some(captures) else {
    return Err(ForeignLeft)
  }
  let sources = rows.filter_map(@row_host.row_captured_input_source)
  guard sources.length() == rows.length() else { return Err(ForeignLeft) }
  guard compiled.compilation is Tasks(compilation) else {
    return Err(ForeignLeft)
  }
  let mut model = None
  for plan in compilation.infers {
    if client_infer_plan_native_keyed_acquisition(plan) is Some(acquisition) &&
      physical_equal(acquisition, keyed) {
      guard model is None else { return Err(ForeignLeft) }
      model = Some(plan)
    }
  }
  prepare_bound_client_keyed_left(
    SourceReadOrigin(prepared, run, lookup_index, model),
    compiled,
    definition,
    keyed,
    captures,
    sources,
    [],
    run,
    None,
    source_at,
    sequence,
    max_entries,
    max_name_bytes,
    Some(borrow_managed),
  )
}
