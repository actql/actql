///|
/// Bounded two-source acquisition uses the existing checked Program and Run.
#export_name("clientProgramAcquisitionCount")
pub fn client_program_acquisition_count(
  prepared : @publication_host.PreparedClientProgram,
) -> Int32 {
  @publication_host.prepared_client_acquisition_count(prepared)
}

///|
#export_name("clientProgramRequiresAcquisitionResultPublication")
pub fn client_program_requires_acquisition_result_publication(
  prepared : @publication_host.PreparedClientProgram,
) -> Bool {
  @strategy.graph_requires_acquisition_result_publication(
    @publication_host.prepared_client_graph(prepared),
  )
}

///|
#export_name("clientProgramCapturedTaskSourceMatches")
pub fn client_program_captured_task_source_matches(
  prepared : @publication_host.PreparedClientProgram,
  source : @query.CapturedInputSource,
  task : Int32,
) -> Bool {
  @publication_host.prepared_client_captured_task_source_matches(
    prepared, source, task,
  )
}

///|
#export_name("clientProgramIssueCapturedTaskSourceLogical")
pub fn client_program_issue_captured_task_source_logical(
  prepared : @publication_host.PreparedClientProgram,
  source : @query.CapturedInputSource,
  identity : @query.CapturedSourceRelationIdentity,
  requirement : @planning.QueryRequirement,
  task : Int32,
) -> Result[@publication.RunEvidenceValue, ClientCapturedSourceLogicalIssue] {
  issue_captured_source_logical_graph(
    @publication_host.prepared_client_graph(prepared),
    source,
    identity,
    requirement,
    task~,
  )
}

///|
#export_name("clientProgramPublicationDataPolicyCid")
pub fn client_program_publication_data_policy_cid(
  prepared : @publication_host.PreparedClientProgram,
) -> String? {
  @publication_host.prepared_client_publication_data_policy_cid(prepared)
}

///|
#export_name("clientProgramIssueCompiledMultiTaskInvocation")
pub fn client_program_issue_compiled_multi_task_invocation(
  value : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  captures : Array[@query.CapturedInputSource],
  identities : Array[@query.CapturedSourceRelationIdentity],
  requirements : Array[@planning.QueryRequirement],
  source_evidence_wires : Array[String],
  input_logical_wires : Array[String],
  authority_scope_cid : String,
  data_policy_cid : String,
  capture_started_at : String,
  capture_completed_at : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  (@publication.RunEvidenceValue, @publication.PublicationContract),
  @publication.RunEvidenceValueIssue,
] {
  @publication_host.issue_client_compiled_multi_task_invocation(
    value, definition, captures, identities, requirements, source_evidence_wires,
    input_logical_wires, authority_scope_cid, data_policy_cid, capture_started_at,
    capture_completed_at, max_wire_bytes, max_nodes, max_depth,
  )
}
