///|
/// Candidate for the already authenticated Request's existing Journal Write.
/// No result here acknowledges the transaction or stops the physical Run.
pub struct ClientRequestCancellationJournalWrite {
  target : ClientRequestCancellationTarget
  action : ClientRunCancellationAction
  run : (String, Int64)?
  request_receipt : ClientJournalPhysicalMutation?
  transfer : ClientRequestCancellationRunTransfer?
}

///|
/// Decide the Request outcome while the same Journal Write owns both the
/// accepted Submission and the current Run point. If a Run is admitted,
/// terminal publication must be observed before planning its cancellation.
pub fn[E] prepare_client_request_cancellation_journal_write(
  target : ClientRequestCancellationTarget,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  observe_terminal : (ClientRequestCancellationRun) -> Result[Bool, E],
  fund_run : (ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  fund_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
  current : () -> Bool,
  policy : ClientLocalNodeValuesInstalledPolicy,
  fund_nested : (Int32, Int32, Int32) -> Result[Unit, E],
  fund_tasks : (Int64) -> Result[Unit, E],
  at : String,
  model_stop_confirmed : (String) -> Bool,
) -> Result[
  ClientRequestCancellationJournalWrite,
  ClientRequestCancellationTransferIssue[E],
] {
  let new_receipt = match
    inspect_client_request_cancellation_target(target, read, current) {
    Ok(receipt) => receipt
    Err(Observation(issue)) => return Err(Observation(issue))
    Err(Unauthorized) => return Err(Unauthorized)
    Err(CustodyLost) => return Err(CustodyLost)
    Err(CapacityExceeded) => return Err(Encoding(CapacityExceeded))
  }
  match
    read("client_runs", target.key, CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64()) {
    Err(issue) => Err(Observation(issue))
    Ok(None) =>
      prepare_client_request_cancellation_before_run(
        target, new_receipt, current,
      )
    Ok(Some(before)) => {
      let definition = Ref(None)
      let (action, transfer) = match
        prepare_client_request_cancellation_run_transfer(
          target,
          before,
          selected => {
            let (_, contract, _) = client_request_cancellation_run_publication_originals(
              selected,
            )
            definition.val = Some(
              @publication.publication_contract_identity(contract),
            )
            observe_terminal(selected)
          },
          read,
          fund_run,
          fund_encode,
          current,
          policy,
          fund_nested,
          fund_tasks,
          at,
          model_stop_confirmed,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      guard definition.val is Some(cid) else { return Err(CustodyLost) }
      // A pending-only cancellation prevents the first Run Write. It cannot
      // exist beside a newly cancellable Run without the original transfer.
      if transfer is Some(_) && new_receipt is None {
        return Err(CustodyLost)
      }
      let revision = if transfer is Some(_) {
        before.revision + 1L
      } else {
        before.revision
      }
      Ok({
        target,
        action,
        run: Some((cid, revision)),
        request_receipt: if transfer is Some(_) {
          new_receipt
        } else {
          None
        },
        transfer,
      })
    }
  }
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
    run: None,
    request_receipt: if action == AcceptCancellation {
      new_receipt
    } else {
      None
    },
    transfer: None,
  })
}

///|
pub fn client_request_cancellation_journal_write_outcome(
  plan : ClientRequestCancellationJournalWrite,
) -> (ClientRunCancellationAction, (String, Int64)?) {
  (plan.action, plan.run)
}

///|
pub fn client_request_cancellation_journal_write_completion(
  plan : ClientRequestCancellationJournalWrite,
) -> (ClientJournalPhysicalExactRow?, Bool, (String, String, String, String)?) {
  plan.transfer.map_or((None, false, None), transfer => {
    (
      transfer.retire,
      transfer.closed_waiting_checkpoint,
      transfer.pending_effect,
    )
  })
}

///|
/// The original Submission and any Run CAS are in one physical group. Scope
/// and authority are checked inside the same Write by its existing owner.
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
  if plan.transfer is Some(transfer) {
    guards.push({ namespace_name: "client_runs", row: transfer.before, })
    writes.push(transfer.receipt)
    writes.push(transfer.run)
  }
  (guards, writes)
}

///|
/// Read-only confirmation of the same proposed group, after a fresh
/// authenticated physical Read. A read-only decision cannot be promoted to
/// confirmation of a mutation.
pub fn[E] confirm_client_request_cancellation_journal_write(
  plan : ClientRequestCancellationJournalWrite,
  original : ClientRequestCancellationTarget,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  custody_lost : E,
) -> Result[Unit, E] {
  guard plan.request_receipt is Some(receipt) &&
    original.key == plan.target.key &&
    original.body == plan.target.body &&
    original.attempt.key == plan.target.attempt.key &&
    original.attempt.revision == plan.target.attempt.revision &&
    original.attempt.body == plan.target.attempt.body else {
    return Err(custody_lost)
  }
  if plan.transfer is Some(transfer) {
    return confirm_client_request_cancellation_run_transfer(
      original, transfer, read, custody_lost,
    )
  }
  // Without a Run this irreversible receipt refers to the still accepted
  // exact Preparing row; there is no Ready successor to reconstruct.
  if original.submission.key != plan.target.submission.key ||
    original.submission.revision != plan.target.submission.revision ||
    original.submission.body != plan.target.submission.body {
    return Err(custody_lost)
  }
  match
    read("client_runs", original.key, CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64()) {
    Ok(None) => ()
    Ok(Some(_)) => return Err(custody_lost)
    Err(issue) => return Err(issue)
  }
  match
    read(
      receipt.target.namespace_name,
      receipt.target.key,
      receipt.body.length().to_int64(),
    ) {
    Ok(Some(row)) if row.key == receipt.target.key &&
      row.revision == 0L &&
      row.body == receipt.body => Ok(())
    Ok(_) => Err(custody_lost)
    Err(issue) => Err(issue)
  }
}
