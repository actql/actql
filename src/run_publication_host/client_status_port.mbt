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
/// Common selects the exact guards and mutations. The physical Write must
/// check its original and the observation's currentness in that Write scope.
pub(all) struct ClientStatusWritePlan[Original, Evidence] {
  read : ClientStatusJournalRead[Original]
  evidence : Evidence
  guards : FixedArray[ClientJournalPhysicalExactRow]
  mutations : FixedArray[ClientJournalPhysicalMutation]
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
/// A returned read bound to the original attempt by the physical owner.
/// Matching successor bytes alone do not establish this relationship.
pub(all) enum ClientStatusAttemptRead[Original] {
  StatusAttemptUnproven
  StatusAttemptObserved(ClientStatusJournalRead[Original])
}

///|
/// One bounded Journal request per async call. Implementations can use the
/// synchronous physical port inside that request or dispatch it to a worker.
/// Before-COMMIT failures can refuse a request; an uncertain COMMIT must
/// return its original observation and cause.
pub(all) struct ClientStatusJournalPort[Selection, Original, Evidence, Attempt, Cause] {
  read_original : async (Selection) -> Result[
    ClientStatusJournalRead[Original],
    ClientStatusIssue[Cause],
  ]
  compare_exchange : async (
    Selection,
    ClientStatusWritePlan[Original, Evidence],
  ) -> Result[
    ClientStatusCommitObservation[Attempt, Cause],
    ClientStatusIssue[Cause],
  ]
  // A fenced store can reopen its generation only after Common accepts the
  // observed successor in the original attempt's scope. The return still
  // has to confirm that the scope was returned.
  read_attempt : async (Attempt, (ClientStatusJournalRead[Original]) -> Bool) -> Result[
    ClientStatusAttemptRead[Original],
    ClientStatusIssue[Cause],
  ]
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
pub(all) struct ClientStatusObservationPort[Selection, Original, Evidence, Cause] {
  authorize : async (Selection) -> Result[Unit, ClientStatusIssue[Cause]]
  observe : async (Selection, Original, Int64) -> Result[
    ClientStatusObservation[Evidence],
    ClientStatusIssue[Cause],
  ]
  current : (Selection, Evidence) -> Result[Unit, ClientStatusIssue[Cause]]
  release : async (Evidence) -> Result[Unit, ClientStatusIssue[Cause]]
}

///|
/// Unix and monotonic samples retain their separate meanings.
pub(all) struct ClientStatusClock[Cause] {
  read : (ClientJournalPhysicalClock) -> Result[Int64, ClientStatusIssue[Cause]]
}
