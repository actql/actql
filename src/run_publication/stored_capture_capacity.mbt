///|
fn preflight_stored_capture(
  wire : String,
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> (@source.JsonSourceGeometry, Int32?)? {
  let measured = @source.preflight_json_source_with_width(
    wire,
    { max_input_bytes: bytes, max_nodes: nodes, max_depth: depth, },
    data_keys=true,
  )
  guard measured is Some((shape, _)) &&
    review_original_geometry_fits(shape, nodes, depth) else {
    return None
  }
  measured
}

///|
// The original whole-codec quote remains the upper bound and the fallback
// when this Read cannot establish the shape for the closed captured Run.
fn stored_capture_capacity(
  shape : @source.JsonSourceGeometry,
  largest_object : Int32?,
  wire_bound : Int32,
) -> @capacity.CapacityEstimate[EffectPreviewIdentityConstructionInventory]? {
  let geometry = review_original_geometry(shape, shape.fields)
  guard protocol_wire_codec_construction_inventory(
      shape.input_bytes,
      geometry.nodes,
      geometry.depth,
      geometry=Some(geometry),
      live_keys=Some(0),
    )
    is Some(upper_bound) else {
    return None
  }
  let estimate = stored_capture_estimate(shape, largest_object, wire_bound)
  let upper_bound = match estimate {
    Some(measured) => publication_inventory_max(upper_bound, measured)
    None => upper_bound
  }
  Some({ upper_bound, estimate, })
}

///|
// parse_contract_wire owns the Source tree during one from_source conversion.
// The parser and converter have returned by protocol validation, self-CID
// hashing and final emission. These stages retain the same canonical value.
fn stored_capture_estimate(
  shape : @source.JsonSourceGeometry,
  largest_object : Int32?,
  wire_bound : Int32,
) -> EffectPreviewIdentityConstructionInventory? {
  guard largest_object is Some(largest_object) &&
    wire_bound >= shape.input_bytes else {
    return None
  }
  let { bytes, nodes, depth, arrays, objects, fields, strings, .. } = review_original_geometry(
    shape, largest_object,
  )
  // Text preserves string data, but canonical spelling can use six bytes
  // for one raw quoted unit. Allow the full observed separators and an
  // independent bound per atom (the writer's numeric scratch is 25 units).
  let text_bytes = Int64::min(
    wire_bound.to_int64(),
    bytes.to_int64() +
    6L * shape.quoted_raw_utf16_units.to_int64() +
    32L * shape.atoms.to_int64(),
  ).to_int()
  // The parser admits one pending key before it verifies the colon. Include
  // that key even for a malformed original that fails at this boundary.
  let parser_fields = if fields < nodes { fields + 1 } else { fields }
  let parser_width = if largest_object < parser_fields {
    largest_object + 1
  } else {
    parser_fields
  }
  guard @source.json_shaped_construction_extent(
      bytes,
      nodes,
      depth,
      parser_fields,
      objects + arrays,
      objects,
      parser_width,
      strings,
      normalize_keys=false,
    )
    is Some(parser) &&
    @json.source_conversion_construction_extent(
      nodes,
      fields,
      objects,
      arrays,
      depth,
      0,
      largest_object_width=Some(largest_object),
    )
    is Some(conversion) &&
    @encode.hash_writer_live_key_inventory(0, depth) is Some(hash) &&
    @encode.text_writer_live_key_inventory(text_bytes, 0, depth) is Some(text) &&
    stored_capture_emit_controls(depth) is Some(emission) else {
    return None
  }
  let retained : EffectPreviewIdentityConstructionInventory = {
    record_headers: conversion.retained.record_headers + 16L,
    reference_slots: conversion.retained.reference_slots + 24L,
    scalar_words: conversion.retained.scalar_words + 16L,
    // Preserving conversion borrows decoded keys and strings from the parser.
    // Retain their backing and the original decoded wire through comparison.
    owned_utf16_units: 2L * bytes.to_int64(),
    owned_wire_bytes: bytes.to_int64(),
  }
  let decode_phase : EffectPreviewIdentityConstructionInventory = {
    record_headers: parser.record_headers + conversion.scratch.record_headers,
    reference_slots: parser.reference_slots + conversion.scratch.reference_slots,
    scalar_words: parser.scalar_words + conversion.scratch.scalar_words,
    owned_utf16_units: parser.owned_utf16_units,
    // UTF-8 encoding for the original preserving parser.
    owned_wire_bytes: bytes.to_int64(),
  }
  // The captured protocol's checked schema DAG bounds pending, growth and
  // popped frames by 24 (see captured_protocol_stack_bound_wbtest). Its only
  // unique arrays borrow the original strings. Charge one detached input copy
  // and the growing seen array at up to four slots per observed quoted token.
  // The fixed packet includes the cursor, per-frame words and references,
  // scalar predicates (including timestamp digit offsets) and local controls.
  // Amount/currency predicates can materialize one character array at a time.
  // Its scalar backing fits at most three times the longest raw quoted token.
  let string_count = shape.quoted_tokens.to_int64()
  let validation : EffectPreviewIdentityConstructionInventory = {
    record_headers: 96L,
    reference_slots: 192L + 4L * string_count,
    scalar_words: 192L + 3L * shape.longest_quoted_raw_utf16.to_int64(),
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
  // Hashing detaches only the root field array. Descendants remain borrowed.
  // Use the widest object for the root to cover invalid inputs as well.
  let hash_phase : EffectPreviewIdentityConstructionInventory = {
    record_headers: hash.record_headers + emission.record_headers + 20L,
    reference_slots: hash.reference_slots +
    emission.reference_slots +
    6L * largest_object.to_int64() +
    32L,
    scalar_words: hash.scalar_words + emission.scalar_words + 24L,
    owned_utf16_units: hash.owned_utf16_units,
    owned_wire_bytes: hash.owned_wire_bytes,
  }
  let text_phase : EffectPreviewIdentityConstructionInventory = {
    record_headers: text.record_headers + emission.record_headers,
    reference_slots: text.reference_slots + emission.reference_slots,
    scalar_words: text.scalar_words + emission.scalar_words,
    owned_utf16_units: text.owned_utf16_units,
    owned_wire_bytes: 0L,
  }
  let scratch = publication_inventory_max(
    decode_phase,
    publication_inventory_max(
      validation,
      publication_inventory_max(hash_phase, text_phase),
    ),
  )
  publication_inventory_add(retained, scratch)
}

///|
// The synchronous canonical emitter has one variant and one cursor per open
// container, with one Array of parent continuations. Those controls are
// separate from the ordered text/hash writer's own container frames.
fn stored_capture_emit_controls(
  depth : Int32,
) -> @shape.CollectionConstructionExtent? {
  let frames = depth.to_int64() + 1L
  @shape.collection_construction_extent({
    records: 2L * frames + 6L,
    record_references: 3L * frames + 8L,
    record_words: 2L * frames + 8L,
    reference_arrays: 1L,
    reference_items: frames,
    scalar_arrays: 0L,
    scalar_items: 0L,
    maps: 0L,
    map_entries: 0L,
  })
}
