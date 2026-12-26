///|
/// A retained decoder index borrows its source. Full admission also needs
/// the live key maps, ancestry and control records, including refusal paths.
/// Neither case acquires the original String or Span storage again.
pub fn preparation_admission_units(
  nodes : Int32,
  fields : Int32,
  objects : Int32,
  arrays : Int32,
  depth : Int32,
  index_only~ : Bool = false,
) -> PreparationRepresentationUnits? {
  guard @decode.admission_construction_inventory(
      nodes, fields, objects, arrays, depth,
    )
    is Some(index) else {
    return None
  }
  if index_only {
    return Some({
      record_headers: index.indexed.record_headers,
      reference_slots: index.indexed.reference_slots,
      scalar_words: index.indexed.scalar_words,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
  }
  Some({
    record_headers: index.indexed.record_headers +
    index.keys.record_headers +
    index.ancestry.record_headers +
    index.controls.record_headers,
    reference_slots: index.indexed.reference_slots +
    index.keys.reference_slots +
    index.ancestry.reference_slots +
    index.controls.reference_slots,
    scalar_words: index.indexed.scalar_words +
    index.keys.scalar_words +
    index.ancestry.scalar_words +
    index.controls.scalar_words,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  })
}

///|
/// A normalizing byte parser owns the decoded input alongside its tree.
/// The byte and measured node bounds tighten the index and its live depth,
/// while the parser keeps its full depth bound and failure prefix.
pub fn preparation_indexed_json_bytes_units(
  bytes : Int32,
  max_nodes : Int32,
  depth : Int32,
  source_nodes~ : Int32? = None,
) -> PreparationRepresentationUnits? {
  let nodes = Int32::min(
    Int32::min(bytes, max_nodes),
    source_nodes.unwrap_or(max_nodes),
  )
  guard nodes > 0 &&
    @source.json_construction_extent(bytes, nodes, depth, normalize_keys=true)
    is Some(parsed) &&
    preparation_admission_units(
      nodes,
      nodes,
      nodes,
      nodes,
      Int32::min(nodes, depth),
    )
    is Some(index) else {
    return None
  }
  compose_preparation_representation([
    preparation_source_units(parsed),
    index,
    { ..empty_preparation_units(), owned_utf16_units: bytes.to_int64(), },
  ])
}

///|
/// Use original structural observations only to narrow their own dimensions.
/// Object count does not substitute for field count on a failed prefix.
pub fn preparation_observed_json_units(
  geometry : @source.JsonSourceGeometry,
  nodes : Int32,
  depth : Int32,
) -> PreparationRepresentationUnits? {
  guard @source.json_source_geometry_construction_extent(geometry, nodes, depth)
    is Some(parsed) &&
    preparation_admission_units(
      nodes,
      Int32::min(geometry.fields, nodes),
      Int32::min(geometry.objects, nodes),
      Int32::min(geometry.arrays, nodes),
      depth,
    )
    is Some(index) else {
    return None
  }
  sum_preparation_units([preparation_source_units(parsed), index])
}

///|
/// A retained JSON index over an unknown tree borrows its text and spans.
/// A tree has at most one field per non-root node. The index retains the
/// field and container envelopes, while key admission and cursors finish.
pub fn preparation_borrowed_json_index_units(
  nodes : Int32,
  depth : Int32,
  text : Int64,
) -> PreparationRepresentationUnits? {
  guard nodes >= 1 &&
    preparation_admission_units(
      nodes,
      nodes - 1,
      nodes,
      nodes,
      depth,
      index_only=true,
    )
    is Some(index) &&
    @source.json_index_borrowed_construction_extent(
      nodes,
      nodes - 1,
      text,
      keep_spans=true,
    )
    is Some(strings) else {
    return None
  }
  sum_preparation_units([index, preparation_source_units(strings)])
}
