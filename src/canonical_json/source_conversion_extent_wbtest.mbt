///|
test "original canonical Source conversion keeps independent tree and text quantities" {
  let small = source_conversion_construction_extent(7, 3, 2, 1, 3, 7).unwrap()
  let text = source_conversion_construction_extent(7, 3, 2, 1, 3, 70).unwrap()
  assert_eq(small.retained, text.retained)
  assert_true(text.retained_utf16_units > small.retained_utf16_units)
  assert_true(text.scratch_utf16_units > small.scratch_utf16_units)
  let tree = source_conversion_construction_extent(70, 3, 2, 1, 3, 7).unwrap()
  assert_true(tree.retained.record_headers > small.retained.record_headers)
  assert_eq(tree.retained_utf16_units, small.retained_utf16_units)
  assert_true(source_conversion_construction_extent(7, 8, 2, 1, 3, 7) is None)
  assert_true(source_conversion_construction_extent(7, 3, 2, 1, 3, -1) is None)
}

///|
test "shaped Source conversion reserves ancestor maps across sibling objects" {
  let whole = source_conversion_construction_extent(601, 300, 300, 1, 2, 0).unwrap()
  let shaped = source_conversion_construction_extent(
    601,
    300,
    300,
    1,
    2,
    0,
    largest_object_width=Some(1),
  ).unwrap()
  assert_eq(shaped.retained, whole.retained)
  assert_eq(shaped.retained_utf16_units, whole.retained_utf16_units)
  assert_eq(shaped.scratch_utf16_units, whole.scratch_utf16_units)
  let all_maps = @shape.map_construction_extent(300L, 300L).unwrap()
  let live_maps = @shape.map_construction_extent(3L, 6L).unwrap()
  assert_eq(
    whole.scratch.record_headers - shaped.scratch.record_headers,
    all_maps.record_headers - live_maps.record_headers,
  )
  assert_eq(
    whole.scratch.reference_slots - shaped.scratch.reference_slots,
    all_maps.reference_slots - live_maps.reference_slots,
  )
  assert_eq(
    whole.scratch.scalar_words - shaped.scratch.scalar_words,
    all_maps.scalar_words - live_maps.scalar_words,
  )
  assert_true(
    source_conversion_construction_extent(
      601,
      300,
      300,
      1,
      2,
      0,
      largest_object_width=Some(0),
    )
    is None,
  )
}

///|
test "Source conversion rejects a duplicate after the parent resumes" {
  let input =
    #|{"é":{"x":1},"b":{"x":1},"e\u0301":2}
  let source = @source.parse_json_bytes_preserving(@utf8.encode(input), {
    max_input_bytes: 100,
    max_nodes: 8,
    max_depth: 4,
  }).unwrap()
  let rejected = try {
    ignore(from_source(source, 8, 4, 100))
    false
  } catch {
    DuplicateKey("é") => true
    _ => false
  }
  assert_true(rejected)
}
