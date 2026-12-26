///|
pub(all) enum ReferencedCatalogPhase {
  Whole
  Observation
  Declaration(Array[Int32])
}

///|
/// Measure one sequence of named resources. Recovery validates each input
/// independently before publishing the combined observation. A later
/// declaration borrows the checked field counts and retained text dimensions.
pub fn referenced_catalog_capacity(
  body_lengths : Array[Int32],
  body_nodes : Array[Int32],
  encoded_units : Int32,
  observation_units : Int32,
  name_lengths : Array[Int32],
  binding_units : Int32,
  connector_units : Int32,
  revision_units : Int32,
  describe : CatalogLimits,
  max_observation_bytes : Int32,
  limits : @source.ParseLimits,
  phase~ : ReferencedCatalogPhase = Whole,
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
    !describe.accepts_body(describe.max_bytes) ||
    max_observation_bytes < 1 ||
    observation_units > max_observation_bytes ||
    observation_units > 715827882 ||
    limits.max_input_bytes < 1 ||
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
    let f = match fields {
      Some(fields) => {
        if fields[index] < 0 || fields[index] > describe.max_fields {
          return None
        }
        fields[index].to_int64()
      }
      None => referenced_field_bound(describe.max_fields, original_bytes)
    }
    let name = name_lengths[index].to_int64()
    total_fields += f
    total_bytes += original_bytes.to_int64()
    total_names += name
    if fields is None {
      guard referenced_metadata_retained(f, n.to_int64(), 0L) is Some(metadata) &&
        @execution.preparation_layout_units(
          [
            // A field lookup owns typed outcomes, object views and
            // temporary reference, decimal and compound-field controls.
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
        // Recheck and projection each hash the original through this prefix.
        codec_workspace(
          receive=[Normalized(b, n, describe.max_depth)],
          transform=[projection],
          write=[Digest(0, 0), Digest(0, 0)],
        )
        is Some(document) else {
        return None
      }
      parts.push(document)
      if observation_only {
        guard referenced_metadata_retained(
            f,
            n.to_int64(),
            // Literal text and the decoded backing each fit the original
            // byte bound. The independent response digest adds 71 units.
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
    // Associations are unique by field name. At most F component fields
    // can also appear under compound parents. Allow six nodes per scalar
    // and a second set for compound views, plus the root.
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
    // The final export must fit an Int32 output. All contributions are
    // nonnegative, so reject an impossible prefix before it can wrap.
    if catalog_bytes > 2147483647L ||
      total_fields > 2147483647L ||
      total_bytes > 2147483647L ||
      total_names > 2147483647L {
      return None
    }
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
    guard codec_documents(limits, [
        (envelope + 100L, 12L),
        (envelope + row_bytes, 7L + row_nodes),
        (envelope + 2L, 8L),
        (envelope + policy, 11L),
        (envelope + 180L, 13L),
        (view_bytes, 60L),
      ])
      is Some(emission) &&
      codec_workspace(write=[TextCopies(4096, 64, 8, copies=2, held=0)])
      is Some(evidence) else {
      return None
    }
    parts.push(emission)
    parts.push(evidence)
    if fields is Some(_) {
      retained_parts.push(evidence)
    }
  }
  let resources = body_lengths.length().to_int64()
  guard catalog_observation_storage(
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
  // Catalog, member and manifest spellings are escaped in one export.
  // The field array contains the writable roles, views and exclusions.
  guard @execution.preparation_count([
      (16L, 1L),
      (resources, 32L),
      (total_fields, 20L),
    ])
    is Some(export_nodes) &&
    export_nodes <= 2147483647L &&
    @execution.preparation_count([(512L, 1L), (total_fields, 64L)], escaped_utf16=[
      (catalog_bytes, 1L),
      (member_bytes, 1L),
      (manifest_bytes, 1L),
      (total_bytes, 16L),
      (total_names, 8L),
      (resources, 512L),
    ])
    is Some(export_bytes) &&
    export_bytes <= 2147483647L else {
    return None
  }
  guard @execution.preparation_json_forest_units([(16L, 1L), (export_nodes, 1L)])
    is Some(export_raw) &&
    codec_documents(limits, [
      (catalog_bytes, catalog_nodes),
      (manifest_bytes, 4L),
      (export_bytes, export_nodes),
    ])
    is Some(exports) &&
    @execution.preparation_indexed_json_parse_units(
      Int64::min(export_bytes, limits.max_input_bytes.to_int64()).to_int(),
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
        Int64::min(export_bytes, limits.max_input_bytes.to_int64()),
        copies=1L,
      ),
    ])
    is Some(native_text) else {
    return None
  }
  for part in [export_raw, exports, export_parse, native_text] {
    parts.push(part)
  }
  if fields is Some(_) {
    // Declarations retain strings, metadata and arrays.
    // Raw JSON forests and writer/hash cursors do not escape the completed
    // callback. The whole export parser remains a conservative upper bound
    // for the returned native JSON graph, including borrowed text backing.
    for part in [export_parse, observation.projection, native_text] {
      retained_parts.push(part)
    }
    return @execution.preparation_closed_capacity(parts, retained_parts)
  }
  @execution.preparation_retained_capacity(parts)
}
