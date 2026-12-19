///|
// Construction DATA only. The caller backs the scalar scan and these quote
// controls before calling this helper. The returned tuple is not admission.
// No output escapes measurement; its writers, cursors, and copied Graph arrays
// coexist with the outer plan measurement until the original call returns.
fn native_static_plan_carrier_measurement_working(
  data : @host.ClientCarrierMeasurementConstruction,
) -> (Int64, Int64, Int64)? {
  guard @host.client_carrier_measurement_variable_layout(data) is Some(variable) else {
    return None
  }
  let operation = @encode.measurement_operation_construction_extent()
  let mut collections = @shape.add_collection_construction_extents(
    variable.collections,
    operation.collections,
  ).unwrap()
  let mut references = 12L + 3L * variable.reference_array_items
  if variable.presence_fields is Some(_) {
    let presence = @execution.relation_schema_measurement_control_extent()
    collections = @shape.add_collection_construction_extents(
      collections,
      presence.collections,
    ).unwrap()
    references = Int64::max(references, presence.reference_array_slots)
  }
  let mut units : @execution.PreparationRepresentationUnits = {
    record_headers: collections.record_headers,
    reference_slots: collections.reference_slots,
    scalar_words: collections.scalar_words,
    owned_utf16_units: variable.owned_utf16_units + operation.owned_utf16_units,
    owned_wire_bytes: 0L,
  }
  if data.graph_branch {
    guard @local.client_static_plan_array_sort_layout(data.graph_nodes)
      is Some(nodes) &&
      @local.client_static_plan_array_sort_layout(data.graph_edges)
      is Some(edges) &&
      @execution.compose_preparation_representation([units, nodes, edges])
      is Some(combined) else {
      return None
    }
    units = combined
  }
  guard @execution.preparation_representation_cost(units) is Some(execution) &&
    @local.client_static_plan_map_bucket_slots(data.value_nodes)
    is Some(buckets) &&
    native_static_plan_variable_raw(
      Int64::max(variable.string_utf16_units, operation.max_string_utf16_units),
      0L,
      0L,
      references,
      buckets,
      0L,
    )
    is Some(variable_raw) else {
    return None
  }
  // Presence preparation has 8 reference fields and 11 scalar words. Sort
  // continuation has 8 reference slots and 15 scalar slots. Writer/checked
  // emission/operation records are smaller; count each scalar at native Int64
  // width so this endpoint also covers mixed Int/Int64 records.
  let record_raw = @resources.managed_record_placement(8L, 15L)
  Some((0L, execution, Int64::max(variable_raw, record_raw)))
}
