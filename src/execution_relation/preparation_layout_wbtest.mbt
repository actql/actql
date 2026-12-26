///|
test "collection backing and completed output stay in their own dimensions" {
  let quote = preparation_layout_units(
    [
      Records(2L, headers=3L, references=5L, words=2L),
      ReferenceArrays(1L, arrays=1L, items=2L),
    ],
    [
      OwnedText(3L, copies=2L),
      OwnedWire(5L, copies=3L),
      OwnedWire(2L, copies=1L),
      OwnedText(100L, copies=0L),
    ],
    base=preparation_string_units(11L),
  ).unwrap()
  assert_eq(quote.record_headers, 10L)
  assert_eq(quote.reference_slots, 29L)
  assert_eq(quote.scalar_words, 6L)
  assert_eq(quote.owned_utf16_units, 17L)
  assert_eq(quote.owned_wire_bytes, 17L)
  assert_eq(preparation_representation_cost(quote), Some(491L))
}

///|
test "layout dimensions reject negative inputs and overflow before pricing" {
  let limit = 9223372036854775807L
  let one : PreparationBacking = OwnedWire(1L, copies=1L)
  let large : PreparationBacking = OwnedWire(limit - 1L, copies=1L)
  let full = preparation_layout_units([], [large, one]).unwrap()
  assert_eq(preparation_representation_cost(full), Some(limit))
  assert_true(preparation_layout_units([], [large, one, one]) is None)
  assert_true(preparation_layout_units([], [one], base=full) is None)
  assert_true(
    preparation_layout_units(
      [],
      [OwnedText(1L, copies=1L)],
      base=preparation_string_units(limit),
    )
    is None,
  )
  assert_true(
    preparation_layout_units(
      [Records(-1L, headers=0L, references=0L, words=0L)],
      [],
    )
    is None,
  )
  for
    bad in [
      OwnedText(-1L, copies=0L),
      OwnedWire(-1L, copies=1L),
      OwnedWire(0L, copies=-1L),
      OwnedText(limit, copies=2L),
      OwnedWire(limit, copies=3L),
    ] {
    assert_true(
      preparation_layout_units([], [bad, OwnedText(1L, copies=0L), one]) is None,
    )
  }
}

///|
test "UTF-8 length passes own only their admission controls" {
  let two = preparation_layout_units([preparation_utf8_length_layout(2L)], []).unwrap()
  assert_eq(two.record_headers, 28L)
  assert_eq(two.reference_slots, 14L)
  assert_eq(two.scalar_words, 34L)
  assert_eq(two.owned_utf16_units, 0L)
  assert_eq(two.owned_wire_bytes, 0L)
  assert_eq(preparation_representation_cost(two), Some(832L))
  assert_true(
    preparation_layout_units([preparation_utf8_length_layout(-1L)], []) is None,
  )
}

///|
test "writer demand is independent of the complete input inventory" {
  let groups = [(7L, 2L), (1L, 6L)]
  assert_eq(preparation_count(groups), Some(20L))
  assert_eq(preparation_writer_bound(20, groups), Some(20))
  assert_eq(preparation_writer_bound(19, groups), Some(19))
  assert_eq(preparation_writer_bound(21, groups), Some(20))
  assert_eq(preparation_writer_bound(0, groups), None)
  assert_eq(preparation_writer_bound(-1, groups), None)
  assert_eq(preparation_writer_bound(4, [(8L, 1L), (-1L, 0L)]), None)
  assert_eq(
    preparation_writer_bound(4, [(9223372036854775807L, 1L), (1L, 1L)]),
    None,
  )
  assert_eq(preparation_writer_bound(4, [(2147483648L, 1L)]), Some(4))
}

///|
test "JSON escaping applies only to independently quoted text" {
  let escaped_utf16 = [(2L, 3L), (1L, 1L)]
  assert_eq(preparation_count([(5L, 2L)], escaped_utf16~), Some(52L))
  assert_eq(preparation_writer_bound(51, [(5L, 2L)], escaped_utf16~), Some(51))
  let max = 9223372036854775807L
  assert_eq(
    preparation_count([(1L, 1L)], escaped_utf16=[(max / 6L, 1L)]),
    Some(max),
  )
  for invalid in [[(-1L, 0L)], [(0L, -1L)], [(max, 3L)], [(max / 6L + 1L, 1L)]] {
    assert_eq(preparation_writer_bound(1, [], escaped_utf16=invalid), None)
  }
}
