///|
/// Prices the common submitted-row decoder and returns retained and working
/// extents plus the parser node ceiling for physical allocator quotes.
pub fn client_submitted_journal_decode_construction(
  stage : ClientSubmittedJournalConstruction,
) -> (Int64, Int64, Int32)? {
  if stage
    is SubmittedJournalStateManifest(bytes, manifest, longest, nodes, depth) {
    return submitted_state_manifest_decode_construction(
      bytes, manifest, longest, nodes, depth,
    )
  }
  let outer_nodes = 16
  let outer_depth = 2
  let (bytes, text_units, nodes, depth) = match stage {
    SubmittedJournalParse(bytes) => (bytes, 0L, outer_nodes, outer_depth)
    SubmittedJournalIntent(bytes, _, nodes, depth) => (bytes, 0L, nodes, depth)
    SubmittedJournalCanonical(bytes, text_units, nodes, depth) =>
      (bytes, text_units, nodes, depth)
    SubmittedJournalRetained(bytes, text_units, nodes, depth) =>
      (bytes, text_units, nodes, depth)
    SubmittedJournalStateManifest(_, _, _, _, _) => return None
  }
  if bytes <= 0 ||
    bytes >= 2147483519 ||
    nodes < 1 ||
    nodes > bytes ||
    depth < 0 ||
    depth > 64 ||
    text_units < 0L ||
    text_units > 3L * bytes.to_int64() {
    return None
  }
  guard @execution.preparation_representation_cost(
      client_submitted_journal_retained_inventory(bytes, text_units),
    )
    is Some(retained) else {
    return None
  }
  if stage is SubmittedJournalRetained(_, _, _, _) {
    return Some((retained, retained, nodes))
  }
  guard @decode.preserving_json_admission_construction_inventory(
      bytes, outer_nodes, outer_depth,
    )
    is Some(outer_parser) &&
    @source.json_tree_retained_construction_extent(
      outer_nodes,
      outer_nodes - 1,
      1,
      0,
      bytes.to_int64(),
    )
    is Some(outer_tree) &&
    submitted_journal_fixed_nested_construction(bytes) is Some(nested) else {
    return None
  }
  let outer : @execution.PreparationRepresentationUnits = {
    record_headers: outer_tree.record_headers,
    reference_slots: outer_tree.reference_slots,
    scalar_words: outer_tree.scalar_words,
    owned_utf16_units: outer_tree.owned_utf16_units,
    owned_wire_bytes: 0L,
  }
  let first : @execution.PreparationRepresentationUnits = {
    record_headers: outer_parser.record_headers,
    reference_slots: outer_parser.reference_slots,
    scalar_words: outer_parser.scalar_words,
    owned_utf16_units: outer_parser.owned_utf16_units,
    owned_wire_bytes: 0L,
  }
  let scratch = if stage is SubmittedJournalParse(_) {
    let scan = @source.json_source_preflight_control_extent()
    // The outer parser backs the admitted row and the borrowed intent String.
    // Only the preflight controls are new before the grammar reservation.
    @execution.compose_preparation_representation([
      first,
      client_run_decode_units(
        scan.record_headers,
        scan.reference_slots,
        scan.scalar_words,
        0L,
        0L,
      ),
    ])
  } else if stage is SubmittedJournalIntent(_, intent_bytes, _, _) {
    guard intent_bytes > 0 &&
      intent_bytes <= bytes &&
      nodes <= intent_bytes &&
      depth > 0 &&
      @decode.preserving_json_parser_construction_inventory(
        intent_bytes, nodes, depth,
      )
      is Some(parser) else {
      return None
    }
    // The outer tree and previously admitted reference remain live here.
    @execution.compose_preparation_representation([
      outer,
      client_run_decode_units(
        parser.record_headers,
        parser.reference_slots,
        parser.scalar_words,
        parser.owned_utf16_units,
        0L,
      ),
    ])
  } else {
    let n = nodes.to_int64()
    let d = depth.to_int64() + 1L
    // from_source(data_keys=true): one value variant and field tuple per node;
    // output/FrozenArray collections, active duplicate-key Maps and recursive
    // map/sort controls. Strings borrow the SAME parsed Source text. Whole-tree
    // array/map endpoints deliberately overbound the actual disjoint shapes.
    guard submitted_journal_canonical_conversion(n, d) is Some(canonical) &&
      @source.json_tree_retained_construction_extent(
        nodes,
        nodes - 1,
        nodes,
        0,
        bytes.to_int64(),
      )
      is Some(tree) &&
      @encode.text_writer_construction_inventory(bytes, nodes, depth)
      is Some(text) &&
      @encode.hash_writer_construction_inventory(nodes + 4, depth + 1)
      is Some(hash) &&
      @encode.text_writer_construction_inventory(
        bytes, outer_nodes, outer_depth,
      )
      is Some(comparison) else {
      return None
    }
    // Text emission, hash and full-row canonical comparison are sequential,
    // but conservatively co-count their bounded controls and buffers here.
    // The original body and both returned text domains remain in retained.
    let rest : @execution.PreparationRepresentationUnits = {
      record_headers: canonical.record_headers +
      tree.record_headers +
      text.record_headers +
      hash.record_headers +
      comparison.record_headers +
      2L,
      reference_slots: canonical.reference_slots +
      tree.reference_slots +
      text.reference_slots +
      hash.reference_slots +
      comparison.reference_slots +
      3L,
      scalar_words: canonical.scalar_words +
      tree.scalar_words +
      text.scalar_words +
      hash.scalar_words +
      comparison.scalar_words +
      2L,
      owned_utf16_units: tree.owned_utf16_units +
      text.owned_utf16_units +
      hash.owned_utf16_units +
      comparison.owned_utf16_units,
      owned_wire_bytes: hash.owned_wire_bytes + bytes.to_int64(),
    }
    @execution.compose_preparation_representation([outer, rest])
  }
  guard scratch is Some(scratch) &&
    @execution.compose_preparation_representation([scratch, nested])
    is Some(total) &&
    @execution.preparation_representation_cost(total) is Some(cost) &&
    @execution.checked_preparation_add_product(retained, cost, 1L)
    is Some(execution) else {
    return None
  }
  Some((retained, execution, nodes))
}

///|
fn submitted_journal_canonical_conversion(
  n : Int64,
  depth_with_root : Int64,
) -> @shape.CollectionConstructionExtent? {
  let d = depth_with_root
  @shape.collection_construction_extent({
    records: 2L * n + 8L * d + 1L,
    record_references: 4L * n + 16L * d,
    record_words: 3L * n + 12L * d,
    reference_arrays: 2L * n + 1L,
    reference_items: 3L * n,
    scalar_arrays: 0L,
    scalar_items: 0L,
    maps: Int64::min(n, d),
    map_entries: n,
  })
}

///|
// The reference decodes its epoch, and the admission decodes its request.
// Keep those small fixed codec envelopes when sizing the variable intent.
fn submitted_journal_fixed_nested_construction(
  row_bytes : Int32,
) -> @execution.PreparationRepresentationUnits? {
  let reference_bytes = CLIENT_SUBMISSION_REFERENCE_RECORD_BYTES
  guard @decode.preserving_json_admission_construction_inventory(
      reference_bytes, 32, 4,
    )
    is Some(reference) &&
    submitted_journal_canonical_conversion(32L, 5L) is Some(canonical) &&
    @encode.text_writer_construction_inventory(reference_bytes, 32, 4)
    is Some(reference_writer) &&
    @decode.preserving_json_admission_construction_inventory(8192, 8, 2)
    is Some(admission) &&
    @encode.text_writer_construction_inventory(8192, 8, 2)
    is Some(admission_writer) &&
    client_run_decode_request_construction() is Some(request) else {
    return None
  }
  @execution.compose_preparation_representation([
    client_run_decode_units(
      3L * reference.record_headers +
      canonical.record_headers +
      3L * reference_writer.record_headers +
      32L,
      3L * reference.reference_slots +
      canonical.reference_slots +
      3L * reference_writer.reference_slots +
      64L,
      3L * reference.scalar_words +
      canonical.scalar_words +
      3L * reference_writer.scalar_words +
      32L,
      3L * (reference.owned_utf16_units + reference_writer.owned_utf16_units),
      // UTF8 encoding occurs before the nested parsers check their own byte
      // limits. Its source still belongs to the already bounded outer row.
      3L * reference_bytes.to_int64() + row_bytes.to_int64(),
    ),
    client_run_decode_units(
      admission.record_headers + admission_writer.record_headers,
      admission.reference_slots + admission_writer.reference_slots,
      admission.scalar_words + admission_writer.scalar_words,
      admission.owned_utf16_units + admission_writer.owned_utf16_units,
      8192L,
    ),
    request,
  ])
}

///|
// The original state envelope backs its parsed strings and canonical rewrite.
// The nested Manifest uses the existing contract decoder's parser, conversion
// and writers measured from this wire. Its Artifact validations run in order.
fn submitted_state_manifest_decode_construction(
  envelope : Int32,
  manifest : Int32,
  longest : Int32,
  nodes : Int32,
  depth : Int32,
) -> (Int64, Int64, Int32)? {
  guard envelope <= CLIENT_RUN_STATE_ORIGINAL_BYTES &&
    manifest > 65536 &&
    manifest < envelope &&
    longest >= 0 &&
    longest <= manifest &&
    nodes >= 1 &&
    nodes <= 8192 &&
    depth >= 1 &&
    depth <= 64 &&
    @decode.preserving_json_admission_construction_inventory(envelope, 8, 1)
    is Some(parser) &&
    @encode.text_writer_construction_inventory(envelope, 8, 1) is Some(writer) &&
    client_run_decode_definition_construction(
      bytes=manifest,
      longest~,
      output_bytes=manifest,
      nodes~,
      depth~,
    )
    is Some(nested) &&
    @source.json_tree_retained_construction_extent(
      nodes,
      nodes - 1,
      nodes,
      0,
      manifest.to_int64(),
    )
    is Some(tree) &&
    @publication.protocol_wire_validation_construction_extent(nodes.to_int64())
    is Some(validation) else {
    return None
  }
  let retained = client_run_decode_units(
    tree.record_headers + 4L,
    tree.reference_slots + 12L,
    tree.scalar_words + 4L,
    tree.owned_utf16_units + envelope.to_int64(),
    0L,
  )
  let envelope_codec = client_run_decode_units(
    parser.record_headers + writer.record_headers,
    parser.reference_slots + writer.reference_slots,
    parser.scalar_words + writer.scalar_words,
    parser.owned_utf16_units + writer.owned_utf16_units,
    envelope.to_int64(),
  )
  guard @execution.preparation_representation_cost(retained) is Some(holding) &&
    @execution.compose_preparation_representation([
      retained,
      envelope_codec,
      nested,
      client_run_decode_units(
        validation.record_headers,
        validation.reference_slots,
        validation.scalar_words,
        0L,
        0L,
      ),
    ])
    is Some(working) &&
    @execution.preparation_representation_cost(working) is Some(peak) else {
    return None
  }
  Some((holding, peak, nodes))
}
