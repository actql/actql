///|
/// Backing that accompanies a collection layout. Copies count simultaneously
/// owned outputs or buffers. Borrowed inputs only need their reference slots.
pub(all) enum PreparationBacking {
  OwnedText(Int64, copies~ : Int64)
  OwnedWire(Int64, copies~ : Int64)
}

///|
/// Expand structural counts and owned backing in their original dimensions.
/// A completed base inventory already accounts for its collection growth.
/// Pricing, phase overlap and reservation remain separate operations.
pub fn preparation_layout_units(
  items : Array[@shape.CollectionLayoutItem],
  backing : Array[PreparationBacking],
  base? : PreparationRepresentationUnits,
) -> PreparationRepresentationUnits? {
  guard @shape.collection_layout_extent(items) is Some(body) else {
    return None
  }
  let mut text = 0L
  let mut wire = 0L
  for part in backing {
    match part {
      OwnedText(units, copies~) =>
        text = @preparation_counts.checked_nonnegative_add_scaled_value(
          text, units, copies,
        )
      OwnedWire(bytes, copies~) =>
        wire = @preparation_counts.checked_nonnegative_add_scaled_value(
          wire, bytes, copies,
        )
    }
  }
  guard text >= 0L && wire >= 0L else { return None }
  let value = {
    ..preparation_collection_units(body),
    owned_utf16_units: text,
    owned_wire_bytes: wire,
  }
  match base {
    None => Some(value)
    Some(base) => sum_preparation_units([base, value])
  }
}

///|
/// A registry extent is already expanded by the checker. Its backing
/// crosses the preparation boundary without applying a second growth rule.
pub fn preparation_registry_units(
  extent : @model_environment.RegistryConstructionExtent,
) -> PreparationRepresentationUnits {
  {
    record_headers: extent.record_headers,
    reference_slots: extent.reference_slots,
    scalar_words: extent.scalar_words,
    owned_utf16_units: extent.owned_utf16_units,
    owned_wire_bytes: extent.owned_wire_bytes,
  }
}

///|
/// Scalar admission owns the controls for one UTF-8 length pass. The
/// constructor determines how many passes may have live state together.
pub fn preparation_utf8_length_layout(
  copies : Int64,
) -> @shape.CollectionLayoutItem {
  let (headers, references, words) = @scalar.utf8_length_admission_construction_units()
  Records(copies, headers~, references~, words~)
}

///|
/// Compute one constructor dimension from (size, multiplicity) groups.
/// Each UTF-16 unit inside a JSON string can expand to a six-byte escape.
/// The caller counts quotes and other syntax as plain groups. A smaller
/// final ceiling must not mask an invalid or overflowing input inventory.
pub fn preparation_count(
  groups : Array[(Int64, Int64)],
  escaped_utf16~ : Array[(Int64, Int64)] = [],
) -> Int64? {
  let mut total = 0L
  for (size, copies) in groups {
    total = @preparation_counts.checked_nonnegative_add_scaled_value(
      total, size, copies,
    )
    guard total >= 0L else { return None }
  }
  for (units, copies) in escaped_utf16 {
    let text = @preparation_counts.checked_nonnegative_add_scaled_value(
      0L, units, copies,
    )
    total = @preparation_counts.checked_nonnegative_add_product_value(
      total, text, 6L,
    )
    guard total >= 0L else { return None }
  }
  Some(total)
}

///|
/// For a writer that stops at its configured ceiling, a smaller document
/// needs only its actual bound. This never reduces the pre-writer inputs.
pub fn preparation_writer_bound(
  ceiling : Int32,
  groups : Array[(Int64, Int64)],
  escaped_utf16~ : Array[(Int64, Int64)] = [],
) -> Int32? {
  guard ceiling > 0 && preparation_count(groups, escaped_utf16~) is Some(demand) else {
    return None
  }
  Some(Int64::min(demand, ceiling.to_int64()).to_int())
}
