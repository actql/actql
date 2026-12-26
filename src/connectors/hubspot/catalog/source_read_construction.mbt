///|
fn property_response_staging_capacity() -> @execution.ExecutionCapacity? {
  guard @execution.preparation_hash_writer_units(0, 0) is Some(hash) &&
    @shape.collection_layout_extent([
      // Original view7R/2W; Result/Option and captured pending/geometry cells,
      // bound method references and Common's twelve-word geometry DATA record.
      // Provider exported scalar vector and SAME frozen Host DATA snapshot.
      Records(1L, headers=10L, references=20L, words=24L),
      ScalarArrays(1L, arrays=2L, items=24L),
    ])
    is Some(controls) else {
    return None
  }
  // Source text/parser/preflight is already funded by the generic Reader.
  // The complete digest scratch/view bound is retained before the first body,
  // including later failed growth, and is never silently charged to spare room.
  @execution.preparation_retained_capacity([
    @execution.preparation_collection_units(controls),
    hash,
    @execution.preparation_string_units(64L),
  ])
}

///|
// Same twelve sizing scalars, never a Catalog/permission/parser transfer.
fn property_response_geometry_data(
  data : Array[Int32],
  expected_bytes : Int32,
) -> @source.JsonSourceGeometry?? {
  if data.is_empty() {
    Some(None)
  } else {
    if data.length() != 12 || data[0] != expected_bytes {
      return None
    }
    for v in data {
      if v < 0 || v > data[0] {
        return None
      }
    }
    if data[7] > data[6] || data[6] > data[1] {
      return None
    }
    Some(
      Some(
        (
          {
            input_bytes: data[0],
            input_utf16_units: data[1],
            objects: data[2],
            arrays: data[3],
            fields: data[4],
            quoted_tokens: data[5],
            quoted_raw_utf16_units: data[6],
            longest_quoted_raw_utf16: data[7],
            atoms: data[8],
            longest_atom_utf16: data[9],
            depth_upper: data[10],
            node_upper: data[11],
          } : @source.JsonSourceGeometry),
      ),
    )
  }
}

///|
// Shared Catalog projection/recheck role. Schema/Contract emission and Host
// schema JSON parsing are different constructors and do not run here.
fn property_observation_construction_capacity(
  bytes : Int32,
  object_units : Int32,
  limits : PropertyLimits,
  geometry : @source.JsonSourceGeometry?,
) -> @execution.ExecutionCapacity? {
  if bytes < 0 ||
    bytes > limits.max_bytes ||
    object_units < 0 ||
    limits.max_bytes < 1 ||
    limits.max_nodes < 1 ||
    limits.max_depth < 1 ||
    limits.max_properties < 1 ||
    limits.max_name_units < 1 {
    return None
  }
  let b = Int32::max(1, bytes)
  let n = Int32::min(
    geometry.map(g => Int32::max(1, g.node_upper)).unwrap_or(b),
    limits.max_nodes,
  )
  let depth = Int32::max(
    1,
    Int32::min(
      geometry.map(g => g.depth_upper).unwrap_or(n),
      Int32::min(n, limits.max_depth),
    ),
  )
  // Full grammar/admission still accounts for every JSON node below. Only
  // native PropertyMetadata/option wrappers follow object occurrences, not
  // every scalar/array node. ObjectView field Maps remain separate below.
  // Count every object,
  // including unknown objects and the root, so a malformed next object/value
  // keeps its original failure prefix covered. No Catalog fact is inferred.
  let projection_nodes = geometry
    .map(g => Int32::min(n, Int32::max(1, g.objects)))
    .unwrap_or(n)
  let projection_fields = geometry
    .map(g => Int32::min(n, g.fields))
    .unwrap_or(n)
  let f = Int32::min(projection_nodes, limits.max_properties)
  let parsed = match geometry {
    None => @execution.preparation_indexed_json_parse_units(b, n, depth, true)
    Some(g) => @execution.preparation_observed_json_units(g, n, depth)
  }
  guard parsed is Some(parsed) &&
    property_projection_construction_extent(
      projection_nodes,
      f,
      object_fields=projection_fields,
    )
    is Some(metadata) &&
    @execution.preparation_layout_units(
      [
        // recheck_property_catalog indexes the original only after confirming
        // equal field counts. Its names/PropertyMetadata remain borrowed.
        Records(1L, headers=16L, references=24L, words=16L),
        Records(f.to_int64(), headers=4L, references=8L, words=4L),
        ReferenceArrays(1L, arrays=2L, items=0L),
        ReferenceArrays(f.to_int64(), arrays=0L, items=1L),
        Maps(1L, maps=1L, entries=0L),
        Maps(f.to_int64(), maps=0L, entries=1L),
      ],
      [
        // The preflight and parser share a decoded source String. The returned
        // PropertyMetadata borrows tree strings. Keep staged and final digest
        // strings here. The original Reader still owns its raw response.
        OwnedText(b.to_int64(), copies=1L),
        OwnedText(64L, copies=2L),
      ],
    )
    is Some(recheck) &&
    @execution.preparation_hash_writer_units(0, 0) is Some(hash) else {
    return None
  }
  // Key normalization returns only its String before parse_json_bytes can
  // return. Its private scalar/text workspace never overlaps the later native
  // PropertyMetadata projection. Keep the complete parser peak as one phase,
  // and every returned tree/key/index/output dependency in the later phase.
  // This is a pre-construction peak quote, not a refund or physical GC claim.
  let key_units = geometry.map(g => g.longest_quoted_raw_utf16).unwrap_or(b)
  guard property_catalog_retained_units(
      bytes,
      object_units,
      limits,
      object_bound?=geometry.map(g => g.objects),
    )
    is Some(catalog) &&
    @execution.compose_preparation_representation([catalog, recheck, hash])
    is Some(fixed) else {
    return None
  }
  @execution.preparation_normalized_projection_capacity(
    parsed,
    key_units,
    fixed,
    [@execution.preparation_collection_units(metadata)],
  )
}
