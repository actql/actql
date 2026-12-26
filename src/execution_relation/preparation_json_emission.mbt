///|
/// Raw Json tags, numeric spellings and field pairs, with the Map and the
/// original, sorted and copied field arrays. This material exists before
/// the writer can refuse a narrower ceiling.
/// Each pair is a node bound and the number of simultaneous copies. Size
/// the underlying collections once using the complete node population.
pub fn preparation_json_forest_units(
  groups : Array[(Int64, Int64)],
) -> PreparationRepresentationUnits? {
  guard preparation_count(groups) is Some(nodes) else { return None }
  preparation_layout_units(
    [
      Records(nodes, headers=3L, references=4L, words=2L),
      ReferenceArrays(nodes, arrays=3L, items=4L),
      Maps(nodes, maps=1L, entries=1L),
    ],
    [],
  )
}

///|
/// One writer and its hash sink. The general key bound is the writer node
/// limit. A proven live-key bound can be smaller without changing that limit.
pub fn preparation_hash_writer_units(
  max_live_keys : Int32,
  depth : Int32,
) -> PreparationRepresentationUnits? {
  guard @encode.hash_writer_live_key_inventory(max_live_keys, depth)
    is Some(hash) else {
    return None
  }
  Some(preparation_hash_units(hash))
}

///|
/// Project an existing writer inventory without reselecting its key bound.
pub fn preparation_hash_units(
  hash : @encode.HashWriterConstructionInventory,
) -> PreparationRepresentationUnits {
  {
    record_headers: hash.record_headers,
    reference_slots: hash.reference_slots,
    scalar_words: hash.scalar_words,
    owned_utf16_units: hash.owned_utf16_units,
    owned_wire_bytes: hash.owned_wire_bytes,
  }
}

///|
/// Charge both complete sinks for the same bounded spelling. Check the
/// original dimensions before narrowing them to the writer ceilings.
pub fn preparation_json_write_and_hash_units(
  bytes : Int64,
  nodes : Int64,
  max_bytes : Int32,
  max_nodes : Int32,
  depth : Int32,
) -> PreparationRepresentationUnits? {
  if bytes < 1L || bytes > 2147483647L || nodes < 1L || nodes > 2147483647L {
    return None
  }
  let b = Int32::min(bytes.to_int(), max_bytes)
  let n = Int32::min(nodes.to_int(), max_nodes)
  guard preparation_json_writer_units(b, n, depth) is Some(text) &&
    preparation_hash_writer_units(n, depth) is Some(hash) else {
    return None
  }
  compose_preparation_representation([text, hash])
}

///|
/// Data-key conversion and canonical emission borrow validated scalar text.
/// The caller identifies distinct raw inputs, retained text and UTF-8
/// backing, and any simultaneously live non-normalizing source parser.
pub fn preparation_data_json_emission_units(
  raw_nodes : Array[(Int64, Int64)],
  writer_bytes : Int32,
  writer_nodes : Int32,
  backing : Array[PreparationBacking],
  max_depth : Int32,
  parser~ : @source.ParseLimits? = None,
) -> PreparationRepresentationUnits? {
  let parsed = match parser {
    None => empty_preparation_units()
    Some(limits) => {
      guard preparation_json_input_units(
          limits.max_input_bytes,
          limits.max_nodes,
          limits.max_depth,
          SourceLiteral,
        )
        is Some(parsed) else {
        return None
      }
      parsed
    }
  }
  let n = writer_nodes.to_int64()
  guard preparation_json_writer_units(writer_bytes, writer_nodes, max_depth)
    is Some(writer) &&
    preparation_json_forest_units(raw_nodes) is Some(raw) &&
    preparation_canonical_json_parts(writer_nodes, max_depth, None)
    is Some((output, conversion)) &&
    preparation_layout_units(
      [
        // Ordered member and emission cursors, their keys, and sort backing.
        // Conversion has returned the immutable tree before emission starts.
        Records(n, headers=2L, references=1L + 4L, words=2L),
        Records(n, headers=6L, references=4L, words=10L),
        ReferenceArrays(n, arrays=3L, items=5L),
        Maps(n, maps=1L, entries=1L),
      ],
      [],
      base=writer,
    )
    is Some(emission) &&
    preparation_layout_units([], backing, base=output) is Some(held) else {
    return None
  }
  // The same retained output is live in both phases. Grow each backing
  // dimension to fit either scratch set without reserving two conversions.
  let workspace = preparation_alternative_units(conversion, emission)
  compose_preparation_representation([parsed, raw, held, workspace])
}
