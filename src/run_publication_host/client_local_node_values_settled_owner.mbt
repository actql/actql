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
    run.body == step.body &&
    step.before.revision < 2147483647L else {
    return Err(custody_lost)
  }
  let claimed_revision = step.before.revision + 1L
  let already_stopped = match client_run_state_storage_retained_control(current) {
    Ok(value) => value == Some((run.revision, true))
    Err(_) => return Err(custody_lost)
  }
  let advance = run.revision == claimed_revision && !already_stopped
  if !advance && !(already_stopped && run.revision == claimed_revision + 1L) {
    return Err(custody_lost)
  }
  let (target, body) = client_local_node_values_execution_owner_row(receipt)
  guard target.key == run.key else {
    return Err(custody_lost)
  }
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
