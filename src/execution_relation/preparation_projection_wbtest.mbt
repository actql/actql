///|
test "normalization retires only its own scratch before the next projection" {
  let zero = empty_preparation_units()
  let (scratch, _) = preparation_normalization_units(3, scratch_only=true).unwrap()
  let fixed = { ..zero, owned_wire_bytes: 5L, }
  let parsed = { ..scratch, owned_wire_bytes: 19L, }
  let before = preparation_normalized_projection_capacity(parsed, 3, fixed, []).unwrap()
  let first = preparation_representation_cost(scratch).unwrap() + 24L
  assert_eq(before.retained_bytes, first)
  assert_eq(before.execution_bytes, first)
  let later = { ..zero, owned_wire_bytes: first, }
  let after = preparation_normalized_projection_capacity(parsed, 3, fixed, [
    later,
  ]).unwrap()
  assert_eq(after.execution_bytes, first + 24L)
  // The full quote still has surplus bytes in other dimensions.
  for
    short in [
      { ..parsed, record_headers: scratch.record_headers - 1L, },
      { ..parsed, reference_slots: scratch.reference_slots - 1L, },
      { ..parsed, scalar_words: scratch.scalar_words - 1L, },
      { ..parsed, owned_utf16_units: scratch.owned_utf16_units - 1L, },
    ] {
    assert_true(
      preparation_normalized_projection_capacity(short, 3, fixed, [later])
      is None,
    )
  }
  assert_true(
    preparation_normalized_projection_capacity(parsed, -1, fixed, []) is None,
  )
}

///|
test "shared text affects only the simultaneous projection, never its other phases" {
  let escaped = execution_capacity(25L, 25L).unwrap()
  let preflight = execution_capacity(0L, 32L).unwrap()
  let peak = execution_capacity(0L, 80L).unwrap()
  let projection = preparation_borrowed_text_capacity(
    escaped, preflight, peak, 7L,
  ).unwrap()
  assert_eq(projection.retained_bytes, 25L)
  assert_eq(projection.execution_bytes, 66L)
  let floor = preparation_borrowed_text_capacity(escaped, preflight, peak, 40L).unwrap()
  assert_eq(floor.retained_bytes, 25L)
  assert_eq(floor.execution_bytes, 57L)
  for bytes in [-1L, 41L, 9223372036854775807L] {
    assert_true(
      preparation_borrowed_text_capacity(escaped, preflight, peak, bytes)
      is None,
    )
  }
}

///|
test "value projection uses separate dimension bounds for the batch and the current value" {
  let first : @admitted.ParameterValuePhaseConstructionInventory = {
    returned: { record_headers: 7L, reference_slots: 1L, scalar_words: 3L, },
    temporary: { record_headers: 2L, reference_slots: 8L, scalar_words: 1L, },
    returned_utf16_units: 2L,
    temporary_utf16_units: 4L,
    normalization: None,
  }
  let second = {
    ..first,
    returned: { record_headers: 1L, reference_slots: 3L, scalar_words: 2L, },
    temporary: { record_headers: 5L, reference_slots: 1L, scalar_words: 6L, },
    returned_utf16_units: 9L,
    temporary_utf16_units: 1L,
  }
  let normalization : @canonical.NormalizationConstructionExtent? = Some({
    record_headers: 1L,
    reference_slots: 2L,
    scalar_words: 3L,
    owned_utf16_units: 4L,
    max_output_utf16_units: 2L,
  })
  let projected = preparation_value_storage(
    [first, second],
    [second, first],
    normalization~,
  ).unwrap()
  let peak = preparation_storage_capacity(projected).unwrap()
  // Returned 7H 3R 3W 9T, current 5H 8R 6W 4T plus a single normalizer.
  assert_eq(peak.retained_bytes, 178L)
  assert_eq(peak.execution_bytes, 442L)
  let single = preparation_value_storage([second], [first], normalization=None).unwrap()
  assert_eq(single.retained.record_headers, 1L)
  assert_eq(single.workspace.record_headers, 2L)
  assert_eq(single.workspace.owned_utf16_units, 4L)
  let invalid = { ..second, returned_utf16_units: -1L, }
  assert_true(
    preparation_value_storage([first, invalid], [second], normalization~)
    is None,
  )
  assert_true(preparation_value_storage([first], [], normalization~) is None)
}
