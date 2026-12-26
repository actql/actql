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
  let observed_paths = fields * depth.to_int64() + fields
  guard @catalog.form_construction_geometry(original.catalog) is Some(g) &&
    record_read_form_inventory(b, bounded) is Some(form) &&
    @execution.preparation_indexed_json_parse_units(b, nodes, depth, false)
    is Some(parsed) &&
    g.path_slots <= 9223372036854775807L - observed_paths - g.fields.to_int64() &&
    @shape.collection_construction_extent({
      // Original paths are copied even when the incoming Form has no fields.
      // Incoming paths are copied too, in addition to metadata-owned paths.
      // Retained observation Some, correspondence tuple/Options and result.
      // Geometry record/Some add2H1R4W before the path producer.
      records: 6L + 3L * g.fields.to_int64(),
      record_references: 5L + 4L * g.fields.to_int64(),
      record_words: 8L + 2L * g.fields.to_int64(),
      reference_arrays: 2L + g.fields.to_int64() + fields,
      reference_items: g.fields.to_int64() + g.path_slots + observed_paths,
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: 0L,
      map_entries: 0L,
    })
    is Some(original_paths) else {
    return None
  }
  @execution.compose_preparation_representation([
    parsed,
    @execution.preparation_collection_units(form.representation),
    @execution.preparation_collection_units(original_paths),
    {
      record_headers: 0L,
      reference_slots: 0L,
      scalar_words: 0L,
      owned_utf16_units: form.owned_utf16_units,
      owned_wire_bytes: form.owned_wire_bytes,
    },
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
    @shape.collection_construction_extent({
      // Same selected-field contract constructor family as read_construction:
      // primitive/Text/TextLimits, nullable alternative, array/Option/Result,
      // recursive lookup and entry tuples. Additional fixed object scratch is
      // per SUBTABLE; field-dependent sorting is already summed by entries.
      records: 16L + 16L * contracts + 20L * tables,
      record_references: 24L + 24L * contracts + 16L * tables,
      record_words: 16L + 16L * contracts + 14L * tables,
      reference_arrays: 8L + 3L * fields,
      reference_items: 8L + 6L * fields + selected,
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: 1L + fields,
      map_entries: 2L * fields,
    })
    is Some(expected) &&
    @shape.collection_construction_extent({
      // Native page/record/field/table carriers plus Result/Option/length and
      // scalar-validation controls. All input cursor/text backing is borrowed.
      // An original object is opened at most four times across projection and
      // normalization; total map entries therefore follow raw nodes, not N*N.
      records: 24L + 24L * raw + 6L * selected,
      record_references: 32L + 32L * raw + 8L * selected,
      record_words: 24L + 24L * raw + 6L * selected,
      reference_arrays: 6L + 4L * raw,
      // Empty tables still allocate original child-definition vectors. Their
      // width is genuine selected metadata, independent of response row count.
      reference_items: 6L +
      8L * raw +
      3L * selected +
      cells * g.max_children.to_int64(),
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: 3L + 5L * raw,
      map_entries: 5L * raw + selected,
    })
    is Some(projection) &&
    @shape.scale_collection_construction_extent(
      @decode.indexed_child_construction_extent(),
      16L * raw + 2L * selected + 8L,
    )
    is Some(children) &&
    @decode.issue_construction_extent(depth) is Some(issue) &&
    @shape.scale_collection_construction_extent(issue, raw + 1L) is Some(issues) else {
    return None
  }
  // Every converted node corresponds to a distinct raw node. SUBTABLE row
  // Object/id replace existing row Object/id, dropping provider wrappers;
  // principal/code collapses an Object, and Timestamp changes text only.
  // The same global value budget bounds successful cells plus a failed prefix.
  // Independent category upper bounds below are algebra, NOT an invented
  // observed SubtreeConstructionGeometry passed to a shared admission port.
  guard @decode.admission_construction_inventory(
      nodes, nodes, nodes, nodes, nodes,
    )
    is Some(index) &&
    @shape.collection_construction_extent({
      // Source Node/Value/Field plus native budget clones and two timestamp
      // strings+substring view; source arrays own their original edge slots.
      records: 7L * n,
      record_references: 6L * n,
      record_words: 5L * n,
      reference_arrays: n,
      reference_items: n,
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: 0L,
      map_entries: 0L,
    })
    is Some(normalized) &&
    @shape.collection_construction_extent({
      // Non-reference typed Value/FrozenArray/field-pair <=3N H4N R2N W.
      // Existing admission continuation <=2N+2 frames, cursor N, array builder
      // N and object/builder/Some <=3N; this co-counts category alternatives.
      records: 10L * n + 2L,
      record_references: 20L * n + 6L,
      record_words: 18L * n + 8L,
      reference_arrays: n + 1L,
      reference_items: 3L * n + 1L,
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: n,
      map_entries: n,
    })
    is Some(typed) &&
    @shape.collection_construction_extent({
      // Per-cell decoder fixed controls (18/47/30) and typed entry/result,
      // CheckedValue, native budget and date/timestamp validation controls.
      // Ancestry sums over the disjoint forest to <=N; the index above uses N
      // for that aggregate, not configured depth multiplied by every cell.
      records: 18L * n + 14L * n + 20L * n,
      record_references: 47L * n + 17L * n + 8L * n,
      record_words: 30L * n + 28L * n + 34L * n,
      reference_arrays: 1L + rows,
      reference_items: rows + n,
      scalar_arrays: 3L * n,
      scalar_items: 28L * n,
      maps: 0L,
      map_entries: 0L,
    })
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
  guard @shape.collection_construction_extent({
      records: 8L * comparisons,
      record_references: 12L * comparisons,
      record_words: 12L * comparisons,
      reference_arrays: columns.to_int64() + 1L,
      reference_items: 2L * contracts + columns.to_int64(),
      scalar_arrays: 1L,
      scalar_items: columns.to_int64(),
      maps: 1L,
      map_entries: columns.to_int64(),
    })
    is Some(equality) &&
    @encode.hash_writer_live_key_inventory(0, 0) is Some(hash) else {
    return None
  }
  let utf8 = @scalar.utf8_length_admission_construction_units()
  @execution.compose_preparation_representation([
    parsed,
    @execution.preparation_collection_units(objects),
    @execution.preparation_collection_units(object_work.scratch),
    @execution.preparation_collection_units(expected),
    @execution.preparation_collection_units(projection),
    @execution.preparation_collection_units(children),
    @execution.preparation_collection_units(issues),
    @execution.preparation_collection_units(normalized),
    @execution.preparation_collection_units(typed),
    @execution.preparation_collection_units(controls),
    @execution.preparation_collection_units(equality),
    {
      record_headers: index.indexed.record_headers +
      index.keys.record_headers +
      index.ancestry.record_headers +
      index.controls.record_headers,
      reference_slots: index.indexed.reference_slots +
      index.keys.reference_slots +
      index.ancestry.reference_slots +
      index.controls.reference_slots,
      scalar_words: index.indexed.scalar_words +
      index.keys.scalar_words +
      index.ancestry.scalar_words +
      index.controls.scalar_words,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    },
    // Reuse the original object-name work for typed key normalization too;
    // its extra sort/map component safely co-counts the sequential alternative.
    @execution.preparation_collection_units(object_work.scratch),
    {
      record_headers: hash.record_headers + utf8.0 + 2L,
      reference_slots: hash.reference_slots + utf8.1 + 1L,
      scalar_words: hash.scalar_words + utf8.2 + 6L,
      // The 19-unit timestamp prefix and 24-unit normalized result coexist.
      owned_utf16_units: 43L * n +
      2L * object_work.scratch_utf16_units +
      hash.owned_utf16_units,
      owned_wire_bytes: hash.owned_wire_bytes,
    },
  ])
}
