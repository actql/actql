///|
/// Price the native proposal and its original lookup construction. The
/// physical caller separately adds ingress, Form/target replies and transport.
pub fn record_key_upsert_proposal_construction_capacity(
  mapping : RecordKeyUpsertMapping,
  max_input_bytes : Int32,
  write : @catalog.RecordWriteLimits,
  request : @catalog.RecordMutationLimits,
  lookup : @catalog.RecordLookupLimits,
) -> @execution.ExecutionCapacity? {
  guard mapping.self is Some(original) && physical_equal(mapping, original) else {
    return None
  }
  let names = mapping.original.names
  if !names.contains(mapping.key) ||
    lookup.max_key_bytes < 1 ||
    lookup.max_columns < names.length() ||
    lookup.max_columns > 998 ||
    lookup.max_comparison_work < 1 ||
    lookup.max_request_bytes < 1 ||
    lookup.max_request_nodes < 1 ||
    lookup.max_request_depth < 1 {
    return None
  }
  guard record_mutation_proposal_values_inventory(
      mapping.original,
      mapping.fields.length(),
      max_input_bytes,
      write,
      request,
    )
    is Some(values) else {
    return None
  }
  let n = names.length().to_int64()
  let f = mapping.fields.length().to_int64()
  let key = mapping.key.length().to_int64()
  let input = lookup.max_key_bytes.to_int64()
  // The pinned nonempty-pattern replacements borrow StringView slices and
  // allocate a next-match Option. Charge both passes at up to N+1 segments
  // each, with their successive views, match controls and cursor words.
  let escape_segments = 2L * (input + 1L)
  // The exact declaration already contains the key. Each String is quoted in
  // one place; JSON escapes take at most six bytes per original UTF16 unit.
  // The provider's query escapes the input first, using at most two units per
  // original unit. The fixed envelope and query grammar fit 128 bytes.
  let mut name_units = 0L
  // The checked selection above contains at most 998 names.
  for name in names {
    name_units += name.length().to_int64()
  }
  guard @execution.preparation_writer_bound(
      lookup.max_request_bytes,
      [(128L, 1L), (n, 3L)],
      escaped_utf16=[
        (key, 1L),
        (input, 2L),
        (mapping.original.catalog.app_id.length().to_int64(), 1L),
        (name_units, 1L),
      ],
    )
    is Some(wire) else {
    return None
  }
  // LookupRequest, encoded body and selected field array survive. The App,
  // key, input identity and field-code backing remain with their original owner.
  // Derive the backing bound from the actual selected count and the pinned
  // grow-only Array rule. The replaced backing stays in workspace below.
  guard @shape.reference_array_push_construction_extent(
      names.length() - 1,
      names.length() - 1,
    )
    is Some(growth) &&
    @shape.reference_array_retained_extent(1L, growth.reference_slots)
    is Some(retained_array) &&
    @execution.preparation_layout_units(
      [
        // Selected-name checks own per-field singleton paths and metadata Options.
        // Checked-cell field iteration owns one Option and pair per visited cell.
        // Include the typed failure and all intermediate query/String controls.
        Records(1L, headers=24L, references=30L, words=22L),
        Records(n, headers=5L, references=8L, words=4L),
        Records(f, headers=4L, references=5L, words=4L),
        Records(escape_segments, headers=6L, references=6L, words=12L),
        ReferenceArrays(1L, arrays=3L, items=4L),
        ReferenceArrays(n, arrays=1L, items=2L),
        Maps(1L, maps=1L, entries=0L),
        Maps(n, maps=0L, entries=1L),
      ],
      [
        // Two replacement passes and query concatenation can overlap the
        // writer. UTF-8 validation can precede the positive byte-limit check.
        OwnedText(key, copies=24L),
        OwnedText(input, copies=24L),
        OwnedText(12L, copies=24L),
        OwnedWire(input, copies=3L),
      ],
    )
    is Some(controls) &&
    @execution.preparation_json_writer_units(
      wire,
      lookup.max_request_nodes,
      Int32::min(lookup.max_request_depth, 2),
      live_keys=4,
    )
    is Some(writer) &&
    @execution.preparation_layout_units(
      [
        Instances(1L, retained_array, copies=1L),
        Records(1L, headers=6L, references=9L, words=6L),
      ],
      [OwnedText(wire.to_int64(), copies=1L)],
      base=values.retained,
    )
    is Some(retained) &&
    @execution.compose_preparation_representation([
      values.workspace,
      controls,
      writer,
    ])
    is Some(workspace) else {
    return None
  }
  @execution.preparation_storage_capacity({ retained, workspace, })
}

///|
/// Both Form path copies and the observed Form retire with the recheck.
pub fn record_key_upsert_form_construction_capacity(
  mapping : RecordKeyUpsertMapping,
  body_bytes : Int32,
  limits : @catalog.FormFieldLimits,
) -> @execution.ExecutionCapacity? {
  guard record_key_upsert_mapping_matches_declaration(mapping, mapping.original) &&
    managed_record_form_inventory(mapping.original, body_bytes, limits)
    is Some(workspace) else {
    return None
  }
  @execution.preparation_storage_capacity({
    retained: @execution.empty_preparation_units(),
    workspace,
  })
}

///|
/// Outcome capacity covers the one original CREATE or revision-checked UPDATE.
pub fn record_key_upsert_response_construction_capacity(
  mapping : RecordKeyUpsertMapping,
  body_bytes : Int32,
  limits : @catalog.RecordMutationLimits,
) -> @execution.ExecutionCapacity? {
  guard record_key_upsert_mapping_matches_declaration(mapping, mapping.original) &&
    record_mutation_response_construction_inventory(
      mapping.original.names.length(),
      body_bytes,
      limits,
      true,
    )
    is Some(inventory) else {
    return None
  }
  @execution.preparation_storage_capacity(inventory)
}

///|
/// Parse the bounded lookup response and retain only the established before
/// state. The lookup request and mapped values remain with the proposal owner.
pub fn record_key_upsert_before_construction_capacity(
  mapping : RecordKeyUpsertMapping,
  body_bytes : Int32,
  pages : @catalog.RecordPageLimits,
  values : @catalog.RecordValueLimits,
  limits : @catalog.RecordMutationLimits,
) -> @execution.ExecutionCapacity? {
  guard mapping.self is Some(original) && physical_equal(mapping, original) else {
    return None
  }
  if pages.max_rows < 1 ||
    pages.max_rows > 2 ||
    body_bytes < 1 ||
    body_bytes > pages.max_bytes ||
    !record_target_before_limits_valid(limits) {
    return None
  }
  let fields = mapping.original.names
  guard record_target_before_construction_inventory(
      mapping.original,
      fields,
      body_bytes,
      pages,
      values,
      limits,
    )
    is Some(base) &&
    @execution.preparation_layout_units(
      [
        // Lookup/Before hosts two original-page array copies and the three
        // validation identity strings. Their cells are all borrowed.
        Records(1L, headers=18L, references=28L, words=22L),
        ReferenceArrays(1L, arrays=4L, items=6L),
        ReferenceArrays(fields.length().to_int64(), arrays=0L, items=1L),
      ],
      [OwnedWire(limits.max_identity_bytes.to_int64(), copies=3L)],
    )
    is Some(ctrl) &&
    @execution.preparation_layout_units(
      [Records(1L, headers=4L, references=9L, words=5L)],
      [],
      base=base.retained,
    )
    is Some(retained) &&
    @execution.compose_preparation_representation([base.workspace, ctrl])
    is Some(workspace) else {
    return None
  }
  @execution.preparation_storage_capacity({ retained, workspace, })
}

///|
fn record_key_upsert_request_checks(
  count : Int32,
) -> @shape.CollectionConstructionExtent? {
  let fields = count.to_int64()
  @shape.collection_layout_extent([
    // The Form/key validation and the comparisons borrow all original text.
    // The UTF8 passes are synchronous and use the same scalar admission owner.
    @execution.preparation_utf8_length_layout(1L),
    Records(1L, headers=16L, references=20L, words=20L),
    Records(fields, headers=4L, references=6L, words=6L),
    ReferenceArrays(1L, arrays=3L, items=3L),
    ReferenceArrays(fields, arrays=2L, items=4L),
  ])
}

///|
/// Quote the revision-checked PUT selected by this proposal's original Before.
/// The retained proposal cells, lookup and observed target stay with their
/// existing owners. Absent Before requires the separate create inventory.
pub fn record_key_upsert_update_construction_capacity(
  proposal : RecordKeyUpsertProposal,
  before : RecordKeyUpsertBefore,
  limits : @catalog.RecordMutationLimits,
) -> @execution.ExecutionCapacity? {
  guard record_key_upsert_has_original_before(proposal, before) &&
    before.target is Some(_) else {
    return None
  }
  record_key_upsert_update_request_capacity(proposal.mapping, limits)
}

///|
fn record_key_upsert_update_request_capacity(
  mapping : RecordKeyUpsertMapping,
  limits : @catalog.RecordMutationLimits,
) -> @execution.ExecutionCapacity? {
  guard record_target_before_limits_valid(limits) && limits.max_records == 1 else {
    return None
  }
  let count = mapping.fields.length()
  guard record_update_request_construction_inventory(count, limits)
    is Some(update) &&
    record_key_upsert_request_checks(count) is Some(checks) &&
    @execution.compose_preparation_representation([
      update.retained,
      {
        ..@execution.empty_preparation_units(),
        record_headers: 3L,
        reference_slots: 6L,
        scalar_words: 2L,
      },
    ])
    is Some(retained) &&
    @execution.compose_preparation_representation([
      update.workspace,
      @execution.preparation_collection_units(checks),
    ])
    is Some(workspace) else {
    return None
  }
  @execution.preparation_storage_capacity({ retained, workspace, })
}

///|
/// Quote CREATE from the original complete absence. The source cells are
/// already checked and retained. Only the appended key carrier, the new
/// checked-cell vector and the two native documents outlive construction.
pub fn record_key_upsert_create_construction_capacity(
  proposal : RecordKeyUpsertProposal,
  before : RecordKeyUpsertBefore,
  write : @catalog.RecordWriteLimits,
  limits : @catalog.RecordMutationLimits,
) -> @execution.ExecutionCapacity? {
  guard record_key_upsert_has_original_before(proposal, before) &&
    before.target is None else {
    return None
  }
  record_key_upsert_create_request_capacity(proposal.mapping, write, limits)
}

///|
fn record_key_upsert_create_request_capacity(
  mapping : RecordKeyUpsertMapping,
  write : @catalog.RecordWriteLimits,
  limits : @catalog.RecordMutationLimits,
) -> @execution.ExecutionCapacity? {
  guard record_target_before_limits_valid(limits) &&
    limits.max_records == 1 &&
    write.max_fields > 0 &&
    write.max_name_bytes > 0 &&
    write.max_nodes > 0 &&
    write.max_depth > 0 &&
    write.max_text_bytes > 0 &&
    write.max_output_bytes > 0 else {
    return None
  }
  let selected = mapping.fields.length()
  let catalog = mapping.original.catalog
  let form_fields = @catalog.form_field_count(catalog)
  // The copied input always has room for one additional key. The admitted
  // prefix of the new native value vector is bounded separately.
  let cells = selected.to_int64() + 1L
  let count = Int64::min(
    cells,
    Int32::min(write.max_fields, write.max_nodes).to_int64(),
  ).to_int()
  let fields = count.to_int64()
  let required = Int32::min(form_fields, write.max_fields).to_int64()
  let copied = @catalog.record_create_copied_target_bound(
    catalog,
    write.max_fields,
    limits.max_comparison_work,
  ).to_int64()
  guard @shape.reference_array_push_construction_extent(count - 1, count - 1)
    is Some(growth) &&
    @shape.reference_array_retained_extent(2L, growth.reference_slots + 1L)
    is Some(arrays) &&
    record_key_upsert_request_checks(selected) is Some(checks) &&
    @shape.collection_layout_extent([
      // Cell copy and growth, required-code projection, checked tuples and
      // per-field Contract/recheck controls. Original cell bodies are borrowed.
      Records(1L, headers=22L, references=26L, words=23L),
      Records(fields, headers=10L, references=18L, words=14L),
      Records(required, headers=6L, references=10L, words=5L),
      ReferenceArrays(1L, arrays=5L, items=2L),
      ReferenceArrays(fields, arrays=2L, items=4L),
      ReferenceArrays(cells, arrays=0L, items=1L),
      ReferenceArrays(required, arrays=0L, items=1L),
      ScalarArrays(1L, arrays=3L, items=28L),
      Maps(1L, maps=2L, entries=0L),
      Maps(copied, maps=0L, entries=1L),
      Maps(fields, maps=0L, entries=1L),
    ])
    is Some(controls) &&
    record_write_value_construction_extents(mapping.original, write)
    is Some((_, traversal)) &&
    @execution.preparation_json_writer_units(
      write.max_output_bytes,
      write.max_nodes,
      write.max_depth,
    )
    is Some(value_writer) &&
    @execution.preparation_json_writer_units(
      limits.max_output_bytes,
      limits.max_output_nodes,
      limits.max_output_depth,
    )
    is Some(request_writer) &&
    @execution.compose_preparation_representation([
      @execution.preparation_collection_units(checks),
      @execution.preparation_collection_units(controls),
      @execution.preparation_collection_units(traversal),
      value_writer,
      request_writer,
      {
        ..@execution.empty_preparation_units(),
        // Native Timestamp emission temporarily holds its substring and UTC spelling.
        owned_utf16_units: 39L,
      },
    ])
    is Some(workspace) else {
    return None
  }
  guard @execution.preparation_layout_units(
      [
        Instances(1L, arrays, copies=1L),
        Records(fields, headers=1L, references=2L, words=0L),
        Records(1L, headers=14L, references=21L, words=10L),
      ],
      [
        OwnedText(write.max_output_bytes.to_int64(), copies=1L),
        OwnedText(limits.max_output_bytes.to_int64(), copies=1L),
      ],
    )
    is Some(retained) else {
    return None
  }
  @execution.preparation_storage_capacity({ retained, workspace, })
}

///|
/// Budget finalization before any target has been read. Exactly one original
/// branch can be constructed, so use the larger branch per dimension.
pub fn record_key_upsert_finalization_construction_capacity(
  mapping : RecordKeyUpsertMapping,
  write : @catalog.RecordWriteLimits,
  limits : @catalog.RecordMutationLimits,
) -> @execution.ExecutionCapacity? {
  guard mapping.self is Some(original) &&
    physical_equal(mapping, original) &&
    record_key_upsert_create_request_capacity(mapping, write, limits)
    is Some(insert) &&
    record_key_upsert_update_request_capacity(mapping, limits) is Some(update) else {
    return None
  }
  @execution.preparation_branch_capacity([insert, update])
}

///|
/// Cold native recovery borrows the saved bytes and returns the rebuilt
/// proposal, Before and request together. Only their retained allocations
/// overlap the following phase; each constructor's synchronous parser or
/// writer has returned before the next phase begins. Host saved envelopes,
/// digests and transport have their own caller-side allowances.
pub fn record_key_upsert_recovery_construction_capacity(
  mapping : RecordKeyUpsertMapping,
  target_bytes : Int32,
  max_input_bytes : Int32,
  lookup : @catalog.RecordLookupLimits,
  pages : @catalog.RecordPageLimits,
  values : @catalog.RecordValueLimits,
  write : @catalog.RecordWriteLimits,
  request_limits : @catalog.RecordMutationLimits,
  before_limits : @catalog.RecordMutationLimits,
) -> @execution.ExecutionCapacity? {
  // Tuple and Result retain the three native outputs. The original outer
  // guard and branch/body comparison borrow text and keep no new byte array.
  guard @execution.preparation_layout_units(
      [
        @execution.preparation_utf8_length_layout(1L),
        Records(1L, headers=14L, references=14L, words=10L),
      ],
      [],
    )
    is Some(workspace) &&
    @execution.preparation_storage_capacity({
      retained: {
        ..@execution.empty_preparation_units(),
        record_headers: 2L,
        reference_slots: 4L,
        scalar_words: 1L,
      },
      workspace,
    })
    is Some(controls) &&
    record_key_upsert_proposal_construction_capacity(
      mapping, max_input_bytes, write, request_limits, lookup,
    )
    is Some(proposal) &&
    record_key_upsert_before_construction_capacity(
      mapping, target_bytes, pages, values, before_limits,
    )
    is Some(before) &&
    record_key_upsert_finalization_construction_capacity(
      mapping, write, request_limits,
    )
    is Some(request) else {
    return None
  }
  guard @execution.preparation_sequence_capacity([proposal, before, request])
    is Some(native) else {
    return None
  }
  @execution.add_execution_capacity(native, controls)
}
