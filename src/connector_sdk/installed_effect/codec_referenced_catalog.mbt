///|
// A complete reference field includes at least {"name":"a","type":"x"}.
// Allow a further allocation for the field at the failing cursor.
fn referenced_field_bound(limit : Int32, bytes : Int32) -> Int64 {
  Int32::min(limit, bytes / 23 + 1).to_int64()
}

///|
/// Fixed observation keys, version, digest slots and decimal generation.
/// The binding and selected resource are independently escaped JSON text.
pub fn named_observation_bound(
  maximum : Int32,
  binding_units : Int32,
  resource_units : Int32,
) -> Int32? {
  @execution.preparation_writer_bound(maximum, [(1024L, 1L)], escaped_utf16=[
    (binding_units.to_int64(), 1L),
    (resource_units.to_int64(), 1L),
  ])
}

///|
// Named observation and catalog recovery retain three metadata families
// (original sync, observation and resource projection). Two independent
// sets of decoded strings can overlap, one for the prior plan and one for
// the current observation. Each family internally borrows its own strings.
// The caller adds the separate listing, binding or raw response it keeps.
pub fn catalog_with_references(
  fields : Int64,
  references : Int64,
  bytes : Int64,
  observation : Int32,
  encoded_units : Int64,
) -> @execution.PreparationRepresentationUnits? {
  @execution.preparation_layout_units(
    [
      // ResourceMetadata and FieldMetadata with optional controls.
      Records(3L, headers=2L, references=4L, words=5L),
      Records(fields, headers=3L * 5L, references=3L * 8L, words=3L * 17L),
      ReferenceArrays(1L, arrays=3L, items=0L),
      ReferenceArrays(fields, arrays=3L, items=3L),
      ReferenceArrays(references, arrays=0L, items=3L),
      Maps(1L, maps=1L, entries=0L),
      Maps(fields, maps=0L, entries=1L),
      // JSON key, digest and binding headers plus referenced name strings.
      Records(1L, headers=64L, references=0L, words=0L),
      Records(fields, headers=6L, references=0L, words=0L),
      Records(references, headers=2L, references=0L, words=0L),
    ],
    [
      OwnedText(bytes, copies=2L),
      OwnedText(observation.to_int64(), copies=3L),
      OwnedText(encoded_units, copies=1L),
      // Observation, resource, response and run identifiers.
      OwnedText(71L, copies=8L),
    ],
  )
}

///|
/// Read one resource with named fields and reference lists. The previous
/// metadata must remain available while the received body is validated.
/// An observed source-node count restricts parsing alone.
pub fn referenced_observation_inventory(
  limits : CatalogLimits,
  max_observation_bytes : Int32,
  binding_units : Int32,
  resource_units : Int32,
  source_nodes~ : Int32? = None,
) -> @execution.PreparationExecutionInventory? {
  if !limits.accepts_body(limits.max_bytes) ||
    max_observation_bytes < 1 ||
    binding_units < 0 ||
    resource_units < 1 {
    return None
  }
  guard @admitted.canonical_base64_wire_length(limits.max_bytes)
    is Some(encoded_units) else {
    return None
  }
  let bytes = limits.max_bytes.to_int64()
  let nodes = Int32::min(limits.max_bytes, limits.max_nodes).to_int64()
  let fields = referenced_field_bound(limits.max_fields, limits.max_bytes)
  // Every retained referenced name spent a distinct original JSON node.
  // Copies borrow each String, never F independently full max_fields lists.
  guard @execution.checked_preparation_add_product(
      0L,
      fields,
      limits.max_fields.to_int64(),
    )
    is Some(reference_bound) else {
    return None
  }
  let references = Int64::min(nodes, reference_bound)
  // Binding(13), SiteCatalog(1), CatalogSync(5), Listing(4), selected entry(4),
  // two Described alternatives(1 each), CatalogObservation(6), result/evidence
  // (7+9), JS recovered binding/entry/root objects(13+4+6), and ten original
  // vector/Option/tuple carriers coexist with the current metadata family.
  guard @shape.collection_layout_extent([
      Records(1L, headers=24L, references=96L, words=32L),
      ReferenceArrays(1L, arrays=10L, items=16L),
      ScalarArrays(1L, arrays=1L, items=1L),
      Maps(1L, maps=2L, entries=2L),
    ])
    is Some(carriers) else {
    return None
  }
  // Fixed keys/version, use CID, digest/null and decimal generation spelling
  // fit within 1024 units. All other emitted Strings are these original
  // binding/name quantities, with the existing JSON writer's <=6 escaping.
  guard named_observation_bound(
      max_observation_bytes, binding_units, resource_units,
    )
    is Some(observation) &&
    catalog_with_references(
      fields, references, bytes, observation, encoded_units,
    )
    is Some(metadata) else {
    return None
  }

  let child = @decode.indexed_child_construction_extent()
  // project_field's bounded scalar/lookup/result family is sequential per
  // field. Co-count 32 original indexed-child constructors, current reference
  // list growth, typed failure/span/path and per-resource sorting controls.
  guard @execution.preparation_layout_units(
      [
        Records(1L, headers=64L, references=96L, words=96L),
        Instances(1L, child, copies=32L),
        ReferenceArrays(1L, arrays=8L, items=16L),
        ReferenceArrays(nodes, arrays=0L, items=1L),
        ReferenceArrays(fields, arrays=0L, items=2L),
        ScalarArrays(1L, arrays=1L, items=1L),
        ScalarArrays(limits.max_depth.to_int64(), arrays=0L, items=1L),
        Maps(1L, maps=1L, entries=0L),
        Maps(fields, maps=0L, entries=1L),
      ],
      [
        // Recovery decodes the evidence while observation hashing owns
        // an independent UTF-8 buffer alongside the raw response.
        OwnedText(71L, copies=4L),
        OwnedWire(bytes, copies=1L),
        OwnedWire(observation.to_int64(), copies=1L),
      ],
    )
    is Some(projection) &&
    @execution.compose_preparation_representation([
      metadata,
      @execution.preparation_collection_units(carriers),
    ])
    is Some(retained) &&
    codec_workspace(
      receive=[
        IndexedBytes(
          limits.max_bytes,
          limits.max_nodes,
          limits.max_depth,
          source_nodes,
        ),
      ],
      transform=[projection],
      write=[Text(observation, 25, 4), Digest(0, 0), Digest(0, 0), Digest(0, 0)],
    )
    is Some(workspace) else {
    return None
  }
  Some({
    retained,
    workspace,
    retained_nodes: 0L,
    workspace_nodes: 0L,
    retained_bytes: 0L,
    workspace_bytes: 0L,
  })
}
