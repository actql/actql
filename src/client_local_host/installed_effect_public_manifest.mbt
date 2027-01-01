///|
// The dependency parser actually normalizes keys. Preserve that constructor's
// complete inventory, plus its owned wire/UTF8 conversion and body carriers.
// Dimensions come from an original immutable wire, not business policy.
pub fn installed_effect_normalized_dependency_capacity(
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> @execution.ExecutionCapacity? {
  installed_effect_normalized_dependency_capacity_with_key_extent(
    bytes, nodes, depth, bytes, bytes,
  )
}

///|
pub fn installed_effect_normalized_dependency_capacity_with_key_extent(
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
  key_bytes : Int32,
  largest_key_bytes : Int32,
) -> @execution.ExecutionCapacity? {
  guard @execution.execution_capacity(0L, 0L) is Some(empty) &&
    installed_effect_response_capacity_with_key_extent(
      empty, bytes, nodes, depth, key_bytes, largest_key_bytes,
    )
    is Some(decoded) &&
    @execution.preparation_representation_cost({
      record_headers: 4L,
      reference_slots: 6L + nodes.to_int64(),
      scalar_words: 2L,
      owned_utf16_units: bytes.to_int64(),
      owned_wire_bytes: bytes.to_int64(),
    })
    is Some(wire) &&
    @execution.execution_capacity(wire, wire) is Some(encoded) else {
    return None
  }
  @execution.add_execution_capacity(decoded, encoded)
}

///|
// PublicationContract/RunEvidenceValue and CapturedEffectDependencyBody return
// immutable span-free canonical values, original wire and typed edge records.
// Their Source parser/index/NFC controls cannot escape. Keep the COMPLETE old
// construction/failure peak, but only these actual returned families accumulate
// beside later constructors. The row decoder below keeps its separate recipe.
pub fn installed_effect_canonical_body_capacity(
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> @execution.ExecutionCapacity? {
  installed_effect_canonical_body_capacity_with_key_extent(
    bytes, nodes, depth, bytes, bytes,
  )
}

///|
/// The original canonical Result encoder proves these key extents. Other
/// dependencies use the complete wire size as their key upper bound.
pub fn installed_effect_canonical_body_capacity_with_key_extent(
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
  key_bytes : Int32,
  largest_key_bytes : Int32,
) -> @execution.ExecutionCapacity? {
  guard installed_effect_normalized_dependency_capacity_with_key_extent(
      bytes, nodes, depth, key_bytes, largest_key_bytes,
    )
    is Some(peak) &&
    @source.json_tree_retained_construction_extent(
      nodes,
      nodes - 1,
      nodes,
      0,
      bytes.to_int64(),
      keep_spans=false,
    )
    is Some(tree) &&
    @execution.preparation_representation_cost({
      // One body/node/wire/contract wrapper family and at most one typed
      // dependency-reference record per original JSON node. Reference strings
      // borrow the SAME canonical tree; the original wire remains alongside it.
      record_headers: tree.record_headers + 8L + nodes.to_int64(),
      reference_slots: tree.reference_slots + 32L + 4L * nodes.to_int64(),
      scalar_words: tree.scalar_words + 8L,
      owned_utf16_units: tree.owned_utf16_units + bytes.to_int64() + 71L,
      owned_wire_bytes: bytes.to_int64(),
    })
    is Some(retained) &&
    @execution.checked_preparation_add_product(
      retained,
      @execution.execution_capacity_execution_bytes(peak) -
      @execution.execution_capacity_retained_bytes(peak),
      1L,
    )
    is Some(complete) else {
    return None
  }
  @execution.execution_capacity(
    retained,
    Int64::max(complete, @execution.execution_capacity_execution_bytes(peak)),
  )
}
