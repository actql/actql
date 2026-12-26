///|
/// Select the constructor that actually owns the input. A literal borrows
/// its input String, preserving admission also owns the byte decoder and
/// index, and the native parser already has a separately funded tree.
pub(all) enum PreparationJsonInput {
  SourceLiteral
  PreservingAdmission
  NativeParseText
}

///|
fn preparation_source_units(
  extent : @source.JsonLiteralConstructionExtent,
) -> PreparationRepresentationUnits {
  {
    record_headers: extent.record_headers,
    reference_slots: extent.reference_slots,
    scalar_words: extent.scalar_words,
    owned_utf16_units: extent.owned_utf16_units,
    owned_wire_bytes: 0L,
  }
}

///|
/// Preserving admission has its own key-map lifetime proof. It cannot use
/// the normalized indexed parser's simultaneous envelopes.
pub fn preparation_json_input_units(
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
  input : PreparationJsonInput,
) -> PreparationRepresentationUnits? {
  match input {
    PreservingAdmission =>
      @decode.preserving_json_admission_construction_inventory(
        bytes, nodes, depth,
      ).map(preparation_source_units)
    SourceLiteral =>
      @source.json_literal_construction_extent(bytes, nodes, depth).map(
        preparation_source_units,
      )
    NativeParseText => {
      // core/json uses the same String builder and retains numeric repr
      // text. Charge only text here when the native tree covers controls.
      guard @source.json_literal_construction_extent(bytes, nodes, depth)
        is Some(literal) else {
        return None
      }
      Some({
        ..empty_preparation_units(),
        owned_utf16_units: literal.owned_utf16_units,
      })
    }
  }
}

///|
pub fn preparation_json_tree_units(
  nodes : Int32,
  fields : Int32,
  objects : Int32,
  arrays : Int32,
  text : Int64,
) -> PreparationRepresentationUnits? {
  @source.json_tree_retained_construction_extent(
    nodes, fields, objects, arrays, text,
  ).map(preparation_source_units)
}

///|
/// The growing tree owns the construction backing of its arrays and maps.
/// Some projections also own a reference and scalar payload per node.
pub(all) enum PreparationJsonTree {
  GrowingJson
  GrowingJsonWithPayload
  RetainedJson
}

///|
pub fn preparation_native_json_units(
  bytes : Int32,
  nodes : Int32,
  tree : PreparationJsonTree,
) -> PreparationRepresentationUnits? {
  if bytes < 0 || nodes < 0 {
    return None
  }
  match tree {
    RetainedJson => {
      // The complete Source tree includes key Strings, Spans, field/value
      // records and container slack. This dominates a completed native tree
      // without charging all retired growth buffers again.
      guard nodes > 0 else { return None }
      preparation_json_tree_units(nodes, nodes - 1, nodes, 0, bytes.to_int64())
    }
    GrowingJson | GrowingJsonWithPayload => {
      let n = nodes.to_int64()
      let slots = if tree is GrowingJsonWithPayload { 2L * n } else { n }
      guard @shape.collection_construction_extent({
          records: n,
          record_references: slots,
          record_words: slots,
          reference_arrays: n,
          reference_items: n,
          scalar_arrays: 0L,
          scalar_items: 0L,
          maps: n,
          map_entries: n,
        })
        is Some(shape) else {
        return None
      }
      Some({
        ..preparation_collection_units(shape),
        owned_utf16_units: bytes.to_int64(),
      })
    }
  }
}

///|
/// CanonicalValue/FrozenArray/field pairs, active BuildFrame stack, seen
/// keys and sort scratch in canonical_json.from_json(data_keys=true). Text
/// is borrowed from the preceding native or normalization owner.
pub fn preparation_canonical_json_units(
  nodes : Int32,
  depth : Int32,
) -> PreparationRepresentationUnits? {
  let n = nodes.to_int64()
  let d = Int32::min(nodes, depth).to_int64()
  let frames = 2L * d + 4L
  guard @shape.collection_construction_extent({
      records: 3L * n + frames + 1L + 6L,
      record_references: 4L * n + 3L * frames + 8L,
      record_words: 2L * n + 2L * frames + 3L + 6L,
      // Owned output vectors, one pending stack and current sort scratch.
      reference_arrays: n + 2L,
      reference_items: 2L * n + frames,
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: d,
      map_entries: n,
    })
    is Some(body) else {
    return None
  }
  preparation_json_traversal_units(body, d)
}

///|
/// All open map iterators remain live, but only the current iterator is
/// advancing. The caller supplies the canonical body and its active depth.
pub fn preparation_json_traversal_units(
  body : @shape.CollectionConstructionExtent,
  depth : Int64,
) -> PreparationRepresentationUnits? {
  preparation_layout_units(
    [
      Instances(1L, body, copies=1L),
      Instances(
        depth,
        @shape.reference_map_iterator_construction_extent(),
        copies=1L,
      ),
      Instances(
        1L,
        @shape.reference_map_iterator_next_construction_extent(),
        copies=1L,
      ),
    ],
    [],
  )
}

///|
/// Return the output bound with the exact normalization inventory. Only
/// callers already accounting for the returned text may select scratch.
pub fn preparation_normalization_units(
  input : Int32,
  scratch_only~ : Bool = false,
) -> (PreparationRepresentationUnits, Int64)? {
  let value = if scratch_only {
    @canonical.nfc_lf_construction_scratch_extent(input)
  } else {
    @canonical.nfc_lf_construction_extent(input)
  }
  guard value is Some(extent) else { return None }
  Some(
    (preparation_normalization_storage(extent), extent.max_output_utf16_units),
  )
}

///|
fn preparation_normalization_storage(
  extent : @canonical.NormalizationConstructionExtent,
) -> PreparationRepresentationUnits {
  {
    record_headers: extent.record_headers,
    reference_slots: extent.reference_slots,
    scalar_words: extent.scalar_words,
    owned_utf16_units: extent.owned_utf16_units,
    owned_wire_bytes: 0L,
  }
}

///|
// Affine growth from the SAME Unicode Owner, not another byte tariff or cap.
// Header/ref/fixed controls cancel; the maximum per-unit coordinate bounds
// both normalization scratch and the separately retained normalized text.
pub fn preparation_normalization_growth_capacity() -> ExecutionCapacity? {
  guard @canonical.nfc_lf_construction_extent(0) is Some(zero) &&
    @canonical.nfc_lf_construction_extent(1) is Some(one) else {
    return None
  }
  preparation_storage_capacity({
    retained: empty_preparation_units(),
    workspace: {
      record_headers: one.record_headers - zero.record_headers,
      reference_slots: one.reference_slots - zero.reference_slots,
      scalar_words: one.scalar_words - zero.scalar_words,
      owned_utf16_units: Int64::max(
        one.owned_utf16_units - zero.owned_utf16_units,
        one.max_output_utf16_units - zero.max_output_utf16_units,
      ),
      owned_wire_bytes: 0L,
    },
  })
}
