///|
test "canonical emission keeps the raw forest before a narrower writer limit" {
  let raw = preparation_json_forest_units([(1L, 1L)]).unwrap()
  assert_eq(raw.record_headers, 23L)
  assert_eq(raw.reference_slots, 84L)
  assert_eq(raw.scalar_words, 42L)
  assert_true(preparation_json_forest_units([(-1L, 1L)]) is None)
  assert_true(
    preparation_json_forest_units([(4611686018427387904L, 1L)]) is None,
  )
  let writer = @encode.text_writer_construction_inventory(64, 1, 1).unwrap()
  let quote = preparation_data_json_emission_units(
    [(2L, 1L)],
    64,
    1,
    [OwnedText(5L, copies=1L), OwnedWire(7L, copies=1L)],
    1,
  ).unwrap()
  // Two raw nodes plus one canonical node with its sort and emit frames.
  assert_eq(quote.record_headers, writer.record_headers + 80L)
  assert_eq(quote.reference_slots, writer.reference_slots + 280L)
  assert_eq(quote.scalar_words, writer.scalar_words + 140L)
  assert_eq(quote.owned_utf16_units, writer.owned_utf16_units + 5L)
  assert_eq(quote.owned_wire_bytes, 7L)
  let limits : @source.ParseLimits = {
    max_input_bytes: 128,
    max_nodes: 8,
    max_depth: 4,
  }
  let input = @source.json_literal_construction_extent(128, 8, 4).unwrap()
  let both = preparation_data_json_emission_units(
    [(2L, 1L)],
    64,
    1,
    [OwnedText(5L, copies=1L), OwnedWire(7L, copies=1L)],
    1,
    parser=Some(limits),
  ).unwrap()
  assert_eq(both.record_headers - quote.record_headers, input.record_headers)
  assert_eq(both.reference_slots - quote.reference_slots, input.reference_slots)
  assert_eq(both.scalar_words - quote.scalar_words, input.scalar_words)
  assert_eq(
    both.owned_utf16_units - quote.owned_utf16_units,
    input.owned_utf16_units,
  )
  assert_eq(both.owned_wire_bytes, quote.owned_wire_bytes)
  assert_true(
    preparation_data_json_emission_units(
      [(2L, 1L)],
      64,
      1,
      [OwnedText(5L, copies=1L), OwnedWire(7L, copies=1L)],
      1,
      parser=Some({ ..limits, max_depth: 0, }),
    )
    is None,
  )
}

///|
test "writer and hash use the same ceiling after validating original extents" {
  let text = @encode.text_writer_construction_inventory(128, 8, 4).unwrap()
  let hash = @encode.hash_writer_construction_inventory(8, 4).unwrap()
  let quote = preparation_json_write_and_hash_units(128L, 8L, 128, 8, 4).unwrap()
  assert_eq(quote.record_headers, text.record_headers + hash.record_headers)
  assert_eq(quote.reference_slots, text.reference_slots + hash.reference_slots)
  assert_eq(quote.scalar_words, text.scalar_words + hash.scalar_words)
  assert_eq(
    quote.owned_utf16_units,
    text.owned_utf16_units + hash.owned_utf16_units,
  )
  assert_eq(quote.owned_wire_bytes, hash.owned_wire_bytes)
  for bound in [129L, 2147483647L] {
    assert_true(
      preparation_json_write_and_hash_units(bound, bound, 128, 8, 4) ==
      Some(quote),
    )
  }
  for invalid in [-1L, 0L, 2147483648L] {
    assert_true(
      preparation_json_write_and_hash_units(invalid, 8L, 128, 8, 4) is None,
    )
    assert_true(
      preparation_json_write_and_hash_units(128L, invalid, 128, 8, 4) is None,
    )
  }
  assert_true(preparation_hash_writer_units(0, 0) is Some(_))
  assert_true(preparation_hash_writer_units(-1, 0) is None)
  assert_true(preparation_hash_writer_units(0, -1) is None)
}

///|
test "writer copies exclude only their own separately retained output text" {
  let original = @encode.text_writer_construction_inventory(64, 7, 3).unwrap()
  for kept in [0, 1, 2] {
    let quote = preparation_json_writer_units(
      64,
      7,
      3,
      copies=2,
      retained_outputs=kept,
    ).unwrap()
    assert_eq(quote.record_headers, 2L * original.record_headers)
    assert_eq(quote.reference_slots, 2L * original.reference_slots)
    assert_eq(quote.scalar_words, 2L * original.scalar_words)
    assert_eq(
      quote.owned_utf16_units,
      2L * original.owned_utf16_units - 64L * kept.to_int64(),
    )
    assert_eq(quote.owned_wire_bytes, 0L)
  }
  assert_true(preparation_json_writer_units(64, 7, 3, copies=0) is None)
  assert_true(
    preparation_json_writer_units(64, 7, 3, retained_outputs=-1) is None,
  )
  assert_true(
    preparation_json_writer_units(64, 7, 3, copies=2, retained_outputs=3)
    is None,
  )
  assert_true(
    preparation_json_writer_units(2147483647, 7, 3, copies=2147483647) is None,
  )
}

///|
test "checked copies preserve wire backing and reject overflow in each dimension" {
  let zero = empty_preparation_units()
  let single = { ..zero, owned_wire_bytes: 1L, }
  let max = 9223372036854775807L
  assert_eq(scale_preparation_units(single, max).unwrap().owned_wire_bytes, max)
  assert_true(scale_preparation_units(single, 0L) == Some(zero))
  assert_true(scale_preparation_units(single, -1L) is None)
  for
    wide in [
      { ..zero, record_headers: max, },
      { ..zero, reference_slots: max, },
      { ..zero, scalar_words: max, },
      { ..zero, owned_utf16_units: max, },
      { ..zero, owned_wire_bytes: max, },
    ] {
    assert_true(scale_preparation_units(wide, 2L) is None)
  }
  assert_true(
    scale_preparation_units({ ..zero, owned_wire_bytes: -1L, }, 0L) is None,
  )
}

///|
test "JSON forest count composition checks every group before a shared writer" {
  let units = preparation_json_forest_units([(1L, 2L), (2L, 1L)]).unwrap()
  // One raw node is 23 headers, 84 slots and 42 words, including
  // the map, field and value arrays. No output bytes escape this stage.
  assert_eq(units.record_headers, 92L)
  assert_eq(units.reference_slots, 336L)
  assert_eq(units.scalar_words, 168L)
  let max = 9223372036854775807L
  for
    groups in [
      [(max, 3L)],
      [(max, 1L), (max, 1L), (2L, 1L)],
      [(1L, 1L), (-1L, 0L)],
      [(0L, -1L)],
    ] {
    assert_true(preparation_json_forest_units(groups) is None)
  }
}

///|
test "known unordered key controls can outlive a smaller writer node allowance" {
  let keys = @encode.text_writer_live_key_inventory(64, 4, 2).unwrap()
  let prefix = preparation_json_writer_units(64, 1, 2, live_keys=4).unwrap()
  assert_eq(prefix.record_headers, keys.record_headers)
  assert_eq(prefix.reference_slots, keys.reference_slots)
  assert_eq(prefix.scalar_words, keys.scalar_words)
  assert_eq(prefix.owned_utf16_units, keys.owned_utf16_units)
  assert_true(preparation_json_writer_units(64, 1, 2, live_keys=0) is Some(_))
  assert_true(preparation_json_writer_units(64, 0, 2, live_keys=4) is None)
  assert_true(preparation_json_writer_units(64, 1, 2, live_keys=-1) is None)
}

///|
test "emission covers the same from_json traversal at every writer depth" {
  for (nodes, depth) in [(1, 0), (1, 1), (2, 2), (8, 2), (128, 128), (65536, 8)] {
    let converted = preparation_canonical_json_units(nodes, depth).unwrap()
    let emitted = preparation_data_json_emission_units([], 64, nodes, [], depth).unwrap()
    assert_true(converted.record_headers <= emitted.record_headers)
    assert_true(converted.reference_slots <= emitted.reference_slots)
    assert_true(converted.scalar_words <= emitted.scalar_words)
  }
}
