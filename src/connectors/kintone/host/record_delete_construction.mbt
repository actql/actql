///|
/// Comparison queries own a temporary concatenation and a returned JSON body.
/// The selected Mapping, API ID and Form fields remain borrowed.
pub fn record_delete_target_read_construction_capacity(
  mapping : RecordDeleteMapping,
  max_fields : Int32,
  limits : @catalog.RecordMutationLimits,
) -> @execution.ExecutionCapacity? {
  if !record_delete_mapping_is_original(mapping) ||
    !record_target_before_limits_valid(limits) ||
    max_fields <= 0 ||
    mapping.before_fields.length() > Int32::min(max_fields, 998) {
    return None
  }
  guard @execution.preparation_json_writer_units(
      limits.max_output_bytes,
      limits.max_output_nodes,
      limits.max_output_depth,
    )
    is Some(writer) else {
    return None
  }
  guard @execution.preparation_writer_bound(limits.max_output_bytes, [
      (limits.max_identity_bytes.to_int64(), 1L),
      ("$id in () order by $id asc limit 1".length().to_int64(), 1L),
    ])
    is Some(query_units) &&
    @execution.preparation_layout_units(
      [Records(1L, headers=6L, references=8L, words=4L)],
      [OwnedText(query_units.to_int64(), copies=2L)],
      base=writer,
    )
    is Some(workspace) else {
    return None
  }
  @execution.preparation_storage_capacity({
    retained: {
      ..@execution.empty_preparation_units(),
      record_headers: 2L,
      reference_slots: 2L,
      owned_utf16_units: limits.max_output_bytes.to_int64(),
    },
    workspace,
  })
}

///|
/// Form metadata is borrowed. The original comparison leaves only Unit.
pub fn record_delete_form_construction_capacity(
  mapping : RecordDeleteMapping,
  body_bytes : Int32,
  limits : @catalog.FormFieldLimits,
) -> @execution.ExecutionCapacity? {
  if !record_delete_mapping_is_original(mapping) {
    return None
  }
  guard managed_record_form_inventory(mapping.original, body_bytes, limits)
    is Some(workspace) else {
    return None
  }
  @execution.preparation_storage_capacity({
    retained: @execution.empty_preparation_units(),
    workspace,
  })
}

///|
/// The same before capture supplies the page, checked row, before wire and
/// revision. The DELETE request adds its own writer, document and copied
/// one-target vector, while sharing the original target and its Strings.
pub fn record_delete_target_construction_capacity(
  mapping : RecordDeleteMapping,
  body_bytes : Int32,
  pages : @catalog.RecordPageLimits,
  values : @catalog.RecordValueLimits,
  limits : @catalog.RecordMutationLimits,
) -> @execution.ExecutionCapacity? {
  if !record_delete_mapping_is_original(mapping) ||
    limits.max_records != 1 ||
    pages.max_rows != 1 {
    return None
  }
  guard record_target_before_construction_inventory(
      mapping.original,
      mapping.before_fields,
      body_bytes,
      pages,
      values,
      limits,
    )
    is Some(before) else {
    return None
  }
  // The immutable App, ID and revision are digit Strings. Their combined
  // length is admitted by the original request constructor before encoding.
  let envelope = "{\"app\":\"\",\"ids\":[\"\"],\"revisions\":[\"\"]}"
  guard @execution.preparation_writer_bound(limits.max_output_bytes, [
      (limits.max_identity_bytes.to_int64(), 1L),
      (envelope.length().to_int64(), 1L),
    ])
    is Some(request_bytes) else {
    return None
  }
  guard @execution.preparation_json_writer_units(
      request_bytes,
      limits.max_output_nodes,
      limits.max_output_depth,
    )
    is Some(writer) &&
    @execution.compose_preparation_representation([
      before.retained,
      {
        record_headers: 9L,
        reference_slots: 18L,
        scalar_words: 10L,
        owned_utf16_units: request_bytes.to_int64(),
        owned_wire_bytes: 0L,
      },
    ])
    is Some(retained) &&
    @execution.compose_preparation_representation([
      before.workspace,
      writer,
      {
        ..@execution.empty_preparation_units(),
        record_headers: 8L,
        reference_slots: 12L,
        scalar_words: 4L,
      },
    ])
    is Some(workspace) else {
    return None
  }
  @execution.preparation_storage_capacity({ retained, workspace, })
}

///|
/// The original request and before observation are already backed. Account
/// for the raw acknowledgement parser, correlation writers and returned DATA.
/// The caller adds the canonical EffectOutcome check's parser and Host copy.
pub fn record_delete_response_construction_capacity(
  mapping : RecordDeleteMapping,
  body_bytes : Int32,
  limits : @catalog.RecordMutationLimits,
) -> @execution.ExecutionCapacity? {
  if !record_delete_mapping_is_original(mapping) ||
    limits.max_records != 1 ||
    !record_target_before_limits_valid(limits) ||
    body_bytes < 0 ||
    body_bytes > limits.max_output_bytes {
    return None
  }
  let bytes = Int32::max(1, body_bytes)
  let nodes = Int32::min(bytes, limits.max_output_nodes)
  let depth = Int32::min(nodes, limits.max_output_depth)
  guard @execution.preparation_writer_bound(limits.max_output_bytes, [
      (limits.max_identity_bytes.to_int64(), 1L),
      (2L, 1L),
    ])
    is Some(target_bytes) else {
    return None
  }
  let outcome_bytes = Int32::min(
    limits.max_output_bytes,
    "{\"result\":{},\"state\":\"applied\"}".length(),
  )
  guard @execution.preparation_indexed_json_parse_units(
      bytes, nodes, depth, false,
    )
    is Some(parser) &&
    @execution.preparation_json_writer_units(target_bytes, 1, 0)
    is Some(target_writer) &&
    @execution.preparation_json_writer_units(
      outcome_bytes,
      3,
      Int32::min(2, limits.max_output_depth),
    )
    is Some(outcome_writer) &&
    @execution.preparation_hash_writer_units(0, 0) is Some(hash) &&
    @decode.issue_construction_extent(depth) is Some(issue) &&
    @shape.collection_layout_extent([
      // Root view, copied selected-column/target arrays and the fixed
      // response, ordered-row, identity and encoding Result/Option controls.
      Records(1L, headers=48L, references=80L, words=48L),
      ReferenceArrays(1L, arrays=12L, items=16L),
      ReferenceArrays(
        mapping.before_fields.length().to_int64(),
        arrays=0L,
        items=4L,
      ),
    ])
    is Some(controls) &&
    @execution.compose_preparation_representation([
      parser,
      target_writer,
      outcome_writer,
      @execution.preparation_collection_units(issue),
      @execution.preparation_collection_units(controls),
      hash,
    ])
    is Some(workspace) &&
    @execution.preparation_layout_units(
      [Records(1L, headers=8L, references=16L, words=8L)],
      [
        OwnedText(64L, copies=1L),
        OwnedText(outcome_bytes.to_int64(), copies=1L),
      ],
    )
    is Some(retained) else {
    return None
  }
  @execution.preparation_storage_capacity({ retained, workspace, })
}
