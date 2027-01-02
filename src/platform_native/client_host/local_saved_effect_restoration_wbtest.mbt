///|
test "Native saved restoration separates outer JSON text from compiler fallback" {
  // Authored sizing DATA only, not a Program, review or approval capability.
  let wire = "{\"wire\":\"" + "x".repeat(190000) + "\"}"
  let source = @source.parse_json_bytes_preserving(@utf8.encode(wire), {
    max_input_bytes: 200000,
    max_nodes: 8,
    max_depth: 2,
  }).unwrap()
  let cursor = @decode.admit(source, {
    max_nodes: 8,
    max_depth: 2,
    max_string_bytes: 200000,
    max_total_string_bytes: 200000,
  }).unwrap()
  let geometry = @decode.observe_subtree_construction_geometry(cursor)
  let material = @local.measure_model_recovery_capacity(
    EffectMaterial,
    1,
    _ => "{}",
    1,
    _ => Ok(()),
    (),
  ).unwrap()
  let (capacity, computation_retained) = saved_effect_restoration_capacities(
    material, wire, geometry, 2,
  ).unwrap()
  let metadata = @local.request_model_recovery_material_capacity(
    wire, geometry, 2, 1,
  ).unwrap()
  assert_eq(
    computation_retained,
    @execution.execution_capacity_retained_bytes(material),
  )
  assert_eq(
    @execution.execution_capacity_retained_bytes(capacity),
    @execution.execution_capacity_retained_bytes(material) +
    @execution.execution_capacity_retained_bytes(metadata) +
    native_saved_restoration_control_bytes,
  )
  assert_true(
    @execution.execution_capacity_execution_bytes(capacity) < 536870912L,
  )
  assert_eq(geometry.nodes, 2)
}

///|
#cfg(target="native")
test "Native saved constructor placement uses pinned text and reference extents" {
  let (header, width, _, array_header, pointer) = @resources.managed_allocator_geometry().unwrap()
  assert_eq(
    native_saved_effect_constructor_placement(65L, 65L),
    Some(Int64::max(header + 129L * width, array_header + 129L * pointer)),
  )
  assert_eq(native_saved_effect_constructor_placement(-1L, 0L), None)
  assert_eq(native_saved_effect_constructor_placement(0L, -1L), None)
  assert_eq(native_saved_effect_constructor_placement(2147483648L, 0L), None)
}

///|
#cfg(target="native")
test "Native private Store envelope placement grows text with a fixed reference bound" {
  let (header, width, terminator, array_header, pointer) = @resources.managed_allocator_geometry().unwrap()
  let envelope = @publication.private_evidence_envelope_json_construction()
  let references = array_header + envelope.reference_slots * pointer
  let extent = @publication.PrivateEvidenceExtent::StoreRecord(6000000)
  let small = @publication.private_evidence_record_bytes(1, extent~).unwrap()
  let large = @publication.private_evidence_record_bytes(4000000, extent~).unwrap()
  assert_true(small > 128 && small <= 256)
  assert_true(large > 4194304 && large <= 8388608)
  assert_eq(
    native_private_store_layout_block(small),
    Some(Int64::max(header + 512L * width + terminator, references)),
  )
  assert_eq(
    native_private_store_layout_block(large),
    Some(header + 16777216L * width + terminator),
  )
}

///|
test "Effect preview display accounts for the admitted canonical text extent" {
  let text = "x".repeat(68079)
  let limits : @checkpoint.WireLimits = {
    max_wire_bytes: text.length(),
    max_nodes: 8,
    max_depth: 2,
  }
  let root = @canonical.from_json(
    Json::string(text),
    limits.max_nodes,
    limits.max_depth,
    limits.max_wire_bytes,
  )
  assert_true(effect_display_root_retained(root, limits) is Some(_))
  assert_eq(
    effect_display_root_retained(root, {
      ..limits,
      max_wire_bytes: limits.max_wire_bytes - 1,
    }),
    None,
  )
}
