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
test "saved material placement separates the captured CSV text from its JSON values" {
  // The original capture has 3,397,032 UTF16 units, 25,188 values and
  // a largest text of 520 units. These are sizing data, not admitted evidence.
  guard native_saved_material_input_shape(3397032, 25188L, 520)
    is Some((text, references, scalars)) else {
    fail("expected placement geometry")
  }
  assert_eq(text, 13588128L)
  assert_eq(references, 100768L)
  assert_eq(scalars, 4096L)
  assert_eq(
    native_saved_material_input_shape(1024, 25188L, 1).unwrap().1,
    references,
  )
  let more_values = native_saved_material_input_shape(3397032, 700000L, 520).unwrap()
  assert_eq(more_values.0, text)
  assert_eq(more_values.1, 2800016L)
  assert_eq(more_values.2, scalars)
}

///|
#cfg(target="native")
test "Native saved material placement covers both text and reference backings" {
  let (header, width, terminator, array_header, pointer) = @resources.managed_allocator_geometry().unwrap()
  let text_span = header + 16777216L * width + terminator
  let ref_span = array_header + 131073L * pointer
  let scalar_span = array_header + 4096L * 4L
  assert_eq(
    native_saved_material_input_raw(3397032, 25188L, 520),
    Some(Int64::max(text_span, Int64::max(ref_span, scalar_span))),
  )
  // Dense small literals make the reference array the largest object.
  let dense_ref_span = array_header + 4194305L * pointer
  assert_eq(
    native_saved_material_input_raw(1400001, 700000L, 1),
    Some(dense_ref_span),
  )
  assert_eq(native_saved_material_input_raw(1024, 2L, 1022), Some(scalar_span))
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
