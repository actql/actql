///|
test "admission charges keys and temporary ancestry only while the decoder owns them" {
  // Five values, three keys, two objects, one array and four tree edges.
  let retained = preparation_admission_units(5, 3, 2, 1, 4, index_only=true).unwrap()
  assert_eq(retained.record_headers, 27L)
  assert_eq(retained.reference_slots, 80L)
  assert_eq(retained.scalar_words, 60L)
  let complete = preparation_admission_units(5, 3, 2, 1, 4).unwrap()
  assert_eq(complete.record_headers, 82L)
  assert_eq(complete.reference_slots, 253L)
  assert_eq(complete.scalar_words, 210L)
  for units in [retained, complete] {
    assert_eq(units.owned_utf16_units, 0L)
    assert_eq(units.owned_wire_bytes, 0L)
  }
  for index_only in [true, false] {
    assert_true(
      preparation_admission_units(0, 0, 0, 0, 0, index_only~) is Some(_),
    )
    assert_true(
      preparation_admission_units(1, -1, 0, 0, 1, index_only~) is None,
    )
    assert_true(
      preparation_admission_units(1, 0, 0, 0, -1, index_only~) is None,
    )
  }
}

///|
test "measured nodes bound index depth while a byte parser still owns its input" {
  let parser = @source.json_construction_extent(64, 1, 80, normalize_keys=true).unwrap()
  let measured = preparation_indexed_json_bytes_units(
    64,
    4096,
    80,
    source_nodes=Some(1),
  ).unwrap()
  // The single-node index admits one object, field and array at depth one.
  assert_eq(measured.record_headers - parser.record_headers, 43L)
  assert_eq(measured.reference_slots - parser.reference_slots, 124L)
  assert_eq(measured.scalar_words - parser.scalar_words, 101L)
  assert_eq(measured.owned_utf16_units - parser.owned_utf16_units, 64L)
  assert_eq(measured.owned_wire_bytes, 0L)
  assert_true(preparation_indexed_json_bytes_units(64, 1, 80) == Some(measured))
  assert_true(
    preparation_indexed_json_bytes_units(64, 4096, 80, source_nodes=Some(0))
    is None,
  )
  assert_true(preparation_indexed_json_bytes_units(0, 4096, 80) is None)
}

///|
test "the retained index preserves original text and one span per node or field" {
  // Three nodes, two possible fields, five strings and five source spans.
  let index = preparation_borrowed_json_index_units(3, 2, 17L).unwrap()
  assert_eq(index.record_headers, 36L)
  assert_eq(index.reference_slots, 76L)
  assert_eq(index.scalar_words, 95L)
  assert_eq(index.owned_utf16_units, 17L)
  assert_eq(index.owned_wire_bytes, 0L)
  assert_true(preparation_borrowed_json_index_units(0, 1, 1L) is None)
  assert_true(preparation_borrowed_json_index_units(1, -1, 1L) is None)
  assert_true(preparation_borrowed_json_index_units(1, 1, -1L) is None)
}
