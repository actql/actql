///|
pub fn client_values_host_effect_checkpoint_members(
  allowed : @host.ClientEffectAllowedRun,
  definition : @publication.PublicationContract,
  checkpoint_wire : String,
) -> Result[Array[String], @host.ClientEffectCheckpointMembersIssue] {
  @host.client_effect_review_checkpoint_members(
    allowed,
    definition,
    checkpoint_wire,
    { max_wire_bytes: 65536, max_nodes: 4096, max_depth: 64, },
    64,
    10000,
  )
}

///|
#export_name("clientValuesHostEffectCheckpointMembers")
pub fn client_values_host_effect_checkpoint_members__js(
  js_arg_0 : @host.ClientEffectAllowedRun,
  js_arg_1 : @publication.PublicationContract,
  js_arg_2 : String,
) -> Result[FixedArray[String], @host.ClientEffectCheckpointMembersIssue] {
  let js_boundary_export_result = client_values_host_effect_checkpoint_members(
    js_arg_0, js_arg_1, js_arg_2,
  )
  match js_boundary_export_result {
    Ok(js_boundary_success_0) =>
      Ok(FixedArray::from_array(js_boundary_success_0[:]))
    Err(js_boundary_error_1) => Err(js_boundary_error_1)
  }
}
