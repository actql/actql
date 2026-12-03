///|
/// Thin private projection of the existing Command recovery owner. Physical
/// Store confirmation, current authority and reader cleanup are independent.
#export_name("clientProgramRecoverEffectCommandContent")
pub fn client_program_recover_effect_command_content(
  run : @publication_host.ClientCompiledRun,
  owner : @publication_host.PreparedClientEffectComputation,
  definition : @publication.PublicationContract,
  captured : @publication.PublicationContract,
  preview : @publication.EffectPreviewIdentity,
  invocation : @publication.PublicationContract,
  source : @publication.CapturedEffectSourceArtifact,
  store_authority_cid : String,
  generation_index : Int32,
  member_index : Int32,
  row : Int32,
  input_name : String,
  candidate : @publication.StoredGeneratedContentReference,
  content : @admitted.CheckedValue,
  max_fields : Int32,
  max_work : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  @publication_host.RecoveredClientEffectCommandContent,
  @publication_host.ClientEffectCommandContentIssue,
] {
  @publication_host.readmit_client_effect_command_content(
    run, owner, definition, captured, preview, invocation, source, store_authority_cid,
    generation_index, member_index, row, input_name, candidate, content, max_fields,
    max_work, max_bytes, max_nodes, max_depth,
  )
}

///|
#export_name("clientProgramRecoveredEffectCommandContentMatches")
pub fn client_program_recovered_effect_command_content_matches(
  value : @publication_host.RecoveredClientEffectCommandContent,
  run : @publication_host.ClientCompiledRun,
  owner : @publication_host.PreparedClientEffectComputation,
  definition : @publication.PublicationContract,
  captured : @publication.PublicationContract,
  preview : @publication.EffectPreviewIdentity,
  member_index : Int32,
  row : Int32,
  input_name : String,
) -> Bool {
  @publication_host.recovered_client_effect_command_content_matches(
    value, run, owner, definition, captured, preview, member_index, row, input_name,
  )
}

///|
#export_name("clientProgramRecoveredEffectCommandContentMatchesIssued")
pub fn client_program_recovered_effect_command_content_matches_issued(
  value : @publication_host.RecoveredClientEffectCommandContent,
  content : @admitted.CheckedValue,
) -> Bool {
  @publication_host.recovered_client_effect_command_content_matches_issued(
    value, content,
  )
}

///|
#export_name("clientProgramRecoveredEffectCommandContentWire")
pub fn client_program_recovered_effect_command_content_wire(
  value : @publication_host.RecoveredClientEffectCommandContent,
) -> Result[String, @publication_host.ClientEffectCommandContentIssue] {
  @publication_host.recovered_client_effect_command_content_wire(value)
}

///|
#export_name("clientProgramRecoveredEffectCommandContentRelease")
pub fn client_program_recovered_effect_command_content_release(
  value : @publication_host.RecoveredClientEffectCommandContent,
) -> Unit {
  @publication_host.release_recovered_client_effect_command_content(value)
}
