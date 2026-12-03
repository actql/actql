///|
pub fn client_values_host_effect_checkpoint_binding(
  allowed : @host.ClientEffectAllowedRun,
  definition : @publication.PublicationContract,
  wire : String,
) -> Result[Array[String], @host.ClientEffectCheckpointBindingIssue] {
  let artifact = match
    client_values_host_admit_effect_checkpoint_binding(
      allowed, definition, wire,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  @host.client_effect_review_checkpoint_binding_fields(artifact)
}

///|
#export_name("clientValuesHostAdmitEffectCheckpointBinding")
pub fn client_values_host_admit_effect_checkpoint_binding(
  allowed : @host.ClientEffectAllowedRun,
  definition : @publication.PublicationContract,
  wire : String,
) -> Result[
  @checkpoint.SealedCheckpoint,
  @host.ClientEffectCheckpointBindingIssue,
] {
  @host.admit_client_effect_review_checkpoint_binding(
    allowed,
    definition,
    wire,
    { max_wire_bytes: 65536, max_nodes: 4096, max_depth: 64, },
  )
}

///|
pub fn client_values_host_effect_checkpoint_binding_fields(
  original : @checkpoint.SealedCheckpoint,
) -> Result[Array[String], @host.ClientEffectCheckpointBindingIssue] {
  @host.client_effect_review_checkpoint_binding_fields(original)
}

///|
pub fn client_values_host_effect_checkpoint_waiting_state(
  original : @checkpoint.SealedCheckpoint,
  stored_wire : String,
  updated_at : String,
  declared_results : Array[String],
) -> Result[String, @host.ClientEffectCheckpointWaitingIssue] {
  @host.client_effect_review_checkpoint_waiting_state(
    original,
    stored_wire,
    updated_at,
    declared_results,
    // Same full waiting-projection bounds as the external Checkpoint bridge.
    { max_wire_bytes: 1048576, max_nodes: 65536, max_depth: 64, },
  )
}

///|
pub fn client_values_host_effect_checkpoint_reconciliation_state(
  original : @checkpoint.SealedCheckpoint,
  allowed : @host.ClientEffectAllowedRun,
  definition : @publication.PublicationContract,
  stored_wire : String,
  preview_wire : String,
  invocation_wire : String,
  set_wire : String,
  member_receipt_wires : Array[String],
  updated_at : String,
  declared_results : Array[String],
) -> Result[String, @host.ClientEffectCheckpointReconciliationIssue] {
  @host.client_effect_review_checkpoint_reconciliation_state(
    original,
    allowed,
    definition,
    stored_wire,
    preview_wire,
    invocation_wire,
    set_wire,
    member_receipt_wires,
    updated_at,
    declared_results,
    { max_wire_bytes: 1048576, max_nodes: 65536, max_depth: 64, },
  )
}

///|
pub fn client_values_host_effect_checkpoint_cancelled_state(
  original : @checkpoint.SealedCheckpoint,
  allowed : @host.ClientEffectAllowedRun,
  definition : @publication.PublicationContract,
  stored_wire : String,
  updated_at : String,
  declared_results : Array[String],
) -> Result[String, @host.ClientEffectCheckpointCancelledIssue] {
  @host.client_effect_review_checkpoint_cancelled_state(
    original,
    allowed,
    definition,
    stored_wire,
    updated_at,
    declared_results,
    { max_wire_bytes: 1048576, max_nodes: 65536, max_depth: 64, },
  )
}

///|
#export_name("clientValuesHostEffectCheckpointBinding")
pub fn client_values_host_effect_checkpoint_binding__js(
  js_arg_0 : @host.ClientEffectAllowedRun,
  js_arg_1 : @publication.PublicationContract,
  js_arg_2 : String,
) -> Result[FixedArray[String], @host.ClientEffectCheckpointBindingIssue] {
  let js_boundary_export_result = client_values_host_effect_checkpoint_binding(
    js_arg_0, js_arg_1, js_arg_2,
  )
  match js_boundary_export_result {
    Ok(js_boundary_success_0) =>
      Ok(FixedArray::from_array(js_boundary_success_0[:]))
    Err(js_boundary_error_1) => Err(js_boundary_error_1)
  }
}

///|
#export_name("clientValuesHostEffectCheckpointBindingFields")
pub fn client_values_host_effect_checkpoint_binding_fields__js(
  js_arg_0 : @checkpoint.SealedCheckpoint,
) -> Result[FixedArray[String], @host.ClientEffectCheckpointBindingIssue] {
  let js_boundary_export_result = client_values_host_effect_checkpoint_binding_fields(
    js_arg_0,
  )
  match js_boundary_export_result {
    Ok(js_boundary_success_0) =>
      Ok(FixedArray::from_array(js_boundary_success_0[:]))
    Err(js_boundary_error_1) => Err(js_boundary_error_1)
  }
}

///|
#export_name("clientValuesHostEffectCheckpointWaitingState")
pub fn client_values_host_effect_checkpoint_waiting_state__js(
  js_arg_0 : @checkpoint.SealedCheckpoint,
  js_arg_1 : String,
  js_arg_2 : String,
  js_arg_3 : FixedArray[String],
) -> Result[String, @host.ClientEffectCheckpointWaitingIssue] {
  let js_boundary_export_result = client_values_host_effect_checkpoint_waiting_state(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    Array::from_fixed_array(js_arg_3),
  )
  js_boundary_export_result
}

///|
#export_name("clientValuesHostEffectCheckpointReconciliationState")
pub fn client_values_host_effect_checkpoint_reconciliation_state__js(
  js_arg_0 : @checkpoint.SealedCheckpoint,
  js_arg_1 : @host.ClientEffectAllowedRun,
  js_arg_2 : @publication.PublicationContract,
  js_arg_3 : String,
  js_arg_4 : String,
  js_arg_5 : String,
  js_arg_6 : String,
  js_arg_7 : FixedArray[String],
  js_arg_8 : String,
  js_arg_9 : FixedArray[String],
) -> Result[String, @host.ClientEffectCheckpointReconciliationIssue] {
  let js_boundary_export_result = client_values_host_effect_checkpoint_reconciliation_state(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    js_arg_5,
    js_arg_6,
    Array::from_fixed_array(js_arg_7),
    js_arg_8,
    Array::from_fixed_array(js_arg_9),
  )
  js_boundary_export_result
}

///|
#export_name("clientValuesHostEffectCheckpointCancelledState")
pub fn client_values_host_effect_checkpoint_cancelled_state__js(
  js_arg_0 : @checkpoint.SealedCheckpoint,
  js_arg_1 : @host.ClientEffectAllowedRun,
  js_arg_2 : @publication.PublicationContract,
  js_arg_3 : String,
  js_arg_4 : String,
  js_arg_5 : FixedArray[String],
) -> Result[String, @host.ClientEffectCheckpointCancelledIssue] {
  let js_boundary_export_result = client_values_host_effect_checkpoint_cancelled_state(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    Array::from_fixed_array(js_arg_5),
  )
  js_boundary_export_result
}
