///|
/// Report of a physical step after checking return to the original scope.
pub(all) enum ClientJournalTransactionScopeResult {
  ReturnedSuccess
  ReturnedFailure(ClientJournalPhysicalTransactionReply)
  ScopeUnavailable
}

///|
pub(all) enum ClientJournalTransactionDisposition {
  TransactionAcknowledged
  TransactionDefinitelyNotStarted
  TransactionRequiresReconciliation
}

///|
/// A confirmed SQL reply does not authorize continuation if return to the
/// original scope or the same-step state observation failed.
pub fn client_journal_transaction_disposition(
  step : ClientJournalPhysicalTransactionStep,
  reported : ClientJournalTransactionScopeResult,
  state : ClientJournalPhysicalTransactionState?,
) -> ClientJournalTransactionDisposition {
  match (reported, step, state) {
    (ReturnedSuccess, BeginDeferred | BeginImmediate, Some(ActiveTransaction))
    | (ReturnedSuccess, Commit | Rollback, Some(NoActiveTransaction)) =>
      TransactionAcknowledged
    (
      ReturnedFailure(StepNotIssued | StepRejected(_, _)),
      BeginImmediate,
      Some(NoActiveTransaction),
    ) => TransactionDefinitelyNotStarted
    _ => TransactionRequiresReconciliation
  }
}
