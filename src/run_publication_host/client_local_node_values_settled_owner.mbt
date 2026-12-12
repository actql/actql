///|
/// The exact Ready Run and immutable execution-owner row matched to the
/// original live physical claim. The physical Host separately checks the
/// settled execution and the actual current lease.
struct ClientLocalNodeValuesSettledOwner {
  owner : ClientJournalPhysicalExactRow?
  run : ClientJournalPhysicalRow
  submission : ClientJournalPhysicalRow
  advance : Bool
}

///|
pub fn ClientLocalNodeValuesStartStep::accept_debug_boundary(
  step : Self,
  previous : ClientCombinedDebugTaskBoundary?,
  boundary : ClientCombinedDebugTaskBoundary,
) -> Bool {
  let initial_revision = step.before.revision + 1L
  let prior = boundary.replacement.original.row
  let (revision, body) = match previous {
    Some(previous) => (previous.replacement.revision, previous.replacement.body)
    None => (initial_revision, step.body)
  }
  step.physical &&
  boundary.start_revision.to_int64() == initial_revision &&
  prior.key == step.before.key &&
  prior.revision == revision &&
  prior.body == body &&
  boundary.replacement.revision == revision + 1L
}

///|
pub fn[E] read_client_local_node_values_settled_owner(
  step : ClientLocalNodeValuesStartStep,
  receipt : ClientLocalNodeValuesExecutionOwnerReceipt,
  current : ClientSavedSubmissionSnapshot,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  custody_lost : E,
  waiting_stop~ : ((ClientJournalPhysicalRow) -> Bool)? = None,
  debug_boundary~ : ClientCombinedDebugTaskBoundary? = None,
  fund_run~ : ((ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])? = None,
  fund_encode~ : ((Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ])? = None,
) -> Result[ClientLocalNodeValuesSettledOwner, E] {
  let original = step.pending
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
  let (claimed_revision, claimed_body) = match debug_boundary {
    None => (step.before.revision + 1L, step.body)
    Some(boundary) => {
      guard boundary.start_revision.to_int64() == step.before.revision + 1L &&
        boundary.replacement.original.row.key == step.before.key else {
        return Err(custody_lost)
      }
      (boundary.replacement.revision, boundary.replacement.body)
    }
  }
  let observed_revision = if waiting_stop is Some(matches) {
    guard original.companion is Effect(_) &&
      debug_boundary is None &&
      claimed_revision < 2147483647L &&
      matches(run) else {
      return Err(custody_lost)
    }
    claimed_revision + 1L
  } else if run.body == claimed_body {
    claimed_revision
  } else {
    guard current.inspection is Some(inspection) &&
      inspection.cancellation_head is Some(head) &&
      head.observed_revision == claimed_revision + 1L &&
      fund_run is Some(decode) &&
      fund_encode is Some(encode) &&
      decode_client_run_journal_row_with_observation_originals(
        claimed_body,
        before_construction=Some(decode),
      )
      is Ok((prior, policy, observation)) &&
      prior.cancellation_head is None &&
      client_run_journal_row_body(
        { ..prior, cancellation_head: Some(head), debug_park: None, },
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
  // The waiting Write already advanced the Run and pinned this exact
  // revision in the checkpoint locator. Record cleanup on the submitted
  // row under all three guards without invalidating that locator.
  let advance = if waiting_stop is Some(_) {
    guard run.revision == observed_revision else { return Err(custody_lost) }
    false
  } else {
    let fresh = run.revision == observed_revision && !already_stopped
    if !fresh && !(already_stopped && run.revision == observed_revision + 1L) {
      return Err(custody_lost)
    }
    fresh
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
        owner: Some({ namespace_name: target.namespace_name, row, }),
      })
    Err(issue) => Err(issue)
    _ => Err(custody_lost)
  }
}

///|
/// A resumed Effect owns its cleanup through the original Checkpoint claim
/// on the Run itself. The Host supplies this only after the exact dispatch
/// receiver has returned its resources.
pub fn prepare_client_resumed_effect_stop(
  original : ClientEffectClosedOriginal,
  snapshot : ClientSavedSubmissionSnapshot,
  intent_id : String,
  claim : @checkpoint.ResumeClaim,
  binding : @checkpoint.ResumeBinding,
) -> Result[ClientLocalNodeValuesSettledOwner?, ClientSavedRunStateUpdateIssue] {
  guard original.companion &&
    original.current is Some((row, _)) &&
    snapshot.run is Some(run) &&
    run.key == row.key &&
    run.revision == row.revision &&
    run.body == row.body else {
    return Err(OriginalUnavailable)
  }
  let checkpoint = original.checkpoint
  guard checkpoint.binding == binding &&
    checkpoint.resume_intent_id == Some(intent_id) &&
    checkpoint.resume_intent is Some(intent) &&
    intent.claimant == claim.claimant &&
    intent.generation == claim.generation else {
    return Err(OriginalUnavailable)
  }
  if intent.state != @checkpoint.ResumeCompleted {
    return Ok(None)
  }
  guard checkpoint.state.status is (Succeeded | Failed | NeedsReconciliation) else {
    return Err(OriginalUnavailable)
  }
  client_run_state_storage_retained_control(snapshot).map(control => {
    Some({
      run,
      submission: snapshot.submission,
      owner: None,
      advance: control != Some((run.revision, true)),
    })
  })
}

///|
/// Observe a recovered direct Model after the Host returns its physical
/// execution and confirms that the same exclusion has replaced the old owner.
pub fn prepare_client_recovered_direct_model_stop(
  saved : ClientLocalSavedRunOriginal,
  owner : ClientJournalPhysicalRow,
  prior_stopped : (ClientLocalExecutionOwnerOriginal) -> Bool,
  at : String,
  result_names : Array[String],
  fund : (Int64, Int64) -> Bool,
  unresolved~ : Bool = false,
) -> Result[ClientRunStateStorageUpdate, ClientSavedRunStateUpdateIssue] {
  guard saved.can_observe_recovered_local_stop() is Ok(true) else {
    return Err(OriginalUnavailable)
  }
  let (_, run) = saved.run()
  let outcome : @publication.RunOutcomeStatus? = if unresolved {
    None
  } else if run.cancellation_requested() {
    Some(Cancelled)
  } else {
    Some(Failed)
  }
  prepare_client_recovered_execution_stop(
    saved,
    owner,
    prior_stopped,
    at,
    result_names,
    outcome,
    if outcome is Some(Failed) {
      Some("The Model response violated its execution contract.")
    } else {
      None
    },
    fund,
  )
}

///|
/// A successor lease can confirm a stopped ordinary local computation.
/// Model, Source, and Effect continuations require their own original owners.
pub fn prepare_client_recovered_values_stop(
  saved : ClientLocalSavedRunOriginal,
  owner : ClientJournalPhysicalRow,
  prior_stopped : (ClientLocalExecutionOwnerOriginal) -> Bool,
  at : String,
  result_names : Array[String],
  fund : (Int64, Int64) -> Bool,
) -> Result[ClientRunStateStorageUpdate, ClientSavedRunStateUpdateIssue] {
  let (_, run) = saved.run()
  guard run.task_materials_cid is None &&
    run.effect_material_originals is None &&
    saved.support() is None &&
    saved.can_observe_recovered_local_stop() is Ok(true) else {
    return Err(OriginalUnavailable)
  }
  // The old lease's end proves execution stopped. It supplies no receipt
  // of an acknowledged cancellation.
  prepare_client_recovered_execution_stop(
    saved,
    owner,
    prior_stopped,
    at,
    result_names,
    Some(Failed),
    None,
    fund,
  )
}

///|
fn prepare_client_recovered_execution_stop(
  saved : ClientLocalSavedRunOriginal,
  owner : ClientJournalPhysicalRow,
  prior_stopped : (ClientLocalExecutionOwnerOriginal) -> Bool,
  at : String,
  result_names : Array[String],
  outcome : @publication.RunOutcomeStatus?,
  failure_message : String?,
  fund : (Int64, Int64) -> Bool,
) -> Result[ClientRunStateStorageUpdate, ClientSavedRunStateUpdateIssue] {
  let (row, run) = saved.run()
  let (snapshot, _, _) = saved.originals()
  let (point, _) = client_local_node_values_execution_owner_point(run.request)
  guard admit_client_local_node_values_execution_owner_receipt(
      run.request,
      run.definition,
      owner,
    )
    is Ok(receipt) &&
    prior_stopped(client_local_node_values_execution_owner_original(receipt)) &&
    @publication.run_definition_run_id(run.definition) is Ok(run_id) &&
    @publication.issue_effect_free_unpublished_run_state_wire(
      run_id,
      at,
      result_names,
      true,
      false,
      65536,
      8192,
      64,
      observed_terminal_outcome=outcome,
      execution_unknown=outcome is None,
      failure_message~,
    )
    is Ok(wire) else {
    return Err(OriginalUnavailable)
  }
  let stopped : ClientLocalNodeValuesSettledOwner = {
    run: row,
    submission: snapshot.submission,
    owner: Some({ namespace_name: point.namespace_name, row: owner, }),
    advance: true,
  }
  prepare_client_run_state_storage_stop(snapshot, stopped, None, wire, fund)
}
