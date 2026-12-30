///|
// The emitter supplies the actual extent. Only the closed authorization
// strings can exceed a protocol CID's quoted length. Price the complete
// document before allocating either wire, parsing, sealing, or binding it.
fn native_model_invocation_scope_construction(
  body : @encode.EncodingConstructionGeometry,
  sealed_bytes : Int32,
  count : Int32,
  boundary : @publication.ModelInvocationBoundary,
) -> (Int64, Int64)? {
  let nodes = body.nodes + 1
  let fields = body.fields + 1
  let strings = body.strings + 1
  let width = body.largest_object + 1
  let mut longest = 71L
  for
    text in [
      boundary.account_id,
      boundary.configuration_cid,
      boundary.entry_id,
      boundary.principal,
      boundary.connection,
      boundary.resource,
      boundary.context_cid,
    ] {
    longest = Int64::max(longest, 6L * text.length().to_int64())
  }
  let longest = Int64::min(longest, sealed_bytes.to_int64()).to_int()
  guard @source.json_source_geometry_construction_extent(
      {
        input_bytes: sealed_bytes,
        input_utf16_units: sealed_bytes,
        objects: body.objects,
        arrays: body.arrays,
        fields,
        quoted_tokens: strings + fields,
        quoted_raw_utf16_units: sealed_bytes,
        longest_quoted_raw_utf16: longest,
        atoms: 2,
        longest_atom_utf16: 16,
        depth_upper: body.depth,
        node_upper: nodes,
      },
      nodes,
      body.depth,
    )
    is Some(parser) &&
    @canonical.source_conversion_construction_extent(
      nodes,
      fields,
      body.objects,
      body.arrays,
      body.depth,
      longest,
      largest_object_width=Some(width),
    )
    is Some(tree) &&
    @publication.protocol_wire_validation_construction_extent(nodes.to_int64())
    is Some(validation) &&
    @encode.text_writer_live_key_inventory(sealed_bytes, fields, body.depth)
    is Some(writer) &&
    @encode.hash_writer_live_key_inventory(fields, body.depth) is Some(hasher) &&
    @shape.collection_construction_extent({
      // The scope keeps one slot-reference array. Binding also has
      // three temporary arrays (slot originals and two CID comparisons).
      records: 12L,
      record_references: 23L,
      record_words: 14L,
      reference_arrays: 4L,
      reference_items: 4L * count.to_int64(),
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: 0L,
      map_entries: 0L,
    })
    is Some(binding) &&
    @execution.preparation_representation_cost({
      // One canonical forest, its strings and final wire, plus the
      // retained bound slot references and the scope/evidence controls.
      record_headers: tree.retained.record_headers + strings.to_int64() + 15L,
      reference_slots: tree.retained.reference_slots +
      36L +
      3L * count.to_int64(),
      scalar_words: tree.retained.scalar_words + 14L,
      owned_utf16_units: 2L * sealed_bytes.to_int64(),
      owned_wire_bytes: 0L,
    })
    is Some(retained) &&
    @execution.preparation_representation_cost({
      record_headers: parser.record_headers +
      tree.scratch.record_headers +
      2L * validation.record_headers +
      2L * writer.record_headers +
      hasher.record_headers +
      binding.record_headers,
      reference_slots: parser.reference_slots +
      tree.scratch.reference_slots +
      2L * validation.reference_slots +
      2L * writer.reference_slots +
      hasher.reference_slots +
      binding.reference_slots,
      scalar_words: parser.scalar_words +
      tree.scratch.scalar_words +
      2L * validation.scalar_words +
      2L * writer.scalar_words +
      hasher.scalar_words +
      binding.scalar_words,
      owned_utf16_units: parser.owned_utf16_units +
      tree.scratch_utf16_units +
      2L * writer.owned_utf16_units +
      hasher.owned_utf16_units,
      owned_wire_bytes: hasher.owned_wire_bytes,
    })
    is Some(scratch) else {
    return None
  }
  @execution.checked_preparation_add_product(retained, scratch, 1L).map(working => {
    (retained, working)
  })
}

///|
let native_model_invocation_scope_limit : NativeClientMockModelIssue = Model(
  @infer.Model(@model.Ledger(@resources.RetentionLimit)),
)

///|
fn native_model_invocation_scope_extent(
  body : @encode.EncodingConstructionGeometry,
  limits : @checkpoint.WireLimits,
) -> Result[(Int32, Int32), NativeClientMockModelIssue] {
  // The sealed object adds one field, whose SHA-256 CID is always 71 bytes.
  let bytes = body.bytes + ",\"self_cid\":\"\"".length() + 71
  let nodes = body.nodes + 1
  if bytes > limits.max_wire_bytes || nodes > limits.max_nodes {
    return Err(native_model_invocation_scope_limit)
  }
  Ok((bytes, nodes))
}
