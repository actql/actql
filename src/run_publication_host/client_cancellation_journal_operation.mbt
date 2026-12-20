///|
/// Facts projected by the same original Run validator, not current permission.
pub(all) struct ClientCancellationRunOperationFacts {
  request : ClientRequestIdentity
  definition : @publication.PublicationContract
  revision : Int64
  cancellation_requested : Bool
  publication_binding : String?
}

///|
pub(all) enum ClientCancellationJournalOperationIssue[E] {
  Observation(E)
  CustodyLost
  Encoding
  CapacityExceeded
  AuthorizationDenied
  ChangedIntent
  Identity(ClientCancellationIdentityIssue)
  Operation(ClientCancellationOperationIssue)
}

///|
/// A bounded write candidate, retained by the caller's existing transaction or
/// prepared-output Owner. Neither this plan nor its rows acknowledge a write.
struct ClientCancellationJournalAppend[R] {
  run : R
  record : ClientCancellationJournalEncoding
  key : String
  issued : Int32
  issued_revision : Int64
}

///|
pub(all) enum ClientCancellationJournalAppendPlan[R] {
  RetainedCancellation(ClientCancellationJournalEncoding)
  AppendCancellation(ClientCancellationJournalAppend[R])
}

///|
pub(all) enum ClientCancellationJournalLookup {
  UnresolvedCancellationHistory
  OriginalCancellation(ClientCancellationJournalEncoding)
}

///|
// These ports remain inside the original current/fenced physical transaction.
// census is the complete Common inventory over that same reader; retained
// invokes the backend's full original Run/nested metadata validation. No
// caller-supplied scope or row digest replaces either observation.
fn[R, E] cancellation_journal_operation_originals(
  request : ClientRequestIdentity,
  namespace_id : String,
  cancel_id : String,
  expected_revision : Int32,
  census : () -> Result[(Int32, Int64), E],
  retained : () -> Result[R?, E],
  facts : (R) -> ClientCancellationRunOperationFacts,
  read_original : (String) -> Result[ClientCancellationJournalEncoding?, E],
) -> Result[
  (
    R,
    ClientCancellationRunOperationFacts,
    ClientCancellationIdentity,
    String,
    ClientCancellationJournalEncoding?,
    Int32,
    Int64,
  ),
  ClientCancellationJournalOperationIssue[E],
] {
  let (issued, issued_revision) = match census() {
    Ok(value) => value
    Err(issue) => return Err(Observation(issue))
  }
  let run = match retained() {
    Ok(Some(value)) => value
    Ok(None) => return Err(CustodyLost)
    Err(issue) => return Err(Observation(issue))
  }
  let original = facts(run)
  if client_request_identity_relation(request, original.request) != SameRequest {
    return Err(CustodyLost)
  }
  let identity = match
    prepare_client_cancellation_identity(
      namespace_id,
      client_request_authority_scope_cid(request),
      cancel_id,
      original.definition,
      expected_revision,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Identity(issue))
  }
  let key = match
    client_cancellation_journal_index(
      namespace_id,
      client_request_authority_scope_cid(request),
      cancel_id,
    ) {
    Some(value) => value
    None => return Err(Encoding)
  }
  let retained_cancellation = match read_original(key) {
    Ok(value) => value
    Err(issue) => return Err(Observation(issue))
  }
  Ok(
    (
      run, original, identity, key, retained_cancellation, issued, issued_revision,
    ),
  )
}

///|
/// Reuse the existing cancellation decision without writing, refreshing a
/// revision or deriving an old operation's result from today's Run flags.
pub fn[R, E] prepare_client_cancellation_journal_append(
  request : ClientRequestIdentity,
  namespace_id : String,
  cancel_id : String,
  expected_revision : Int32,
  max_records : Int32,
  publication_binding : String?,
  census : () -> Result[(Int32, Int64), E],
  retained : () -> Result[R?, E],
  facts : (R) -> ClientCancellationRunOperationFacts,
  read_original : (String) -> Result[ClientCancellationJournalEncoding?, E],
  observe_terminal : (R) -> Result[Bool, E],
  current : () -> Bool,
) -> Result[
  ClientCancellationJournalAppendPlan[R],
  ClientCancellationJournalOperationIssue[E],
] {
  let (run, original_run, identity, key, original, issued, issued_revision) = match
    cancellation_journal_operation_originals(
      request, namespace_id, cancel_id, expected_revision, census, retained, facts,
      read_original,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if original is None && original_run.publication_binding != publication_binding {
    return Err(ChangedIntent)
  }
  // The physical publication observer is called only for a new operation,
  // while the same original Store/Run binding is still held by the caller.
  let terminal = if original is Some(_) {
    false
  } else {
    match observe_terminal(run) {
      Ok(value) => value
      Err(issue) => return Err(Observation(issue))
    }
  }
  if original_run.revision > 2147483647L {
    return Err(CapacityExceeded)
  }
  let action = match
    prepare_client_cancellation_operation(
      identity,
      original.map(value => value.identity),
      original_run.definition,
      original_run.revision.to_int(),
      true,
      terminal,
      original_run.cancellation_requested,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Operation(issue))
  }
  if !current() {
    return Err(AuthorizationDenied)
  }
  match action {
    ReplayOriginalCancellation => Ok(RetainedCancellation(original.unwrap()))
    RecordCancellation(action) => {
      if issued >= max_records {
        return Err(CapacityExceeded)
      }
      let record : ClientCancellationJournalEncoding = {
        namespace_id,
        cancel_id,
        expected_revision,
        request,
        definition: original_run.definition,
        identity,
        action,
        observed_revision: original_run.revision +
        (if action == AcceptCancellation { 1L } else { 0L }),
      }
      Ok(AppendCancellation({ run, record, key, issued, issued_revision, }))
    }
  }
}

///|
pub fn[R] client_cancellation_append_original(
  plan : ClientCancellationJournalAppend[R],
) -> R {
  plan.run
}

///|
pub fn[R] client_cancellation_append_record(
  plan : ClientCancellationJournalAppend[R],
) -> ClientCancellationJournalEncoding {
  plan.record
}

///|
/// Project the same immutable append planned for the Run CAS. Replays and
/// observations of a prior cancellation or terminal Run cannot issue a head.
pub fn[R] client_cancellation_append_accepted_head(
  plan : ClientCancellationJournalAppend[R],
) -> ClientAcceptedCancellationHead? {
  match plan.record.action {
    AcceptCancellation =>
      Some({
        record_key: plan.key,
        observed_revision: plan.record.observed_revision,
      })
    AlreadyRequested | AlreadyTerminal => None
  }
}

///|
/// Produce exact existing row/witness/CAS DATA. The caller still owns the
/// actual Run update, all atomic writes, COMMIT/Unknown and current checks.
pub fn[R] client_cancellation_append_rows(
  plan : ClientCancellationJournalAppend[R],
) -> (String, Bytes, Bytes, Int64, Bytes)? {
  client_cancellation_journal_row_body(plan.record).map(body => {
    (
      plan.key,
      body,
      @utf8.encode(@sha.hex(body)),
      plan.issued_revision,
      @utf8.encode((plan.issued + 1).to_string()),
    )
  })
}

///|
/// The append selected this exact physical row under the same Write.
pub fn client_cancellation_append_saved_physical_mutations(
  plan : ClientCancellationJournalAppend[ClientLocalSavedRunOriginal],
  fund_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
  checkpoint~ : String? = None,
) -> Result[Array[ClientJournalPhysicalMutation], ClientJournalEncodingIssue] {
  let saved = plan.run
  let (row, run) = saved.run()
  cancellation_append_physical_mutations(
    plan,
    row,
    {
      ..run,
      checkpoint: checkpoint.map_or(run.checkpoint, value => Some(value)),
    },
    Some(saved.run_policy_wire),
    Some(saved.run_observation_wire),
    fund_encode,
    companion=saved.checkpoint_companion,
  )
}

///|
/// Return the exact address for a cancellation that needs a resume settlement.
/// The address neither claims the continuation nor permits physical work.
pub fn client_cancellation_pending_effect_target(
  saved : ClientLocalSavedRunOriginal,
  action : ClientRunCancellationAction,
) -> (String, String, String, String)? {
  guard action == AcceptCancellation &&
    saved.cancellable_checkpoint is Some(checkpoint) &&
    checkpoint.artifact.checkpoint.kind == @checkpoint.EffectSet &&
    checkpoint.state.status == @publication.Resuming &&
    checkpoint.resume_intent is Some(intent) &&
    intent.state == @checkpoint.ResumePending &&
    intent.generation == 0L else {
    return None
  }
  let (_, run) = saved.run()
  guard run.publication_binding is Some(store_binding) else { return None }
  Some(
    (
      checkpoint.artifact.checkpoint.checkpoint_id,
      checkpoint.artifact.checkpoint_cid,
      @publication.publication_contract_identity(run.definition),
      store_binding,
    ),
  )
}

///|
/// Confirm the persisted pause under the same accepted cancellation Write.
/// An approved Target with no resume claim can also exit inside this Write.
pub fn client_cancel_paused_checkpoint(
  saved : ClientLocalSavedRunOriginal,
  action : ClientRunCancellationAction,
  cancellation_intent_cid : () -> String,
  at : String,
  model_stop_confirmed : () -> Bool,
) -> Result[
  (String, ClientJournalPhysicalExactRow?, Bool)?,
  ClientJournalEncodingIssue,
] {
  guard action == AcceptCancellation &&
    saved.cancellable_checkpoint is Some(checkpoint) else {
    return Ok(None)
  }
  guard client_cancel_paused_checkpoint_record(
      checkpoint,
      cancellation_intent_cid,
      () => at,
      model_stop_confirmed,
    )
    is Ok(next) else {
    return Err(Encoding)
  }
  guard next is Some(exited) else { return Ok(None) }
  if checkpoint.is_pending_target_resume() {
    return client_checkpoint_journal_row_body(exited)
      .map_err(_ => ClientJournalEncodingIssue::Encoding)
      .map(body => {
        Some((body, None, source_read_identity_matches(checkpoint.artifact)))
      })
  }
  let (row, run) = saved.run()
  guard client_waiting_checkpoint_indexes(
      run.request,
      run.definition,
      checkpoint.artifact,
      row.revision,
      checkpoint.updated_at,
    )
    is Ok((_, pending)) else {
    return Err(Encoding)
  }
  let body = if checkpoint.artifact.checkpoint.kind == @checkpoint.EffectSet {
    client_checkpoint_journal_companion_row_body(exited)
  } else {
    client_checkpoint_journal_row_body(exited)
  }
  guard body is Ok(checkpoint_body) else { return Err(Encoding) }
  Ok(
    Some(
      (
        checkpoint_body,
        Some({
          namespace_name: pending.target.namespace_name,
          row: {
            key: pending.target.key,
            revision: pending.successor_revision(),
            body: pending.body,
          },
        }),
        checkpoint.artifact.checkpoint.kind
        is (@checkpoint.ModelInvocation | @checkpoint.EffectSet) ||
        source_read_identity_matches(checkpoint.artifact),
      ),
    ),
  )
}

///|
/// The typed paused exit used inside an accepted cancellation Write. Only an
/// unanswered review or an unclaimed Target can stop without provider work.
pub fn client_cancel_paused_checkpoint_record(
  checkpoint : ClientCheckpointJournalRecord,
  cancellation_intent_cid : () -> String,
  clock : () -> String,
  model_stop_confirmed : () -> Bool,
) -> Result[ClientCheckpointJournalRecord?, ClientJournalEncodingIssue] {
  let pending_target = checkpoint.is_pending_target_resume()
  if !pending_target &&
    !(checkpoint.state.status == @publication.WaitingCheckpoint &&
      checkpoint.resume_intent is None &&
      checkpoint.unknown_effects.is_empty() &&
      checkpoint.effect_ledger.all(entry => entry.state is @effect.Prepared) &&
    (
      checkpoint.artifact.checkpoint.kind != @checkpoint.ModelInvocation ||
      model_stop_confirmed()
    )) {
    return Ok(None)
  }
  let at = clock()
  let limits = client_checkpoint_journal_limits()
  guard @checkpoint.issue_waiting_exit_run_state(
      checkpoint.state.run_id,
      at,
      checkpoint.declared_results,
      [],
      limits,
    )
    is Ok(wire) &&
    @checkpoint.admit_run_state_wire(wire, limits) is Ok(state) else {
    return Err(Encoding)
  }
  let exited = { ..checkpoint, state, updated_at: at, }
  if pending_target && checkpoint.resume_intent is Some(intent) {
    guard @values.timestamp_epoch_milliseconds(at) is Some(stopped_at) &&
      stopped_at > 0L else {
      return Err(Encoding)
    }
    // The accepted cancellation fences the unclaimed intent in this Write.
    return Ok(
      Some({
        ..exited,
        resume_intent: Some({
          state: @checkpoint.ResumeCompleted,
          generation: intent.generation + 1L,
          claimant: cancellation_intent_cid(),
          lease_expires_ms: stopped_at,
        }),
      }),
    )
  }
  Ok(Some(exited))
}

///|
fn[R] cancellation_append_physical_mutations(
  plan : ClientCancellationJournalAppend[R],
  row : ClientJournalPhysicalRow,
  record : ClientRunJournalEncoding,
  policy : String?,
  observation : String?,
  fund_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
  companion~ : Bool = false,
) -> Result[Array[ClientJournalPhysicalMutation], ClientJournalEncodingIssue] {
  let writes : Array[ClientJournalPhysicalMutation] = []
  if client_cancellation_append_accepted_head(plan) is Some(head) {
    let body = match
      client_run_journal_row_body(
        { ..record, cancellation_head: Some(head), debug_park: None, },
        local_run_policy_originals=policy,
        run_observation_originals=observation,
        checkpoint_companion=companion,
        before_construction=Some(fund_encode),
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    writes.push({
      target: { namespace_name: "client_runs", key: row.key, },
      expected_revision: Some(row.revision),
      body,
    })
  }
  guard client_cancellation_append_rows(plan)
    is Some((key, body, witness, issued_revision, issued_body)) else {
    return Err(Encoding)
  }
  writes.push({
    target: { namespace_name: "client_cancellations", key, },
    expected_revision: None,
    body,
  })
  writes.push({
    target: { namespace_name: "client_cancel_originals", key, },
    expected_revision: None,
    body: witness,
  })
  writes.push({
    target: { namespace_name: "client_cancel_custody", key: "issued", },
    expected_revision: Some(issued_revision),
    body: issued_body,
  })
  Ok(writes)
}

///|
/// Read the immutable original only. Missing history is unresolved; it cannot
/// request a new cancellation, observe physical stop or manufacture success.
pub fn[R, E] lookup_client_cancellation_journal_original(
  request : ClientRequestIdentity,
  namespace_id : String,
  cancel_id : String,
  expected_revision : Int32,
  census : () -> Result[(Int32, Int64), E],
  retained : () -> Result[R?, E],
  facts : (R) -> ClientCancellationRunOperationFacts,
  read_original : (String) -> Result[ClientCancellationJournalEncoding?, E],
  current : () -> Bool,
) -> Result[
  ClientCancellationJournalLookup,
  ClientCancellationJournalOperationIssue[E],
] {
  let (_, _, identity, _, original, _, _) = match
    cancellation_journal_operation_originals(
      request, namespace_id, cancel_id, expected_revision, census, retained, facts,
      read_original,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if !current() {
    return Err(AuthorizationDenied)
  }
  match original {
    None => Ok(UnresolvedCancellationHistory)
    Some(value) =>
      match client_cancellation_identity_relation(identity, value.identity) {
        SameOperation => Ok(OriginalCancellation(value))
        ChangedIntent => Err(Operation(ChangedIntent))
        DifferentOperation => Err(Operation(DifferentOperation))
      }
  }
}
