///|
/// Variable collection storage retained by the pure compiler measurement.
/// Counts come from the SAME checked task/Result/publication inventory, never
/// codec maxima or completed output. Repeated port/claim occurrences remain
/// distinct bounds; witness deduplication may retain fewer bodies. This does
/// not cover nested lowering/Carrier helper scratch, work or physical supply.
pub fn prepared_client_pure_measurement_storage(
  value : PreparedClientProgram,
  limits : ClientPureCompilationLimits,
) -> Result[
  @execution.PreparationRepresentationUnits,
  ClientValuesExecutablePlanIssue,
] {
  if !client_pure_compilation_limits_valid(
      limits.max_facts,
      limits.max_witnesses,
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
    ) {
    return Err(InvalidLimits)
  }
  match client_pure_measurement_storage_owned(value, [], NoCompilerContent) {
    Some(units) => Ok(units)
    None => Err(Encoding)
  }
}

///|
/// Actual composed inventory storage before its measurement arrays exist.
/// Component trees are borrowed and remain separately backed by their owner.
pub fn prepared_client_model_measurement_storage(
  value : PreparedClientProgram,
  components : Array[ClientInferPlanGraph],
  limits : ClientPureCompilationLimits,
) -> Result[
  @execution.PreparationRepresentationUnits,
  ClientValuesExecutablePlanIssue,
] {
  if !client_pure_compilation_limits_valid(
      limits.max_facts,
      limits.max_witnesses,
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
    ) {
    return Err(InvalidLimits)
  }
  let content = match
    select_client_terminal_model_content_output(value, components, None) {
    Ok(content) => content
    Err(issue) => return Err(TaskGraph(issue))
  }
  match client_pure_measurement_storage_owned(value, components, content) {
    Some(units) => Ok(units)
    None => Err(Encoding)
  }
}

///|
fn client_pure_compilation_limits_valid(
  max_facts : Int32,
  max_witnesses : Int32,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Bool {
  max_facts > 0 &&
  max_witnesses > 0 &&
  max_wire_bytes > 0 &&
  max_nodes > 0 &&
  max_depth > 0
}

///|
/// Storage of the same serialization compiler measurement. The original
/// component arrays remain borrowed; the shared inventory owns only the
/// returned measurement collections, not a second Graph or Model purpose.
pub fn prepared_client_serialization_measurement_storage(
  value : PreparedClientProgram,
  component : ClientSerializationPlanGraph,
  limits : ClientPureCompilationLimits,
) -> Result[
  @execution.PreparationRepresentationUnits,
  ClientValuesExecutablePlanIssue,
] {
  if !client_pure_compilation_limits_valid(
      limits.max_facts,
      limits.max_witnesses,
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
    ) {
    return Err(InvalidLimits)
  }
  match
    client_pure_measurement_storage_owned(
      value,
      [],
      NoCompilerContent,
      serialization=Some(component),
    ) {
    Some(units) => Ok(units)
    None => Err(Encoding)
  }
}

///|
fn client_pure_measurement_storage_owned(
  value : PreparedClientProgram,
  components : Array[ClientInferPlanGraph],
  content : ClientCompilerContentPlan,
  serialization~ : ClientSerializationPlanGraph? = None,
  allow_empty_results~ : Bool = false,
) -> @execution.PreparationRepresentationUnits? {
  let graph = value.graph
  let tasks = @strategy.graph_task_count(graph).to_int64()
  let results = @strategy.graph_result_count(graph).to_int64()
  let edges = @strategy.graph_data_count(graph).to_int64()
  if tasks < 1L || (results < 1L && !allow_empty_results) || edges < 0L {
    return None
  }
  let mut component_nodes = 0L
  let mut component_edges = 0L
  let mut component_count = components.length().to_int64()
  let mut content_fragments = 0L
  let mut content_inputs = 0L
  let mut lookup_occurrences = 0L
  for component in components {
    guard client_infer_graph_original_parts(
        component, value, 2147483647, 2147483647, 2147483647,
      )
      is Some((nodes, edges, _)) &&
      @execution.checked_preparation_add_product(
        component_nodes,
        nodes.length().to_int64(),
        1L,
      )
      is Some(next_nodes) &&
      @execution.checked_preparation_add_product(
        component_edges,
        edges.length().to_int64(),
        1L,
      )
      is Some(next_edges) else {
      return None
    }
    component_nodes = next_nodes
    component_edges = next_edges
    if component.keyed is Some(keyed) {
      // The ordinary task slot already accounts for the joined node.
      lookup_occurrences += 1L
      component_nodes += 2L
      component_edges += keyed.edges.length().to_int64()
      let source = keyed.component.original.fragments
      for index in 0..<@strategy.graph_data_count(graph) {
        guard @strategy.graph_data_at(graph, index) is Some(edge) else {
          return None
        }
        if edge.consumer == source.task && edge.input == source.left_input {
          component_edges += 1L
        }
      }
    }
  }
  let borrowed = match content {
    BorrowedCompilerContent(original) => Some(original)
    _ => serialization
  }
  if borrowed is Some(component) {
    guard client_serialization_graph_original_parts(
        component, value, 2147483647, 2147483647, 2147483647,
      )
      is Some((nodes, edges, _)) else {
      return None
    }
    component_nodes += nodes.length().to_int64()
    component_edges += edges.length().to_int64()
    component_count += 1L
  }
  let ordinary = tasks - component_count
  if ordinary < 0L {
    return None
  }
  let mut ports = 0L
  for task in 0..<@strategy.graph_task_count(graph) {
    guard @strategy.graph_task_input_count(graph, task) is Some(count) else {
      return None
    }
    guard @execution.checked_preparation_add_product(
        ports,
        count.to_int64(),
        1L,
      )
      is Some(next) else {
      return None
    }
    ports = next
  }
  let mut facts = 0L
  let mut witnesses = 0L
  let program = @strategy.graph_program(graph)
  for unit in 0..<@checked.unit_count(program) {
    guard @checked.unit_publication_count(program, unit) is Some(count) &&
      @execution.checked_preparation_add_product(facts, count.to_int64(), 2L)
      is Some(next) else {
      return None
    }
    facts = next
    for index in 0..<count {
      guard @checked.unit_publication_at(program, unit, index)
        is Some(publication) else {
        return None
      }
      for scope in [Rows, Bytes] {
        guard client_publication_limit_claim(publication, scope) is Some(claim) else {
          continue
        }
        let count = @capacity.claim_count(@capacity.limit_claims(claim))
        guard @execution.checked_preparation_add_product(
            witnesses,
            count.to_int64(),
            1L,
          )
          is Some(next) else {
          return None
        }
        witnesses = next
      }
    }
  }
  let profile = match content {
    NoCompilerContent => if component_count != 0L { 1L } else { 0L }
    BorrowedCompilerContent(_) => 2L
    CompilerContent(selected) if selected.model is Some(_) => 2L
    CompilerContent(_) => 1L
  }
  if content is CompilerContent(selected) {
    guard @strategy.graph_task_owner(graph, selected.task) is Some(owner) else {
      return None
    }
    let preparation = @lower.bound_preparation(owner)
    let source_count = @pipeline.input_count(@lower.pipeline(preparation)).to_int64()
    let mut suffix_ports = 0L
    let mut prefix_references = 0L
    for step in (selected.step + 1)..<(selected.terminal + 1) {
      guard @lower.node_at(preparation, step) is Some(node) else { return None }
      for port in 0..<@lower.node_input_count(node) {
        suffix_ports += 1L
        match @lower.node_input_target(node, port) {
          Some(@pipeline.Step(producer)) if producer < selected.step =>
            prefix_references += 1L
          _ => ()
        }
      }
    }
    // Each distinct earlier producer requires at most one fragment. Bound
    // its work array and input occurrences before the measurement map exists.
    let references = Int64::min(prefix_references, selected.step.to_int64())
    content_fragments = (selected.terminal - selected.step).to_int64() +
      references
    content_inputs = @journal_capacity.checked_nonnegative_add_scaled_value(
      suffix_ports, references, source_count,
    )
    guard content_inputs >= 0L else { return None }
    if selected.model is None {
      component_nodes += 2L
      component_edges += 1L
    }
    component_nodes += content_fragments
    component_edges += suffix_ports + content_inputs
  }
  let measured_fragments = ordinary + content_fragments
  guard @execution.checked_preparation_add_product(ports, content_inputs, 1L)
    is Some(measured_ports) else {
    return None
  }
  // Each Fragment has initial, projected, wire and output-contract geometry
  // and a separate four-word projection workspace report.
  let task_tuples = 4L
  // Each Result holds its six projection geometries, original Plan geometry
  // and max(direct, projected) root. Data edges and fact/witness bodies each
  // hold one three-scalar geometry; graph arrays borrow those same tuples.
  guard @execution.checked_preparation_add_product(
      0L, measured_fragments, task_tuples,
    )
    is Some(tuples) &&
    @execution.checked_preparation_add_product(tuples, measured_ports, 1L)
    is Some(tuples) &&
    @execution.checked_preparation_add_product(tuples, results, 8L)
    is Some(tuples) &&
    @execution.checked_preparation_add_product(tuples, edges, 1L)
    is Some(tuples) &&
    @execution.checked_preparation_add_product(tuples, facts, 3L)
    is Some(tuples) &&
    @execution.checked_preparation_add_product(tuples, witnesses, 1L)
    is Some(tuples) &&
    @execution.checked_preparation_add_product(tuples, component_nodes, 1L)
    is Some(tuples) &&
    @execution.checked_preparation_add_product(tuples, component_edges, 1L)
    is Some(tuples) &&
    @execution.checked_preparation_add_product(tuples, tasks, 1L)
    is Some(records) &&
    @execution.checked_preparation_add_product(records, measured_fragments, 1L)
    is Some(records) &&
    @execution.checked_preparation_add_product(records, results, 1L)
    is Some(records) &&
    @execution.checked_preparation_add_product(records, profile, 1L)
    is Some(records) &&
    @execution.checked_preparation_add_product(0L, tuples, 3L) is Some(words) &&
    @execution.checked_preparation_add_product(0L, measured_fragments, 8L)
    is Some(references) &&
    @execution.checked_preparation_add_product(references, results, 6L)
    is Some(references) &&
    @execution.checked_preparation_add_product(references, tasks, 3L)
    is Some(references) &&
    @execution.checked_preparation_add_product(references, profile, 1L)
    is Some(references) &&
    @execution.checked_preparation_add_product(
      references, lookup_occurrences, 4L,
    )
    is Some(references) &&
    @execution.checked_preparation_add_product(records, lookup_occurrences, 2L)
    is Some(records) else {
    return None
  }
  // fragments, Results, projections, names, graph nodes/edges/roots, three
  // fact arrays and two witness arrays; each Fragment owns its port array.
  // The result-CID placeholder array contains inline Unit values, not refs.
  guard @execution.checked_preparation_add_product(15L, measured_fragments, 1L)
    is Some(arrays) &&
    @execution.checked_preparation_add_product(arrays, profile, 1L)
    is Some(arrays) &&
    @execution.checked_preparation_add_product(arrays, lookup_occurrences, 4L)
    is Some(arrays) &&
    @execution.checked_preparation_add_product(0L, measured_fragments, 2L)
    is Some(items) &&
    @execution.checked_preparation_add_product(items, tasks, 2L) is Some(items) &&
    @execution.checked_preparation_add_product(items, component_count, 1L)
    is Some(items) &&
    @execution.checked_preparation_add_product(items, lookup_occurrences, 7L)
    is Some(items) &&
    @execution.checked_preparation_add_product(items, component_nodes, 1L)
    is Some(items) &&
    @execution.checked_preparation_add_product(items, component_edges, 1L)
    is Some(items) &&
    @execution.checked_preparation_add_product(items, results, 6L)
    is Some(items) &&
    @execution.checked_preparation_add_product(items, edges, 1L) is Some(items) &&
    @execution.checked_preparation_add_product(items, measured_ports, 1L)
    is Some(items) &&
    @execution.checked_preparation_add_product(items, facts, 3L) is Some(items) &&
    @execution.checked_preparation_add_product(items, witnesses, 2L)
    is Some(items) &&
    @execution.checked_preparation_add_product(items, profile, 1L)
    is Some(items) &&
    // SAME-emitter construction geometry has nine scalar counts per retained
    // report plus its collection. Variable reports are bounded by the same
    // original tuple occurrences above; ten fixed final/Values report slots
    // cover pipeline/contract and nodes/edges/roots/graph/program/material/
    // manifest/Plan measurements. No policy maximum or second scan is used.
    @execution.checked_preparation_add_product(tuples, 10L, 1L)
    is Some(geometry_reports) &&
    @execution.checked_preparation_add_product(records, geometry_reports, 3L)
    is Some(records) &&
    @execution.checked_preparation_add_product(references, geometry_reports, 4L)
    is Some(references) &&
    @execution.checked_preparation_add_product(
      references, measured_fragments, 3L,
    )
    is Some(references) &&
    @execution.checked_preparation_add_product(words, geometry_reports, 9L)
    is Some(words) &&
    @execution.checked_preparation_add_product(items, geometry_reports, 1L)
    is Some(items) &&
    @execution.checked_preparation_add_product(records, content_inputs, 1L)
    is Some(records) &&
    @execution.checked_preparation_add_product(references, content_inputs, 3L)
    is Some(references) &&
    @execution.checked_preparation_add_product(records, measured_fragments, 1L)
    is Some(records) &&
    @execution.checked_preparation_add_product(
      references, measured_fragments, 1L,
    )
    is Some(references) &&
    @execution.checked_preparation_add_product(words, measured_fragments, 4L)
    is Some(words) &&
    @shape.collection_construction_extent({
      records,
      record_references: references + 9L,
      record_words: words,
      reference_arrays: arrays + (if content_fragments > 0L { 6L } else { 5L }),
      reference_items: items,
      scalar_arrays: 1L,
      scalar_items: results,
      // Model selection, draft Lookup groups, expanded Lookup tasks, and left destinations.
      maps: 4L + (if content_fragments > 0L { 1L } else { 0L }),
      map_entries: component_count +
      3L * lookup_occurrences +
      (if content_fragments > 0L { content_fragments + 2L } else { 0L }),
    })
    is Some(collections) else {
    return None
  }
  // Generated task labels stay in Fragment geometry; checked output/Result
  // names and witness CIDs are borrowed. Projection labels are sequential.
  let task_label = client_compilation_task_node_id(
      @strategy.graph_task_count(graph) - 1,
    )
    .length()
    .to_int64()
  let result_label = if results == 0L {
    0L
  } else {
    client_compilation_result_node_id(@strategy.graph_result_count(graph) - 1)
    .length()
    .to_int64()
  }
  guard @execution.checked_preparation_add_product(
      result_label, tasks, task_label,
    )
    is Some(text) else {
    return None
  }
  let base : @execution.PreparationRepresentationUnits = {
    record_headers: collections.record_headers,
    reference_slots: collections.reference_slots,
    scalar_words: collections.scalar_words,
    owned_utf16_units: text,
    owned_wire_bytes: 0L,
  }
  guard content is CompilerContent(selected) else { return Some(base) }
  // This component is measured before issuance. Its Content geometry contains
  // five tuples and five collection slots (only the node array has an item).
  // The policy report holds collection counts and three body geometries.
  guard @execution.preparation_array_representation(5L, 1L, true)
    is Some(arrays) else {
    return None
  }
  @execution.compose_preparation_representation([
    base,
    arrays,
    {
      record_headers: 17L,
      reference_slots: 23L,
      scalar_words: 41L,
      owned_utf16_units: client_serialization_node_id(
        selected.task,
        selected.step,
      )
      .length()
      .to_int64(),
      owned_wire_bytes: 0L,
    },
  ])
}
