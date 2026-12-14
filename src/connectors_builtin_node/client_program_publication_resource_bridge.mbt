///|
#export_name("clientProgramIssueProgramInitialRetention")
pub fn client_program_issue_program_initial_retention(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  retention_contract_cid : String,
  effective_data_policy_cid : String,
  clock : @publication_host.ClientLocalNodePublicationClock,
  metadata_retention_policy_cid : String,
  clock_contract_cid : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  @publication.PublicationContract,
  @client_local_host.ClientClosedValuesPreparationIssue,
] {
  let (available_until, delete_by, extension_ceiling_at, metadata_delete_by) = clock.bounds()
  @client_local_host.issue_program_initial_retention(
    owner, prepared, request, retention_contract_cid, effective_data_policy_cid,
    available_until, delete_by, extension_ceiling_at, metadata_retention_policy_cid,
    metadata_delete_by, clock_contract_cid, max_bytes, max_nodes, max_depth,
  )
}

///|
/// Fixed ordinary Node publication growth on the original preparation owner.
/// The handle carries provenance, not caller-supplied byte/work quantities.
#export_name("clientProgramReservePublication")
pub fn client_program_reserve_publication(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
) -> Result[
  @client_local_host.ClientProgramPublication,
  @client_local_host.ClientClosedValuesPreparationIssue,
] {
  @client_local_host.reserve_program_publication(owner, prepared)
}

///|
/// Issue once through the existing Values invocation engine and bind that
/// exact returned original to the same preparation's publication lineage.
#export_name("clientProgramIssuePublicationInvocation")
pub fn client_program_issue_publication_invocation(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  data_policy_cid : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  (@publication.RunEvidenceValue, @publication.PublicationContract),
  @client_local_host.ClientClosedValuesPreparationIssue,
] {
  @client_local_host.issue_program_publication_invocation(
    owner, prepared, compiled, definition, data_policy_cid, max_wire_bytes, max_nodes,
    max_depth,
  )
}

///|
#export_name("clientProgramPrepareCapture")
pub fn client_program_prepare_capture(
  publication : @client_local_host.ClientProgramPublication,
  definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  definitions : FixedArray[@publication.PublicationContract],
  artifacts : FixedArray[@publication.PublicationContract],
  manifest : @publication.PublicationContract,
  receipt : @publication.PublicationContract,
  snapshots : FixedArray[@publication.CapturedResultSnapshot],
  authoring : @publication.RunEvidenceValue,
  models : FixedArray[@publication.RunEvidenceValue],
) -> Result[
  @client_local_host.ClientProgramCapture,
  @client_local_host.ClientClosedValuesPreparationIssue,
] {
  @client_local_host.prepare_program_capture_from_fixed_arrays(
    publication, definition, invocation, definitions, artifacts, manifest, receipt,
    snapshots, authoring, models,
  )
}

///|
#export_name("clientProgramStartCapture")
pub fn client_program_start_capture(
  capture : @client_local_host.ClientProgramCapture,
) -> Result[
  @client_local_host.ClientProgramCapture,
  @client_local_host.ClientClosedValuesPreparationIssue,
] {
  @client_local_host.start_program_capture(capture)
}

///|
#export_name("clientProgramAdvanceCapture")
pub fn client_program_advance_capture(
  capture : @client_local_host.ClientProgramCapture,
  quantum : Int32,
) -> Result[
  (Bool, Int32),
  @client_local_host.ClientClosedValuesPreparationIssue,
] {
  @client_local_host.advance_program_capture(capture, quantum)
}

///|
#export_name("clientProgramFinishCapture")
pub fn client_program_finish_capture(
  capture : @client_local_host.ClientProgramCapture,
) -> Result[
  @publication.PublicationContract,
  @client_local_host.ClientClosedValuesPreparationIssue,
] {
  @client_local_host.finish_program_capture(capture)
}

///|
#export_name("clientProgramCancelCapture")
pub fn client_program_cancel_capture(
  capture : @client_local_host.ClientProgramCapture,
) -> Unit {
  @client_local_host.cancel_program_capture(capture)
}

///|
#export_name("clientProgramCaptureLimits")
pub fn client_program_capture_limits(
  capture : @client_local_host.ClientProgramCapture,
) -> Result[
  (Int32, Int32, Int32),
  @client_local_host.ClientClosedValuesPreparationIssue,
] {
  @client_local_host.program_capture_limits(capture)
}

///|
pub fn client_program_prepare_chain_validation(
  capture : @client_local_host.ClientProgramCapture,
  definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  definitions : Array[@publication.PublicationContract],
  artifacts : Array[@publication.PublicationContract],
  manifest : @publication.PublicationContract,
  receipt : @publication.PublicationContract,
  captured_run : @publication.PublicationContract,
) -> Result[
  @client_local_host.ClientProgramValidation,
  @client_local_host.ClientProgramValidationIssue,
] {
  @client_local_host.prepare_program_chain_validation(
    capture, definition, invocation, definitions, artifacts, manifest, receipt, captured_run,
  )
}

///|
#export_name("clientProgramPrepareCommitValidation")
pub fn client_program_prepare_commit_validation(
  capture : @client_local_host.ClientProgramCapture,
  definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  definitions : FixedArray[@publication.PublicationContract],
  artifacts : FixedArray[@publication.PublicationContract],
  derivations : FixedArray[@publication.PublicationContract],
  orderings : FixedArray[@publication.PublicationContract],
  retentions : FixedArray[@publication.PublicationContract],
  bindings : FixedArray[@publication.PublicationContract],
  manifest : @publication.PublicationContract,
  receipt : @publication.PublicationContract,
  captured_run : @publication.PublicationContract,
  request : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  index : @publication.PublicationContract,
) -> Result[
  @client_local_host.ClientProgramValidation,
  @client_local_host.ClientProgramValidationIssue,
] {
  @client_local_host.prepare_program_commit_validation_from_fixed_arrays(
    capture, definition, invocation, definitions, artifacts, derivations, orderings,
    retentions, bindings, manifest, receipt, captured_run, request, attempt, index,
  )
}

///|
#export_name("clientProgramStartValidation")
pub fn client_program_start_validation(
  validation : @client_local_host.ClientProgramValidation,
) -> Result[
  @client_local_host.ClientProgramValidation,
  @client_local_host.ClientProgramValidationIssue,
] {
  @client_local_host.start_program_validation(validation)
}

///|
#export_name("clientProgramAdvanceValidation")
pub fn client_program_advance_validation(
  validation : @client_local_host.ClientProgramValidation,
  quantum : Int32,
) -> Result[(Bool, Int32), @client_local_host.ClientProgramValidationIssue] {
  @client_local_host.advance_program_validation(validation, quantum)
}

///|
#export_name("clientProgramFinishValidation")
pub fn client_program_finish_validation(
  validation : @client_local_host.ClientProgramValidation,
) -> Result[Unit, @client_local_host.ClientProgramValidationIssue] {
  @client_local_host.finish_program_validation(validation)
}

///|
#export_name("clientProgramCancelValidation")
pub fn client_program_cancel_validation(
  validation : @client_local_host.ClientProgramValidation,
) -> Unit {
  @client_local_host.cancel_program_validation(validation)
}

///|
#export_name("clientProgramBeginSnapshot")
pub fn client_program_begin_snapshot(
  publication : @client_local_host.ClientProgramPublication,
  output : StrategyHostOutputExport,
) -> Result[
  @client_local_host.ClientProgramSnapshot,
  @client_local_host.ClientClosedValuesPreparationIssue,
] {
  @client_local_host.begin_program_snapshot(publication, output.core)
}

///|
#export_name("clientProgramSnapshotCapacityFailure")
pub fn client_program_snapshot_capacity_failure(
  result : Result[
    @client_local_host.ClientProgramSnapshot,
    @client_local_host.ClientClosedValuesPreparationIssue,
  ],
) -> @resources.PublicationByteRefusal? {
  match result {
    Err(PublicationCapacityExceeded(refusal)) => Some(refusal)
    _ => None
  }
}

///|
#export_name("clientProgramAdvanceSnapshot")
pub fn client_program_advance_snapshot(
  snapshot : @client_local_host.ClientProgramSnapshot,
  quantum : Int32,
) -> Result[
  (Bool, Int32),
  @client_local_host.ClientClosedValuesPreparationIssue,
] {
  @client_local_host.advance_program_snapshot(snapshot, quantum)
}

///|
#export_name("clientProgramFinishSnapshot")
pub fn client_program_finish_snapshot(
  snapshot : @client_local_host.ClientProgramSnapshot,
) -> Result[
  @publication.CapturedResultSnapshot,
  @client_local_host.ClientClosedValuesPreparationIssue,
] {
  @client_local_host.finish_program_snapshot(snapshot)
}

///|
#export_name("clientProgramCancelSnapshot")
pub fn client_program_cancel_snapshot(
  snapshot : @client_local_host.ClientProgramSnapshot,
) -> Unit {
  @client_local_host.cancel_program_snapshot(snapshot)
}

///|
pub fn client_program_issue_captured_publication_invocation(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  captures : Array[@query.CapturedInputSource],
  identities : Array[@query.CapturedSourceRelationIdentity],
  requirements : Array[@planning.QueryRequirement],
  sources : Array[@publication.RunEvidenceValue],
  inputs : Array[@publication.RunEvidenceValue],
  keyed : @publication_host.ClientKeyedLookupObservation?,
  authority_scope_cid : String,
  data_policy_cid : String,
  capture_started_at : String,
  capture_completed_at : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  (@publication.RunEvidenceValue, @publication.PublicationContract),
  @client_local_host.ClientClosedValuesPreparationIssue,
] {
  @client_local_host.issue_program_captured_publication_invocation(
    owner, prepared, compiled, definition, captures, identities, requirements, sources,
    inputs, keyed, authority_scope_cid, data_policy_cid, capture_started_at, capture_completed_at,
    max_wire_bytes, max_nodes, max_depth,
  )
}

///|
#export_name("clientProgramKeyedLookupObservationOriginals")
pub fn client_program_keyed_lookup_observation_originals(
  value : @publication_host.ClientKeyedLookupObservation,
) -> (@publication.RunEvidenceValue, @publication.RunEvidenceValue, String)? {
  @publication_host.client_keyed_lookup_observation_originals(value)
}

///|
#export_name("clientProgramIssueNodeValuesInstalledRetention")
pub fn client_program_issue_node_values_installed_retention(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  original : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  created_at : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  @publication.PublicationContract,
  @client_local_host.ClientClosedValuesPreparationIssue,
] {
  guard @publication_host.client_local_node_values_retention_parameters(
      original, created_at,
    )
    is Some(
      (
        retention,
        policy,
        metadata,
        clock,
        available,
        deletion,
        extension,
        metadata_delete,
      ),
    ) else {
    return Err(Policy)
  }
  @client_local_host.issue_program_initial_retention(
    owner, prepared, request, retention, policy, available, deletion, extension,
    metadata, metadata_delete, clock, max_bytes, max_nodes, max_depth,
  )
}

///|
#export_name("clientProgramRebindAcceptedModelResultRetention")
pub fn client_program_rebind_accepted_model_result_retention(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  first : @publication_host.ClientLocalNodeValuesFirstWrite,
  policy : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  @publication.PublicationContract,
  @client_local_host.ClientClosedValuesPreparationIssue,
] {
  @client_local_host.rebind_accepted_model_result_retention(
    owner, prepared, request, first, policy, max_bytes, max_nodes, max_depth,
  )
}

///|
#export_name("clientProgramPrepareChainValidation")
pub fn client_program_prepare_chain_validation__js(
  js_arg_0 : @client_local_host.ClientProgramCapture,
  js_arg_1 : @publication.PublicationContract,
  js_arg_2 : @publication.PublicationContract,
  js_arg_3 : FixedArray[@publication.PublicationContract],
  js_arg_4 : FixedArray[@publication.PublicationContract],
  js_arg_5 : @publication.PublicationContract,
  js_arg_6 : @publication.PublicationContract,
  js_arg_7 : @publication.PublicationContract,
) -> Result[
  @client_local_host.ClientProgramValidation,
  @client_local_host.ClientProgramValidationIssue,
] {
  let js_boundary_export_result = client_program_prepare_chain_validation(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    Array::from_fixed_array(js_arg_3),
    Array::from_fixed_array(js_arg_4),
    js_arg_5,
    js_arg_6,
    js_arg_7,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramIssueCapturedPublicationInvocation")
pub fn client_program_issue_captured_publication_invocation__js(
  js_arg_0 : @client_local_host.ClientInstalledManagedRun,
  js_arg_1 : @publication_host.PreparedClientProgram,
  js_arg_2 : @publication_host.ClientCompiledRun,
  js_arg_3 : @publication.PublicationContract,
  js_arg_4 : FixedArray[@query.CapturedInputSource],
  js_arg_5 : FixedArray[@query.CapturedSourceRelationIdentity],
  js_arg_6 : FixedArray[@planning.QueryRequirement],
  js_arg_7 : FixedArray[@publication.RunEvidenceValue],
  js_arg_8 : FixedArray[@publication.RunEvidenceValue],
  js_arg_9 : @publication_host.ClientKeyedLookupObservation?,
  js_arg_10 : String,
  js_arg_11 : String,
  js_arg_12 : String,
  js_arg_13 : String,
  js_arg_14 : Int32,
  js_arg_15 : Int32,
  js_arg_16 : Int32,
) -> Result[
  (@publication.RunEvidenceValue, @publication.PublicationContract),
  @client_local_host.ClientClosedValuesPreparationIssue,
] {
  let js_boundary_export_result = client_program_issue_captured_publication_invocation(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    Array::from_fixed_array(js_arg_4),
    Array::from_fixed_array(js_arg_5),
    Array::from_fixed_array(js_arg_6),
    Array::from_fixed_array(js_arg_7),
    Array::from_fixed_array(js_arg_8),
    js_arg_9,
    js_arg_10,
    js_arg_11,
    js_arg_12,
    js_arg_13,
    js_arg_14,
    js_arg_15,
    js_arg_16,
  )
  js_boundary_export_result
}
