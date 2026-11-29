///|
test "Journal transaction acknowledgement requires original scope and expected state" {
  for
    (step, expected) in [
      (BeginDeferred, ActiveTransaction),
      (BeginImmediate, ActiveTransaction),
      (Commit, NoActiveTransaction),
      (Rollback, NoActiveTransaction),
    ] {
    assert_true(
      client_journal_transaction_disposition(
        step,
        ReturnedSuccess,
        Some(expected),
      )
      is TransactionAcknowledged,
    )
    assert_true(
      client_journal_transaction_disposition(step, ReturnedSuccess, None)
      is TransactionRequiresReconciliation,
    )
    assert_true(
      client_journal_transaction_disposition(
        step,
        ScopeUnavailable,
        Some(expected),
      )
      is TransactionRequiresReconciliation,
    )
  }
}

///|
test "only a definitely unstarted immediate begin avoids reconciliation" {
  for reply in [StepNotIssued, StepRejected(5, 5)] {
    assert_true(
      client_journal_transaction_disposition(
        BeginImmediate,
        ReturnedFailure(reply),
        Some(NoActiveTransaction),
      )
      is TransactionDefinitelyNotStarted,
    )
    assert_true(
      client_journal_transaction_disposition(
        BeginImmediate,
        ReturnedFailure(reply),
        Some(ActiveTransaction),
      )
      is TransactionRequiresReconciliation,
    )
  }
  for step in [BeginImmediate, Commit, Rollback] {
    for reply in [StepReplyLost, StepConfirmed] {
      assert_true(
        client_journal_transaction_disposition(
          step,
          ReturnedFailure(reply),
          Some(NoActiveTransaction),
        )
        is TransactionRequiresReconciliation,
      )
    }
  }
}
