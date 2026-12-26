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
// Immutable data-key output and the additional scratch of from_json.
// A known all-object tree has one field per non-root value. Its leaves
// borrow the input's scalar text. Unshaped inputs include failed prefixes
// and use the same full container, field and pending-stack bounds as before.
fn preparation_canonical_json_parts(
  nodes : Int32,
  depth : Int32,
  objects : Int32?,
) -> (PreparationRepresentationUnits, PreparationRepresentationUnits)? {
  if nodes < 0 || depth < 0 {
    return None
  }
  let n = nodes.to_int64()
  let d = Int32::min(nodes, depth).to_int64()
  let (containers, fields, frames) = match objects {
    Some(count) => {
      if depth < 1 || count < depth || count > nodes {
        return None
      }
      // A closed object has Next/Append per level and one current Visit.
      (count.to_int64(), n - 1L, 2L * d + 1L)
    }
    None => (n, n, 2L * d + 4L)
  }
  guard preparation_layout_units(
      [
        // One variant per value, one FrozenArray per container and one
        // key/value tuple per object field. Array items need only a slot.
        Records(n, headers=1L, references=1L, words=2L),
        Records(containers, headers=1L, references=1L, words=0L),
        Records(fields, headers=1L, references=2L, words=0L),
        ReferenceArrays(containers, arrays=1L, items=0L),
        ReferenceArrays(fields, arrays=0L, items=1L),
      ],
      [],
    )
    is Some(output) &&
    @shape.collection_layout_extent([
      // InputBudget, current sort, pending frames and active seen-key sets.
      Records(1L, headers=1L + 6L, references=8L, words=3L + 6L),
      Records(frames, headers=1L, references=3L, words=2L),
      ReferenceArrays(1L, arrays=2L, items=frames + fields),
      Maps(1L, maps=d, entries=fields),
    ])
    is Some(scratch) &&
    preparation_json_traversal_units(scratch, d) is Some(workspace) else {
    return None
  }
  Some((output, workspace))
}

///|
/// Bound a data-key conversion. Supply objects only for an original closed
/// shape with no arrays, the exact node count and its object nesting depth.
pub fn preparation_canonical_json_units(
  nodes : Int32,
  depth : Int32,
  objects? : Int32,
) -> PreparationRepresentationUnits? {
  guard preparation_canonical_json_parts(nodes, depth, objects)
    is Some((output, workspace)) else {
    return None
  }
  compose_preparation_representation([output, workspace])
}

///|
/// All open map iterators remain live, but only the current iterator is
/// advancing. The caller supplies the canonical body and its active depth.
fn preparation_json_traversal_units(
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
