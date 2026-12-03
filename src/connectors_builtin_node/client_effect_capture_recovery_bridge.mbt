///|
#export_name("clientProgramInstalledEffectCapturePreparedAvailable")
pub fn client_program_installed_effect_capture_prepared_available(
  owner : @client_local_host.ClientInstalledEffectCaptureRecovery,
) -> Bool {
  @client_local_host.installed_effect_capture_prepared_available(owner)
}

///|
#export_name("clientProgramAdmitInstalledEffectCapturedRun")
pub fn client_program_admit_installed_effect_captured_run(
  owner : @client_local_host.ClientInstalledEffectCaptureRecovery,
  wire : String,
) -> Result[
  @publication.PreparedCapturedEffectRun,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.admit_installed_effect_captured_run(owner, wire)
}

///|
#export_name("clientProgramReserveInstalledEffectCaptureEncrypted")
pub fn client_program_reserve_installed_effect_capture_encrypted(
  owner : @client_local_host.ClientInstalledEffectCaptureRecovery,
  bytes : Int32,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.reserve_installed_effect_capture_encrypted(owner, bytes)
}

///|
#export_name("clientProgramReserveInstalledEffectCaptureEnvelope")
pub fn client_program_reserve_installed_effect_capture_envelope(
  owner : @client_local_host.ClientInstalledEffectCaptureRecovery,
  wire : String,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.reserve_installed_effect_capture_envelope(owner, wire)
}

///|
#export_name("clientProgramReserveRequestEffectCaptureEncrypted")
pub fn client_program_reserve_request_effect_capture_encrypted(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  bytes : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[Unit, @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.reserve_request_effect_capture_encrypted(
    parent, input, request, definition, bytes, max_bytes, max_nodes, max_depth,
  )
}

///|
#export_name("clientProgramReserveRequestEffectCaptureEnvelope")
pub fn client_program_reserve_request_effect_capture_envelope(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  wire : String,
) -> Result[Unit, @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.reserve_request_effect_capture_envelope(
    parent, input, request, definition, wire,
  )
}

///|
#export_name("clientProgramReserveRequestEffectCaptureDecoded")
pub fn client_program_reserve_request_effect_capture_decoded(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  wire : String,
) -> Result[Unit, @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.reserve_request_effect_capture_decoded(
    parent, input, request, definition, wire,
  )
}

///|
#export_name("clientProgramAdmitRequestEffectCapturedRun")
pub fn client_program_admit_request_effect_captured_run(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  wire : String,
) -> Result[
  @publication.PreparedCapturedEffectRun,
  @client_local_host.ClientRequestPreparationIssue,
] {
  @client_local_host.admit_request_effect_captured_run(
    parent, input, request, definition, wire,
  )
}

///|
#export_name("clientProgramRecoveredEffectCapturedRunContract")
pub fn client_program_recovered_effect_captured_run_contract(
  value : @publication.PreparedCapturedEffectRun,
) -> @publication.PublicationContract {
  @publication.prepared_captured_effect_run_contract(value)
}

///|
#export_name("clientProgramRecoveredEffectCapturedRunLimits")
pub fn client_program_recovered_effect_captured_run_limits(
  value : @publication.PreparedCapturedEffectRun,
) -> (Int32, Int32, Int32) {
  @publication.prepared_captured_effect_run_limits(value)
}

///|
pub fn client_program_recovered_effect_captured_run_schemas(
  value : @publication.PreparedCapturedEffectRun,
) -> Array[(String, String)] {
  @publication.prepared_captured_effect_run_schemas(value)
}

///|
pub fn client_program_recovered_effect_captured_run_payloads(
  value : @publication.PreparedCapturedEffectRun,
) -> Array[String] {
  @publication.prepared_captured_effect_run_payloads(value)
}

///|
pub fn client_program_recovered_effect_captured_run_chain_valid(
  run : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  definitions : Array[@publication.PublicationContract],
  artifacts : Array[@publication.PublicationContract],
  manifest : @publication.PublicationContract,
  receipt : @publication.PublicationContract,
  captured : @publication.PublicationContract,
  prepared : @publication.PreparedCapturedEffectRun,
  preview : @publication.EffectPreviewIdentity,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Bool {
  @publication.validate_prepared_effectful_computation_evidence_chain(
    run, invocation, definitions, artifacts, manifest, receipt, captured, prepared,
    preview, max_bytes, max_nodes, max_depth,
  )
  is Ok(_)
}

///|
pub fn client_program_recovered_effect_captured_run_sources(
  run_definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  definitions : Array[@publication.PublicationContract],
  result_artifacts : Array[@publication.PublicationContract],
  manifest : @publication.PublicationContract,
  receipt : @publication.PublicationContract,
  captured : @publication.PublicationContract,
  prepared : @publication.PreparedCapturedEffectRun,
  preview : @publication.EffectPreviewIdentity,
  member_indices : Array[Int32],
  artifacts : Array[@publication.PublicationContract],
  store_authority_cid : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  Array[@publication.CapturedEffectSourceArtifact],
  @publication.RunEvidenceChainIssue,
] {
  @publication.prepared_captured_effect_run_sources(
    run_definition, invocation, definitions, result_artifacts, manifest, receipt,
    captured, prepared, preview, member_indices, artifacts, store_authority_cid,
    max_bytes, max_nodes, max_depth,
  )
}

///|
/// Issue the final Effectful Receipt only from an admitted computation chain
/// and the exact private Preview and Effect Set receipts. This is not apply
/// authority or a durable publication commit.
pub fn client_program_issue_prepared_effectful_final_run_receipt(
  run_definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  definitions : Array[@publication.PublicationContract],
  artifacts : Array[@publication.PublicationContract],
  manifest : @publication.PublicationContract,
  computation_receipt : @publication.PublicationContract,
  captured_run : @publication.PublicationContract,
  prepared : @publication.PreparedCapturedEffectRun,
  preview : @publication.EffectPreviewIdentity,
  set_receipt_wire : String,
  member_receipt_wires : Array[String],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> @publication.PublicationContract raise NodeHostFailure {
  let final_receipt = match
    @publication.issue_effectful_final_run_receipt(
      run_definition,
      computation_receipt,
      captured_run,
      preview,
      set_receipt_wire,
      member_receipt_wires,
      max_wire_bytes,
      max_nodes,
      max_depth,
      prepared_capture=Some(prepared),
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
  match
    @publication.admit_effectful_final_run_evidence_chain(
      run_definition,
      invocation,
      definitions,
      artifacts,
      manifest,
      computation_receipt,
      captured_run,
      preview,
      set_receipt_wire,
      member_receipt_wires,
      @publication.publication_contract_json(final_receipt),
      max_wire_bytes,
      max_nodes,
      max_depth,
      prepared_capture=Some(prepared),
    ) {
    Ok(_) => final_receipt
    Err(_) => raise InvalidCommand
  }
}

///|
/// The final Effectful Receipt, not its computation Receipt, is indexed.
/// The Host must separately prove checked kind and current apply authority.
pub fn client_program_prepared_effectful_publication_commit_valid(
  run_definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  definitions : Array[@publication.PublicationContract],
  artifacts : Array[@publication.PublicationContract],
  derivations : Array[@publication.PublicationContract],
  orderings : Array[@publication.PublicationContract],
  retentions : Array[@publication.PublicationContract],
  durable_bindings : Array[@publication.PublicationContract],
  manifest : @publication.PublicationContract,
  computation_receipt : @publication.PublicationContract,
  captured_run : @publication.PublicationContract,
  prepared : @publication.PreparedCapturedEffectRun,
  preview : @publication.EffectPreviewIdentity,
  set_receipt_wire : String,
  member_receipt_wires : Array[String],
  final_receipt_wire : String,
  request : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  index_entry : @publication.PublicationContract,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Bool {
  @publication.validate_effectful_publication_commit_with_result_evidence(
    run_definition,
    invocation,
    definitions,
    artifacts,
    derivations,
    orderings,
    retentions,
    durable_bindings,
    manifest,
    computation_receipt,
    captured_run,
    preview,
    set_receipt_wire,
    member_receipt_wires,
    final_receipt_wire,
    request,
    attempt,
    index_entry,
    max_wire_bytes,
    max_nodes,
    max_depth,
    prepared_capture=Some(prepared),
  )
  is Ok(_)
}

///|
#export_name("clientProgramRecoveredEffectCapturedRunSchemas")
pub fn client_program_recovered_effect_captured_run_schemas__js(
  js_arg_0 : @publication.PreparedCapturedEffectRun,
) -> FixedArray[(String, String)] {
  let js_boundary_export_result = client_program_recovered_effect_captured_run_schemas(
    js_arg_0,
  )
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("clientProgramRecoveredEffectCapturedRunPayloads")
pub fn client_program_recovered_effect_captured_run_payloads__js(
  js_arg_0 : @publication.PreparedCapturedEffectRun,
) -> FixedArray[String] {
  let js_boundary_export_result = client_program_recovered_effect_captured_run_payloads(
    js_arg_0,
  )
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("clientProgramRecoveredEffectCapturedRunChainValid")
pub fn client_program_recovered_effect_captured_run_chain_valid__js(
  js_arg_0 : @publication.PublicationContract,
  js_arg_1 : @publication.PublicationContract,
  js_arg_2 : FixedArray[@publication.PublicationContract],
  js_arg_3 : FixedArray[@publication.PublicationContract],
  js_arg_4 : @publication.PublicationContract,
  js_arg_5 : @publication.PublicationContract,
  js_arg_6 : @publication.PublicationContract,
  js_arg_7 : @publication.PreparedCapturedEffectRun,
  js_arg_8 : @publication.EffectPreviewIdentity,
  js_arg_9 : Int32,
  js_arg_10 : Int32,
  js_arg_11 : Int32,
) -> Bool {
  let js_boundary_export_result = client_program_recovered_effect_captured_run_chain_valid(
    js_arg_0,
    js_arg_1,
    Array::from_fixed_array(js_arg_2),
    Array::from_fixed_array(js_arg_3),
    js_arg_4,
    js_arg_5,
    js_arg_6,
    js_arg_7,
    js_arg_8,
    js_arg_9,
    js_arg_10,
    js_arg_11,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramRecoveredEffectCapturedRunSources")
pub fn client_program_recovered_effect_captured_run_sources__js(
  js_arg_0 : @publication.PublicationContract,
  js_arg_1 : @publication.PublicationContract,
  js_arg_2 : FixedArray[@publication.PublicationContract],
  js_arg_3 : FixedArray[@publication.PublicationContract],
  js_arg_4 : @publication.PublicationContract,
  js_arg_5 : @publication.PublicationContract,
  js_arg_6 : @publication.PublicationContract,
  js_arg_7 : @publication.PreparedCapturedEffectRun,
  js_arg_8 : @publication.EffectPreviewIdentity,
  js_arg_9 : FixedArray[Int32],
  js_arg_10 : FixedArray[@publication.PublicationContract],
  js_arg_11 : String,
  js_arg_12 : Int32,
  js_arg_13 : Int32,
  js_arg_14 : Int32,
) -> Result[
  FixedArray[@publication.CapturedEffectSourceArtifact],
  @publication.RunEvidenceChainIssue,
] {
  let js_boundary_export_result = client_program_recovered_effect_captured_run_sources(
    js_arg_0,
    js_arg_1,
    Array::from_fixed_array(js_arg_2),
    Array::from_fixed_array(js_arg_3),
    js_arg_4,
    js_arg_5,
    js_arg_6,
    js_arg_7,
    js_arg_8,
    Array::from_fixed_array(js_arg_9),
    Array::from_fixed_array(js_arg_10),
    js_arg_11,
    js_arg_12,
    js_arg_13,
    js_arg_14,
  )
  match js_boundary_export_result {
    Ok(js_boundary_success_0) =>
      Ok(FixedArray::from_array(js_boundary_success_0[:]))
    Err(js_boundary_error_1) => Err(js_boundary_error_1)
  }
}

///|
#export_name("clientProgramIssuePreparedEffectfulFinalRunReceipt")
pub fn client_program_issue_prepared_effectful_final_run_receipt__js(
  js_arg_0 : @publication.PublicationContract,
  js_arg_1 : @publication.PublicationContract,
  js_arg_2 : FixedArray[@publication.PublicationContract],
  js_arg_3 : FixedArray[@publication.PublicationContract],
  js_arg_4 : @publication.PublicationContract,
  js_arg_5 : @publication.PublicationContract,
  js_arg_6 : @publication.PublicationContract,
  js_arg_7 : @publication.PreparedCapturedEffectRun,
  js_arg_8 : @publication.EffectPreviewIdentity,
  js_arg_9 : String,
  js_arg_10 : FixedArray[String],
  js_arg_11 : Int32,
  js_arg_12 : Int32,
  js_arg_13 : Int32,
) -> @publication.PublicationContract raise NodeHostFailure {
  let js_boundary_export_result = client_program_issue_prepared_effectful_final_run_receipt(
    js_arg_0,
    js_arg_1,
    Array::from_fixed_array(js_arg_2),
    Array::from_fixed_array(js_arg_3),
    js_arg_4,
    js_arg_5,
    js_arg_6,
    js_arg_7,
    js_arg_8,
    js_arg_9,
    Array::from_fixed_array(js_arg_10),
    js_arg_11,
    js_arg_12,
    js_arg_13,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramPreparedEffectfulPublicationCommitValid")
pub fn client_program_prepared_effectful_publication_commit_valid__js(
  js_arg_0 : @publication.PublicationContract,
  js_arg_1 : @publication.PublicationContract,
  js_arg_2 : FixedArray[@publication.PublicationContract],
  js_arg_3 : FixedArray[@publication.PublicationContract],
  js_arg_4 : FixedArray[@publication.PublicationContract],
  js_arg_5 : FixedArray[@publication.PublicationContract],
  js_arg_6 : FixedArray[@publication.PublicationContract],
  js_arg_7 : FixedArray[@publication.PublicationContract],
  js_arg_8 : @publication.PublicationContract,
  js_arg_9 : @publication.PublicationContract,
  js_arg_10 : @publication.PublicationContract,
  js_arg_11 : @publication.PreparedCapturedEffectRun,
  js_arg_12 : @publication.EffectPreviewIdentity,
  js_arg_13 : String,
  js_arg_14 : FixedArray[String],
  js_arg_15 : String,
  js_arg_16 : @publication.PublicationContract,
  js_arg_17 : @publication.PublicationContract,
  js_arg_18 : @publication.PublicationContract,
  js_arg_19 : Int32,
  js_arg_20 : Int32,
  js_arg_21 : Int32,
) -> Bool {
  let js_boundary_export_result = client_program_prepared_effectful_publication_commit_valid(
    js_arg_0,
    js_arg_1,
    Array::from_fixed_array(js_arg_2),
    Array::from_fixed_array(js_arg_3),
    Array::from_fixed_array(js_arg_4),
    Array::from_fixed_array(js_arg_5),
    Array::from_fixed_array(js_arg_6),
    Array::from_fixed_array(js_arg_7),
    js_arg_8,
    js_arg_9,
    js_arg_10,
    js_arg_11,
    js_arg_12,
    js_arg_13,
    Array::from_fixed_array(js_arg_14),
    js_arg_15,
    js_arg_16,
    js_arg_17,
    js_arg_18,
    js_arg_19,
    js_arg_20,
    js_arg_21,
  )
  js_boundary_export_result
}
