///|
/// A bounded read transfers the selected original after its scope returns.
pub(all) struct ClientJournalReadReply[Original, Mark] {
  original : Original
  stamp : Mark?
}

///|
pub type ClientJournalOperationRead[Plan, Original, Mark, Issue] = async (Plan) -> Result[
  ClientJournalReadReply[Original, Mark],
  Issue,
]

///|
/// An attempt is present only when the physical adapter can identify the
/// exact COMMIT whose outcome is unknown.
pub(all) enum ClientJournalCommitObservation[Mark, Attempt, Cause, Issue] {
  Committed(Mark?)
  Conflict(Issue)
  DefinitelyNotCommitted(Issue)
  OutcomeUnknown(Attempt?, Cause?)
  Unavailable(Issue)
}

///|
/// An operation uses a bounded read plan and the existing physical CAS plan.
/// Recovery accepts a successor inside the fenced original attempt's Read.
/// Success also requires that Read to return.
pub(all) struct ClientOperationJournal[Plan, Original, Mark, Evidence, Attempt, Cause, Issue] {
  read_original : ClientJournalOperationRead[Plan, Original, Mark, Issue]
  compare_exchange : async (ClientJournalPhysicalWritePlan, Evidence) -> ClientJournalCommitObservation[
    Mark,
    Attempt,
    Cause,
    Issue,
  ]
  read_attempt : async (
    Attempt,
    Plan,
    (ClientJournalReadReply[Original, Mark]) -> Bool,
  ) -> Result[Bool, Issue]
}
