///|
/// Measure a completed Relation declaration on its construction workspace
/// before transferring its surviving records, arrays and text to the caller.
pub fn relation_declaration_retained_bytes(
  declaration : RowDeclaration,
) -> Int64? {
  guard declaration.local_file_store is None &&
    declaration.file_read_profiles is None else {
    return None
  }
  let views = declaration.views.length().to_int64()
  let mut fields = 0L
  let mut strings = 7L +
    declaration.contracts.length().to_int64() +
    declaration.view_bodies.length().to_int64()
  let mut text = declaration.connector_id.length().to_int64() +
    declaration.connector_registration.length().to_int64() +
    declaration.connector_version.length().to_int64() +
    declaration.catalog.length().to_int64() +
    declaration.catalog_cid.length().to_int64() +
    declaration.manifest_entry.length().to_int64() +
    declaration.manifest_entry_cid.length().to_int64()
  for wire in declaration.contracts {
    text += wire.length().to_int64()
  }
  for wire in declaration.view_bodies {
    text += wire.length().to_int64()
  }
  for view in declaration.views {
    let count = view.fields.length().to_int64()
    fields += count
    strings += 6L + count
    text += view.resource.length().to_int64() +
      view.source_ref.length().to_int64() +
      view.view_cid.length().to_int64() +
      view.carrier_schema_cid.length().to_int64() +
      view.data_policy_cid.length().to_int64() +
      view.classification.length().to_int64()
    for field in view.fields {
      text += field.length().to_int64()
    }
  }
  guard @shape.collection_construction_extent({
      records: 1L + views + strings,
      record_references: 12L + 7L * views + strings,
      record_words: 2L * strings,
      reference_arrays: 3L + views,
      reference_items: views +
      fields +
      declaration.contracts.length().to_int64() +
      declaration.view_bodies.length().to_int64(),
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: 0L,
      map_entries: 0L,
    })
    is Some(shape) else {
    return None
  }
  let records = @execution.preparation_collection_units(shape)
  @execution.preparation_representation_cost({
    ..records,
    owned_utf16_units: text,
    owned_wire_bytes: text,
  })
}
