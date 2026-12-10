///|
// Every parsed JSON value consumes at least one byte of its input. The intent
// is carried inside the row, so its input cannot exceed the measured row.
fn client_submitted_journal_parse_nodes(row_bytes : Int32) -> Int32 {
  Int32::min(row_bytes, 65536)
}

///|
/// Prices the common submitted-row decoder and returns retained and working
/// extents plus the parser node ceiling for physical allocator quotes.
pub fn client_submitted_journal_decode_construction(
  stage : ClientSubmittedJournalConstruction,
) -> (Int64, Int64, Int32)? {
  let outer_nodes = 16
  let outer_depth = 2
  let (bytes, text_units, nodes, depth, parsing) = match stage {
    SubmittedJournalParse(bytes) =>
      (bytes, 0L, client_submitted_journal_parse_nodes(bytes), 64, true)
    SubmittedJournalCanonical(bytes, text_units, nodes, depth) =>
      (bytes, text_units, nodes, depth, false)
    SubmittedJournalRetained(bytes, text_units, nodes, depth) =>
      (bytes, text_units, nodes, depth, false)
  }
  if bytes <= 0 ||
    bytes >= 2147483519 ||
    nodes < 1 ||
    nodes > 65536 ||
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
    @decode.preserving_json_parser_construction_inventory(
      bytes,
      nodes,
      Int32::max(1, depth),
    )
    is Some(inner_parser) else {
    return None
  }
  let outer : @execution.PreparationRepresentationUnits = {
    record_headers: outer_tree.record_headers,
    reference_slots: outer_tree.reference_slots,
    scalar_words: outer_tree.scalar_words,
    owned_utf16_units: outer_tree.owned_utf16_units,
    owned_wire_bytes: 0L,
  }
  let parser : @execution.PreparationRepresentationUnits = {
    record_headers: inner_parser.record_headers,
    reference_slots: inner_parser.reference_slots,
    scalar_words: inner_parser.scalar_words,
    owned_utf16_units: inner_parser.owned_utf16_units,
    owned_wire_bytes: 0L,
  }
  let first : @execution.PreparationRepresentationUnits = {
    record_headers: outer_parser.record_headers,
    reference_slots: outer_parser.reference_slots,
    scalar_words: outer_parser.scalar_words,
    owned_utf16_units: outer_parser.owned_utf16_units,
    owned_wire_bytes: 0L,
  }
  let scratch = if parsing {
    // Outer parser scratch has returned before the intent parser starts.
    // Its tree/index and original intent text remain beside that parser.
    guard @execution.compose_preparation_representation([outer, parser])
      is Some(inner) &&
      @execution.preparation_representation_cost(first) is Some(first_cost) &&
      @execution.preparation_representation_cost(inner) is Some(inner_cost) else {
      return None
    }
    Int64::max(first_cost, inner_cost)
  } else {
    let n = nodes.to_int64()
    let d = depth.to_int64() + 1L
    // from_source(data_keys=true): one value variant and field tuple per node;
    // output/FrozenArray collections, active duplicate-key Maps and recursive
    // map/sort controls. Strings borrow the SAME parsed Source text. Whole-tree
    // array/map endpoints deliberately overbound the actual disjoint shapes.
    guard @shape.collection_construction_extent({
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
      is Some(canonical) &&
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
    guard @execution.compose_preparation_representation([outer, rest])
      is Some(total) &&
      @execution.preparation_representation_cost(total) is Some(cost) else {
      return None
    }
    cost
  }
  guard @execution.checked_preparation_add_product(retained, scratch, 1L)
    is Some(execution) else {
    return None
  }
  Some((retained, execution, nodes))
}
