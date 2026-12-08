///|
test "stored capture reservation uses measured shape and retains the unknown fallback" {
  let wire = "{\"data\":[" +
    "{\"x\":1},".repeat(2047) +
    "{\"x\":1}],\"metadata\":{\"list\":[{\"a\":0,\"b\":1,\"c\":2}]}}"
  let bytes = wire.length()
  let (measured, width) = review_original_wire_preflight(
    wire,
    bytes,
    bytes,
    64,
    measure_object_width=true,
  ).unwrap()
  assert_eq(width, Some(3))
  assert_eq(measured.fields, 2054)
  let known = stored_capture_capacity(measured, width, bytes).unwrap()
  let (unobserved, unknown_width) = review_original_wire_preflight(
    wire, bytes, bytes, 64,
  ).unwrap()
  let unknown = stored_capture_capacity(unobserved, unknown_width, bytes).unwrap()
  assert_true(unknown.estimate is None)
  assert_eq(
    known.upper_bound.reference_slots,
    unknown.for_reservation().reference_slots,
  )
  let estimate = known.for_reservation()
  assert_true(estimate.reference_slots < known.upper_bound.reference_slots)
  assert_true(estimate.scalar_words < known.upper_bound.scalar_words)

  // The parser and complete canonical tree coexist during conversion. The
  // reservation cannot drop either live forest when the keys are narrow.
  let parser = @source.json_shaped_construction_extent(
    bytes,
    measured.node_upper,
    measured.depth_upper,
    measured.fields + 1,
    measured.objects + measured.arrays,
    measured.objects,
    4,
    Int32::min(measured.node_upper, measured.quoted_tokens),
    normalize_keys=false,
  ).unwrap()
  let canonical = @json.source_conversion_construction_extent(
    measured.node_upper,
    measured.fields,
    measured.objects,
    measured.arrays,
    measured.depth_upper,
    0,
  ).unwrap()
  assert_true(
    estimate.record_headers >=
    parser.record_headers +
    canonical.retained.record_headers +
    canonical.scratch.record_headers,
  )
  assert_true(
    estimate.reference_slots >=
    parser.reference_slots +
    canonical.retained.reference_slots +
    canonical.scratch.reference_slots,
  )
  assert_true(
    estimate.scalar_words >=
    parser.scalar_words +
    canonical.retained.scalar_words +
    canonical.scratch.scalar_words,
  )
}

///|
test "stored capture preflight ignores quoted punctuation and handles sibling widths" {
  let wire =
    #|{"a":{"x":1,"y":2},"b":["{\"z\":1}",{"a":0,"b":1,"c":2,"d":3}]}
  let (shape, width) = review_original_wire_preflight(
    wire,
    wire.length(),
    wire.length(),
    64,
    measure_object_width=true,
  ).unwrap()
  assert_eq(width, Some(4))
  assert_eq(shape.fields, 8)
  // Over-depth input retains the original limit refusal. A width frame is
  // never read beyond the storage funded for this preflight.
  assert_true(
    review_original_wire_preflight(
      wire,
      wire.length(),
      wire.length(),
      2,
      measure_object_width=true,
    )
    is None,
  )
}
