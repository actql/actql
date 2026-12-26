///|
fn property_response_staging_capacity() -> @execution.ExecutionCapacity? {
  guard @encode.hash_writer_live_key_inventory(0, 0) is Some(hash) &&
    @shape.collection_construction_extent({
      // Original view7R/2W; Result/Option and captured pending/geometry cells,
      // bound method references and Common's twelve-word geometry DATA record.
      records: 10L,
      record_references: 20L,
      record_words: 24L,
      reference_arrays: 0L,
      reference_items: 0L,
      // Provider exported scalar vector and SAME frozen Host DATA snapshot.
      scalar_arrays: 2L,
      scalar_items: 24L,
      maps: 0L,
      map_entries: 0L,
    })
    is Some(controls) else {
    return None
  }
  // Source text/parser/preflight is already funded by the generic Reader.
  // The complete digest scratch/view bound is retained before the first body,
  // including later failed growth, and is never silently charged to spare room.
  initialization_capacity([
    @execution.preparation_collection_units(controls),
    {
      record_headers: hash.record_headers + 1L,
      reference_slots: hash.reference_slots,
      scalar_words: hash.scalar_words,
      owned_utf16_units: hash.owned_utf16_units + 64L,
      owned_wire_bytes: hash.owned_wire_bytes,
    },
  ])
}

///|
// Both closed metadata and metadata/page-superset callers use the SAME
// canonical Owner's scratch/output split. Parsing completes before their
// synchronous projection/emission starts. No returned tree/key/index or
// earlier/failed prefix is removed, and the complete parser phase still fits.
fn source_normalization_phase_capacity(
  parsed : @execution.PreparationRepresentationUnits,
  key_units : Int32,
  fixed : @execution.PreparationRepresentationUnits,
  later : Array[@execution.PreparationRepresentationUnits],
) -> @execution.ExecutionCapacity? {
  guard @canonical.nfc_lf_construction_scratch_extent(key_units)
    is Some(scratch) &&
    parsed.record_headers >= scratch.record_headers &&
    parsed.reference_slots >= scratch.reference_slots &&
    parsed.scalar_words >= scratch.scalar_words &&
    parsed.owned_utf16_units >= scratch.owned_utf16_units else {
    return None
  }
  let projected : Array[@execution.PreparationRepresentationUnits] = [
    {
      record_headers: parsed.record_headers - scratch.record_headers,
      reference_slots: parsed.reference_slots - scratch.reference_slots,
      scalar_words: parsed.scalar_words - scratch.scalar_words,
      owned_utf16_units: parsed.owned_utf16_units - scratch.owned_utf16_units,
      owned_wire_bytes: parsed.owned_wire_bytes,
    },
    fixed,
  ]
  for part in later {
    projected.push(part)
  }
  guard initialization_capacity([parsed, fixed]) is Some(parser_phase) &&
    initialization_capacity(projected) is Some(projection_phase) else {
    return None
  }
  @execution.execution_capacity(
    Int64::max(
      @execution.execution_capacity_retained_bytes(parser_phase),
      @execution.execution_capacity_retained_bytes(projection_phase),
    ),
    Int64::max(
      @execution.execution_capacity_execution_bytes(parser_phase),
      @execution.execution_capacity_execution_bytes(projection_phase),
    ),
  )
}

///|
fn property_response_observed_construction(
  geometry : @source.JsonSourceGeometry,
  n : Int32,
  depth : Int32,
) -> @execution.PreparationRepresentationUnits? {
  guard @source.json_source_geometry_construction_extent(geometry, n, depth)
    is Some(parsed) &&
    @decode.admission_construction_inventory(
      n,
      Int32::min(geometry.fields, n),
      Int32::min(geometry.objects, n),
      Int32::min(geometry.arrays, n),
      depth,
    )
    is Some(index) else {
    return None
  }
  Some({
    record_headers: parsed.record_headers +
    index.indexed.record_headers +
    index.keys.record_headers +
    index.ancestry.record_headers +
    index.controls.record_headers,
    reference_slots: parsed.reference_slots +
    index.indexed.reference_slots +
    index.keys.reference_slots +
    index.ancestry.reference_slots +
    index.controls.reference_slots,
    scalar_words: parsed.scalar_words +
    index.indexed.scalar_words +
    index.keys.scalar_words +
    index.ancestry.scalar_words +
    index.controls.scalar_words,
    owned_utf16_units: parsed.owned_utf16_units,
    owned_wire_bytes: 0L,
  })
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
    Some(g) => property_response_observed_construction(g, n, depth)
  }
  guard parsed is Some(parsed) &&
    property_projection_construction_extent(
      projection_nodes,
      f,
      object_fields=projection_fields,
    )
    is Some(metadata) &&
    @shape.collection_construction_extent({
      // recheck_property_catalog indexes the original only after confirming
      // equal field counts. Its names/PropertyMetadata remain borrowed.
      records: 16L + 4L * f.to_int64(),
      record_references: 24L + 8L * f.to_int64(),
      record_words: 16L + 4L * f.to_int64(),
      reference_arrays: 2L,
      reference_items: f.to_int64(),
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: 1L,
      map_entries: f.to_int64(),
    })
    is Some(recheck) &&
    @encode.hash_writer_live_key_inventory(0, 0) is Some(hash) else {
    return None
  }
  // Key normalization returns only its String before parse_json_bytes can
  // return. Its private scalar/text workspace never overlaps the later native
  // PropertyMetadata projection. Keep the complete parser peak as one phase,
  // and every returned tree/key/index/output dependency in the later phase.
  // This is a pre-construction peak quote, not a refund or physical GC claim.
  let key_units = geometry.map(g => g.longest_quoted_raw_utf16).unwrap_or(b)
  guard @execution.compose_preparation_representation([
      property_catalog_retained_units(
        bytes,
        object_units,
        limits,
        object_bound?=geometry.map(g => g.objects),
      ),
      @execution.preparation_collection_units(recheck),
      {
        record_headers: hash.record_headers,
        reference_slots: hash.reference_slots,
        scalar_words: hash.scalar_words,
        // parse_json_bytes/preflight owns ONE decoded source String. The
        // parser inventory separately owns its decoded tree and live scalar
        // builders. PropertyMetadata borrows those returned Strings; neither
        // its projection nor sha.hex(bytes) serializes/encodes a new preimage.
        // Original raw Bytes stay on the same physical child/Reader. Keep
        // both staged/final digest Strings and the shared fixed hash scratch.
        owned_utf16_units: hash.owned_utf16_units + b.to_int64() + 128L,
        owned_wire_bytes: hash.owned_wire_bytes,
      },
    ])
    is Some(fixed) else {
    return None
  }
  source_normalization_phase_capacity(parsed, key_units, fixed, [
    @execution.preparation_collection_units(metadata),
  ])
}
