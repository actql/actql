///|
/// SAME mapped Value admission as CREATE, followed by the UPDATE proposal.
/// The shared native admission envelope co-counts CREATE's unused request
/// writer as workspace only. No synthetic CREATE Mapping is constructed.
pub fn record_update_proposal_construction_inventory(
  mapping : RecordUpdateMapping,
  max_input_bytes : Int32,
  write : @catalog.RecordWriteLimits,
  request : @catalog.RecordMutationLimits,
) -> @execution.PreparationStorage? {
  if !record_update_mapping_is_original(mapping) {
    return None
  }
  record_mutation_proposal_values_inventory(
    mapping.original,
    mapping.written_fields.length(),
    max_input_bytes,
    write,
    request,
  )
}

///|
// The admitted write values and their synchronous parser have the same
// construction geometry before either UPDATE or keyed UPSERT looks up a row.
fn record_mutation_proposal_values_inventory(
  original : RecordDeclaration,
  field_count : Int32,
  max_input_bytes : Int32,
  write : @catalog.RecordWriteLimits,
  request : @catalog.RecordMutationLimits,
) -> @execution.PreparationStorage? {
  guard record_write_admission_construction_inventory(
      original, field_count, max_input_bytes, write, request,
    )
    is Some(native) &&
    @execution.preparation_indexed_json_parse_units(
      max_input_bytes,
      Int32::min(max_input_bytes, write.max_nodes),
      Int32::min(max_input_bytes, write.max_depth),
      false,
    )
    is Some(parser) &&
    record_write_value_construction_extents(original, write)
    is Some((values, _)) else {
    return None
  }
  let f = Int32::min(write.max_fields, write.max_nodes).to_int64()
  // Retained: proposal/self, WriteValues/original cells and EncodedDocument;
  // per field, both original/rechecked Contract alternatives conservatively
  // fit the SAME6H10R5W family. The checked original Value body is held once.
  // Input-decoded String backing, native value document and bare value wire
  // may overlap. Timestamp normalization adds at most39 units per field.
  guard @execution.preparation_layout_units(
      [
        Records(1L, headers=8L, references=14L, words=6L),
        Records(f, headers=16L, references=26L, words=10L),
        ReferenceArrays(1L, arrays=4L, items=4L),
        ReferenceArrays(f, arrays=0L, items=3L),
      ],
      [
        OwnedText(max_input_bytes.to_int64(), copies=1L),
        OwnedText(write.max_output_bytes.to_int64(), copies=2L),
        OwnedText(39L, copies=f),
      ],
    )
    is Some(output) &&
    @execution.compose_preparation_representation([
      @execution.preparation_collection_units(values),
      output,
    ])
    is Some(retained) &&
    @execution.compose_preparation_representation([parser, native])
    is Some(workspace) else {
    return None
  }
  Some({ retained, workspace, })
}

///|
/// Complete native Form recheck returns Unit. The original Catalog is
/// borrowed, and every newly parsed Form/path/compare control ends here.
pub fn record_update_form_construction_inventory(
  mapping : RecordUpdateMapping,
  body_bytes : Int32,
  limits : @catalog.FormFieldLimits,
) -> @execution.PreparationStorage? {
  if !record_update_mapping_is_original(mapping) {
    return None
  }
  guard managed_record_form_inventory(mapping.original, body_bytes, limits)
    is Some(workspace) else {
    return None
  }
  Some({ retained: @execution.empty_preparation_units(), workspace, })
}

///|
/// Complete native target page/checked before/version production. The SAME
/// page producer supplies its original parse, contract and value workspace.
/// Retained output keeps its immutable decoder index/String/Span material,
/// Native page, checked Values, before text and version; no parser work stack
/// or key-admission Map is credited as continuing output.
pub fn record_update_target_construction_inventory(
  mapping : RecordUpdateMapping,
  body_bytes : Int32,
  pages : @catalog.RecordPageLimits,
  values : @catalog.RecordValueLimits,
  limits : @catalog.RecordMutationLimits,
) -> @execution.PreparationStorage? {
  if !record_update_mapping_is_original(mapping) || pages.max_rows != 1 {
    return None
  }
  record_target_before_construction_inventory(
    mapping.original,
    mapping.before_fields,
    body_bytes,
    pages,
    values,
    limits,
  )
}

///|
fn record_target_before_construction_inventory(
  original : RecordDeclaration,
  before_fields : Array[String],
  body_bytes : Int32,
  pages : @catalog.RecordPageLimits,
  values : @catalog.RecordValueLimits,
  limits : @catalog.RecordMutationLimits,
) -> @execution.PreparationStorage? {
  if !record_target_before_limits_valid(limits) ||
    before_fields.length() == 2147483647 {
    return None
  }
  let columns = before_fields.length() + 1
  guard managed_record_page_inventory(
      original,
      before_fields,
      columns,
      body_bytes,
      pages,
      values,
      limits.max_comparison_work,
    )
    is Some(page) &&
    @catalog.selected_form_construction_geometry(
      original.catalog,
      before_fields,
    )
    is Some(g) else {
    return None
  }
  let b = Int32::max(1, body_bytes)
  let nodes = Int32::min(b, pages.max_nodes)
  let n = nodes.to_int64()
  let typed = Int32::min(nodes, values.max_nodes).to_int64()
  let f = g.fields.to_int64()
  let t = g.tables.to_int64()
  let entries = f + t + 1L
  // Same primitive/Decimal/date/array/object before projection as the managed
  // reader. JSON String escaping costs at most6 units per source unit;
  // timestamp spelling adds at most43 units per value. Names are the original
  // selected metadata. Clamp constructor demand, not its semantic limits.
  guard @execution.preparation_writer_bound(
      limits.max_output_bytes,
      [(typed, 43L), (128L, 1L)],
      escaped_utf16=[(b.to_int64(), 1L), (g.code_units, 1L)],
    )
    is Some(before_bytes) else {
    return None
  }
  guard @execution.preparation_borrowed_json_index_units(
      nodes,
      Int32::min(nodes, pages.max_depth),
      b.to_int64(),
    )
    is Some(index) &&
    @contract.object_retained_construction_extent(
      entries.to_int(),
      g.tables + 1,
    )
    is Some(objects) &&
    @execution.preparation_layout_units(
      [
        // Page/checked/target/Preview/self and fixed projection records. Raw
        // records/fields/table rows and their retained child Cursors fit5N
        // records/12N refs/3N words. Type alternatives below co-count the actual
        // original contract forest, immutable Value/FrozenArray/field-pair body,
        // checked cells and their complete row/column arrays.
        Records(1L, headers=20L + 16L, references=40L + 24L, words=20L + 16L),
        Records(n, headers=5L, references=12L, words=3L),
        Records(f, headers=16L * 3L, references=24L * 3L, words=16L * 3L),
        Records(t, headers=20L, references=16L, words=14L),
        Records(typed, headers=5L, references=8L, words=2L),
        ReferenceArrays(1L, arrays=8L, items=8L),
        ReferenceArrays(n, arrays=2L, items=4L),
        ReferenceArrays(typed, arrays=1L, items=3L),
        ReferenceArrays(f, arrays=3L, items=6L),
        ReferenceArrays(columns.to_int64(), arrays=0L, items=1L),
        ReferenceArrays(
          Int32::min(nodes, pages.max_cells).to_int64(),
          arrays=0L,
          items=g.max_children.to_int64(),
        ),
      ],
      [
        // Decimal normalization may own the full source text. Keep timestamp
        // spelling, the response digest and version CID with the before value.
        OwnedText(b.to_int64(), copies=1L),
        OwnedText(43L, copies=typed),
        OwnedText(before_bytes.to_int64(), copies=1L),
        OwnedText(64L, copies=1L),
        OwnedText(71L, copies=1L),
      ],
    )
    is Some(output) &&
    @execution.preparation_json_writer_units(
      before_bytes,
      limits.max_output_nodes,
      limits.max_output_depth,
    )
    is Some(writer) &&
    @execution.preparation_hash_writer_units(0, 1) is Some(hash) &&
    @execution.preparation_layout_units(
      [
        Records(1L, headers=24L, references=48L, words=24L),
        Records(columns.to_int64(), headers=0L, references=4L, words=0L),
      ],
      [],
      base=hash,
    )
    is Some(checks) &&
    @execution.compose_preparation_representation([
      @execution.preparation_collection_units(objects),
      output,
      index,
    ])
    is Some(retained) &&
    @execution.compose_preparation_representation([page, writer, checks])
    is Some(workspace) else {
    return None
  }
  Some({ retained, workspace, })
}

///|
/// Original final native PUT serialization. Proposal/Preview values and their
/// complete page remain borrowed; only request/document and its one-record
/// pair vector survive this constructor. No revision or values are rebuilt.
pub fn record_update_finalization_construction_inventory(
  mapping : RecordUpdateMapping,
  limits : @catalog.RecordMutationLimits,
) -> @execution.PreparationStorage? {
  if !record_update_mapping_is_original(mapping) ||
    !record_target_before_limits_valid(limits) ||
    limits.max_records != 1 {
    return None
  }
  record_update_request_construction_inventory(
    mapping.before_fields.length(),
    limits,
  )
}

///|
fn record_update_request_construction_inventory(
  field_count : Int32,
  limits : @catalog.RecordMutationLimits,
) -> @execution.PreparationStorage? {
  let f = field_count.to_int64()
  guard @execution.preparation_json_writer_units(
      limits.max_output_bytes,
      limits.max_output_nodes,
      limits.max_output_depth,
    )
    is Some(writer) &&
    @shape.collection_layout_extent([
      Records(1L, headers=32L, references=64L, words=32L),
      Records(f, headers=6L, references=12L, words=4L),
      ReferenceArrays(1L, arrays=12L, items=12L),
      ReferenceArrays(f, arrays=0L, items=4L),
    ])
    is Some(checks) &&
    @execution.compose_preparation_representation([
      writer,
      @execution.preparation_collection_units(checks),
    ])
    is Some(workspace) else {
    return None
  }
  Some({
    retained: {
      record_headers: 9L,
      reference_slots: 18L,
      scalar_words: 10L,
      owned_utf16_units: limits.max_output_bytes.to_int64(),
      owned_wire_bytes: 0L,
    },
    workspace,
  })
}

///|
pub fn record_update_proposal_construction_capacity(
  mapping : RecordUpdateMapping,
  max_input_bytes : Int32,
  write : @catalog.RecordWriteLimits,
  request : @catalog.RecordMutationLimits,
) -> @execution.ExecutionCapacity? {
  guard record_update_proposal_construction_inventory(
      mapping, max_input_bytes, write, request,
    )
    is Some(inventory) else {
    return None
  }
  @execution.preparation_storage_capacity(inventory)
}

///|
pub fn record_update_form_construction_capacity(
  mapping : RecordUpdateMapping,
  body_bytes : Int32,
  limits : @catalog.FormFieldLimits,
) -> @execution.ExecutionCapacity? {
  guard record_update_form_construction_inventory(mapping, body_bytes, limits)
    is Some(inventory) else {
    return None
  }
  @execution.preparation_storage_capacity(inventory)
}

///|
pub fn record_update_target_construction_capacity(
  mapping : RecordUpdateMapping,
  body_bytes : Int32,
  pages : @catalog.RecordPageLimits,
  values : @catalog.RecordValueLimits,
  limits : @catalog.RecordMutationLimits,
) -> @execution.ExecutionCapacity? {
  guard record_update_target_construction_inventory(
      mapping, body_bytes, pages, values, limits,
    )
    is Some(inventory) else {
    return None
  }
  @execution.preparation_storage_capacity(inventory)
}

///|
pub fn record_update_finalization_construction_capacity(
  mapping : RecordUpdateMapping,
  limits : @catalog.RecordMutationLimits,
) -> @execution.ExecutionCapacity? {
  guard record_update_finalization_construction_inventory(mapping, limits)
    is Some(inventory) else {
    return None
  }
  @execution.preparation_storage_capacity(inventory)
}

///|
/// One native acknowledgement and correlated applied outcome. Only exact
/// id/revision Strings, response digest, original request references and the
/// outcome document survive. Malformed wide objects keep full parser/closed
/// object refusal workspace; they never supply a successful outcome.
pub fn record_update_response_construction_inventory(
  mapping : RecordUpdateMapping,
  body_bytes : Int32,
  limits : @catalog.RecordMutationLimits,
) -> @execution.PreparationStorage? {
  if !record_update_mapping_is_original(mapping) {
    return None
  }
  record_mutation_response_construction_inventory(
    mapping.before_fields.length(),
    body_bytes,
    limits,
    false,
  )
}

///|
fn record_mutation_response_construction_inventory(
  field_count : Int32,
  body_bytes : Int32,
  limits : @catalog.RecordMutationLimits,
  keyed : Bool,
) -> @execution.PreparationStorage? {
  if body_bytes < 0 ||
    !record_target_before_limits_valid(limits) ||
    limits.max_records != 1 ||
    body_bytes > limits.max_output_bytes {
    return None
  }
  let b = Int32::max(1, body_bytes)
  let nodes = Int32::min(b, limits.max_output_nodes)
  let depth = Int32::min(nodes, limits.max_output_depth)
  let extra = if keyed { 1L } else { 0L }
  guard @execution.preparation_writer_bound(
      limits.max_output_bytes,
      [(128L, 1L), (extra, 32L)],
      escaped_utf16=[(Int32::min(b, limits.max_identity_bytes).to_int64(), 1L)],
    )
    is Some(outcome_bytes) else {
    return None
  }
  let child = @decode.indexed_child_construction_extent()
  guard @execution.preparation_indexed_json_parse_units(b, nodes, depth, false)
    is Some(parser) &&
    @decode.closed_object_field_construction_extent(Some(nodes), 2, 0L)
    is Some(closed) &&
    @decode.issue_construction_extent(depth) is Some(issue) &&
    @shape.collection_layout_extent([
      Instances(1L, child, copies=6L),
      Instances(extra, child, copies=4L),
      // Root and row closed views, exact scalar/identity comparison Results,
      // one-record acknowledgement, SHA/output wrappers and DATA predicates.
      // Keyed upsert adds its response/branch/outcome wrappers, and the
      // create codec can hold the separate singleton ID and revision arrays.
      Records(1L, headers=48L, references=80L, words=48L),
      Records(extra, headers=16L, references=28L, words=12L),
      ReferenceArrays(1L, arrays=12L, items=12L),
      ReferenceArrays(extra, arrays=2L, items=2L),
      ReferenceArrays(field_count.to_int64(), arrays=0L, items=4L),
    ])
    is Some(controls) &&
    @execution.preparation_json_writer_units(
      outcome_bytes,
      limits.max_output_nodes,
      limits.max_output_depth,
    )
    is Some(writer) &&
    @execution.preparation_hash_writer_units(0, 0) is Some(hash) &&
    @execution.compose_preparation_representation([
      parser,
      writer,
      @execution.preparation_collection_units(closed),
      @execution.preparation_collection_units(closed),
      @execution.preparation_collection_units(issue),
      @execution.preparation_collection_units(controls),
      hash,
    ])
    is Some(workspace) &&
    @execution.preparation_layout_units(
      [
        Records(1L, headers=16L, references=24L, words=16L),
        Records(extra, headers=6L, references=12L, words=4L),
      ],
      [
        OwnedText(b.to_int64(), copies=1L),
        OwnedText(outcome_bytes.to_int64(), copies=1L),
        OwnedText(64L, copies=1L),
      ],
    )
    is Some(retained) else {
    return None
  }
  Some({ retained, workspace, })
}

///|
pub fn record_update_response_construction_capacity(
  mapping : RecordUpdateMapping,
  body_bytes : Int32,
  limits : @catalog.RecordMutationLimits,
) -> @execution.ExecutionCapacity? {
  guard record_update_response_construction_inventory(
      mapping, body_bytes, limits,
    )
    is Some(inventory) else {
    return None
  }
  @execution.preparation_storage_capacity(inventory)
}
