///|
// This controller's records, copied input inventories and producer-column
// metadata only. Provider execution/output backing remains its existing quote.
// The pinned Array spare-capacity envelope covers both Native and JS metadata.
// No byte coefficient is an admission policy, transport cap or row prediction.
fn composed_keyed_root_control_bytes(
  sequences : Array[@execution.GeneratedSequence],
) -> Int64? {
  let mut ports = 0L
  let mut columns = 0L
  for sequence in sequences {
    let owner = @execution.generated_sequence_owner(sequence)
    let prepared = @lower.bound_preparation(owner)
    for position in 0..<@execution.generated_sequence_step_count(sequence) {
      guard @execution.generated_sequence_step_index_at(sequence, position)
        is Some(step) &&
        @lower.node_at(prepared, step) is Some(node) else {
        return None
      }
      for port in 0..<@lower.node_input_count(node) {
        guard @lower.node_input_target(node, port) is Some(target) else {
          return None
        }
        if target is @pipeline.Input(_) {
          guard @lower.preparation_schema_at(prepared, target) is Some(schema) &&
            closed_values_append_capacity(@schema.field_count(schema))
            is Some(count) else {
            return None
          }
          ports += 1L
          columns += count
        }
      }
    }
  }
  let roots = sequences.length().to_int64()
  if roots == 0L {
    return Some(0L)
  }
  guard closed_values_append_capacity(sequences.length()) is Some(root_slots) &&
    ports < 2147483647L &&
    closed_values_append_capacity(ports.to_int()) is Some(port_slots) else {
    return None
  }
  // Main controller/prefix, dependent/root arrays, and original-retirement
  // back-reference/Some frames: 12H,30R,16W.
  // Each retained Root: driver+three Some frames, Core provenance, original
  // prefix+dependency Array, and the two completed-segment input copies.
  // Each external read: exact binding/identity, restricted completion/liveness,
  // ProducerRead, columns, tuple and copied port slots. One bounded read cursor
  // and return/Some frames coexist during construction (included in this peak).
  let base : @execution.PreparationRepresentationUnits = {
    record_headers: 12L + 16L * roots + 13L * ports,
    reference_slots: 30L +
    33L * roots +
    29L * ports +
    2L * root_slots +
    4L * port_slots,
    // Each retained producer also keeps its checked original task coordinate.
    scalar_words: 16L + 15L * roots + 23L * ports + columns,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
  // One closed Model-origin variant for the retained keyed original, rather
  // than a charge per Source/root. Source-only has its own checked binding.
  guard @execution.compose_preparation_representation([
      base,
      @publication_host.client_composed_keyed_model_origin_construction_inventory(),
    ])
    is Some(original) else {
    return None
  }
  @execution.preparation_representation_cost(original)
}

///|
/// Borrow the checked Lookup task’s original completed left operand.
pub fn prepare_installed_original_composed_keyed_host_input_left(
  owner : ClientInstalledManagedRun,
  scope : @publication_host.ClientModelReadScope,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  plan : @publication_host.ClientInferPlanGraph,
  keyed : @publication_host.ClientKeyedAcquisition,
  row_at : (Int32) -> @row_source_host.RowCapturedInput?,
  host : @strategy.CapturedEffectRunDAG,
  max_entries : Int32,
  max_name_bytes : Int32,
  borrow_managed : @strategy.CapturedManagedRelationRead?,
) -> Result[
  @publication_host.ClientKeyedLeftRead,
  @publication_host.ClientModelKeyedLeftPreparationIssue,
] {
  guard !owner.source_free_opening &&
    owner.serialization_prefix is None &&
    @publication_host.client_keyed_acquisition_coordinates(keyed) is Some(at) &&
    !owner.model_prefixes.any(held => held.0 == at) else {
    return Err(@publication_host.LeftInstalledOwner)
  }
  guard require_installed_managed_run(owner) is Ok(_) &&
    owner.preparation is Some(PlannedEffectManaged(_, selected)) &&
    selected.model is Some(model) &&
    physical_equal(model.compiled, compiled) &&
    physical_equal(model.definition, definition) &&
    prepared_installed_effect_model_sequence(selected, plan) is Ok(_) &&
    selected.sequences.get(at.1) is Some(sequence) &&
    owner.source_free_captured is Some(run) &&
    physical_equal(run, @strategy.captured_effect_run_dag(host)) else {
    return Err(@publication_host.LeftInstalledOwner)
  }
  @publication_host.prepare_client_original_composed_keyed_host_input_left(
    scope, compiled, definition, plan, keyed, row_at, host, sequence, max_entries,
    max_name_bytes, borrow_managed,
  )
}
