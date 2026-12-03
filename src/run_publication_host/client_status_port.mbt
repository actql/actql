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
}

///|
/// The original selected by a bounded read and its optional physical stamp.
/// The read and its transaction have returned before this value is delivered.
pub(all) struct ClientStatusJournalRead[Original] {
  original : Original
  stamp : ClientJournalOriginalDataStamp?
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
/// Facts from the original COMMIT and the return of its scope. An attempt
/// identifies the original operation only when the adapter can prove it.
pub(all) struct ClientStatusCommitObservation[Attempt, Cause] {
  reply : ClientJournalTransactionScopeResult
  state : ClientJournalPhysicalTransactionState?
  stamp : ClientJournalOriginalDataStamp?
  attempt : Attempt?
  cause : Cause?
}

///|
/// One bounded Journal request per async call. Implementations can use the
/// synchronous physical port inside that request or dispatch it to a worker.
/// Before-COMMIT failures can refuse a request; an uncertain COMMIT must
/// return its original observation and cause.
pub(all) struct ClientStatusJournalPort[Original, Evidence, Change, Attempt, Cause] {
  read_original : async (ClientStatusReadPurpose) -> Result[
    ClientStatusJournalRead[Original],
    ClientStatusIssue[Cause],
  ]
  compare_exchange : async (Change, Evidence) -> Result[
    ClientStatusCommitObservation[Attempt, Cause],
    ClientStatusIssue[Cause],
  ]
  // A fenced store can reopen its generation only after Common accepts the
  // observed successor in the original attempt's scope. True confirms that
  // this scope also returned. Matching successor bytes alone do not suffice.
  read_attempt : async (
    Attempt,
    ClientStatusReadPurpose,
    (ClientStatusJournalRead[Original]) -> Bool,
  ) -> Result[Bool, ClientStatusIssue[Cause]]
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
