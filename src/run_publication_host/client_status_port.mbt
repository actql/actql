///|
/// Present a retained Run state without treating a historical observation as
/// current Result availability. Both CLI and SDK readers use this projection.
pub fn client_status_journal_only_wire(wire : String) -> String? {
  let state = @json.parse(wire) catch { _ => return None }
  guard state is Object(fields) &&
    fields.get("result_availability") is Some(Object(availability)) else {
    return None
  }
  if availability.is_empty() {
    return Some(wire)
  }
  let names : Array[String] = []
  for name, observation in availability {
    guard observation is Object(facts) else { return None }
    facts["state"] = Json::string("unknown")
    facts["reason"] = Json::string("verification_pending")
    names.push(name)
  }
  names.sort_by(@canonical_value.compare_utf16)
  fields["result_available"] = Json::boolean(false)
  fields["next_action"] = {
    "kind": "refresh_availability",
    "results": Json::array(names.map(Json::string)),
  }
  try {
    let writer = @encode.writer(65536, 8192, 32)
    @encode.emit_json(state, writer)
    Some(@encode.finish(writer))
  } catch {
    _ => None
  }
}

///|
/// Refusals and retained causes for the current status operation.
pub(all) enum ClientStatusIssue[Cause] {
  StatusAccessDenied
  StatusCancelled
  StatusOriginalUnavailable
  StatusForeignOriginal
  StatusObservationChanged
  StatusStateFailure(ClientSavedRunStateUpdateIssue)
  StatusJournalFailure(Cause)
  StatusObservationFailure(Cause)
  StatusClockFailure(Cause)
  StatusCommitUnknown(Cause?)
  StatusExecutionFailure(Error)
}

///|
/// Stop preparation reads the original receipt inside the current Read. A
/// successor Read matches its exact owner row when the COMMIT stamp is absent
/// or changed.
pub(all) enum ClientStatusReadPurpose[Mark] {
  ReadStatusOriginal
  ReadStatusUpdate
  ReadStatusSuccessor(ClientJournalPhysicalExactRow?, Mark?)
}

///|
pub(all) struct ClientSavedStatusOriginal {
  snapshot : ClientSavedSubmissionSnapshot
  stopped : Result[
    ClientLocalNodeValuesSettledOwner,
    ClientSavedRunStateUpdateIssue,
  ]?
  matched_owner : Bool
}

///|
/// Determines whether the operation may record a newly observed state.
pub(all) enum ClientSavedStatusAccess {
  ReadSavedStatus
  RefreshSavedStatus
}

///|
/// The observer identifies which fact it acquired for this Run. A retained
/// reply is a saved observation. It cannot certify a new control revision
/// or that an unclaimed dispatch stopped.
pub(all) enum ClientStatusObservationBasis {
  RestoredStatus
  ResultAvailability
  RunControl
  RunControlAtCurrentTime(confirm_unclaimed_start~ : Bool)
}

///|
/// The observation supplies a typed state candidate and the physical evidence
/// kept by this operation. Common chooses the revision and whether to publish.
pub(all) struct ClientStatusObservation[Evidence] {
  // Common admits this projection under the existing wire bound after
  // revalidating the original.
  value : String
  manifest : @publication.PublicationContract?
  basis : ClientStatusObservationBasis
  evidence : Evidence
}

///|
pub(all) struct ClientStatusObservationPort[Original, Evidence, Cause] {
  authorize : async () -> Result[Unit, ClientStatusIssue[Cause]]
  observe : async (Original, Int64) -> Result[
    ClientStatusObservation[Evidence],
    ClientStatusIssue[Cause],
  ]
  current : (Evidence) -> Result[Unit, ClientStatusIssue[Cause]]
  release : async (Evidence) -> Result[Unit, ClientStatusIssue[Cause]]
}

///|
/// Unix and monotonic samples retain their separate meanings.
pub(all) struct ClientStatusClock[Cause] {
  read : (ClientJournalPhysicalClock) -> Result[Int64, ClientStatusIssue[Cause]]
}
