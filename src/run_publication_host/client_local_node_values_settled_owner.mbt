///|
/// The exact Ready Run and immutable execution-owner row matched to the
/// original live physical claim. The physical Host separately checks the
/// settled execution and the actual current lease.
struct ClientLocalNodeValuesSettledOwner {
  owner : ClientJournalPhysicalExactRow
  run : ClientJournalPhysicalRow
  submission : ClientJournalPhysicalRow
  advance : Bool
}

///|
pub fn[E] read_client_local_node_values_settled_owner(
  step : ClientLocalNodeValuesStartStep,
  receipt : ClientLocalNodeValuesExecutionOwnerReceipt,
  current : ClientSavedSubmissionSnapshot,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  custody_lost : E,
  fund_run~ : ((ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])? = None,
  fund_encode~ : ((Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ])? = None,
) -> Result[ClientLocalNodeValuesSettledOwner, E] {
  let original = step.pending.first.original
  guard step.physical &&
    client_saved_submission_run_identity(current) is Some((request, definition)) &&
    current.run is Some(run) &&
    client_request_identity_relation(request, original.request) == SameRequest &&
    @publication.publication_contract_identity(definition) ==
    @publication.publication_contract_identity(original.definition) &&
    client_submission_reference_record_wire(current.record.reference) ==
    client_submission_reference_record_wire(original.reference) &&
    client_submitted_intent_wire(current.record.intent) ==
    client_submitted_intent_wire(original.intent) &&
    run.key == step.before.key &&
    step.before.revision < 2147483647L else {
    return Err(custody_lost)
  }
  let claimed_revision = step.before.revision + 1L
  let observed_revision = if run.body == step.body {
    claimed_revision
  } else {
    guard current.inspection is Some(inspection) &&
      inspection.cancellation_head is Some(head) &&
      head.observed_revision == claimed_revision + 1L &&
      fund_run is Some(decode) &&
      fund_encode is Some(encode) &&
      decode_client_run_journal_row_with_observation_originals(
        step.body,
        before_construction=Some(decode),
      )
      is Ok((prior, policy, observation)) &&
      prior.cancellation_head is None &&
      client_run_journal_row_body(
        { ..prior, cancellation_head: Some(head), },
        local_run_policy_originals=policy,
        run_observation_originals=observation,
        before_construction=Some(encode),
      )
      is Ok(successor) &&
      successor == run.body else {
      return Err(custody_lost)
    }
    let cancellation_read = (table, key) => {
      let extent = match table {
        "client_cancellations" => CLIENT_CANCELLATION_JOURNAL_BODY_BYTES
        "client_cancel_originals" => 64
        CLIENT_SUBMISSION_PREPARING_ATTEMPT_NAMESPACE =>
          CLIENT_SUBMISSION_PREPARING_ATTEMPT_BODY_BYTES
        CLIENT_REQUEST_CANCELLATION_NAMESPACE =>
          CLIENT_REQUEST_CANCELLATION_TRANSFER_BODY_BYTES
        _ => return Err(custody_lost)
      }
      read(table, key, extent.to_int64())
    }
    match
      confirm_client_saved_submission_cancellation(
        current, cancellation_read, custody_lost,
      ) {
      Ok(true) => head.observed_revision
      Ok(false) => return Err(custody_lost)
      Err(issue) => return Err(issue)
    }
  }
  let already_stopped = match
    client_run_state_storage_retained_control(current) {
    Ok(value) => value == Some((run.revision, true))
    Err(_) => return Err(custody_lost)
  }
  let advance = run.revision == observed_revision && !already_stopped
  if !advance && !(already_stopped && run.revision == observed_revision + 1L) {
    return Err(custody_lost)
  }
  let (target, body) = client_local_node_values_execution_owner_row(receipt)
  guard target.key == run.key else { return Err(custody_lost) }
  match read(target.namespace_name, target.key, body.length().to_int64()) {
    Ok(Some(row)) if row.key == target.key &&
      row.revision == 0L &&
      row.body == body =>
      Ok({
        run,
        advance,
        submission: current.submission,
        owner: { namespace_name: target.namespace_name, row, },
      })
    Err(issue) => Err(issue)
    _ => Err(custody_lost)
  }
}
