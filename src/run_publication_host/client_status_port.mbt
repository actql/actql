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
pub(all) enum ClientStatusReadPurpose {
  ReadStatusOriginal
  ReadStatusUpdate
  ReadStatusSuccessor(
    ClientJournalPhysicalExactRow?,
    ClientJournalOriginalDataStamp?,
  )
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
/// The observation supplies a typed state candidate and the physical evidence
/// kept by this operation. Common chooses the revision and whether to publish.
pub(all) struct ClientStatusObservation[Evidence] {
  // Common admits this projection under the existing wire bound after
  // revalidating the original.
  value : String
  manifest : @publication.PublicationContract?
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
