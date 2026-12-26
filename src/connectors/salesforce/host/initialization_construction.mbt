///|
/// ONE genuine Describe recovery/static-declaration pass, with native export,
/// Source evidence and row projection. Call independently for provider and
/// Common restores; the capacity is always issued by the Common runtime.
/// Extents come from the same bounded published original, before any decode.
/// No current Site, authorization, or replacement declaration is constructed.
pub fn initialization_construction_capacity(
  body_lengths : Array[Int32],
  encoded_units : Int32,
  observation_units : Int32,
  name_lengths : Array[Int32],
  binding_units : Int32,
  connector_units : Int32,
  revision_units : Int32,
  describe : @catalog.DescribeLimits,
  max_observation_bytes : Int32,
  limits : @catalog.DeclarationLimits,
) -> @execution.ExecutionCapacity? {
  sf_initialization_construction_capacity(
    body_lengths, body_lengths, encoded_units, observation_units, name_lengths, binding_units,
    connector_units, revision_units, describe, max_observation_bytes, limits,
  )
}

///|
priv enum SfInitializationPhase {
  Whole
  Observation
  Declaration(Array[Int32])
}

///|
fn sf_initialization_construction_capacity(
  body_lengths : Array[Int32],
  body_nodes : Array[Int32],
  encoded_units : Int32,
  observation_units : Int32,
  name_lengths : Array[Int32],
  binding_units : Int32,
  connector_units : Int32,
  revision_units : Int32,
  describe : @catalog.DescribeLimits,
  max_observation_bytes : Int32,
  limits : @catalog.DeclarationLimits,
  phase~ : SfInitializationPhase = Whole,
  resource_catalog~ : Bool = false,
) -> @execution.ExecutionCapacity? {
  if body_lengths.is_empty() ||
    body_lengths.length() != name_lengths.length() ||
    body_lengths.length() != body_nodes.length() ||
    encoded_units < 0 ||
    observation_units < 0 ||
    binding_units < 0 ||
    connector_units < 0 ||
    revision_units < 0 ||
    describe.max_bytes < 1 ||
    describe.max_nodes < 1 ||
    describe.max_depth < 1 ||
    describe.max_fields < 1 ||
    describe.max_name_units < 1 ||
    max_observation_bytes < 1 ||
    observation_units > max_observation_bytes ||
    observation_units > 715827882 ||
    limits.max_bytes < 1 ||
    limits.max_nodes < 1 ||
    limits.max_depth < 1 {
    return None
  }
  let fields = match phase {
    Declaration(value) => Some(value)
    _ => None
  }
  if fields is Some(fields) && fields.length() != body_lengths.length() {
    return None
  }
  let observation_only = phase is Observation
  let retained_parts = []
  let parts = []
  let mut total_fields = 0L
  let mut total_bytes = 0L
  let mut total_names = 0L
  let mut catalog_bytes = 256L +
    6L * (connector_units.to_int64() + revision_units.to_int64() + 71L)
  let mut catalog_nodes = 9L
  let mut member_bytes = 0L
  let child = @decode.indexed_child_construction_extent()
  for index, original_bytes in body_lengths {
    if original_bytes < 0 ||
      original_bytes > describe.max_bytes ||
      name_lengths[index] < 0 {
      return None
    }
    let b = Int32::max(1, original_bytes)
    let n = Int32::min(
      Int32::min(b, Int32::max(1, body_nodes[index])),
      describe.max_nodes,
    )
    // A completed field requires at least {"name":"a","type":"x"}
    // (23 bytes); one current failed field can allocate before this proof.
    let f = match fields {
      Some(fields) => {
        if fields[index] < 0 || fields[index] > describe.max_fields {
          return None
        }
        fields[index].to_int64()
      }
      None =>
        Int32::min(describe.max_fields, original_bytes / 23 + 1).to_int64()
    }
    let name = name_lengths[index].to_int64()
    total_fields += f
    total_bytes += original_bytes.to_int64()
    total_names += name
    if fields is None {
      guard @execution.preparation_indexed_json_parse_units(
          b,
          n,
          describe.max_depth,
          true,
        )
        is Some(parsed) &&
        sf_initialization_metadata_retained(f, n.to_int64(), 0L)
        is Some(metadata) &&
        @execution.preparation_layout_units(
          [
            // project_field additionally owns lookup results, object views and
            // temporary referenceTo, decimal and compound-field controls.
            Records(n.to_int64(), headers=2L, references=4L, words=2L),
            Instances(f, child, copies=24L),
            Instances(1L, child, copies=16L),
            Instances(n.to_int64(), child, copies=1L),
            ScalarArrays(b.to_int64(), arrays=0L, items=3L),
            Maps(n.to_int64(), maps=0L, entries=3L),
          ],
          [
            OwnedText(b.to_int64(), copies=4L),
            OwnedText(71L, copies=2L),
            OwnedWire(original_bytes.to_int64(), copies=1L),
          ],
          base=metadata,
        )
        is Some(projection) &&
        @execution.preparation_hash_writer_units(0, 0) is Some(digest) &&
        // Recovery verifies the digest and project_describe hashes the same
        // original. Both workspaces coexist with the projection prefix.
        @execution.scale_preparation_units(digest, 2L) is Some(digests) else {
        return None
      }
      parts.push(parsed)
      parts.push(projection)
      parts.push(digests)
      if observation_only {
        guard sf_initialization_metadata_retained(
            f,
            n.to_int64(),
            // JsonString normalizes keys only. Metadata stores literal
            // values, not keys: decoded value text plus a borrowed source
            // substring's complete backing fits two original UTF16 bounds.
            // The independently computed response SHA is another 71 units.
            2L * b.to_int64() + 71L,
          )
          is Some(retained) else {
          return None
        }
        retained_parts.push(retained)
      }
    }
    if observation_only {
      continue
    }
    // Compound association is unique by original field name. Across all
    // parents at most F component fields are reused, even for ten-role Address.
    // Scalar/decimal/multipicklist <=6 nodes, compound parent <=5 plus those
    // same component nodes: 12F+5 covers root and all legal compound shapes.
    let row_nodes = 12L * f + 5L
    let row_bytes = 96L + 180L * f + 12L * original_bytes.to_int64()
    let id_units = connector_units.to_int64() + name + 48L
    let envelope = 256L + 6L * (id_units + revision_units.to_int64() + 71L)
    let policy = 256L + 6L * (connector_units.to_int64() + name)
    let view_bytes = 2048L +
      6L * (6L * id_units + 8L * revision_units.to_int64() + 6L * 71L)
    let envelopes_bytes = 5L * envelope + 100L + row_bytes + 2L + policy + 180L
    let envelopes_nodes = 5L * 7L + 5L + row_nodes + 1L + 4L + 6L
    catalog_bytes += envelopes_bytes + view_bytes + 12L
    catalog_nodes += envelopes_nodes + 60L
    member_bytes += envelopes_bytes + view_bytes
    // Failed write-side contract attempts, exclusions, association maps and
    // retained read/writable arrays are independent of writer success.
    guard @execution.preparation_json_forest_units([
        (row_nodes, 1L),
        (f, 6L),
        (160L, 1L),
      ])
      is Some(raw) &&
      @shape.collection_layout_extent([
        Records(1L, headers=48L, references=96L, words=32L),
        Records(f, headers=24L, references=48L, words=24L),
        ReferenceArrays(1L, arrays=48L, items=128L),
        ReferenceArrays(f, arrays=4L, items=40L),
        Maps(1L, maps=4L, entries=0L),
        Maps(f, maps=1L, entries=4L),
      ])
      is Some(declared) else {
      return None
    }
    parts.push(raw)
    parts.push(@execution.preparation_collection_units(declared))
    if fields is Some(_) {
      retained_parts.push(@execution.preparation_collection_units(declared))
    }
    for
      (bytes, nodes) in [
        (envelope + 100L, 12L),
        (envelope + row_bytes, 7L + row_nodes),
        (envelope + 2L, 8L),
        (envelope + policy, 11L),
        (envelope + 180L, 13L),
        (view_bytes, 60L),
      ] {
      guard @execution.preparation_json_write_and_hash_units(
          bytes,
          nodes,
          limits.max_bytes,
          limits.max_nodes,
          limits.max_depth,
        )
        is Some(emission) else {
        return None
      }
      parts.push(emission)
    }
    // Shared evidence emits two independent bounded members per actual view.
    for _ in 0..<2 {
      guard @execution.preparation_json_writer_units(4096, 64, 8)
        is Some(evidence) else {
        return None
      }
      parts.push(evidence)
      if fields is Some(_) {
        retained_parts.push(evidence)
      }
    }
  }
  let resources = body_lengths.length().to_int64()
  guard sf_initialization_observation_storage(
      encoded_units, observation_units, binding_units, total_names, total_fields,
      resources, max_observation_bytes,
    )
    is Some(observation) else {
    return None
  }
  parts.push(observation.projection)
  parts.push(observation.emission)
  parts.push(observation.scratch)
  if observation_only {
    retained_parts.push(observation.projection)
    retained_parts.push(observation.emission)
    return @execution.preparation_closed_capacity(parts, retained_parts)
  }
  if resource_catalog {
    // One outer Map and one column Map per described Resource. The maps
    // borrow the original names and retain the capability records.
    guard @shape.collection_layout_extent([
        Records(1L, headers=6L, references=16L, words=4L),
        Records(resources, headers=4L, references=6L, words=4L),
        Records(total_fields, headers=3L, references=2L, words=6L),
        Maps(1L, maps=1L, entries=0L),
        Maps(resources, maps=1L, entries=1L),
        Maps(total_fields, maps=0L, entries=1L),
      ])
      is Some(snapshot) else {
      return None
    }
    let snapshot = @execution.preparation_collection_units(snapshot)
    parts.push(snapshot)
    retained_parts.push(snapshot)
  }
  let manifest_bytes = 128L +
    6L *
    (
      binding_units.to_int64() +
      connector_units.to_int64() +
      revision_units.to_int64()
    )
  // StaticDeclarationJson escapes catalog, envelope, view and manifest text;
  // arrays retain names in seven writable roles, views and exclusion reasons.
  let export_nodes = 16L + 32L * resources + 20L * total_fields
  let export_bytes = 512L +
    6L *
    (
      catalog_bytes +
      member_bytes +
      manifest_bytes +
      16L * total_bytes +
      8L * total_names +
      512L * resources
    ) +
    64L * total_fields
  if export_bytes > 2147483647L || export_nodes > 2147483647L {
    return None
  }
  guard @execution.preparation_json_forest_units([(16L, 1L), (export_nodes, 1L)])
    is Some(export_raw) &&
    @execution.preparation_json_write_and_hash_units(
      catalog_bytes,
      catalog_nodes,
      limits.max_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    is Some(catalog) &&
    @execution.preparation_json_write_and_hash_units(
      manifest_bytes,
      4L,
      limits.max_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    is Some(manifest) &&
    @execution.preparation_json_write_and_hash_units(
      export_bytes,
      export_nodes,
      limits.max_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    is Some(exported) &&
    @execution.preparation_indexed_json_parse_units(
      Int64::min(export_bytes, limits.max_bytes.to_int64()).to_int(),
      Int64::min(export_nodes, limits.max_nodes.to_int64()).to_int(),
      limits.max_depth,
      false,
    )
    is Some(export_parse) &&
    @execution.preparation_layout_units([], [
      OwnedText(catalog_bytes, copies=2L),
      OwnedText(member_bytes, copies=2L),
      OwnedText(manifest_bytes, copies=2L),
      OwnedText(
        Int64::min(export_bytes, limits.max_bytes.to_int64()),
        copies=1L,
      ),
    ])
    is Some(native_text) else {
    return None
  }
  for
    part in [export_raw, catalog, manifest, exported, export_parse, native_text] {
    parts.push(part)
  }
  if fields is Some(_) {
    // StaticDeclaration/RowDeclaration retain strings, metadata and arrays;
    // raw Json forests and writer/hash cursors do not escape the completed
    // callback. The whole export parser remains a conservative upper bound
    // for the returned native JSON graph, including borrowed text backing.
    for part in [export_parse, observation.projection, native_text] {
      retained_parts.push(part)
    }
    return @execution.preparation_closed_capacity(parts, retained_parts)
  }
  @execution.preparation_retained_capacity(parts)
}

///|
/// ONE actual execution Mapping. Fields/source names are original bounded
/// write inputs, not profile-wide maxima; Describe bytes bound required names.
/// The original StaticDeclaration and authorization remain in their issuer.
pub fn execution_mapping_construction_capacity(
  field_count : Int32,
  field_units : Int32,
  source_count : Int32,
  source_units : Int32,
  key_units : Int32,
  resource_units : Int32,
  connector_units : Int32,
  revision_units : Int32,
  describe_bytes : Int32,
  max_fields : Int32,
  limits : @catalog.DeclarationLimits,
) -> @execution.ExecutionCapacity? {
  if field_count < 0 ||
    field_units < 0 ||
    source_count < 0 ||
    source_units < 0 ||
    key_units < 0 ||
    resource_units < 0 ||
    connector_units < 0 ||
    revision_units < 0 ||
    describe_bytes < 0 ||
    max_fields < 1 ||
    limits.max_bytes < 1 ||
    limits.max_nodes < 1 ||
    limits.max_depth < 1 {
    return None
  }
  let f = field_count.to_int64() + source_count.to_int64()
  let required = Int32::min(max_fields, describe_bytes / 23 + 1).to_int64()
  let names = field_units.to_int64() +
    source_units.to_int64() +
    key_units.to_int64()
  let schema_nodes = 5L + 6L * (f + 2L)
  let schema_bytes = 96L + 180L * (f + 2L) + 6L * names
  let mapping_nodes = 64L + schema_nodes + 4L * f + required
  let mapping_bytes = 2048L +
    schema_bytes +
    6L *
    (
      4L * names +
      describe_bytes.to_int64() +
      3L * connector_units.to_int64() +
      3L * resource_units.to_int64() +
      revision_units.to_int64() +
      6L * 71L
    ) +
    64L * f
  guard @execution.preparation_json_forest_units([(mapping_nodes, 4L)])
    is Some(raw) &&
    @execution.preparation_layout_units(
      [
        // RowSource/ExecutionWrite tuples, unique/sort/filter arrays, optional
        // key/required/omittable paths and exact selected contract attempts.
        Records(1L, headers=32L, references=64L, words=32L),
        Records(f, headers=24L, references=40L, words=24L),
        ReferenceArrays(1L, arrays=24L, items=64L),
        ReferenceArrays(f, arrays=0L, items=16L),
        ReferenceArrays(required, arrays=0L, items=4L),
        Maps(1L, maps=2L, entries=0L),
        Maps(f, maps=0L, entries=2L),
      ],
      [OwnedText(names, copies=1L), OwnedText(mapping_bytes, copies=2L)],
    )
    is Some(controls) else {
    return None
  }
  let parts = [raw, controls]
  // request identity, ResourceIdentity, target-schema identity, Mapping seal.
  // Text for the three hash-only families is conservative co-retention.
  for
    (bytes, nodes) in [
      (mapping_bytes, mapping_nodes),
      (512L, 7L),
      (schema_bytes, schema_nodes),
      (mapping_bytes, mapping_nodes),
    ] {
    guard @execution.preparation_json_write_and_hash_units(
        bytes,
        nodes,
        limits.max_bytes,
        limits.max_nodes,
        limits.max_depth,
      )
      is Some(emitted) else {
      return None
    }
    parts.push(emitted)
  }
  @execution.preparation_retained_capacity(parts)
}
