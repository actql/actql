///|
/// Original relation-write Mapping construction. Existing Row document,
/// parser/contract/writer inventories cover the selected view, complete
/// carrier identity and the later target-field extraction. Separate writer,
/// parsed schema and small envelope inventories cover emitted identities and
/// sealing. No Mapping or schema is constructed by this quantity inspection.
pub fn record_update_mapping_construction_capacity(
  original : RecordDeclaration,
  source_count : Int32,
  input_units : Int64,
  limits : @rows.RowDeclarationLimits,
) -> @execution.ExecutionCapacity? {
  if source_count < 1 {
    return None
  }
  record_mutation_mapping_construction_capacity(
    original,
    source_count,
    input_units,
    limits,
    None,
  )
}

///|
/// The key and proposed write sources are already owned by the caller.
/// input_units counts the resource and source spellings before the key.
pub fn record_key_upsert_mapping_construction_capacity(
  original : RecordDeclaration,
  key : String,
  source_count : Int32,
  input_units : Int64,
  limits : @rows.RowDeclarationLimits,
) -> @execution.ExecutionCapacity? {
  if source_count < 1 || key.is_empty() || key.length() > limits.max_bytes {
    return None
  }
  record_mutation_mapping_construction_capacity(
    original,
    source_count,
    input_units,
    limits,
    Some(key.length()),
  )
}

///|
/// DELETE selects the same Relation and emits the same identity families
/// without constructing any writable source entries.
pub fn record_delete_mapping_construction_capacity(
  original : RecordDeclaration,
  input_units : Int64,
  limits : @rows.RowDeclarationLimits,
) -> @execution.ExecutionCapacity? {
  record_mutation_mapping_construction_capacity(
    original,
    0,
    input_units,
    limits,
    None,
  )
}

///|
fn record_mutation_mapping_construction_capacity(
  original : RecordDeclaration,
  source_count : Int32,
  input_units : Int64,
  limits : @rows.RowDeclarationLimits,
  key_units : Int32?,
) -> @execution.ExecutionCapacity? {
  let unit_bound = 9223372036854775807L / 64L
  if source_count < 0 ||
    source_count > limits.max_fields ||
    input_units < 0L ||
    input_units > unit_bound ||
    limits.max_bytes < 1 ||
    limits.max_nodes < 1 ||
    limits.max_depth < 1 ||
    limits.max_fields < 1 ||
    limits.max_views < 1 {
    return None
  }
  // The required names in a successful Mapping must also be source targets.
  // Reserve a further copy of those spellings plus the keyed relation fields.
  let mut units = match key_units {
    Some(key) => 2L * input_units + key.to_int64() + 64L
    None => input_units
  }
  for
    wires in [original.declaration.view_bodies, original.declaration.contracts] {
    for wire in wires {
      if units > unit_bound - wire.length().to_int64() {
        return None
      }
      units += wire.length().to_int64()
    }
  }
  if units > unit_bound {
    return None
  }
  // UTF8 costs at most3 bytes per UTF16 unit. Original schema text plus
  // repeated fixed envelopes/sources bound the emitted prefixes. The native
  // constructor still keeps ALL selected semantic byte/node/depth limits.
  guard @execution.preparation_writer_bound(
      limits.max_bytes,
      [(4096L, 1L), (source_count.to_int64(), 1024L)],
      escaped_utf16=[(units, 1L)],
    )
    is Some(bytes) &&
    @execution.preparation_writer_bound(limits.max_nodes, [
      (256L, 1L),
      (units, 1L),
      (source_count.to_int64(), 64L),
    ])
    is Some(nodes) else {
    return None
  }
  guard @rows.relation_document_mapping_construction_inventory({
      max_bytes: bytes,
      max_nodes: nodes,
      max_depth: Int32::min(nodes, limits.max_depth),
      max_rows: 1,
    })
    is Some(stage) else {
    return None
  }
  let count = @catalog.form_field_count(original.catalog)
  if count == 2147483647 {
    return None
  }
  let fields = Int32::min(limits.max_fields, count + 1).to_int64()
  let extra_key_refs = if key_units is Some(_) { 1L } else { 0L }
  // Original native Mapping/self, RowMapping, retained name vectors and
  // decoded name backing. The original Catalog/declaration remain borrowed.
  guard @execution.preparation_layout_units(
      [
        Records(1L, headers=24L, references=48L, words=16L),
        Records(fields, headers=4L, references=12L, words=4L),
        Records(extra_key_refs, headers=0L, references=1L, words=0L),
      ],
      [
        OwnedText(bytes.to_int64(), copies=2L),
        OwnedText(input_units, copies=4L),
        OwnedText(512L, copies=1L),
      ],
    )
    is Some(retained) else {
    return None
  }
  let selection_workspace = match key_units {
    None => stage
    Some(_) => {
      let required = Int32::min(count, limits.max_fields).to_int64()
      let source = source_count.to_int64()
      let copied = @catalog.record_create_copied_target_bound(
        original.catalog,
        limits.max_fields,
        limits.max_nodes,
      ).to_int64()
      guard @shape.collection_layout_extent([
          // Key/field contract admission, copied-target Map with its growth,
          // required field scan, filtering and the sorted required prefix.
          // These arrays borrow field codes from the original Form.
          Records(1L, headers=24L, references=36L, words=24L),
          Records(required, headers=8L, references=12L, words=6L),
          Records(source, headers=4L, references=6L, words=4L),
          ReferenceArrays(1L, arrays=6L, items=8L),
          ReferenceArrays(source, arrays=1L, items=2L),
          ReferenceArrays(required, arrays=0L, items=4L),
          Maps(1L, maps=1L, entries=0L),
          Maps(copied, maps=0L, entries=1L),
        ])
        is Some(work) else {
        return None
      }
      @execution.preparation_collection_units(work)
    }
  }
  guard @execution.preparation_indexed_json_parse_units(
      bytes,
      nodes,
      limits.max_depth,
      false,
    )
    is Some(schema_json) &&
    @execution.preparation_json_writer_units(
      bytes,
      nodes,
      limits.max_depth,
      copies=6,
    )
    is Some(writer) &&
    @execution.preparation_hash_writer_units(nodes, limits.max_depth)
    is Some(hash) &&
    @execution.scale_preparation_units(hash, 5L) is Some(hashes) &&
    @execution.preparation_layout_units(
      [
        Records(1L, headers=96L, references=192L, words=96L),
        Records(fields, headers=24L, references=48L, words=24L),
        Records(source_count.to_int64(), headers=12L, references=24L, words=0L),
        ReferenceArrays(1L, arrays=24L, items=128L),
        ReferenceArrays(fields, arrays=0L, items=16L),
        ReferenceArrays(source_count.to_int64(), arrays=0L, items=12L),
        ScalarArrays(1L, arrays=2L, items=16L),
        Maps(1L, maps=8L, entries=96L),
        Maps(fields, maps=0L, entries=12L),
        Maps(source_count.to_int64(), maps=0L, entries=8L),
      ],
      [
        OwnedText(bytes.to_int64(), copies=8L),
        OwnedWire(bytes.to_int64(), copies=8L),
      ],
    )
    is Some(envelopes) else {
    return None
  }
  // UPDATE also extracts fields from its completed Mapping. UPSERT retains
  // the selected sources directly and uses the Form selection workspace.
  // The separate schema, identity and Mapping writers share the checked input.
  @execution.preparation_workspace_capacity(retained, [
    stage, selection_workspace, schema_json, writer, envelopes, hashes,
  ])
}

///|
/// One installed Kintone driver/request/recipe assembly. Original Mapping,
/// metadata and Site are borrowed. This covers method+receiver closures,
/// fixed initial/maximum vectors,5 member/12 row/13 Credential slot records,
/// binding/current predicates and empty nominal-holder maps. Per-row entries
/// and their payloads are separately priced by the operation recipe.
pub fn record_update_installation_construction_capacity(
  fields : Int32,
  text_units : Int32,
  retained_text_units : Int32,
) -> @execution.ExecutionCapacity? {
  record_mutation_installation_construction_capacity(
    fields, text_units, retained_text_units, false,
  )
}

///|
pub fn record_key_upsert_installation_construction_capacity(
  fields : Int32,
  text_units : Int32,
  retained_text_units : Int32,
) -> @execution.ExecutionCapacity? {
  record_mutation_installation_construction_capacity(
    fields, text_units, retained_text_units, true,
  )
}

///|
fn record_mutation_installation_construction_capacity(
  fields : Int32,
  text_units : Int32,
  retained_text_units : Int32,
  keyed : Bool,
) -> @execution.ExecutionCapacity? {
  if fields < 1 || text_units < 1 || retained_text_units < 0 {
    return None
  }
  let f = fields.to_int64()
  let extra = if keyed { 1L } else { 0L }
  let slots = if keyed { 2L + 13L + 11L } else { 5L + 12L + 13L }
  guard @execution.preparation_layout_units(
      [
        // The keyed adapter captures additional lookup, branch and saved
        // codec method closures, and keeps its two write slots distinct.
        Records(
          1L,
          headers=2L * 192L + 96L,
          references=14L * 192L + 768L,
          words=256L,
        ),
        Records(extra, headers=24L, references=96L, words=16L),
        Records(f, headers=0L, references=8L, words=8L),
        ReferenceArrays(1L, arrays=64L, items=1024L),
        ReferenceArrays(extra, arrays=8L, items=32L),
        ReferenceArrays(slots, arrays=0L, items=1L),
        ReferenceArrays(f, arrays=0L, items=8L),
        ScalarArrays(1L, arrays=16L, items=512L),
        Maps(1L, maps=8L, entries=2L),
      ],
      [
        // Borrow the configuration and metadata. Count only new connection,
        // path and CID spellings here.
        OwnedText(retained_text_units.to_int64(), copies=1L),
      ],
    )
    is Some(retained) &&
    @execution.preparation_layout_units(
      [
        Records(1L, headers=256L, references=2048L, words=256L),
        Records(f, headers=0L, references=16L, words=0L),
      ],
      [
        OwnedText(text_units.to_int64(), copies=24L),
        OwnedWire(text_units.to_int64(), copies=12L),
      ],
    )
    is Some(workspace) else {
    return None
  }
  @execution.preparation_storage_capacity({ retained, workspace, })
}
