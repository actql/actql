///|
test "sequential scratch uses a complete phase peak while simultaneous owners add" {
  let retained : PreparationRepresentationUnits = {
    record_headers: 1L,
    reference_slots: 3L,
    scalar_words: 2L,
    owned_utf16_units: 4L,
    owned_wire_bytes: 5L,
  }
  let zero = empty_preparation_units()
  let left = { ..zero, record_headers: 3L, }
  let right = { ..zero, reference_slots: 7L, }
  let full = preparation_retained_capacity([retained, left, right]).unwrap()
  assert_eq(full.retained_bytes, 173L)
  assert_eq(full.execution_bytes, 173L)
  let joint = preparation_workspace_capacity(retained, [left, right]).unwrap()
  assert_eq(joint.retained_bytes, 69L)
  assert_eq(joint.execution_bytes, 173L)
  for phases in [[left, right], [right, left, right]] {
    let quote = preparation_phase_capacity(retained, phases.map(part => [part])).unwrap()
    assert_eq(quote.retained_bytes, 69L)
    assert_eq(quote.execution_bytes, 125L)
  }
  let alone = preparation_phase_capacity(preparation_string_units(4L), []).unwrap()
  assert_eq(alone.retained_bytes, 24L)
  assert_eq(alone.execution_bytes, 24L)
}

///|
test "capacity rejects invalid owners even in a smaller or earlier phase" {
  let zero = empty_preparation_units()
  let invalid = preparation_string_units(-1L)
  let valid = preparation_string_units(12L)
  for parts in [[valid, invalid], [invalid, valid]] {
    assert_true(preparation_retained_capacity(parts) is None)
    assert_true(preparation_workspace_capacity(valid, parts) is None)
    assert_true(
      preparation_phase_capacity(valid, parts.map(part => [part])) is None,
    )
  }
  assert_true(preparation_phase_capacity(invalid, [[valid]]) is None)
  let wide = { ..zero, record_headers: 576460752303423488L, }
  assert_true(preparation_phase_capacity(zero, [[wide]]) is None)
}

///|
test "a storage peak can equal but cannot exceed the signed byte ceiling" {
  let zero = empty_preparation_units()
  let retained = { ..zero, owned_wire_bytes: 9223372036854775791L, }
  let header = { ..zero, record_headers: 1L, }
  let one_more = { ..header, owned_wire_bytes: 1L, }
  let exact = preparation_phase_capacity(retained, [[header]]).unwrap()
  assert_eq(exact.retained_bytes, 9223372036854775791L)
  assert_eq(exact.execution_bytes, 9223372036854775807L)
  assert_true(preparation_phase_capacity(retained, [[one_more]]) is None)
  assert_true(preparation_workspace_capacity(retained, [one_more]) is None)
  assert_true(preparation_retained_capacity([retained, one_more]) is None)
}

///|
test "unpriced inventory preserves counts until capacity projection" {
  let zero = empty_preparation_units()
  let max = { ..zero, reference_slots: 9223372036854775807L, }
  let one = { ..zero, reference_slots: 1L, }
  assert_true(sum_preparation_units([max, zero]) == Some(max))
  assert_true(compose_preparation_representation([max, zero]) is None)
  assert_true(sum_preparation_units([max, one]) is None)
  assert_true(
    sum_preparation_units([one, { ..zero, reference_slots: -1L, }]) is None,
  )
}

///|
test "phase groups keep shared inputs once and validate completed prefixes" {
  let empty = empty_preparation_units()
  let shared = { ..empty, owned_wire_bytes: 9L, }
  let header = { ..empty, record_headers: 1L, }
  let text = { ..empty, owned_utf16_units: 10L, }
  let phases = [[header, text], [header, header]]
  let full = preparation_phase_capacity(header, phases, shared~).unwrap()
  assert_eq(full.retained_bytes, 16L)
  assert_eq(full.execution_bytes, 61L)
  let later = preparation_phase_capacity(header, phases, shared~, completed=1).unwrap()
  assert_eq(later.execution_bytes, 57L)
  let finished = preparation_phase_capacity(
    header,
    phases,
    shared~,
    completed=2,
  ).unwrap()
  assert_eq(finished.execution_bytes, 25L)
  let max = { ..empty, owned_wire_bytes: 9223372036854775807L, }
  assert_true(
    preparation_phase_capacity(empty, [[max]], shared~, completed=1) is None,
  )
  assert_true(
    preparation_phase_capacity(empty, [[max, shared]], completed=1) is None,
  )
  assert_true(
    preparation_phase_capacity(empty, [], shared={ ..empty, scalar_words: -1L, })
    is None,
  )
}
