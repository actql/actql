///|
/// A bounded read transfers the selected original after its scope returns.
pub(all) struct ClientJournalReadReply[Original] {
  original : Original
  stamp : ClientJournalOriginalDataStamp?
}

///|
pub type ClientJournalOperationRead[Plan, Original, Issue] = async (Plan) -> Result[
  ClientJournalReadReply[Original],
  Issue,
]

///|
/// An attempt is present only when the physical adapter can identify the
/// exact COMMIT whose outcome is unknown.
pub(all) struct ClientJournalCommitObservation[Attempt, Cause] {
  reply : ClientJournalTransactionScopeResult
  state : ClientJournalPhysicalTransactionState?
  stamp : ClientJournalOriginalDataStamp?
  attempt : Attempt?
  cause : Cause?
}

///|
/// An operation uses a bounded read plan and the existing physical CAS plan.
/// Recovery accepts a successor inside the fenced original attempt's Read.
/// Success also requires that Read to return.
pub(all) struct ClientOperationJournal[Plan, Original, Evidence, Attempt, Cause, Issue] {
  read_original : ClientJournalOperationRead[Plan, Original, Issue]
  compare_exchange : async (ClientJournalPhysicalWritePlan, Evidence) -> Result[
    ClientJournalCommitObservation[Attempt, Cause],
    Issue,
  ]
  read_attempt : async (
    Attempt,
    Plan,
    (ClientJournalReadReply[Original]) -> Bool,
  ) -> Result[Bool, Issue]
}
