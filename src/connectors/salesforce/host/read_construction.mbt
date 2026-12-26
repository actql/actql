///|
// Named Describe and Catalog recovery retain three metadata families
// (original sync, observation and resource projection). Two independent
// sets of decoded strings can overlap, one for the prior plan and one for
// the current observation. Each family internally borrows its own strings.
// The caller adds the separate listing, binding or raw response it keeps.
fn sf_read_metadata_construction_inventory(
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
      // JSON key, digest and binding headers plus referenceTo item strings.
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

///|
fn sf_read_observation_construction_inventory(
  limits : @catalog.DescribeLimits,
  max_observation_bytes : Int32,
  binding_units : Int32,
  resource_units : Int32,
  source_nodes~ : Int32? = None,
) -> @execution.PreparationExecutionInventory? {
  if limits.max_bytes < 1 ||
    limits.max_nodes < 1 ||
    limits.max_depth < 1 ||
    limits.max_fields < 1 ||
    limits.max_name_units < 1 ||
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
  // A completed field includes at least {"name":"a","type":"x"}; one
  // current failed field can allocate before that complete-prefix proof.
  let fields = Int32::min(limits.max_fields, limits.max_bytes / 23 + 1).to_int64()
  // Every retained referenceTo item spent a distinct original JSON node.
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
  guard sf_observation_writer_bound(
      max_observation_bytes, binding_units, resource_units,
    )
    is Some(observation) &&
    sf_read_metadata_construction_inventory(
      fields, references, bytes, observation, encoded_units,
    )
    is Some(metadata) &&
    @execution.preparation_json_writer_units(observation, 25, 4) is Some(writer) &&
    @execution.preparation_hash_writer_units(0, 0) is Some(digest) &&
    @execution.scale_preparation_units(digest, 3L) is Some(digests) &&
    @execution.preparation_indexed_json_bytes_units(
      limits.max_bytes,
      limits.max_nodes,
      limits.max_depth,
      source_nodes~,
    )
    is Some(parse) else {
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
    @execution.compose_preparation_representation([
      parse, projection, writer, digests,
    ])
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

///|
/// The existing named Describe constructor, including its retained evidence,
/// normalizing parser, native metadata, binding projection and recovery peak.
/// An Effect metadata occurrence consumes these SAME Owner quantities; this
/// supplies neither HTTP/secret backing nor a Run, read decision or grant.
pub fn named_describe_construction_capacity(
  describe : @catalog.DescribeLimits,
  max_observation_bytes : Int32,
  binding_units : Int32,
  resource_units : Int32,
  source_geometry~ : @source.JsonSourceGeometry? = None,
) -> @execution.ExecutionCapacity? {
  guard sf_read_observation_construction_inventory(
      describe,
      max_observation_bytes,
      binding_units,
      resource_units,
      source_nodes=source_geometry.map(geometry => geometry.node_upper),
    )
    is Some(inventory) else {
    return None
  }
  @execution.preparation_execution_capacity(inventory)
}

///|
/// Lexical geometry of this original received body only. Its caller funds the
/// decoded Source String and fixed preflight controls before entering here.
/// This neither validates Describe grammar nor supplies metadata/authority;
/// a refused preflight leaves the original consumer's full envelope intact.
pub fn named_describe_response_geometry(
  body : Bytes,
  limits : @catalog.DescribeLimits,
) -> @source.JsonSourceGeometry? {
  if body.length() > limits.max_bytes {
    return None
  }
  let text = @utf8.decode(body[:], ignore_bom=false) catch { _ => return None }
  let preflight = match
    @source.start_json_source_preflight(text, {
      max_input_bytes: limits.max_bytes,
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
    }) {
    Ok(value) => value
    Err(_) => return None
  }
  defer @source.cancel_json_source_preflight(preflight)
  for tick = 0 {
    match @source.advance_json_source_preflight(preflight, 4096) {
      Ok(JsonSourceContinue(..)) => continue tick + 1
      Ok(JsonSourceReady(geometry, ..)) => break Some(geometry)
      _ => break None
    }
  }
}

///|
// Pre-entry backing for that exact Source decode and lexical scan. The later
// Describe parser reuses this workspace sequentially; no grammar tree or
// metadata family is allocated by this fixed-control prelude.
fn sf_read_describe_preflight_capacity(
  max_bytes : Int32,
) -> @execution.ExecutionCapacity? {
  @execution.json_source_preflight_capacity(max_bytes)
}

///|
/// Fixed observation keys, version, digest slots and decimal generation.
/// The binding and selected resource are independently escaped JSON text.
fn sf_observation_writer_bound(
  maximum : Int32,
  binding_units : Int32,
  resource_units : Int32,
) -> Int32? {
  @execution.preparation_writer_bound(maximum, [(1024L, 1L)], escaped_utf16=[
    (binding_units.to_int64(), 1L),
    (resource_units.to_int64(), 1L),
  ])
}
