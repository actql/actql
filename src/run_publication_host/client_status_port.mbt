///|
/// Refusals and retained causes for the current status operation.
pub(all) enum ClientStatusIssue[Cause] {
  StatusAccessDenied
  StatusCancelled
  StatusOriginalUnavailable
  StatusForeignOriginal
  StatusObservationChanged
  // The entry exhausted its pre-write observation attempts.
  StatusObservationUnstable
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
/// Common selects the change from this original. The physical Write checks the
/// exact original and the observation's currentness inside that Write scope.
pub(all) struct ClientStatusWritePlan[Original, Evidence, Change] {
  read : ClientStatusJournalRead[Original]
  evidence : Evidence
  change : Change
}

///|
/// Exact row guards and mutations for the existing Submitted/Run Journal.
pub(all) struct ClientStatusRowWrite {
  guards : FixedArray[ClientJournalPhysicalExactRow]
  mutations : FixedArray[ClientJournalPhysicalMutation]
}

///|
/// A new observation counter and key in the existing Request Journal row.
pub(all) struct ClientStatusRequestStateWrite {
  revision : Int64
  key : String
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
pub(all) struct ClientStatusJournalPort[Selection, Original, Evidence, Change, Attempt, Cause] {
  read_original : async (Selection) -> Result[
    ClientStatusJournalRead[Original],
    ClientStatusIssue[Cause],
  ]
  compare_exchange : async (
    Selection,
    ClientStatusWritePlan[Original, Evidence, Change],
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
