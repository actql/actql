///|
// Actual immutable checked counts, before the acquisition/sequence/role/field
// holders are built. The same collection owner includes old/new Array/Map
// backing. Policy walks and writers are separately funded before their entry.
fn client_keyed_plan_metadata_storage_original(
  owner : PreparedClientProgram,
  check : @checked.SourceExecution,
  physical_profile~ : Bool,
) -> @execution.PreparationRepresentationUnits? {
  let graph = owner.graph
  guard @checked.source_execution_kind(check) is @checked.KeyedRequest(binding) &&
    @strategy_view.graph_checked_source_lookup_port(graph, check) is Some(slot) &&
    @strategy.graph_task_owner(graph, slot.consumer) is Some(preparation) &&
    @strategy.graph_task_input_origins(graph, slot.consumer) is Some(ports) &&
    @strategy_view.graph_task_operation_receiving_slot(
      graph,
      slot.consumer,
      preparation,
      @acquisition.keyed_join_step(binding.join),
      0,
    )
    is Some(left_slot) else {
    return None
  }
  let prepared = @lower.bound_preparation(preparation)
  guard left_slot != slot.input &&
    client_task_fragment_input(prepared, left_slot, ports[left_slot])
    is Some((left_port, left)) &&
    client_task_fragment_input(prepared, slot.input, ports[slot.input])
    is Some((right_port, right)) &&
    @carrier.relation_rows(left) is Some(left_rows) &&
    @carrier.complete_schema(left_rows) is Some(left_schema) &&
    @carrier.relation_rows(right) is Some(right_rows) &&
    @carrier.complete_schema(right_rows) is Some(right_schema) else {
    return None
  }
  let template = @acquisition.keyed_join_request(binding.join)
  let request = @acquisition.parameterized_keyed_request(template)
  let correlation = @acquisition.keyed_request_correlation(request)
  let roles = @environment.source_correlation_pair_count(correlation).to_int64() +
    @acquisition.parameterized_keyed_request_field_count(template).to_int64()
  let fields = @schema.field_count(left_schema).to_int64() +
    @schema.field_count(right_schema).to_int64()
  guard @shape.collection_construction_extent({
      // Fragment inputs (10 references/5 words), common barrier (13 references),
      // optional physical wrapper (2 references), component (6 references
      // including the original barrier document and profile slot), lookup Fragment
      // (6 refs), acquisition/Effect view,
      // the selected pair/Option and each role tuple/two possible Options.
      records: 10L + 3L * roles + (if physical_profile { 1L } else { 0L }),
      record_references: 10L +
      13L +
      (if physical_profile { 2L } else { 0L }) +
      6L +
      6L +
      16L +
      4L +
      5L * roles,
      record_words: 5L + 4L,
      reference_arrays: 4L,
      reference_items: roles + fields,
      scalar_arrays: 2L,
      scalar_items: 2L * ports.length().to_int64(),
      maps: 0L,
      map_entries: 0L,
    })
    is Some(collections) else {
    return None
  }
  // The exact same task/join labels are emitted by both constructors. Decimal
  // labels are measured from these actual Ints, not a user row/byte ceiling.
  let task_label = client_compilation_task_node_id(slot.consumer)
  let prefix = task_label +
    "_lookup_" +
    @acquisition.keyed_join_step(binding.join).to_string()
  Some({
    record_headers: collections.record_headers,
    reference_slots: collections.reference_slots,
    scalar_words: collections.scalar_words,
    owned_utf16_units: 2L * prefix.length().to_int64() +
    "_left".length().to_int64() +
    task_label.length().to_int64() +
    (if ports[left_slot] is @execution.OperationOperand(_, _) {
      left_port.length().to_int64()
    } else {
      0L
    }) +
    (if ports[slot.input] is @execution.OperationOperand(_, _) {
      right_port.length().to_int64()
    } else {
      0L
    }),
    owned_wire_bytes: 0L,
  })
}

///|
/// Before-lowering constructor DATA for the checked Source-only generic join.
/// Variable lowering bodies and actual emitted geometry are quoted separately
/// by the SAME preparation owner, as in the existing Model compiler.
pub fn prepared_client_effect_keyed_plan_measurement_storage(
  effect : PreparedClientEffectComputation,
  keyed : ClientKeyedAcquisition,
) -> @execution.PreparationRepresentationUnits? {
  guard client_keyed_acquisition_matches_effect_program(keyed, effect) &&
    prepared_client_effect_infer_occurrences(effect) is Some([]) else {
    return None
  }
  guard client_keyed_plan_metadata_storage_original(
      client_effect_program_view(effect),
      keyed.check,
      physical_profile=false,
    )
    is Some(metadata) &&
    @shape.collection_construction_extent({
      // One measurement holder plus two Fragment measurement records, their
      // geometry triples/producer pairs, and the three node/one pair geometry.
      // The measurement holder and its component borrow the barrier data
      // directly. Model compiler inputs retain their original layout.
      records: 19L,
      record_references: 27L,
      record_words: 45L,
      reference_arrays: 2L,
      reference_items: 5L,
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: 0L,
      map_entries: 0L,
    })
    is Some(measurement) else {
    return None
  }
  @execution.compose_preparation_representation([
    metadata,
    {
      record_headers: measurement.record_headers,
      reference_slots: measurement.reference_slots,
      scalar_words: measurement.scalar_words,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    },
  ])
}
