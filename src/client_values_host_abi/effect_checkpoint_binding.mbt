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
fn client_values_host_admit_effect_checkpoint_binding(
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
