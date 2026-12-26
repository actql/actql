///|
#export_name("clientResidentAdmissionDurableJson")
pub fn client_resident_admission_durable_json(
  admission : @remote.CoordinatorDispatchIntentAdmission,
) -> Result[String, @remote.DispatchIssue] {
  @remote.coordinator_dispatch_admission_durable_json(admission)
}

///|
#export_name("clientResidentAdmitDurableJson")
pub fn client_resident_admit_durable_json(
  body : String,
) -> Result[@remote.DurableCoordinatorDispatchRecord, @remote.DispatchIssue] {
  @remote.admit_durable_coordinator_dispatch_record(@utf8.encode(body))
}

///|
#export_name("clientResidentRestoreDurable")
pub fn client_resident_restore_durable(
  journal : @remote.CoordinatorDispatchJournal,
  durable : @remote.DurableCoordinatorDispatchRecord,
) -> Result[@remote.CoordinatorDispatchIntentRecord, @remote.DispatchIssue] {
  @remote.restore_durable_coordinator_dispatch_record(journal, durable)
}

///|
#export_name("clientResidentDurableRevision")
pub fn client_resident_durable_revision(
  durable : @remote.DurableCoordinatorDispatchRecord,
) -> Int32 {
  @remote.durable_coordinator_dispatch_record_revision(durable)
}

///|
#export_name("clientResidentDurableRequest")
pub fn client_resident_durable_request(
  durable : @remote.DurableCoordinatorDispatchRecord,
) -> @remote.DispatchRequest {
  @remote.durable_coordinator_dispatch_record_request(durable)
}

///|
#export_name("clientResidentPrepareResponseObservation")
pub fn client_resident_prepare_response_observation(
  record : @remote.CoordinatorDispatchIntentRecord,
  response : @remote.RemoteDispatchResponse,
) -> Result[@remote.CoordinatorDispatchTransition, @remote.DispatchIssue] {
  @remote.prepare_coordinator_response_observation(record, response)
}

///|
#export_name("clientResidentResponseDurableJson")
pub fn client_resident_response_durable_json(
  durable : @remote.DurableCoordinatorDispatchRecord,
  transition : @remote.CoordinatorDispatchTransition,
  response : @remote.RemoteDispatchResponse,
) -> Result[String, @remote.DispatchIssue] {
  @remote.coordinator_response_durable_json(durable, transition, response)
}

///|
#export_name("clientResidentAcceptedSiteOutput")
pub fn client_resident_accepted_site_output(
  durable : @remote.DurableCoordinatorDispatchRecord,
) -> Result[FixedArray[String], @remote.DispatchIssue] {
  @remote.durable_coordinator_accepted_site_output(durable)
}

///|
#export_name("clientResidentCanRetireReleaseDelivery")
pub fn client_resident_can_retire_release_delivery(
  record : @remote.CoordinatorDispatchIntentRecord,
) -> Bool {
  @remote.coordinator_can_retire_release_delivery(record)
}

///|
#export_name("clientResidentPollMaterials")
pub fn client_resident_poll_materials(
  request : @remote.DispatchRequest,
  binding : @remote.RemoteInputBinding,
  materials : String,
) -> Result[String, @remote.DispatchIssue] {
  @remote.remote_poll_dispatch_materials_json(request, binding, materials)
}
