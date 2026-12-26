///|
fn managed_record_form_inventory(
  original : RecordDeclaration,
  body_bytes : Int32,
  limits : @catalog.FormFieldLimits,
) -> @execution.PreparationRepresentationUnits? {
  if body_bytes < 0 ||
    limits.max_bytes <= 0 ||
    body_bytes > limits.max_bytes ||
    limits.max_nodes <= 0 ||
    limits.max_depth <= 0 ||
    limits.max_fields <= 0 ||
    limits.max_name_units <= 0 {
    return None
  }
  let b = Int32::max(1, body_bytes)
  let nodes = Int32::min(b, limits.max_nodes)
  let depth = Int32::min(nodes, limits.max_depth)
  // The metadata inventory's error path also uses this actual-body bound;
  // an unused configured depth cannot manufacture an enormous parser tree.
  let bounded = { ..limits, max_depth: depth, }
  let fields = Int32::min(nodes, limits.max_fields).to_int64()
  guard @catalog.form_construction_geometry(original.catalog) is Some(g) &&
    record_form_construction_units(b, bounded) is Some(form) &&
    @execution.preparation_indexed_json_parse_units(b, nodes, depth, false)
    is Some(parsed) &&
    @shape.collection_layout_extent([
      // Original paths are copied even when the incoming Form has no fields.
      // Incoming paths are copied too, in addition to metadata-owned paths.
      // Retained observation Some, correspondence tuple/Options and result.
      // Geometry record/Some add2H1R4W before the path producer.
      Records(1L, headers=6L, references=5L, words=8L),
      Records(g.fields.to_int64(), headers=3L, references=4L, words=2L),
      ReferenceArrays(1L, arrays=2L, items=0L),
      ReferenceArrays(g.fields.to_int64(), arrays=1L, items=1L),
      ReferenceArrays(fields, arrays=1L, items=1L),
      ReferenceArrays(g.path_slots, arrays=0L, items=1L),
      ReferenceArrays(fields, arrays=0L, items=depth.to_int64()),
    ])
    is Some(original_paths) else {
    return None
  }
  @execution.compose_preparation_representation([
    parsed,
    form,
    @execution.preparation_collection_units(original_paths),
  ])
}

///|
fn managed_record_page_inventory(
  original : RecordDeclaration,
  names : Array[String],
  columns : Int32,
  body_bytes : Int32,
  pages : @catalog.RecordPageLimits,
  values : @catalog.RecordValueLimits,
  pairs : Int32,
) -> @execution.PreparationRepresentationUnits? {
  if body_bytes < 0 ||
    pages.max_bytes <= 0 ||
    body_bytes > pages.max_bytes ||
    pages.max_nodes <= 0 ||
    pages.max_depth <= 0 ||
    pages.max_rows <= 0 ||
    pages.max_columns <= 0 ||
    pages.max_cells <= 0 ||
    pages.max_table_rows <= 0 ||
    values.max_columns <= 0 ||
    values.max_name_bytes <= 0 ||
    values.max_nodes <= 0 ||
    values.max_depth <= 0 ||
    values.max_text_bytes <= 0 ||
    pairs <= 0 ||
    columns < 0 {
    return None
  }
  let b = Int32::max(1, body_bytes)
  let raw_nodes = Int32::min(b, pages.max_nodes)
  let raw = raw_nodes.to_int64()
  let depth = Int32::min(raw_nodes, pages.max_depth)
  let nodes = Int32::min(raw_nodes, values.max_nodes)
  let n = nodes.to_int64()
  let rows = Int32::min(raw_nodes, pages.max_rows).to_int64()
  let cells = Int32::min(raw_nodes, pages.max_cells).to_int64()
  let selected = names.length().to_int64()
  guard @catalog.selected_form_construction_geometry(original.catalog, names)
    is Some(g) else {
    return None
  }
  let fields = g.fields.to_int64()
  let tables = g.tables.to_int64()
  let entries = fields + tables + 1L
  let contracts = 3L * fields + 1L
  // Original expected contract trees are disjoint by top-level selection.
  // Every field creates its initial Text contract; a SUBTABLE additionally
  // creates Object+Array, including the synthetic id and final root object
  // validation in record_contracts. No schema wire or declaration is rebuilt.
  if entries > 2147483647L || g.code_units > 9223372036854775807L / 128L {
    return None
  }
  let child = @decode.indexed_child_construction_extent()
  guard @execution.preparation_indexed_json_parse_units(
      b, raw_nodes, depth, false,
    )
    is Some(parsed) &&
    @contract.object_retained_construction_extent(
      entries.to_int(),
      g.tables + 1,
    )
    is Some(objects) &&
    @contract.object_construction_inventory(entries.to_int(), g.max_code_units)
    is Some(object_work) &&
    @shape.collection_layout_extent(
      record_contract_layout(fields, contracts, selected, tables),
    )
    is Some(expected) &&
    @decode.issue_construction_extent(depth) is Some(issue) &&
    @shape.collection_layout_extent([
      // Native page/record/field/table carriers plus Result/Option/length and
      // scalar-validation controls. All input cursor/text backing is borrowed.
      // An original object is opened at most four times across projection and
      // normalization; total map entries therefore follow raw nodes, not N*N.
      // Empty tables still allocate original child-definition vectors. Their
      // width is genuine selected metadata, independent of response row count.
      Records(1L, headers=24L, references=32L, words=24L),
      Records(raw, headers=24L, references=32L, words=24L),
      Records(selected, headers=6L, references=8L, words=6L),
      ReferenceArrays(1L, arrays=6L, items=6L),
      ReferenceArrays(raw, arrays=4L, items=8L),
      ReferenceArrays(selected, arrays=0L, items=3L),
      ReferenceArrays(cells, arrays=0L, items=g.max_children.to_int64()),
      Maps(1L, maps=3L, entries=0L),
      Maps(raw, maps=5L, entries=5L),
      Maps(selected, maps=0L, entries=1L),
      Instances(raw, child, copies=16L),
      Instances(selected, child, copies=2L),
      Instances(1L, child, copies=8L),
      Instances(raw, issue, copies=1L),
      Instances(1L, issue, copies=1L),
    ])
    is Some(projection) else {
    return None
  }
  // Every converted node corresponds to a distinct raw node. SUBTABLE row
  // Object/id replace existing row Object/id, dropping provider wrappers;
  // principal/code collapses an Object, and Timestamp changes text only.
  // The same global value budget bounds successful cells plus a failed prefix.
  // Independent category upper bounds below are algebra, NOT an invented
  // observed SubtreeConstructionGeometry passed to a shared admission port.
  guard @execution.preparation_admission_units(
      nodes, nodes, nodes, nodes, nodes,
    )
    is Some(index) &&
    @shape.collection_layout_extent([
      // Source Node/Value/Field plus native budget clones and two timestamp
      // strings+substring view; source arrays own their original edge slots.
      Records(n, headers=7L, references=6L, words=5L),
      ReferenceArrays(n, arrays=1L, items=1L),
    ])
    is Some(normalized) &&
    @shape.collection_layout_extent([
      // Non-reference typed Value/FrozenArray/field-pair <=3N H4N R2N W.
      // Existing admission continuation <=2N+2 frames, cursor N, array builder
      // N and object/builder/Some <=3N; this co-counts category alternatives.
      Records(1L, headers=2L, references=6L, words=8L),
      Records(n, headers=10L, references=20L, words=18L),
      ReferenceArrays(1L, arrays=1L, items=1L),
      ReferenceArrays(n, arrays=1L, items=3L),
      Maps(n, maps=1L, entries=1L),
    ])
    is Some(typed) &&
    @shape.collection_layout_extent([
      // Per-cell decoder fixed controls (18/47/30) and typed entry/result,
      // CheckedValue, native budget and date/timestamp validation controls.
      // Ancestry sums over the disjoint forest to <=N; the index above uses N
      // for that aggregate, not configured depth multiplied by every cell.
      Records(
        n,
        headers=18L + 14L + 20L,
        references=47L + 17L + 8L,
        words=30L + 28L + 34L,
      ),
      ReferenceArrays(1L, arrays=1L, items=0L),
      ReferenceArrays(rows, arrays=1L, items=1L),
      ReferenceArrays(n, arrays=0L, items=1L),
      ScalarArrays(n, arrays=3L, items=28L),
    ])
    is Some(controls) else {
    return None
  }
  // Equality schedules original expected children only after checking its
  // remaining-pair budget. Names continuations scan at most64 units per poll;
  // the original selected code lengths, not the response, bound those polls.
  let comparisons = contracts +
    fields +
    g.code_units / 64L +
    columns.to_int64() +
    1L
  guard @execution.preparation_layout_units(
      [
        Records(comparisons, headers=8L, references=12L, words=12L),
        @execution.preparation_utf8_length_layout(1L),
        Records(1L, headers=2L, references=1L, words=6L),
        ReferenceArrays(1L, arrays=1L, items=0L),
        ReferenceArrays(columns.to_int64(), arrays=1L, items=1L),
        ReferenceArrays(contracts, arrays=0L, items=2L),
        ScalarArrays(1L, arrays=1L, items=0L),
        ScalarArrays(columns.to_int64(), arrays=0L, items=1L),
        Maps(1L, maps=1L, entries=0L),
        Maps(columns.to_int64(), maps=0L, entries=1L),
      ],
      [
        // The timestamp prefix and its normalized result coexist.
        OwnedText(19L, copies=n),
        OwnedText(24L, copies=n),
        OwnedText(object_work.scratch_utf16_units, copies=2L),
      ],
    )
    is Some(equality) &&
    @execution.preparation_hash_writer_units(0, 0) is Some(hash) else {
    return None
  }
  @execution.compose_preparation_representation([
    parsed,
    @execution.preparation_collection_units(objects),
    @execution.preparation_collection_units(object_work.scratch),
    @execution.preparation_collection_units(expected),
    @execution.preparation_collection_units(projection),
    @execution.preparation_collection_units(normalized),
    @execution.preparation_collection_units(typed),
    @execution.preparation_collection_units(controls),
    equality,
    index,
    // Reuse the original object-name work for typed key normalization too;
    // its extra sort/map component safely co-counts the sequential alternative.
    @execution.preparation_collection_units(object_work.scratch),
    hash,
  ])
}
