///|
/// Logical constructor quantities for from_source's existing immutable tree.
/// Inputs are independent bounds for ONE current document. They are neither
/// observations of an accepted tree, byte prices, authority nor a reservation.
#derive(Eq, Debug)
pub(all) struct SourceConversionConstructionExtent {
  retained : @shape.CollectionConstructionExtent
  scratch : @shape.CollectionConstructionExtent
  retained_utf16_units : Int64
  scratch_utf16_units : Int64
}

///|
/// A verified largest_object_width and depth for the same input bound
/// simultaneously live duplicate-key maps. Omit the width for a generic quote.
pub fn source_conversion_construction_extent(
  nodes : Int32,
  fields : Int32,
  objects : Int32,
  arrays : Int32,
  depth : Int32,
  input_text_units : Int32,
  largest_object_width~ : Int32? = None,
) -> SourceConversionConstructionExtent? {
  if nodes < 1 ||
    fields < 0 ||
    objects < 0 ||
    arrays < 0 ||
    depth < 0 ||
    fields > nodes ||
    objects > nodes ||
    arrays > nodes ||
    input_text_units < 0 {
    return None
  }
  let n = nodes.to_int64()
  let f = fields.to_int64()
  let o = objects.to_int64()
  let a = arrays.to_int64()
  let (maps, map_entries) = match largest_object_width {
    None => (o, f)
    Some(width) => {
      let w = width.to_int64()
      if width < 0 || width > fields || f > o * w {
        return None
      }
      // The caller observed the maximum width in the same original wire.
      // The recursive visitor drops each object's seen Map before its next
      // sibling. Keep a guard frame and key on top of the lexical envelope.
      let active = Int64::min(o, depth.to_int64() + 1L)
      (active, Int64::min(f, active * (w + 1L)))
    }
  }
  guard @shape.collection_construction_extent({
      // CanonicalValue variant per node; FrozenArray wrapper per container;
      // object (key,value) tuple and separately normalized key String per field.
      records: n + o + a + 2L * f,
      record_references: n + o + a + 2L * f,
      record_words: n,
      reference_arrays: o + a,
      reference_items: n + f,
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: 0L,
      map_entries: 0L,
    })
    is Some(retained) &&
    @shape.collection_construction_extent({
      // Original InputBudget, map callback closure and seen Map per object.
      // Active Map backing and Array growth coexist with the retained
      // canonical tree. Unshaped callers keep the full Map inventory.
      // VM call frames are outside this source recipe.
      records: 1L + o + a,
      record_references: o + a,
      record_words: 3L,
      reference_arrays: o + a,
      reference_items: n + f,
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps,
      map_entries,
    })
    is Some(scratch) &&
    @value.nfc_lf_construction_scratch_extent(input_text_units) is Some(nfc) &&
    @value.nfc_lf_retained_output_units(input_text_units.to_int64())
    is Some(text) &&
    @shape.add_collection_construction_extents(scratch, {
      record_headers: nfc.record_headers,
      reference_slots: nfc.reference_slots,
      scalar_words: nfc.scalar_words,
    })
    is Some(scratch) else {
    return None
  }
  Some({
    retained,
    scratch,
    retained_utf16_units: text,
    scratch_utf16_units: nfc.owned_utf16_units,
  })
}
