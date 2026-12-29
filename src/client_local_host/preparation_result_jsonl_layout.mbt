///|
/// Quote the saved row before grammar admission, then its text encoding. DATA keys and values retain their
/// decoded spelling. The caller separately owns the raw frame and row wire.
pub fn saved_result_observed_text_cost(
  shape : @source.JsonSourceGeometry,
  limits : @source.ParseLimits,
  csv_quoting_quantum~ : Int32? = None,
) -> (Int64, Int64, Int64)? {
  let nodes = Int32::min(shape.node_upper, limits.max_nodes)
  let depth = Int32::min(shape.depth_upper, limits.max_depth)
  let fields = Int32::min(shape.fields, nodes)
  let objects = Int32::min(shape.objects, nodes)
  let arrays = Int32::min(shape.arrays, nodes)
  let containers = Int64::min(
    nodes.to_int64(),
    objects.to_int64() + arrays.to_int64(),
  ).to_int()
  guard nodes >= 1 &&
    depth >= 1 &&
    @source.json_shaped_construction_extent(
      shape.input_bytes,
      nodes,
      limits.max_depth,
      fields,
      containers,
      objects,
      fields,
      Int32::min(shape.quoted_tokens, nodes),
      normalize_keys=false,
    )
    is Some(grammar) &&
    compilation_canonical_layout({
      nodes,
      arrays,
      objects,
      fields: Int32::min(fields, nodes - 1),
      depth,
      largest_object: Int32::min(fields, nodes - 1),
    })
    is Some(canonical) else {
    return None
  }
  let input_bytes = shape.input_bytes.to_int64()
  let source : @execution.PreparationRepresentationUnits = {
    record_headers: grammar.record_headers + 4L,
    reference_slots: grammar.reference_slots + 6L,
    scalar_words: grammar.scalar_words + 6L,
    // The existing byte entrance encodes the framed String and decodes it
    // again before grammar admission. The returned tree borrows parsed text.
    owned_utf16_units: grammar.owned_utf16_units + input_bytes,
    owned_wire_bytes: input_bytes,
  }
  // Reordering fields does not add punctuation or text. Unescaped scalar
  // text keeps its spelling under DATA admission. Give each atom a new
  // finite number's full spelling, then apply the existing writer limit.
  let canonical_bytes = input_bytes + 25L * shape.atoms.to_int64()
  let output_bytes = Int64::min(
    limits.max_input_bytes.to_int64(),
    canonical_bytes,
  ).to_int()
  // CSV can double quotes in nested values and add a quote pair and
  // delimiter for each cell. Its encoder can build this text before
  // the final wire limit rejects it, so reserve the intermediate too.
  let (csv_bytes, csv_buffers) : (
    Int64,
    @execution.PreparationRepresentationUnits,
  ) = match csv_quoting_quantum {
    Some(quantum) => {
      guard quantum > 0 else { return None }
      let quantum = quantum.to_int64()
      let fields = fields.to_int64()
      let bytes = canonical_bytes +
        shape.quoted_raw_utf16_units.to_int64() +
        2L * shape.quoted_tokens.to_int64() +
        3L * fields +
        1L
      // Keep the accumulated pieces, one live escape step, and the completed
      // cell and row copies. The serializer supplies its existing step width.
      let pieces = (bytes + quantum - 1L) / quantum + fields
      (
        bytes,
        {
          record_headers: pieces + quantum + 2L * fields,
          reference_slots: 2L * pieces + 2L * quantum + 4L * fields,
          scalar_words: 0L,
          owned_utf16_units: 4L * bytes,
          owned_wire_bytes: bytes,
        },
      )
    }
    None =>
      (
        0L,
        {
          record_headers: 0L,
          reference_slots: 0L,
          scalar_words: 0L,
          owned_utf16_units: 0L,
          owned_wire_bytes: 0L,
        },
      )
  }
  guard @encode.text_writer_construction_inventory(output_bytes, nodes, depth)
    is Some(writer) &&
    compilation_canonical_emitter_layout(depth) is Some(emitter) else {
    return None
  }
  let writer_units : @execution.PreparationRepresentationUnits = {
    record_headers: writer.record_headers + 6L,
    reference_slots: writer.reference_slots + 12L + 2L * fields.to_int64(),
    scalar_words: writer.scalar_words + 8L,
    // Keep the admitted text, its framed copy and the UTF8 output.
    owned_utf16_units: writer.owned_utf16_units +
    shape.quoted_raw_utf16_units.to_int64() +
    output_bytes.to_int64() +
    1L,
    owned_wire_bytes: output_bytes.to_int64() + 1L,
  }
  guard @execution.compose_preparation_representation([
      source,
      canonical.tree,
      canonical.temporary,
    ])
    is Some(decode) &&
    @execution.compose_preparation_representation([
      canonical.tree,
      writer_units,
      emitter,
      csv_buffers,
    ])
    is Some(encode) &&
    @execution.preparation_representation_cost(decode) is Some(decode_bytes) &&
    @execution.preparation_representation_cost(encode) is Some(encode_bytes) else {
    return None
  }
  Some(
    (
      Int64::max(decode_bytes, encode_bytes),
      Int64::max(csv_bytes, output_bytes.to_int64() + 1L),
      Int64::max(decode.reference_slots, encode.reference_slots),
    ),
  )
}
