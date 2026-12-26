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
  @installed_effect.generated_identity_reply_units(
    @catalog.form_field_count(mapping.original.catalog),
    {
      max_input_bytes: limits.max_output_bytes,
      max_nodes: limits.max_output_nodes,
      max_depth: limits.max_output_depth,
    },
  )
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
