///|
/// Complete project_form_fields + original Form correspondence constructor
/// envelope. Original paths are compared in place inside their existing owner;
/// no later response bound substitutes for a snapshot of original geometry.
/// This runs no projection and issues no current/read/write/capacity grant.
pub fn record_create_mapped_form_recheck_construction_inventory(
  mapping : RecordCreateMapping,
  limits : @catalog.FormFieldLimits,
) -> @execution.PreparationRepresentationUnits? {
  if !record_create_mapping_is_original(mapping) ||
    limits.max_bytes < 1 ||
    limits.max_nodes < 1 ||
    limits.max_depth < 1 ||
    limits.max_fields < 1 ||
    limits.max_name_units < 1 {
    return None
  }
  record_form_construction_units(limits.max_nodes, limits)
}

///|
/// One standard row's SAME original Mapping correspondence, CREATE response
/// acknowledgement and typed provider outcome. The prior native constructor
/// selects max_records=1. This is not a batch quote or terminal Ledger proof.
pub fn record_create_mapped_response_construction_inventory(
  mapping : RecordCreateMapping,
  limits : @catalog.RecordMutationLimits,
) -> @execution.PreparationRepresentationUnits? {
  if !record_create_mapping_is_original(mapping) ||
    limits.max_records != 1 ||
    limits.max_identity_bytes < 1 ||
    limits.max_comparison_work < 1 ||
    limits.max_output_bytes < 1 ||
    limits.max_output_nodes < 1 ||
    limits.max_output_depth < 1 {
    return None
  }
  // Invalid received objects can be as wide as the complete admitted tree.
  // The allowed ids/revisions pair NEVER bounds that failed constructor.
  guard @decode.closed_object_field_construction_extent(
      Some(limits.max_output_nodes),
      2,
      0L,
    )
    is Some(closed) &&
    @decode.issue_construction_extent(limits.max_output_depth) is Some(issue) &&
    @shape.scale_collection_construction_extent(
      @decode.indexed_child_construction_extent(),
      4L,
    )
    is Some(children) else {
    return None
  }
  // Ack/self-Some/Ok3H5R2W; id+revision tuple1H2R; text Results2H2R2W;
  // length Options2H4W; cursor Ok1H1R1W; identity-work Ok1H2W;
  // outcome+Ok2H4R1W; EncodedDocument1H1R3W; three failure wrappers3H3R3W.
  // Mapping validation additionally owns5 captured predicates7R and its
  // one-record copy plus all actual writable-field names (not just Mapping
  // destinations). Strings remain the original decoder/installed Form borrows.
  guard @shape.collection_layout_extent([
      Records(1L, headers=21L, references=25L, words=18L),
      ReferenceArrays(1L, arrays=5L, items=6L),
      ReferenceArrays(
        @catalog.form_field_count(mapping.original.catalog).to_int64(),
        arrays=0L,
        items=1L,
      ),
    ])
    is Some(body) &&
    @execution.preparation_hash_writer_units(0, 0) is Some(hash) &&
    @execution.preparation_json_writer_units(
      limits.max_output_bytes,
      limits.max_output_nodes,
      limits.max_output_depth,
    )
    is Some(writer) else {
    return None
  }
  @execution.sum_preparation_units([
    @execution.preparation_collection_units(body),
    @execution.preparation_collection_units(closed),
    @execution.preparation_collection_units(issue),
    @execution.preparation_collection_units(children),
    hash,
    writer,
  ])
}

///|
pub fn record_create_mapped_form_recheck_construction_capacity(
  mapping : RecordCreateMapping,
  limits : @catalog.FormFieldLimits,
) -> @execution.ExecutionCapacity? {
  guard record_create_mapped_form_recheck_construction_inventory(
      mapping, limits,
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
pub fn record_create_mapped_response_construction_capacity(
  mapping : RecordCreateMapping,
  limits : @catalog.RecordMutationLimits,
) -> @execution.ExecutionCapacity? {
  guard record_create_mapped_response_construction_inventory(mapping, limits)
    is Some(inventory) else {
    return None
  }
  @execution.preparation_storage_capacity({
    retained: inventory,
    workspace: @execution.empty_preparation_units(),
  })
}
