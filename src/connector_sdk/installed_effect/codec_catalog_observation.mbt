///|
fn indexed_catalog_staging() -> @execution.ExecutionCapacity? {
  guard @execution.preparation_hash_writer_units(0, 0) is Some(hash) &&
    @shape.collection_layout_extent([
      // Original view, Result/Option and captured response geometry,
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
/// Price a full indexed observation and its typed option projection. When
/// available, the checked geometry distinguishes object count and map width.
pub fn option_observation_capacity(
  bytes : Int32,
  object_units : Int32,
  limits : CatalogLimits,
  geometry : @source.JsonSourceGeometry?,
) -> @execution.ExecutionCapacity? {
  if !limits.accepts_body(bytes) || object_units < 0 {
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
  // native field metadata/option wrappers follow object occurrences, not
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
  let f = Int32::min(projection_nodes, limits.max_fields)
  let parsed = match geometry {
    None => @execution.preparation_indexed_json_parse_units(b, n, depth, true)
    Some(g) => @execution.preparation_observed_json_units(g, n, depth)
  }
  guard parsed is Some(parsed) &&
    option_catalog_projection(
      projection_nodes,
      f,
      object_fields=projection_fields,
    )
    is Some(metadata) &&
    @execution.preparation_layout_units(
      [
        // Index the original only after confirming
        // equal field counts. Its names/field metadata remain borrowed.
        Records(1L, headers=16L, references=24L, words=16L),
        Records(f.to_int64(), headers=4L, references=8L, words=4L),
        ReferenceArrays(1L, arrays=2L, items=0L),
        ReferenceArrays(f.to_int64(), arrays=0L, items=1L),
        Maps(1L, maps=1L, entries=0L),
        Maps(f.to_int64(), maps=0L, entries=1L),
      ],
      [
        // The preflight and parser share a decoded source String. The returned
        // field metadata borrows tree strings. Keep staged and final digest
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
  // field metadata projection. Keep the complete parser peak as one phase,
  // and every returned tree/key/index/output dependency in the later phase.
  // This is a pre-construction peak quote, not a refund or physical GC claim.
  let key_units = geometry.map(g => g.longest_quoted_raw_utf16).unwrap_or(b)
  guard option_catalog_retained(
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

///|
/// Retain a checked catalog after revalidation. Only text still borrowed
/// from the parser is excluded from their simultaneous peak.
pub fn option_recheck_capacity(
  body_bytes : Int32,
  object_units : Int32,
  limits : CatalogLimits,
  geometry : @source.JsonSourceGeometry?,
) -> @execution.ExecutionCapacity? {
  guard option_observation_capacity(body_bytes, object_units, limits, geometry)
    is Some(peak) &&
    option_catalog_retained(
      body_bytes,
      object_units,
      limits,
      object_bound?=geometry.map(g => g.objects),
    )
    is Some(output) &&
    @execution.preparation_retained_capacity([output]) is Some(catalog) &&
    indexed_catalog_staging() is Some(staging) &&
    @execution.json_source_preflight_capacity(limits.max_bytes)
    is Some(preflight) &&
    retired_reader_capacity() is Some(host) &&
    @execution.add_execution_capacity(staging, host) is Some(staging) else {
    return None
  }
  // The preflight and grammar reuse the same cursor. Catalog strings
  // alias the indexed tree during projection, while the complete catalog
  // must remain independently funded when the parser returns.
  guard @execution.preparation_borrowed_text_capacity(
      catalog,
      preflight,
      peak,
      body_bytes.to_int64(),
    )
    is Some(complete) else {
    return None
  }
  @execution.add_execution_capacity(complete, staging)
}

///|
/// After the Unit check and cursor retirement, outer async Reader frames can
/// still borrow the small project/prepare/retire closures until they return.
/// Keep these references after the parser and catalog can be dropped.
pub fn retired_reader_capacity() -> @execution.ExecutionCapacity? {
  @execution.preparation_workspace_capacity(
    {
      record_headers: 8L,
      reference_slots: 32L,
      scalar_words: 4L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    },
    [],
  )
}
