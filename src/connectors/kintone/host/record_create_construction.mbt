///|
fn create_construction_domain(contract : @contract.Contract) -> Bool {
  match contract.shape {
    @contract.Text(_) | @contract.Date | @contract.Timestamp => true
    @contract.Array(item, ..) =>
      !contract.nullable && !item.nullable && item.shape is @contract.Text(_)
    _ => false
  }
}

///|
fn create_construction_max(
  left : @shape.CollectionConstructionExtent,
  right : @shape.CollectionConstructionExtent,
) -> @shape.CollectionConstructionExtent {
  {
    record_headers: Int64::max(left.record_headers, right.record_headers),
    reference_slots: Int64::max(left.reference_slots, right.reference_slots),
    scalar_words: Int64::max(left.scalar_words, right.scalar_words),
  }
}

///|
// Shared mapped-write Value body family. CREATE and UPDATE use the SAME
// original Catalog/checked text, date, timestamp and String-array admission.
// This inspects types only, without constructing values or a copied Mapping.
fn record_write_value_construction_extents(
  original : RecordDeclaration,
  write : @catalog.RecordWriteLimits,
) -> (@shape.CollectionConstructionExtent, @shape.CollectionConstructionExtent)? {
  if write.max_fields < 1 ||
    write.max_nodes < 1 ||
    write.max_nodes == 2147483647 ||
    write.max_text_bytes < 1 {
    return None
  }
  let fields = Int32::min(write.max_fields, write.max_nodes)
  let n = write.max_nodes.to_int64()
  // All cells share the native max_nodes/max_text_bytes counters. A synthetic
  // envelope ROOT describes their forest; it is quantity DATA only and is
  // never materialized/admitted as a Value or Parameter. At most F native
  // arrays plus that root coexist; the remaining nodes may all be text leaves.
  let arrays = Int32::min(fields, write.max_nodes)
  let geometry : @decode.SubtreeConstructionGeometry = {
    nodes: write.max_nodes + 1,
    arrays: arrays + 1,
    array_items: write.max_nodes,
    objects: 0,
    fields: 0,
    texts: write.max_nodes - arrays,
    max_object_fields: 0,
    max_key_utf16: 0,
    max_text_utf16: write.max_text_bytes,
    total_utf16: write.max_text_bytes.to_int64(),
    work: 2L * n + 1L,
  }
  let mut values : @shape.CollectionConstructionExtent = {
    record_headers: 0L,
    reference_slots: 0L,
    scalar_words: 0L,
  }
  let mut traversal = values
  let mut supported = 0
  for index in 0..<@catalog.form_field_count(original.catalog) {
    guard @catalog.record_write_field_contract_at(original.catalog, index)
      is Some(contract) else {
      continue
    }
    if !create_construction_domain(contract) {
      return None
    }
    supported += 1
    guard @admitted.contract_value_body_construction_inventory(
        contract, geometry,
      )
      is Some(body) &&
      body.owned_value_utf16_units == 0L &&
      body.owned_decimal_scratch_utf16_units == 0L &&
      body.key_normalization is None else {
      return None
    }
    // Validate EVERY actual Form contract. All permitted alternatives use the
    // same non-Decimal Value family over the shared forest bound; componentwise
    // maxima cover that family without multiplying a global node budget by F.
    values = create_construction_max(values, body.value_extent)
    traversal = create_construction_max(traversal, body.traversal_extent)
  }
  if supported == 0 {
    return None
  }
  Some((values, traversal))
}

///|
/// One standard row's EXISTING native constructor and saved-value wire export,
/// including retained cells/documents and a failed prefix. Native batch is unchanged;
/// this selected per-row implementation requires max_records=1. No constructor
/// runs here and no unsupported field can select a default inventory.
pub fn record_create_mapped_request_construction_inventory(
  mapping : RecordCreateMapping,
  max_input_bytes : Int32,
  write : @catalog.RecordWriteLimits,
  request : @catalog.RecordMutationLimits,
) -> @execution.PreparationRepresentationUnits? {
  if !record_create_mapping_is_original(mapping) {
    return None
  }
  record_write_admission_construction_inventory(
    mapping.original,
    mapping.written_fields.length(),
    max_input_bytes,
    write,
    request,
  )
}

///|
// The original CREATE envelope also covers UPDATE's identical mapped-value
// admission, correspondence, native document and saved-value writer. Its
// unused CREATE request writer remains a conservative WORKSPACE alternative;
// UPDATE prices its own returned proposal separately, without retaining it.
fn record_write_admission_construction_inventory(
  original : RecordDeclaration,
  written_fields : Int32,
  max_input_bytes : Int32,
  write : @catalog.RecordWriteLimits,
  request : @catalog.RecordMutationLimits,
) -> @execution.PreparationRepresentationUnits? {
  if max_input_bytes < 1 ||
    write.max_fields < 1 ||
    write.max_name_bytes < 1 ||
    write.max_nodes < 1 ||
    write.max_nodes == 2147483647 ||
    write.max_depth < 1 ||
    write.max_text_bytes < 1 ||
    write.max_output_bytes < 1 ||
    request.max_records != 1 ||
    request.max_identity_bytes < 1 ||
    request.max_comparison_work < 1 ||
    request.max_output_bytes < 1 ||
    request.max_output_nodes < 1 ||
    request.max_output_depth < 1 {
    return None
  }
  if written_fields <= 0 || written_fields > write.max_fields {
    return None
  }
  // Native admission can construct an unmapped but otherwise writable field
  // before final Mapping correspondence refuses it. Cover that failed prefix.
  let fields = Int32::min(write.max_fields, write.max_nodes)
  let f = fields.to_int64()
  let n = write.max_nodes.to_int64()
  guard record_write_value_construction_extents(original, write)
    is Some((values, traversal)) else {
    return None
  }
  // Per field: two original Form-derived Contract projections at most6H10R5W
  // each; initial+rechecked CheckedValue2H4R; cells/originals/checked tuples
  // 3H7R. Native source/target Strings and installed Form metadata are borrowed.
  // Shared Request/WriteValues/self Some/two EncodedDocuments/five success
  // Results/WireEmitCursor/captured Mapping predicates add16H22R13W.
  // The extracted checked-row parser adds one Ok(Array) and the shared request
  // validation adds one Ok(Unit):2H1R1W. The emitted document remains co-counted
  // as constructor workspace even though the request now retains only its text.
  // Four field arrays + two one-element lookup-path arrays per field; three
  // one-record request/value copies. The seen-field Map owns F keys.
  guard @shape.collection_layout_extent([
      Records(1L, headers=18L, references=23L, words=14L),
      Records(f, headers=17L, references=31L, words=10L),
      ReferenceArrays(1L, arrays=7L, items=3L),
      ReferenceArrays(f, arrays=2L, items=6L),
      Maps(1L, maps=1L, entries=0L),
      Maps(f, maps=0L, entries=1L),
    ])
    is Some(native) else {
    return None
  }
  // The typed admission/recheck entry keeps14H17R28W beyond the Value body.
  // Two row open_object views add4H6R2W and their original maps below.
  // Date/Timestamp validation co-counts both initial/recheck alternatives:
  // seven digit Options, instant/Some, date tuple and the fixed month tables.
  // The SAME scalar owner's UTF8 controls run synchronously once at a time,
  // never once per text character or field. One scalar-count Option is extra.
  guard @shape.collection_layout_extent([
      @execution.preparation_utf8_length_layout(1L),
      Records(
        1L,
        headers=14L + 4L + 20L + 1L + 2L + 10L,
        references=17L + 6L + 8L + 10L,
        words=28L + 2L + 34L + 2L + 10L,
      ),
      ScalarArrays(1L, arrays=6L, items=56L),
      Maps(1L, maps=2L, entries=0L),
      Maps(n, maps=0L, entries=2L),
    ])
    is Some(controls) &&
    @shape.scale_collection_construction_extent(
      @decode.indexed_field_construction_extent(),
      f,
    )
    is Some(field_reads) &&
    @decode.issue_construction_extent(write.max_depth) is Some(issue) else {
    return None
  }
  // The10 failure wrappers cover Decode/Abort/failed poll/admission Err/native
  // invalid field/Write/inner+outer JSON Err/execution Catalog+Err. The original
  // decoder owns the same copied path/span inventory. No failed output escapes.
  // The third writer emits saved Common values. Its WireFrames and one current
  // StringEmitCursor fit the same non-reference traversal envelope: <=2N+2
  // live frames, each <=3 references/4 words, plus its existing array backing.
  let value_writer = @execution.preparation_json_writer_units(
    write.max_output_bytes,
    write.max_nodes,
    write.max_depth,
  )
  let request_writer = @execution.preparation_json_writer_units(
    request.max_output_bytes,
    request.max_output_nodes,
    request.max_output_depth,
  )
  let saved_writer = @execution.preparation_json_writer_units(
    max_input_bytes,
    write.max_nodes,
    write.max_depth,
  )
  guard value_writer is Some(value_writer) &&
    request_writer is Some(request_writer) &&
    saved_writer is Some(saved_writer) else {
    return None
  }
  @execution.sum_preparation_units([
    @execution.preparation_collection_units(native),
    @execution.preparation_collection_units(controls),
    @execution.preparation_collection_units(values),
    @execution.preparation_collection_units(traversal),
    @execution.preparation_collection_units(traversal),
    @execution.preparation_collection_units(field_reads),
    @execution.preparation_collection_units(
      @decode.indexed_child_construction_extent(),
    ),
    @execution.preparation_collection_units(issue),
    value_writer,
    request_writer,
    saved_writer,
    // The two Timestamp substring/concat spellings add 19 + 20 units at
    // the current field. All original scalar text stays with the source.
    { ..@execution.empty_preparation_units(), owned_utf16_units: 39L, },
  ])
}

///|
/// Price ONLY the native constructor/output inventory above with the existing
/// execution owner. The standard Host still adds parser/index/input/wrapper,
/// physical request/response/secret and complete retained-lifetime overlap.
/// Holding this entire constructor envelope until output retirement deliberately
/// does not infer an early release from constructor return or GC.
pub fn record_create_mapped_request_construction_capacity(
  mapping : RecordCreateMapping,
  max_input_bytes : Int32,
  write : @catalog.RecordWriteLimits,
  request : @catalog.RecordMutationLimits,
) -> @execution.ExecutionCapacity? {
  guard record_create_mapped_request_construction_inventory(
      mapping, max_input_bytes, write, request,
    )
    is Some(inventory) else {
    return None
  }
  @execution.preparation_storage_capacity({
    retained: inventory,
    workspace: @execution.empty_preparation_units(),
  })
}

///|
/// The complete native proposal ingress, for fresh emission OR exact saved
/// body comparison. This adds the outer Common change-envelope constructors
/// to the existing mapped-row family; it does not reuse the array ingress as
/// the whole proposal price. Parser/index/input backing remains a separate
/// caller component, as do Host/physical/secret and failed-child overlap.
pub fn record_create_mapped_proposal_construction_inventory(
  mapping : RecordCreateMapping,
  max_input_bytes : Int32,
  write : @catalog.RecordWriteLimits,
  request : @catalog.RecordMutationLimits,
) -> @execution.PreparationRepresentationUnits? {
  guard record_create_mapped_request_construction_inventory(
      mapping, max_input_bytes, write, request,
    )
    is Some(base) &&
    // Unknown/duplicate fields may fail before native value admission. The
    // allowed width TWO never bounds that supplied object or its key maps.
    @decode.closed_object_field_construction_extent(
      Some(write.max_nodes),
      2,
      0L,
    )
    is Some(envelope) &&
    @shape.scale_collection_construction_extent(
      @decode.indexed_child_construction_extent(),
      2L,
    )
    is Some(lookups) &&
    @decode.issue_construction_extent(write.max_depth) is Some(issue) else {
    return None
  }
  // Allowed-name Array2 and the one-record [values] Array1. text's Ok and
  // missing/wrong-state Err add2H1R2W; both entry Result wrapper alternatives
  // add4H4R4W. Cold's CompareOutput+ComparedText+finish tuple add3H2R7W.
  // The two saved-body UTF8 checks (outer ingress and inner native restore)
  // use the scalar owner's SAME controls, with no encoded copy of that body.
  // The base deliberately still co-counts its emitted TextOutput constructor
  // beside these comparator controls, so it also bounds the fresh branch.
  guard @shape.collection_layout_extent([
      Records(1L, headers=9L, references=7L, words=13L),
      @execution.preparation_utf8_length_layout(2L),
      ReferenceArrays(1L, arrays=2L, items=3L),
    ])
    is Some(controls) else {
    return None
  }
  @execution.sum_preparation_units([
    base,
    @execution.preparation_collection_units(envelope),
    @execution.preparation_collection_units(lookups),
    @execution.preparation_collection_units(issue),
    @execution.preparation_collection_units(controls),
  ])
}

///|
/// Price only the proposal-native family above, held until output retirement.
/// The original saved body is borrowed from its separately backed caller; no
/// constructor, grant, clock, new lifetime or physical operation is issued.
pub fn record_create_mapped_proposal_construction_capacity(
  mapping : RecordCreateMapping,
  max_input_bytes : Int32,
  write : @catalog.RecordWriteLimits,
  request : @catalog.RecordMutationLimits,
) -> @execution.ExecutionCapacity? {
  guard record_create_mapped_proposal_construction_inventory(
      mapping, max_input_bytes, write, request,
    )
    is Some(inventory) else {
    return None
  }
  @execution.preparation_storage_capacity({
    retained: inventory,
    workspace: @execution.empty_preparation_units(),
  })
}
