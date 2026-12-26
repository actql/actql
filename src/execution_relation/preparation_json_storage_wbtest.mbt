///|
test "preserving byte admission and a borrowed literal keep distinct inventories" {
  for depth in [1, 4, 4096] {
    let literal = @source.json_literal_construction_extent(1024, 16, depth).unwrap()
    let index = @decode.preserving_json_admission_construction_inventory(
      1024, 16, depth,
    ).unwrap()
    let parsed = preparation_json_input_units(1024, 16, depth, SourceLiteral).unwrap()
    let admitted = preparation_json_input_units(
      1024,
      16,
      depth,
      PreservingAdmission,
    ).unwrap()
    let text = preparation_json_input_units(1024, 16, depth, NativeParseText).unwrap()
    assert_eq(parsed.record_headers, literal.record_headers)
    assert_eq(parsed.reference_slots, literal.reference_slots)
    assert_eq(parsed.scalar_words, literal.scalar_words)
    assert_eq(parsed.owned_utf16_units, literal.owned_utf16_units)
    assert_eq(parsed.owned_wire_bytes, 0L)
    assert_eq(admitted.record_headers, index.record_headers)
    assert_eq(admitted.reference_slots, index.reference_slots)
    assert_eq(admitted.scalar_words, index.scalar_words)
    assert_eq(admitted.owned_utf16_units, index.owned_utf16_units)
    assert_eq(admitted.owned_wire_bytes, 0L)
    assert_eq(
      text.record_headers +
      text.reference_slots +
      text.scalar_words +
      text.owned_wire_bytes,
      0L,
    )
    assert_eq(text.owned_utf16_units, literal.owned_utf16_units)
    assert_true(parsed != admitted)
  }
  for input in [SourceLiteral, PreservingAdmission, NativeParseText] {
    assert_true(preparation_json_input_units(0, 1, 1, input) is None)
    assert_true(preparation_json_input_units(1, 0, 1, input) is None)
    assert_true(preparation_json_input_units(1, 1, 0, input) is None)
    assert_true(preparation_json_input_units(-1, 1, 1, input) is None)
    assert_true(preparation_json_input_units(1, 1, 1, input) is Some(_))
  }
}

///|
test "native JSON retains the requested payload and canonical traversal only" {
  // One record, one growing array and one growing map with one entry.
  let base = preparation_native_json_units(7, 1, GrowingJson).unwrap()
  assert_eq(base.record_headers, 15L)
  assert_eq(base.reference_slots, 46L)
  assert_eq(base.scalar_words, 37L)
  assert_eq(base.owned_utf16_units, 7L)
  assert_eq(base.owned_wire_bytes, 0L)
  let extra = preparation_native_json_units(7, 1, GrowingJsonWithPayload).unwrap()
  assert_true(extra == { ..base, reference_slots: 47L, scalar_words: 38L, })
  // Six build frames, three vectors, one active iterator and one next pair.
  let canonical = preparation_canonical_json_units(1, 1).unwrap()
  assert_eq(canonical.record_headers, 46L)
  assert_eq(canonical.reference_slots, 132L)
  assert_eq(canonical.scalar_words, 68L)
  assert_eq(canonical.owned_utf16_units + canonical.owned_wire_bytes, 0L)
  assert_true(preparation_canonical_json_units(1, 4096) == Some(canonical))
  assert_true(preparation_canonical_json_units(1, -1) is None)
  assert_true(preparation_canonical_json_units(-1, 1) is None)
  assert_true(preparation_native_json_units(0, 0, GrowingJson) is Some(_))
  assert_true(preparation_native_json_units(0, 0, RetainedJson) is None)
  for tree in [GrowingJson, GrowingJsonWithPayload, RetainedJson] {
    assert_true(preparation_native_json_units(-1, 1, tree) is None)
    assert_true(preparation_native_json_units(1, -1, tree) is None)
  }
}

///|
test "normalization removes exactly the separately retained output" {
  for units in [0, 1, 8000, 2147483647] {
    let (whole, output) = preparation_normalization_units(units).unwrap()
    let (scratch, bound) = preparation_normalization_units(
      units,
      scratch_only=true,
    ).unwrap()
    assert_eq(output, 4L * units.to_int64())
    assert_eq(bound, output)
    assert_true(
      compose_preparation_representation([
        scratch,
        preparation_string_units(output),
      ]) ==
      Some(whole),
    )
  }
  let growth = preparation_normalization_growth_capacity().unwrap()
  // Each input unit adds 27 scalar slots and 20 UTF-16 units.
  assert_eq(growth.retained_bytes, 0L)
  assert_eq(growth.execution_bytes, 256L)
  assert_true(preparation_normalization_units(-1) is None)
  assert_true(preparation_normalization_units(-1, scratch_only=true) is None)
}

///|
test "a nested JSON traversal advances one iterator independently of depth" {
  let body : @shape.CollectionConstructionExtent = {
    record_headers: 2L,
    reference_slots: 4L,
    scalar_words: 1L,
  }
  let active = preparation_json_traversal_units(body, 2L).unwrap()
  assert_eq(active.record_headers, 18L)
  assert_eq(active.reference_slots, 19L)
  assert_eq(active.scalar_words, 9L)
  assert_eq(active.owned_utf16_units, 0L)
  assert_true(preparation_json_traversal_units(body, -1L) is None)
  assert_true(
    preparation_json_traversal_units(body, 9223372036854775807L) is None,
  )
}

///|
test "canonical object projection shares one conversion with exact field counts" {
  // Eight values, two objects, seven field pairs and five pending frames.
  // The two output vectors, stack, sort and both iterators are live.
  let exact = preparation_canonical_json_units(8, 2, objects=2).unwrap()
  assert_eq(exact.record_headers, 99L)
  assert_eq(exact.reference_slots, 284L)
  assert_eq(exact.scalar_words, 184L)
  assert_eq(exact.owned_utf16_units + exact.owned_wire_bytes, 0L)
  let bound = preparation_canonical_json_units(8, 2).unwrap()
  assert_true(bound.record_headers > exact.record_headers)
  assert_true(bound.reference_slots > exact.reference_slots)
  assert_true(bound.scalar_words > exact.scalar_words)
  assert_true(preparation_canonical_json_units(8, 2, objects=1) is None)
  assert_true(preparation_canonical_json_units(8, 0, objects=2) is None)
  assert_true(preparation_canonical_json_units(1, 1, objects=2) is None)
}
