///|
/// Candidate for the already authenticated Request's existing Journal Write.
/// No result here acknowledges the transaction or stops the physical Run.
pub struct ClientRequestCancellationJournalWrite {
  target : ClientRequestCancellationTarget
  action : ClientRunCancellationAction
  request_receipt : ClientJournalPhysicalMutation?
}

///|
/// Prepare the original Request receipt when the selected Write has no Run.
pub fn[E] prepare_client_request_cancellation_before_run(
  target : ClientRequestCancellationTarget,
  new_receipt : ClientJournalPhysicalMutation?,
  current : () -> Bool,
) -> Result[
  ClientRequestCancellationJournalWrite,
  ClientRequestCancellationTransferIssue[E],
] {
  if !current() {
    return Err(Unauthorized)
  }
  if target.record.run_admission is Some(_) {
    return Err(CustodyLost)
  }
  let action = if target.record.preparation_problem is Some(_) {
    AlreadyTerminal
  } else if new_receipt is Some(_) {
    AcceptCancellation
  } else {
    AlreadyRequested
  }
  Ok({
    target,
    action,
    request_receipt: if action == AcceptCancellation {
      new_receipt
    } else {
      None
    },
  })
}

///|
pub fn client_request_cancellation_journal_write_outcome(
  plan : ClientRequestCancellationJournalWrite,
) -> (ClientRunCancellationAction, (String, Int64)?) {
  (plan.action, None)
}

///|
/// The original Submission guards belong to the same physical Write as the
/// pre-Run receipt. Its owner checks the current scope and authority.
pub fn client_request_cancellation_journal_write_rows(
  plan : ClientRequestCancellationJournalWrite,
) -> (
  Array[ClientJournalPhysicalExactRow],
  Array[ClientJournalPhysicalMutation],
) {
  let writes = []
  let guards = []
  if plan.request_receipt is Some(receipt) {
    guards.push({
      namespace_name: "client_submitted_intents",
      row: plan.target.submission,
    })
    guards.push({
      namespace_name: CLIENT_SUBMISSION_PREPARING_ATTEMPT_NAMESPACE,
      row: plan.target.attempt,
    })
    writes.push(receipt)
  }
  (guards, writes)
}
