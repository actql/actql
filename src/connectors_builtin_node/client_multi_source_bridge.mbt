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

///|
#export_name("clientProgramIssueCompiledMultiTaskInvocation")
pub fn client_program_issue_compiled_multi_task_invocation__js(
  js_arg_0 : @publication_host.ClientCompiledRun,
  js_arg_1 : @publication.PublicationContract,
  js_arg_2 : FixedArray[@query.CapturedInputSource],
  js_arg_3 : FixedArray[@query.CapturedSourceRelationIdentity],
  js_arg_4 : FixedArray[@planning.QueryRequirement],
  js_arg_5 : FixedArray[String],
  js_arg_6 : FixedArray[String],
  js_arg_7 : String,
  js_arg_8 : String,
  js_arg_9 : String,
  js_arg_10 : String,
  js_arg_11 : Int32,
  js_arg_12 : Int32,
  js_arg_13 : Int32,
) -> Result[
  (@publication.RunEvidenceValue, @publication.PublicationContract),
  @publication.RunEvidenceValueIssue,
] {
  let js_boundary_export_result = client_program_issue_compiled_multi_task_invocation(
    js_arg_0,
    js_arg_1,
    Array::from_fixed_array(js_arg_2),
    Array::from_fixed_array(js_arg_3),
    Array::from_fixed_array(js_arg_4),
    Array::from_fixed_array(js_arg_5),
    Array::from_fixed_array(js_arg_6),
    js_arg_7,
    js_arg_8,
    js_arg_9,
    js_arg_10,
    js_arg_11,
    js_arg_12,
    js_arg_13,
  )
  js_boundary_export_result
}
