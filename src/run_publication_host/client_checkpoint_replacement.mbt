///|
pub(all) enum ClientCheckpointReplacementIssue {
  ReplacementOriginalChanged
  ReplacementLeaseEnded
  ReplacementCapacityExceeded
  ReplacementWaiting(ClientWaitingCheckpointRecordIssue)
}

///|
/// A candidate owns the original rows and the complete replacement plan.
/// The previous Checkpoint's bytes are kept in its original ID row.
pub struct ClientCheckpointReplacement {
  priv plan : ClientJournalPhysicalWritePlan
  priv lease_expires_ms : Int64
  next : ClientCheckpointJournalRecord
}

///|
/// Measure and stage the archive before offering a Write. The caller supplies
/// the installed Store's exact Run and ID rows from the same original Read.
pub fn prepare_client_checkpoint_replacement(
  before : ClientJournalPhysicalRow,
  locator : ClientJournalPhysicalRow,
  claim : @checkpoint.ResumeClaim,
  binding : @checkpoint.ResumeBinding,
  store_binding : String,
  now_ms : Int64,
  next : @checkpoint.SealedCheckpoint,
  at : String,
  fund : (Int32, Int32, Int32) -> Bool,
  before_decode : (ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  effect_authorization~ : ClientEffectCheckpointAuthorization? = None,
) -> Result[ClientCheckpointReplacement, ClientCheckpointReplacementIssue] {
  let (run, policy, observation) = match
    decode_client_run_journal_row_with_observation_originals(
      before.body,
      before_construction=Some(before_decode),
    ) {
    Ok(value) => value
    Err(_) => return Err(ReplacementOriginalChanged)
  }
  if !fund(locator.body.length(), 16, 4) {
    return Err(ReplacementCapacityExceeded)
  }
  guard before.key == client_request_scope_cid(run.request) &&
    before.revision >= 0L &&
    before.revision < 9223372036854775807L &&
    run.publication_binding == Some(store_binding) &&
    !run.cancellation_requested() &&
    run.checkpoint is Some(wire) &&
    decode_client_checkpoint_locator(locator)
    is Ok(
      {
        request,
        checkpoint_id,
        checkpoint_cid,
        state: ActiveCheckpointLocator,
      },
    ) &&
    client_request_identity_relation(request, run.request) == SameRequest &&
    checkpoint_id != next.checkpoint.checkpoint_id else {
    return Err(ReplacementOriginalChanged)
  }
  if !fund(wire.length() * 3, 4096, 64) {
    return Err(ReplacementCapacityExceeded)
  }
  guard decode_client_checkpoint_journal_row(
      wire,
      run.definition,
      client_effect_ledger_wire_limits(),
    )
    is Ok(previous) &&
    previous.artifact.checkpoint.checkpoint_id == checkpoint_id &&
    previous.artifact.checkpoint_cid == checkpoint_cid &&
    client_checkpoint_locator_body(run.request, previous.artifact) ==
    Ok(locator.body) &&
    previous.state.status == @publication.Resuming &&
    previous.binding == binding &&
    !previous.settlement_only &&
    previous.unknown_effects.is_empty() &&
    previous.resume_intent is Some(intent) else {
    return Err(ReplacementOriginalChanged)
  }
  if @checkpoint.decide_resume_fence(intent, claim, now_ms) !=
    @checkpoint.FenceCurrent {
    return Err(ReplacementLeaseEnded)
  }
  let archive = match
    encode_client_checkpoint_locator(
      run.request,
      previous.artifact,
      ArchivedCheckpointLocator(wire),
      fund=Some(fund),
    ) {
    Ok(body) => body
    Err(CheckpointLocatorCapacityExceeded) =>
      return Err(ReplacementCapacityExceeded)
    Err(InvalidCheckpointLocator) => return Err(ReplacementOriginalChanged)
  }
  let limits = client_effect_ledger_wire_limits()
  if !fund(limits.max_wire_bytes, limits.max_nodes, limits.max_depth) {
    return Err(ReplacementCapacityExceeded)
  }
  let (waiting, waiting_wire) = match
    stage_client_waiting_checkpoint_record(
      run.definition,
      next,
      previous.declared_results,
      [],
      binding,
      at,
      limits,
      effect_authorization~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(ReplacementWaiting(issue))
  }
  let body = match
    client_run_journal_row_body(
      { ..run, checkpoint: Some(waiting_wire), },
      local_run_policy_originals=policy,
      run_observation_originals=observation,
      measure_construction=true,
      before_construction=Some((bytes, nodes, depth) => {
        if fund(bytes, nodes, depth) {
          Ok(())
        } else {
          Err(CapacityExceeded)
        }
      }),
    ) {
    Ok(body) if body.length() <= CLIENT_RUN_JOURNAL_BODY_BYTES => body
    Ok(_) | Err(CapacityExceeded) => return Err(ReplacementCapacityExceeded)
    Err(_) => return Err(ReplacementOriginalChanged)
  }
  let authority = client_request_authority_scope_cid(request)
  guard client_checkpoint_locator_body(run.request, next) is Ok(next_locator) &&
    client_checkpoint_pending_run_targets(run.request, run.definition, next)
    is Some(targets) &&
    client_checkpoint_pending_insert(authority, at, next, targets)
    is Ok(pending) else {
    return Err(ReplacementOriginalChanged)
  }
  let mutations : Array[ClientJournalPhysicalMutation] = [
    {
      target: {
        namespace_name: "client_checkpoint_id_index",
        key: locator.key,
      },
      expected_revision: Some(locator.revision),
      body: archive,
    },
    {
      target: { namespace_name: "client_runs", key: before.key, },
      expected_revision: Some(before.revision),
      body,
    },
    {
      target: {
        namespace_name: "client_checkpoint_id_index",
        key: client_checkpoint_locator_key(
          authority,
          next.checkpoint.checkpoint_id,
        ),
      },
      expected_revision: None,
      body: next_locator,
    },
    pending,
  ]
  if next.checkpoint.kind == @checkpoint.EffectSet {
    guard client_effect_ledger_base_witness(
        run.request,
        run.definition,
        waiting,
      )
      is Some(witness) else {
      return Err(ReplacementOriginalChanged)
    }
    mutations.push({
      target: { namespace_name: "client_effect_custody", key: before.key, },
      expected_revision: None,
      body: witness,
    })
  }
  Ok({
    plan: {
      guards: [
        { namespace_name: "client_runs", row: before, },
        { namespace_name: "client_checkpoint_id_index", row: locator, },
      ],
      mutations: FixedArray::from_array(mutations),
    },
    lease_expires_ms: intent.lease_expires_ms,
    next: waiting,
  })
}

///|
/// A delay before the Write may end the original lease. The physical Write
/// compares the two original rows even when the lease still permits staging.
pub fn ClientCheckpointReplacement::write_plan(
  self : Self,
  now_ms : Int64,
) -> Result[ClientJournalPhysicalWritePlan, ClientCheckpointReplacementIssue] {
  if now_ms >= 0L && now_ms < self.lease_expires_ms {
    Ok(self.plan)
  } else {
    Err(ReplacementLeaseEnded)
  }
}
