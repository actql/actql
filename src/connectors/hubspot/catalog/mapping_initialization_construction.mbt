///|
/// DATA inventory for the existing bounded Mapping constructor, before it
/// copies fields or opens any writer. The provider Catalog remains in its
/// runtime; the caller supplies only captured counts to the Common issuer.
/// This quote grants no writable property or permission.
pub fn execution_mapping_construction_capacity(
  field_count : Int32,
  source_count : Int32,
  input_units : Int64,
  limits : MappingLimits,
) -> @execution.ExecutionCapacity? {
  if limits.max_properties <= 0 ||
    limits.max_fields <= 0 ||
    limits.max_name_bytes <= 0 ||
    limits.max_bytes <= 0 ||
    limits.max_nodes <= 0 ||
    limits.max_depth <= 0 ||
    field_count < 0 ||
    field_count > 1073741821 ||
    source_count < 0 ||
    input_units < 0L ||
    // Reject arithmetic demand that cannot have a finite Int64 composition.
    // This is not a provider field/value bound or permission decision.
    input_units > 2305843009213693951L ||
    field_count >= limits.max_fields ||
    source_count > limits.max_fields {
    return None
  }
  let f = field_count.to_int64()
  let s = source_count.to_int64()
  // HubSpot's supported property contracts are bounded primitive/Decimal
  // carriers or checkbox Arrays of String. This covers the constructor's
  // fixed keys, repeated schemas/sources, escaped names and identifiers.
  // Clamp demand, not the actual constructor limits: a tiny selected Mapping
  // must not initialize/retain every unused byte/node of a wider output cap.
  guard @execution.preparation_writer_bound(limits.max_bytes, [
      (4096L, 1L),
      (Int64::min(input_units, limits.max_bytes.to_int64()), 48L),
      (f, 2048L),
      (s, 1024L),
    ])
    is Some(bytes) &&
    @execution.preparation_writer_bound(limits.max_nodes, [
      (256L, 1L),
      (f, 128L),
      (s, 64L),
    ])
    is Some(nodes) else {
    return None
  }
  let depth = Int32::min(limits.max_depth, 16)
  // The result keeps the final document, selected names/sources, canonical
  // identifiers and its native/Host projection records. Original field text
  // and the immutable Catalog are references; the final document owns text.
  guard @execution.preparation_layout_units(
      [
        Records(1L, headers=24L, references=48L, words=24L),
        Records(f, headers=4L, references=8L, words=4L),
        Records(s, headers=4L, references=8L, words=4L),
      ],
      [OwnedText(bytes.to_int64(), copies=2L), OwnedText(512L, copies=1L)],
    )
    is Some(retained) else {
    return None
  }
  // Checked Object contracts, selected/sorted name arrays, source maps and
  // the declaration's schema identity remain live with intermediate documents.
  guard @contract.object_construction_inventory(
      field_count + 2,
      limits.max_name_bytes,
    )
    is Some(object) &&
    @contract.checked_emission_construction_extent(field_count * 2 + 4)
    is Some(emission) &&
    @execution.preparation_json_writer_units(bytes, nodes, depth, copies=6)
    is Some(writer) &&
    @execution.preparation_hash_writer_units(0, 0) is Some(hash) &&
    @execution.preparation_layout_units(
      [
        Records(1L, headers=32L, references=48L, words=32L),
        Records(f, headers=16L, references=24L, words=16L),
        Records(s, headers=12L, references=20L, words=12L),
        ReferenceArrays(1L, arrays=12L, items=16L),
        ReferenceArrays(f, arrays=0L, items=10L),
        ReferenceArrays(s, arrays=0L, items=8L),
        ScalarArrays(1L, arrays=2L, items=64L),
        ScalarArrays(f, arrays=0L, items=4L),
        ScalarArrays(s, arrays=0L, items=4L),
        Maps(1L, maps=4L, entries=0L),
        Maps(f, maps=0L, entries=4L),
        Maps(s, maps=0L, entries=4L),
      ],
      [
        OwnedText(object.scratch_utf16_units, copies=1L),
        OwnedText(bytes.to_int64(), copies=8L),
        OwnedWire(bytes.to_int64(), copies=2L),
      ],
    )
    is Some(controls) else {
    return None
  }
  // Schema, row mapping, request identity, resource identity, preimage and
  // final document writers overlap. Completed output above remains retained;
  // these builders and hashing/UTF-8 scratch end at synchronous return.
  @execution.preparation_workspace_capacity(retained, [
    @execution.preparation_collection_units(object.retained),
    @execution.preparation_collection_units(object.scratch),
    @execution.preparation_collection_units(emission),
    controls,
    writer,
    hash,
  ])
}
