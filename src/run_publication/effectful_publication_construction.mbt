///|
fn publication_inventory_add(
  left : EffectPreviewIdentityConstructionInventory,
  right : EffectPreviewIdentityConstructionInventory,
) -> EffectPreviewIdentityConstructionInventory? {
  guard @shape.add_collection_construction_extents(
      {
        record_headers: left.record_headers,
        reference_slots: left.reference_slots,
        scalar_words: left.scalar_words,
      },
      {
        record_headers: right.record_headers,
        reference_slots: right.reference_slots,
        scalar_words: right.scalar_words,
      },
    )
    is Some(control) &&
    right.owned_utf16_units <= 9223372036854775807L - left.owned_utf16_units &&
    right.owned_wire_bytes <= 9223372036854775807L - left.owned_wire_bytes else {
    return None
  }
  Some({
    record_headers: control.record_headers,
    reference_slots: control.reference_slots,
    scalar_words: control.scalar_words,
    owned_utf16_units: left.owned_utf16_units + right.owned_utf16_units,
    owned_wire_bytes: left.owned_wire_bytes + right.owned_wire_bytes,
  })
}

///|
fn publication_inventory_max(
  left : EffectPreviewIdentityConstructionInventory,
  right : EffectPreviewIdentityConstructionInventory,
) -> EffectPreviewIdentityConstructionInventory {
  {
    record_headers: Int64::max(left.record_headers, right.record_headers),
    reference_slots: Int64::max(left.reference_slots, right.reference_slots),
    scalar_words: Int64::max(left.scalar_words, right.scalar_words),
    owned_utf16_units: Int64::max(
      left.owned_utf16_units,
      right.owned_utf16_units,
    ),
    owned_wire_bytes: Int64::max(left.owned_wire_bytes, right.owned_wire_bytes),
  }
}

///|
// One escaping immutable contract: canonical backing, complete wire and its
// decoded text, measured-usage Some/tuple, Host view/bounds, and two existing
// WeakMap entries. A returned contract retains no Source parser or visit map.
fn publication_returned_contract_inventory(
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
  geometry~ : @encode.EncodingConstructionGeometry? = None,
) -> EffectPreviewIdentityConstructionInventory? {
  guard @json.source_conversion_construction_extent(
      nodes,
      geometry.map(v => v.fields).unwrap_or(nodes),
      geometry.map(v => v.objects).unwrap_or(nodes),
      geometry.map(v => v.arrays).unwrap_or(nodes),
      depth,
      0,
    )
    is Some(canonical) &&
    @shape.collection_construction_extent({
      records: 7L,
      record_references: 11L,
      record_words: 7L,
      reference_arrays: 0L,
      reference_items: 0L,
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: 0L,
      map_entries: 2L,
    })
    is Some(contract) else {
    return None
  }
  Some({
    record_headers: canonical.retained.record_headers + contract.record_headers,
    reference_slots: canonical.retained.reference_slots +
    contract.reference_slots,
    scalar_words: canonical.retained.scalar_words + contract.scalar_words,
    owned_utf16_units: 2L * bytes.to_int64() + 71L,
    owned_wire_bytes: 0L,
  })
}
