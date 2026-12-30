///|
/// Bridge for the simulated Site used by the real Gateway transport tests.
/// Keep these constructors under the test owner so installed Hosts only
/// expose the Gateway protocol and the actual Resident lifecycle.
pub(all) suberror RemoteSiteFixtureIssue {
  RemoteDispatch(@remote.DispatchIssue)
  InvalidCommand
}

///|
#export_name("strategyRemoteBudgetPrepare")
pub fn strategy_remote_budget_prepare(
  retained_bytes : Int64,
  execution_bytes : Int64,
) -> @remote.RemoteDispatchBudget raise RemoteSiteFixtureIssue {
  match
    @remote.prepare_remote_dispatch_budget(retained_bytes, execution_bytes) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteBudgetIdentity")
pub fn strategy_remote_budget_identity(
  budget : @remote.RemoteDispatchBudget,
) -> String {
  @remote.remote_dispatch_budget_cid(budget)
}

///|
#export_name("strategyRemoteOutputIntentPrepare")
pub fn strategy_remote_output_intent_prepare(
  request : @remote.DispatchRequest,
  store_authority_cid : String,
  publication_attempt_cid : String,
  result_definition_cid : String,
  ordering_evidence_cid : String,
  coordinator_authority : String,
  transfer_attempt : String,
  transfer_route : Int32,
  destination_site_key : String,
  destination_site_generation : Int32,
  transfer_max_bytes : Int64,
  transfer_expires_unix_ms : Int64,
  source_grant_cid : String,
  destination_grant_cid : String,
  route_capability_cid : String,
  transfer_origin : String,
) -> @remote.RemoteOutputIntent raise RemoteSiteFixtureIssue {
  let route = match transfer_route {
    0 => @transfer.DirectStream
    1 => @transfer.TransferStore
    _ => raise InvalidCommand
  }
  match
    @remote.prepare_remote_output_intent(request, {
      store_authority_cid,
      publication_attempt_cid,
      result_definition_cid,
      ordering_evidence_cid,
      coordinator_authority,
      transfer_attempt,
      transfer_route: route,
      destination_site_key,
      destination_site_generation,
      transfer_max_bytes,
      transfer_expires_unix_ms,
      source_grant_cid,
      destination_grant_cid,
      route_capability_cid,
      transfer_origin,
    }) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemotePublicationPayloadPrepare")
pub fn strategy_remote_publication_payload_prepare(
  store_authority_cid : String,
  publication_attempt_cid : String,
  material_generation_cid : String,
  result_definition_cid : String,
  logical_relation_cid : String,
  result_schema_cid : String,
  ordering_evidence_cid : String,
  durable_codec_cid : String,
  max_bytes : Int64,
  row_count : Int64,
) -> @payload.PublicationPayloadRequest raise RemoteSiteFixtureIssue {
  match
    @payload.prepare_publication_payload_request(
      store_authority_cid, publication_attempt_cid, material_generation_cid, result_definition_cid,
      logical_relation_cid, result_schema_cid, ordering_evidence_cid, durable_codec_cid,
      max_bytes, row_count,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyRemoteOutputPlanPrepare")
pub fn strategy_remote_output_plan_prepare(
  output : @remote.RemotePollOutput,
  subject : @remote.RemoteManagedOutputSubject,
  payload_request : @payload.PublicationPayloadRequest,
  transfer_request : @transfer.RemoteTransferRequest,
) -> @remote.RemoteOutputPlan raise RemoteSiteFixtureIssue {
  match
    @remote.prepare_remote_output_plan(
      output, subject, payload_request, transfer_request,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteOutputPlanJson")
pub fn strategy_remote_output_plan_json(
  plan : @remote.RemoteOutputPlan,
) -> String raise RemoteSiteFixtureIssue {
  match @remote.remote_output_plan_json(plan) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteInputBindingIdentity")
pub fn strategy_remote_input_binding_identity(
  binding : @remote.RemoteInputBinding,
) -> String {
  @remote.remote_input_binding_cid(binding)
}

///|
#export_name("strategyRemotePollNotSeenJson")
pub fn strategy_remote_poll_not_seen_json(
  request : @remote.DispatchRequest,
) -> String raise RemoteSiteFixtureIssue {
  match @remote.remote_poll_not_seen_json(request) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteDispatchReplyJson")
pub fn strategy_remote_dispatch_reply_json(
  record : @remote.DispatchRecord,
) -> String raise RemoteSiteFixtureIssue {
  match @remote.remote_dispatch_reply_json(record) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteDispatchStatusJson")
pub fn strategy_remote_dispatch_status_json(
  record : @remote.DispatchRecord,
  evidence : @remote.RemoteExecutionEvidence?,
  subject : @remote.RemoteManagedOutputSubject?,
  measurement : @remote.RemoteManagedOutputMeasurement?,
) -> String raise RemoteSiteFixtureIssue {
  match
    @remote.remote_dispatch_status_json(record, evidence, subject, measurement) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteRecordMatchesDispatch")
pub fn strategy_remote_record_matches_dispatch(
  record : @remote.DispatchRecord,
  request : @remote.DispatchRequest,
) -> Bool {
  @remote.dispatch_record_matches_request(record, request)
}

///|
#export_name("strategyRemoteCoordinatorIntentIsNew")
pub fn strategy_remote_coordinator_intent_is_new(
  admission : @remote.CoordinatorDispatchIntentAdmission,
) -> Bool {
  @remote.coordinator_dispatch_intent_kind(admission) == @remote.NewDispatch
}

///|
#export_name("strategyRemoteJournalCreate")
pub fn strategy_remote_journal_create(
  site : @site.ExecutionSite,
) -> @remote.SiteDispatchJournal raise RemoteSiteFixtureIssue {
  match @remote.create_site_dispatch_journal(site, "actql-remote-site/0.1") {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteAdmissionPrepare")
pub fn strategy_remote_admission_prepare(
  journal : @remote.SiteDispatchJournal,
  request : @remote.DispatchRequest,
) -> @remote.DispatchAdmission raise RemoteSiteFixtureIssue {
  match @remote.prepare_dispatch_acceptance(journal, request) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteAdmissionCommit")
pub fn strategy_remote_admission_commit(
  admission : @remote.DispatchAdmission,
  durable : Bool,
) -> @remote.DispatchRecord raise RemoteSiteFixtureIssue {
  match @remote.commit_dispatch_acceptance(admission, durable) {
    Ok((_, record)) => record
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemotePrepareProvisioning")
pub fn strategy_remote_prepare_provisioning(
  record : @remote.DispatchRecord,
  capability : @remote.RemoteExecutionCapability,
) -> @remote.DispatchTransition raise RemoteSiteFixtureIssue {
  match @remote.prepare_begin_provisioning(record, capability) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemotePrepareExecution")
pub fn strategy_remote_prepare_execution(
  record : @remote.DispatchRecord,
) -> @remote.DispatchTransition raise RemoteSiteFixtureIssue {
  match @remote.prepare_begin_remote_execution(record) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemotePrepareSettled")
pub fn strategy_remote_prepare_settled(
  record : @remote.DispatchRecord,
) -> @remote.DispatchTransition raise RemoteSiteFixtureIssue {
  match @remote.prepare_confirm_native_settled(record) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemotePrepareCancelled")
pub fn strategy_remote_prepare_cancelled(
  record : @remote.DispatchRecord,
) -> @remote.DispatchTransition raise RemoteSiteFixtureIssue {
  match @remote.prepare_confirm_execution_cancelled(record) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemotePrepareRetained")
pub fn strategy_remote_prepare_retained(
  record : @remote.DispatchRecord,
  material_generation : String,
  holding_evidence_cid : String,
) -> @remote.DispatchTransition raise RemoteSiteFixtureIssue {
  match
    @remote.prepare_retain_remote_output(
      record, material_generation, holding_evidence_cid,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteRegisterEvidenceIssuer")
pub fn strategy_remote_register_evidence_issuer(
  site : @site.ExecutionSite,
  runtime_bundle_cid : String,
  connector_registration : String,
  connector_revision : String,
  strategy_revision : String,
  evidence_kind : String,
  issuer_capability_cid : String,
) -> @remote.RemoteEvidenceIssuer raise RemoteSiteFixtureIssue {
  match
    @remote.register_remote_evidence_issuer(
      site, runtime_bundle_cid, connector_registration, connector_revision, strategy_revision,
      evidence_kind, issuer_capability_cid,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteRegisterExecutionCapability")
pub fn strategy_remote_register_execution_capability(
  site : @site.ExecutionSite,
  runtime_bundle_cid : String,
  connector_registration : String,
  connector_revision : String,
  strategy_revision : String,
  operation_capability_cid : String,
) -> @remote.RemoteExecutionCapability raise RemoteSiteFixtureIssue {
  match
    @remote.register_remote_execution_capability(
      site, runtime_bundle_cid, connector_registration, connector_revision, strategy_revision,
      operation_capability_cid,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteOutputHoldingEvidenceIdentity")
pub fn strategy_remote_output_holding_evidence_identity(
  request : @remote.DispatchRequest,
  material_generation : String,
  retained_bytes : Int64,
) -> String raise RemoteSiteFixtureIssue {
  match
    @remote.remote_output_holding_evidence_cid(
      request, material_generation, retained_bytes,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteManagedOutputSubjectPrepare")
pub fn strategy_remote_managed_output_subject_prepare(
  dispatch_request_cid : String,
  material_generation : String,
  holding_evidence_cid : String,
  managed_profile_cid : String,
  result_schema_cid : String,
  logical_view_cid : String,
  representation_codec_cid : String,
  physical_manifest_cid : String,
  measurement_evidence_cid : String,
  row_count : Int32,
  retained_bytes : Int64,
) -> @remote.RemoteManagedOutputSubject raise RemoteSiteFixtureIssue {
  match
    @remote.prepare_remote_managed_output_subject(
      dispatch_request_cid, material_generation, holding_evidence_cid, managed_profile_cid,
      result_schema_cid, logical_view_cid, representation_codec_cid, physical_manifest_cid,
      measurement_evidence_cid, row_count, retained_bytes,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteManagedOutputEvidenceKind")
pub fn strategy_remote_managed_output_evidence_kind() -> String {
  @remote.remote_managed_output_evidence_kind()
}

///|
fn strategy_remote_managed_output_subject_projection(
  subject : @remote.RemoteManagedOutputSubject,
) -> Array[String] {
  @remote.remote_managed_output_subject_projection(subject)
}

///|
fn strategy_remote_managed_output_measurement_prepare(
  row_count : Int32,
  admission_nodes : Int32,
  admission_text_bytes : Int32,
  admission_work : Int32,
  column_rows : Array[Int32],
  column_bytes : Array[Int32],
  column_nodes : Array[Int32],
  column_max_value_bytes : Array[Int32],
  column_null_rows : Array[Int32],
  column_admitted_depths : Array[Int32],
) -> @remote.RemoteManagedOutputMeasurement raise RemoteSiteFixtureIssue {
  match
    @remote.prepare_remote_managed_output_measurement(
      row_count, admission_nodes, admission_text_bytes, admission_work, column_rows,
      column_bytes, column_nodes, column_max_value_bytes, column_null_rows, column_admitted_depths,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteIssueManagedOutputEvidence")
pub fn strategy_remote_issue_managed_output_evidence(
  issuer : @remote.RemoteEvidenceIssuer,
  record : @remote.DispatchRecord,
  subject : @remote.RemoteManagedOutputSubject,
) -> @remote.RemoteExecutionEvidence raise RemoteSiteFixtureIssue {
  match @remote.issue_remote_managed_output_evidence(issuer, record, subject) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemotePrepareEvidence")
pub fn strategy_remote_prepare_evidence(
  record : @remote.DispatchRecord,
  evidence : @remote.RemoteExecutionEvidence,
) -> @remote.DispatchTransition raise RemoteSiteFixtureIssue {
  match @remote.prepare_durable_execution_evidence(record, evidence) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemotePrepareRelease")
pub fn strategy_remote_prepare_release(
  record : @remote.DispatchRecord,
) -> @remote.DispatchTransition raise RemoteSiteFixtureIssue {
  match @remote.prepare_begin_remote_release(record) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemotePrepareReleased")
pub fn strategy_remote_prepare_released(
  record : @remote.DispatchRecord,
) -> @remote.DispatchTransition raise RemoteSiteFixtureIssue {
  match @remote.prepare_confirm_remote_release(record) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemotePrepareLossRecovery")
pub fn strategy_remote_prepare_loss_recovery(
  record : @remote.DispatchRecord,
) -> @remote.DispatchTransition raise RemoteSiteFixtureIssue {
  match @remote.prepare_reconcile_cleanup_after_loss(record) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemotePrepareForceLoss")
pub fn strategy_remote_prepare_force_loss(
  journal : @remote.SiteDispatchJournal,
  record : @remote.DispatchRecord,
  authorized : Bool,
) -> @remote.ForceLossTransition raise RemoteSiteFixtureIssue {
  match @remote.prepare_force_loss(journal, record, authorized) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteForceLossCommit")
pub fn strategy_remote_force_loss_commit(
  transition : @remote.ForceLossTransition,
  durable : Bool,
) -> Unit raise RemoteSiteFixtureIssue {
  match @remote.commit_force_loss(transition, durable) {
    Ok(_) => ()
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteTransitionCommit")
pub fn strategy_remote_transition_commit(
  transition : @remote.DispatchTransition,
  durable : Bool,
) -> Unit raise RemoteSiteFixtureIssue {
  match @remote.commit_dispatch_transition(transition, durable) {
    Ok(_) => ()
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
fn strategy_remote_record_status(
  record : @remote.DispatchRecord,
) -> Array[Int32] {
  @remote.dispatch_record_state_codes(record)
}

///|
#export_name("strategyRemoteRecordRevision")
pub fn strategy_remote_record_revision(
  record : @remote.DispatchRecord,
) -> Int32 {
  @remote.dispatch_record_revision(record)
}

///|
#export_name("strategyRemoteRecordDurableJson")
pub fn strategy_remote_record_durable_json(
  record : @remote.DispatchRecord,
) -> String raise RemoteSiteFixtureIssue {
  match @remote.dispatch_record_durable_json(record) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteAdmissionDurableJson")
pub fn strategy_remote_admission_durable_json(
  admission : @remote.DispatchAdmission,
) -> String raise RemoteSiteFixtureIssue {
  match @remote.dispatch_admission_durable_json(admission) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteDispatchResponseCanRetireCancellationDelivery")
pub fn strategy_remote_dispatch_response_can_retire_cancellation_delivery(
  response : @remote.RemoteDispatchResponse,
) -> Bool {
  @remote.remote_dispatch_response_can_retire_cancellation_delivery(response)
}

///|
#export_name("strategyRemoteManagedOutputSubjectProjection")
pub fn strategy_remote_managed_output_subject_projection__js(
  js_arg_0 : @remote.RemoteManagedOutputSubject,
) -> FixedArray[String] {
  let js_boundary_export_result = strategy_remote_managed_output_subject_projection(
    js_arg_0,
  )
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("strategyRemoteManagedOutputMeasurementPrepare")
pub fn strategy_remote_managed_output_measurement_prepare__js(
  js_arg_0 : Int32,
  js_arg_1 : Int32,
  js_arg_2 : Int32,
  js_arg_3 : Int32,
  js_arg_4 : FixedArray[Int32],
  js_arg_5 : FixedArray[Int32],
  js_arg_6 : FixedArray[Int32],
  js_arg_7 : FixedArray[Int32],
  js_arg_8 : FixedArray[Int32],
  js_arg_9 : FixedArray[Int32],
) -> @remote.RemoteManagedOutputMeasurement raise RemoteSiteFixtureIssue {
  let js_boundary_export_result = strategy_remote_managed_output_measurement_prepare(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    Array::from_fixed_array(js_arg_4),
    Array::from_fixed_array(js_arg_5),
    Array::from_fixed_array(js_arg_6),
    Array::from_fixed_array(js_arg_7),
    Array::from_fixed_array(js_arg_8),
    Array::from_fixed_array(js_arg_9),
  )
  js_boundary_export_result
}

///|
#export_name("strategyRemoteRecordStatus")
pub fn strategy_remote_record_status__js(
  js_arg_0 : @remote.DispatchRecord,
) -> FixedArray[Int32] {
  let js_boundary_export_result = strategy_remote_record_status(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}
