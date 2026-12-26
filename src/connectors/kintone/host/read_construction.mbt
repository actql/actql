///|
/// Project a Form and include the comparison carriers for the same fields.
/// A read can use the received length to tighten its geometry. A complete
/// recheck uses the whole configured node envelope. The issue path keeps
/// its own depth bound even when the field count is smaller.
fn record_form_construction_units(
  body_bytes : Int32,
  limits : @catalog.FormFieldLimits,
) -> @execution.PreparationRepresentationUnits? {
  let nodes = Int32::min(body_bytes, limits.max_nodes)
  let n = nodes.to_int64()
  let f = Int32::min(nodes, limits.max_fields).to_int64()
  let d = Int32::min(nodes, limits.max_depth).to_int64()
  // Shared JSON nodes bound ALL options and lookup entries together. Every
  // Object cursor is opened at most twice: properties in guard+loop, or a
  // SUBTABLE field in metadata+children selection. Hence <=2N maps and <=2N
  // entries across those maps, not N maps of width N.
  // Per field: metadata1H10R; seven private Options7H7R7W (co-count Bool
  // scalar/reference alternatives); metadata Ok1H1R1W; flag/optional-text
  // Results4H4R4W; non-retained form_text Some <=2F+3N+1;
  // scalar-reader Results <=8F+3N+1; Presence6H6R6W; names Ok1H1R1W;
  // pending tuple1H2R, popped Some1H1R1W and two length Options2H4W.
  // Full correspondence additionally calls form_field_named twice per field:
  // two original-metadata Some wrappers2H2R2W plus match tuple1H2R.
  // Initial pending/root and final Catalog/Ok/Form+Err/InvalidField+Err
  // controls add12H14R12W. Input names/text and original paths are borrowed.
  let child = @decode.indexed_child_construction_extent()
  guard @decode.issue_construction_extent(limits.max_depth) is Some(issue) &&
    @shape.collection_layout_extent([
      Records(1L, headers=12L, references=14L, words=12L),
      Records(f, headers=37L, references=46L, words=36L),
      Records(n, headers=10L, references=12L, words=8L),
      // Fields, pending and initial prefix, then each path, option list
      // and lookup target array, including empty lookup targets.
      ReferenceArrays(1L, arrays=3L, items=0L),
      ReferenceArrays(f, arrays=3L, items=2L),
      ReferenceArrays(f, arrays=0L, items=d),
      ReferenceArrays(n, arrays=0L, items=2L),
      Maps(n, maps=2L, entries=2L),
      Instances(1L, child, copies=2L),
      Instances(f, child, copies=11L),
      Instances(n, child, copies=4L),
      Instances(f, @decode.indexed_field_construction_extent(), copies=1L),
      // Each lookup first attempts text before array length. Its ordinary
      // alternative owns an issue, in addition to one terminal refusal.
      Instances(f, issue, copies=1L),
      Instances(1L, issue, copies=1L),
    ])
    is Some(body) &&
    @execution.preparation_hash_writer_units(0, 0) is Some(hash) else {
    return None
  }
  @execution.sum_preparation_units([
    @execution.preparation_collection_units(body),
    hash,
  ])
}

///|
/// Full synchronous ProjectForm/DeclareRecords/DeclarationJson native demand.
/// Raw-byte and identifier extents come from the original bounded inputs.
/// Every provider prefix, including option/lookup arrays and SUBTABLE path
/// copies, stays backed until initializer retirement; this issues no original.
pub fn record_read_declaration_construction_capacity(
  body_bytes : Int32,
  encoded_units : Int32,
  selected_count : Int32,
  selected_units : Int32,
  app_units : Int32,
  resource_units : Int32,
  connector_units : Int32,
  revision_units : Int32,
  form : @catalog.FormFieldLimits,
  values : @catalog.RecordValueLimits,
  declaration : @rows.RowDeclarationLimits,
) -> @execution.ExecutionCapacity? {
  if body_bytes < 0 ||
    encoded_units < 0 ||
    selected_count < 0 ||
    selected_units < 0 ||
    app_units < 0 ||
    resource_units < 0 ||
    connector_units < 0 ||
    revision_units < 0 ||
    form.max_bytes < 1 ||
    body_bytes > form.max_bytes ||
    form.max_nodes < 1 ||
    form.max_depth < 1 ||
    form.max_fields < 1 ||
    form.max_name_units < 1 ||
    values.max_columns < 1 ||
    values.max_name_bytes < 1 ||
    values.max_nodes < 1 ||
    values.max_depth < 1 ||
    values.max_text_bytes < 1 ||
    declaration.max_bytes < 1 {
    return None
  }
  let b = Int32::max(1, body_bytes)
  let f = Int32::min(b, Int32::min(form.max_fields, form.max_nodes)).to_int64()
  // Each selected tree is disjoint (top-level names are unique). A SUBTABLE
  // contributes array+object+synthetic id, all other supported fields <=array
  // plus string. The producer creates its initial text Contract even when it
  // subsequently refuses NUMBER/CALC; cap successful traversal by node budget.
  let c = Int64::min(3L * f + 1L, values.max_nodes.to_int64() + 1L)
  let object_entries = 4L * f + 2L
  if object_entries > 2147483647L {
    return None
  }
  let string_contract = "{\"nullable\":false,\"type\":\"string\"}"
    .length()
    .to_int64()
  let object_contract = "{\"additional_properties\":false,\"fields\":{},\"nullable\":false,\"type\":\"object\"}"
    .length()
    .to_int64()
  let array_contract = "{\"items\":{},\"nullable\":false,\"type\":\"array\"}"
    .length()
    .to_int64() -
    2L
  guard @execution.preparation_writer_bound(
      declaration.max_bytes,
      [
        (2L + 7L, 1L),
        (string_contract, 1L),
        (object_contract + array_contract + string_contract + 11L, f),
      ],
      escaped_utf16=[(body_bytes.to_int64(), 1L)],
    )
    is Some(sb) &&
    @execution.preparation_writer_bound(values.max_nodes, [(4L, 1L), (f, 12L)])
    is Some(sn) else {
    return None
  }
  guard record_form_construction_units(b, form) is Some(metadata) &&
    @execution.preparation_indexed_json_parse_units(
      b,
      Int32::min(b, form.max_nodes),
      form.max_depth,
      false,
    )
    is Some(parsed) &&
    @contract.object_retained_construction_extent(
      object_entries.to_int(),
      (f + 2L).to_int(),
    )
    is Some(objects) &&
    @contract.object_construction_inventory(
      object_entries.to_int(),
      Int32::min(b, values.max_name_bytes),
    )
    is Some(object_work) &&
    @contract.checked_emission_construction_extent(c.to_int()) is Some(emission) &&
    @execution.preparation_json_writer_units(sb, sn, values.max_depth)
    is Some(writer) &&
    @rows.single_relation_declaration_construction_inventory(
      sb,
      sn,
      (f + 1L).to_int(),
      "{\"relation_keys\":{\"candidate_keys\":[[\"$id\"]]}}".length(),
      5,
      resource_units,
      connector_units,
      revision_units,
      declaration,
    )
    is Some(common) &&
    @execution.preparation_layout_units(
      record_contract_layout(f, c, selected_count.to_int64(), 0L),
      [
        OwnedText(object_work.scratch_utf16_units, copies=1L),
        OwnedText(encoded_units.to_int64(), copies=1L),
        OwnedText(selected_units.to_int64(), copies=1L),
        OwnedText(app_units.to_int64(), copies=1L),
        OwnedText(sb.to_int64(), copies=1L),
        OwnedWire(body_bytes.to_int64(), copies=1L),
        OwnedWire(sb.to_int64(), copies=1L),
      ],
    )
    is Some(schema) else {
    return None
  }
  @execution.preparation_retained_capacity([
    parsed,
    metadata,
    @execution.preparation_collection_units(objects),
    @execution.preparation_collection_units(object_work.scratch),
    @execution.preparation_collection_units(emission),
    schema,
    writer,
    common,
  ])
}

///|
/// The Form declaration and managed recheck both construct field contracts,
/// recursive lookup results and selected name vectors. A managed SUBTABLE
/// also keeps its object controls. The caller supplies the applicable node
/// bound and counts its sorting workspace separately.
fn record_contract_layout(
  fields : Int64,
  contracts : Int64,
  selected : Int64,
  tables : Int64,
) -> Array[@shape.CollectionLayoutItem] {
  [
    Records(1L, headers=16L, references=24L, words=16L),
    Records(contracts, headers=16L, references=24L, words=16L),
    Records(tables, headers=20L, references=16L, words=14L),
    ReferenceArrays(1L, arrays=8L, items=8L),
    ReferenceArrays(fields, arrays=3L, items=6L),
    ReferenceArrays(selected, arrays=0L, items=1L),
    Maps(1L, maps=1L, entries=0L),
    Maps(fields, maps=1L, entries=2L),
  ]
}
