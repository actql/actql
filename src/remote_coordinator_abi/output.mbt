///|
/// In-process proof that one Site plan matches the retained dispatch output
/// and the checked Run's Result Definition. No CID grants publication access.
struct CoordinatorCheckedOutputPlan {
  output : @remote.RemotePollOutput
  plan : @remote.RemoteOutputPlan
}

///|
/// The Host supplies currently authorized publication and movement fields.
/// A CID is identity evidence, not a grant. Accepted Site output must already
/// be retained before issuing the exact read-only Output Plan poll.
#export_name("coordinatorIssueOutputPlanPollJson")
pub fn coordinator_issue_output_plan_poll_json(
  durable : @remote.DurableCoordinatorDispatchRecord,
  store_authority_cid : String,
  publication_attempt_cid : String,
  result_definition_cid : String,
  ordering_evidence_cid : String,
  coordinator_authority : String,
  transfer_attempt : String,
  transfer_route : String,
  destination_site_key : String,
  destination_site_generation : Int32,
  transfer_max_bytes : Int64,
  transfer_expires_unix_ms : Int64,
  source_grant_cid : String,
  destination_grant_cid : String,
  route_capability_cid : String,
  transfer_origin : String,
) -> Result[String, @remote.DispatchIssue] {
  match coordinator_accepted_site_output(durable) {
    Ok(fields) if !fields.is_empty() => ()
    _ => return Err(@remote.InvalidJournal)
  }
  let request = @remote.durable_coordinator_dispatch_record_request(durable)
  let key = @remote.dispatch_request_journal_key(request)
  if key.length() == 0 || key[0] != coordinator_authority {
    return Err(@remote.DispatchIdentityMismatch)
  }
  let route = match transfer_route {
    "direct" => @transfer.DirectStream
    "store" => @transfer.TransferStore
    _ => return Err(@remote.InvalidDispatch)
  }
  let intent = match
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
    Err(issue) => return Err(issue)
  }
  @remote.remote_poll_output_plan_json(request, intent)
}

///|
#export_name("coordinatorAdmitCheckedOutputPlan")
pub fn coordinator_admit_checked_output_plan(
  durable : @remote.DurableCoordinatorDispatchRecord,
  poll_body : String,
  plan_body : String,
  expected_result_definition_cid : String,
  max_chunks : Int32,
  max_manifest_bytes : Int32,
  max_referenced_bytes : Int64,
) -> Result[CoordinatorCheckedOutputPlan, @remote.DispatchIssue] {
  match
    @remote.admit_coordinator_output_plan(
      durable, poll_body, plan_body, expected_result_definition_cid, max_chunks,
      max_manifest_bytes, max_referenced_bytes,
    ) {
    Ok((output, plan)) => Ok({ output, plan, })
    Err(issue) => Err(issue)
  }
}

///|
#export_name("coordinatorCheckedOutputPlanCid")
pub fn coordinator_checked_output_plan_cid(
  checked : CoordinatorCheckedOutputPlan,
) -> String {
  @remote.remote_output_plan_identity(checked.plan)
}

///|
#export_name("coordinatorCheckedOutputIntentCid")
pub fn coordinator_checked_output_intent_cid(
  checked : CoordinatorCheckedOutputPlan,
) -> String {
  @remote.remote_output_intent_identity(
    @remote.remote_poll_output_intent(checked.output),
  )
}

///|
/// Publication facts are projected from the fully admitted Site plan.
/// They remain claims until the payload and Store evidence are independently
/// checked; this projection does not authorize publication or reading.
#export_name("coordinatorCheckedOutputPublicationFacts")
pub fn coordinator_checked_output_publication_facts(
  checked : CoordinatorCheckedOutputPlan,
) -> FixedArray[String] {
  let request = @remote.remote_output_plan_payload_request(checked.plan)
  [
    @payload.publication_payload_request_result_definition(request),
    @payload.publication_payload_request_logical_relation(request),
    @payload.publication_payload_request_schema(request),
    @payload.publication_payload_request_ordering_evidence(request),
    @payload.publication_payload_request_codec(request),
    @payload.publication_payload_request_row_count(request).to_string(),
    @payload.publication_payload_material_identity(request),
  ]
}

///|
/// The common owner checks that the same dispatch and Result occurrence was
/// already admitted before preparing an output intent for durable storage.
#export_name("coordinatorPrepareOutputIntent")
pub fn coordinator_prepare_output_intent(
  journal : @remote.CoordinatorDispatchJournal,
  checked : CoordinatorCheckedOutputPlan,
) -> Result[@remote.CoordinatorOutputAdmission, @remote.DispatchIssue] {
  @remote.prepare_coordinator_output_intent(
    journal,
    checked.output,
    @remote.remote_output_plan_payload_request(checked.plan),
    @remote.remote_output_plan_transfer_request(checked.plan),
  )
}

///|
#export_name("coordinatorOutputIntentIsNew")
pub fn coordinator_output_intent_is_new(
  admission : @remote.CoordinatorOutputAdmission,
) -> Bool {
  @remote.coordinator_output_intent_kind(admission) == @remote.NewDispatch
}

///|
#export_name("coordinatorCommitOutputIntent")
pub fn coordinator_commit_output_intent(
  admission : @remote.CoordinatorOutputAdmission,
) -> Result[@remote.CoordinatorOutputRecord, @remote.DispatchIssue] {
  match @remote.commit_coordinator_output_intent(admission, true) {
    Ok((_, record)) => Ok(record)
    Err(issue) => Err(issue)
  }
}

///|
#export_name("coordinatorOutputRecordStatus")
pub fn coordinator_output_record_status(
  record : @remote.CoordinatorOutputRecord,
) -> FixedArray[String] {
  FixedArray::from_array(@remote.coordinator_output_record_status(record))
}

///|
#export_name("coordinatorOutputInitialPollJson")
pub fn coordinator_output_initial_poll_json(
  record : @remote.CoordinatorOutputRecord,
) -> Result[String, @remote.DispatchIssue] {
  @remote.coordinator_output_initial_poll_json(record)
}

///|
/// Physical storage must persist these exact bytes before committing the
/// prepared output intent in the in-process owner.
#export_name("coordinatorOutputAdmissionDurableJson")
pub fn coordinator_output_admission_durable_json(
  checked : CoordinatorCheckedOutputPlan,
) -> Result[String, @remote.DispatchIssue] {
  @remote.coordinator_output_admission_durable_json(
    checked.output,
    checked.plan,
  )
}

///|
#export_name("coordinatorAdmitDurableOutputJson")
pub fn coordinator_admit_durable_output_json(
  body : String,
  dispatch : @remote.DurableCoordinatorDispatchRecord,
  expected_result_definition_cid : String,
  max_chunks : Int32,
  max_manifest_bytes : Int32,
  max_referenced_bytes : Int64,
) -> Result[@remote.DurableCoordinatorOutputRecord, @remote.DispatchIssue] {
  @remote.admit_durable_coordinator_output_record(
    @utf8.encode(body),
    dispatch,
    expected_result_definition_cid,
    max_chunks,
    max_manifest_bytes,
    max_referenced_bytes,
  )
}

///|
#export_name("coordinatorRestoreDurableOutput")
pub fn coordinator_restore_durable_output(
  journal : @remote.CoordinatorDispatchJournal,
  durable : @remote.DurableCoordinatorOutputRecord,
) -> Result[@remote.CoordinatorOutputRecord, @remote.DispatchIssue] {
  @remote.restore_durable_coordinator_output_record(journal, durable)
}

///|
#export_name("coordinatorDurableOutputRevision")
pub fn coordinator_durable_output_revision(
  durable : @remote.DurableCoordinatorOutputRecord,
) -> Int32 {
  @remote.durable_coordinator_output_record_revision(durable)
}

///|
#export_name("coordinatorDurableOutputJson")
pub fn coordinator_durable_output_json(
  durable : @remote.DurableCoordinatorOutputRecord,
) -> String {
  @remote.durable_coordinator_output_record_json(durable)
}

///|
#export_name("coordinatorDurableOutputPollJson")
pub fn coordinator_durable_output_poll_json(
  durable : @remote.DurableCoordinatorOutputRecord,
) -> Result[String, @remote.DispatchIssue] {
  @remote.durable_coordinator_output_record_poll_json(durable)
}

///|
#export_name("coordinatorDurableOutputRequestJson")
pub fn coordinator_durable_output_request_json(
  durable : @remote.DurableCoordinatorOutputRecord,
) -> Result[String, @remote.DispatchIssue] {
  @remote.durable_coordinator_output_request_json(durable)
}

///|
#export_name("coordinatorAdmitOutputTransferReplyJson")
pub fn coordinator_admit_output_transfer_reply_json(
  durable : @remote.DurableCoordinatorOutputRecord,
  reply : String,
) -> Result[String, @remote.DispatchIssue] {
  @remote.durable_coordinator_output_admit_transfer_reply_json(durable, reply)
}

///|
#export_name("coordinatorOutputTransferRequestCid")
pub fn coordinator_output_transfer_request_cid(
  durable : @remote.DurableCoordinatorOutputRecord,
) -> String {
  @remote.durable_coordinator_output_transfer_request_cid(durable)
}

///|
/// Project only claims retained in the admitted Output Plan. A Store's
/// physical custody check remains separate from this projection.
#export_name("coordinatorDurableOutputPublicationFacts")
pub fn coordinator_durable_output_publication_facts(
  durable : @remote.DurableCoordinatorOutputRecord,
) -> FixedArray[String] {
  let facts = @remote.durable_coordinator_output_publication_facts(durable)
  [
    facts.store_authority_cid,
    facts.result_definition_cid,
    facts.logical_relation_cid,
    facts.result_schema_cid,
    facts.ordering_evidence_cid,
    facts.codec_contract_cid,
    facts.row_count.to_string(),
    facts.material_generation_cid,
  ]
}

///|
#export_name("coordinatorPrepareOutputResultJson")
pub fn coordinator_prepare_output_result_json(
  durable : @remote.DurableCoordinatorOutputRecord,
  reply : String,
  payload_physical_digest : String,
) -> Result[String, @remote.DispatchIssue] {
  @remote.durable_coordinator_output_prepare_result_json(
    durable, reply, payload_physical_digest,
  )
}

///|
#export_name("coordinatorPrepareOutputUnknown")
pub fn coordinator_prepare_output_unknown(
  record : @remote.CoordinatorOutputRecord,
) -> Result[@remote.CoordinatorOutputTransition, @remote.DispatchIssue] {
  @remote.prepare_coordinator_output_unknown(record)
}

///|
#export_name("coordinatorPrepareOutputSuccessJson")
pub fn coordinator_prepare_output_success_json(
  record : @remote.CoordinatorOutputRecord,
  body : String,
) -> Result[@remote.CoordinatorOutputTransition, @remote.DispatchIssue] {
  @remote.prepare_coordinator_output_success_json(record, body)
}

///|
#export_name("coordinatorOutputTransitionExpectedRevision")
pub fn coordinator_output_transition_expected_revision(
  transition : @remote.CoordinatorOutputTransition,
) -> Int32 {
  @remote.coordinator_output_transition_expected_revision(transition)
}

///|
#export_name("coordinatorOutputTransitionDurableJson")
pub fn coordinator_output_transition_durable_json(
  durable : @remote.DurableCoordinatorOutputRecord,
  transition : @remote.CoordinatorOutputTransition,
) -> Result[String, @remote.DispatchIssue] {
  @remote.coordinator_output_transition_durable_json(durable, transition)
}

///|
#export_name("coordinatorCommitOutputTransition")
pub fn coordinator_commit_output_transition(
  transition : @remote.CoordinatorOutputTransition,
) -> Result[@remote.CoordinatorOutputRecord, @remote.DispatchIssue] {
  @remote.commit_coordinator_output_transition(transition, true)
}

///|
#export_name("coordinatorOutputResultJson")
pub fn coordinator_output_result_json(
  record : @remote.CoordinatorOutputRecord,
) -> Result[String, @remote.DispatchIssue] {
  @remote.coordinator_output_record_result_json(record)
}

///|
#export_name("coordinatorOutputReportAckJson")
pub fn coordinator_output_report_ack_json(
  record : @remote.CoordinatorOutputRecord,
  body : String,
) -> Result[String, @remote.DispatchIssue] {
  @remote.coordinator_output_report_ack_json(record, body)
}

///|
#export_name("coordinatorOutputReportRefusalJson")
pub fn coordinator_output_report_refusal_json(
  record : @remote.CoordinatorOutputRecord,
  body : String,
  reason : String,
) -> Result[String, @remote.DispatchIssue] {
  @remote.coordinator_output_report_refusal_json(record, body, reason)
}
