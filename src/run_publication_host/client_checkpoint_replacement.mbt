///|
pub(all) enum ClientCheckpointReplacementIssue {
  ReplacementOriginalChanged
  ReplacementLeaseEnded
  ReplacementCapacityExceeded
  ReplacementWaiting(ClientWaitingCheckpointRecordIssue)
  ReplacementEffect(ClientEffectWaitingStepIssue)
}

///|
/// A candidate owns the original rows and the complete replacement plan.
/// The previous Checkpoint wire is kept by its original Run.
pub struct ClientCheckpointReplacement {
  priv plan : ClientJournalPhysicalWritePlan
  priv lease_expires_ms : Int64
  prior_waiting_revision : Int64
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
  model_lease~ : ClientModelResumeLease? = None,
  next_binding~ : @checkpoint.ResumeBinding? = None,
  target_capture~ : (
    ClientEffectCaptureOriginal,
    FixedArray[ClientEffectDispatchClaim],
  )? = None,
  source_review? : String,
  source_update~ : ClientSourceReviewProgressUpdate?,
) -> Result[ClientCheckpointReplacement, ClientCheckpointReplacementIssue] {
  let (original_run, policy, observation) = match
    decode_client_run_journal_row_with_observation_originals(
      before.body,
      before_construction=Some(before_decode),
    ) {
    Ok(value) => value
    Err(_) => return Err(ReplacementOriginalChanged)
  }
  let run = match source_update {
    None => original_run
    Some(update) => {
      guard (
          (
            next.checkpoint.kind is @checkpoint.ReadAccess &&
            is_source_read_checkpoint_id(next.checkpoint.checkpoint_id)
          ) ||
          (
            next.checkpoint.kind is @checkpoint.ModelInvocation &&
            update.approved is Some(_)
          )
        ) &&
        target_capture is None &&
        original_run.source_progress is Some(wire) &&
        update.matches_before(wire) else {
        return Err(ReplacementOriginalChanged)
      }
      { ..original_run, source_progress: Some(update.wire), }
    }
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
        waiting_revision,
        state: ActiveCheckpointLocator,
      },
    ) &&
    client_request_identity_relation(request, run.request) == SameRequest &&
    waiting_revision < before.revision &&
    checkpoint_id != next.checkpoint.checkpoint_id else {
    return Err(ReplacementOriginalChanged)
  }
  if !fund(wire.length() * 3, 4096, 64) {
    return Err(ReplacementCapacityExceeded)
  }
  guard decode_client_checkpoint_journal_row_and_approval(
      wire,
      run.definition,
      client_effect_ledger_wire_limits(),
    )
    is Ok((previous, approval)) &&
    previous.artifact.checkpoint.checkpoint_id == checkpoint_id &&
    previous.artifact.checkpoint_cid == checkpoint_cid &&
    client_checkpoint_locator_body(
      run.request,
      previous.artifact,
      waiting_revision,
    ) ==
    Ok(locator.body) &&
    previous.state.status == @publication.Resuming &&
    previous.binding == binding &&
    model_lease.map_or(true, lease => lease.binding == previous.binding) &&
    !previous.settlement_only &&
    previous.unknown_effects.is_empty() &&
    previous.resume_intent is Some(intent) else {
    return Err(ReplacementOriginalChanged)
  }
  let authorized = match model_lease {
    None => {
      let source = source_read_identity_matches(previous.artifact)
      let source_entered = source &&
        previous.source_read_entered_generation == Some(claim.generation) &&
        approval
        .map(decision => @checkpoint.resumed_approval_current(decision, at))
        .unwrap_or(false)
      let source_archived = source &&
        previous.source_read_entered_generation is None &&
        (
          next.checkpoint.kind == @checkpoint.ReadAccess ||
          next.checkpoint.kind == @checkpoint.ModelInvocation
        ) &&
        source_update is Some(update) &&
        update.retains_pending_answer(previous.artifact) &&
        approval
        .map(decision => @checkpoint.resumed_approval_current(decision, at))
        .unwrap_or(false)
      @checkpoint.decide_resume_fence(intent, claim, now_ms) ==
      @checkpoint.FenceCurrent &&
      (!source || source_entered || source_archived) &&
      (
        next_binding is None ||
        (
          (source_entered || source_archived) &&
          next.checkpoint.kind == @checkpoint.ModelInvocation
        )
      )
    }
    Some(lease) =>
      claim == lease.claim &&
      (
        next.checkpoint.kind == @checkpoint.ModelInvocation ||
        (
          next.checkpoint.kind == @checkpoint.EffectSet &&
          target_capture is Some(_)
        )
      ) &&
      approval is Some(approval) &&
      lease.matches_current_claim(
        previous,
        approval,
        previous.artifact.checkpoint.required_artifact_cid,
        now_ms,
      )
  }
  if !authorized {
    return Err(ReplacementLeaseEnded)
  }
  let lease_expires_ms = model_lease.map_or(intent.lease_expires_ms, lease => {
    intent.lease_expires_ms.min(lease.grant_expires_ms)
  })
  let lease_expires_ms = match approval.bind(value => value.expires_at) {
    Some(expires) => {
      guard @values.timestamp_epoch_milliseconds(expires) is Some(deadline) else {
        return Err(ReplacementOriginalChanged)
      }
      lease_expires_ms.min(deadline)
    }
    None => lease_expires_ms
  }
  if now_ms >= lease_expires_ms {
    return Err(ReplacementLeaseEnded)
  }
  let (archived_locator, archive_row) = match
    prepare_client_checkpoint_archive(
      locator,
      run.request,
      previous.artifact,
      waiting_revision,
      wire,
      fund,
    ) {
    Ok(archive) => archive
    Err(CheckpointLocatorCapacityExceeded) =>
      return Err(ReplacementCapacityExceeded)
    Err(InvalidCheckpointLocator) => return Err(ReplacementOriginalChanged)
  }
  if target_capture is Some((capture, claims)) {
    guard (
        (
          previous.artifact.checkpoint.kind == @checkpoint.ReadAccess &&
          next_binding is None
        ) ||
        (
          previous.artifact.checkpoint.kind == @checkpoint.ModelInvocation &&
          model_lease is Some(_) &&
          capture.model_effect_packet_wire is Some(_) &&
          run.effect_material_originals == capture.model_effect_packet_wire &&
          next_binding ==
          Some(
            client_effect_waiting_resume_binding(
              capture.request,
              capture.materials.prepared,
            ),
          )
        )
      ) &&
      approval is Some(decision) &&
      @checkpoint.resumed_approval_current(decision, at) &&
      run.physical_start_claimed &&
      run.dispatch_reserved &&
      client_request_identity_relation(run.request, capture.request) ==
      SameRequest &&
      capture.publication.body == store_binding &&
      @publication.publication_contract_identity(
        capture.materials.run_definition,
      ) ==
      @publication.publication_contract_identity(run.definition) else {
      return Err(ReplacementOriginalChanged)
    }
    if next.checkpoint.kind == @checkpoint.EffectSet {
      let step = match
        stage_claimed_effect_waiting(
          run.request,
          capture.materials,
          before,
          run,
          policy,
          observation,
          next,
          store_binding,
          next_binding.unwrap_or(binding),
          at,
          effect_authorization,
          claims,
          (bytes, nodes, depth, held) => {
            if fund(bytes + held, nodes, depth) {
              Ok(())
            } else {
              Err(CapacityExceeded)
            }
          },
        ) {
        Ok(step) => step
        Err(Encoding(CapacityExceeded)) =>
          return Err(ReplacementCapacityExceeded)
        Err(issue) => return Err(ReplacementEffect(issue))
      }
      let plan = step.write_plan()
      let mutations = Array::from_iter(plan.mutations.iter())
      mutations.push(archived_locator)
      mutations.push(archive_row)
      return Ok({
        plan: {
          ..plan,
          guards: [
            plan.guards[0],
            { namespace_name: "client_checkpoint_id_index", row: locator, },
          ],
          mutations: FixedArray::from_array(mutations),
        },
        lease_expires_ms,
        prior_waiting_revision: waiting_revision,
        next: step.record,
      })
    }
    let subject_current = if is_source_read_checkpoint_id(
        next.checkpoint.checkpoint_id,
      ) {
      let limits = client_checkpoint_journal_limits()
      guard source_review is Some(review) &&
        effect_authorization is Some(authorization) &&
        @scalar.admit_utf8_length(review, limits.max_wire_bytes) is Ok(bytes) else {
        return Err(ReplacementOriginalChanged)
      }
      if !fund(4 * bytes, bytes.min(limits.max_nodes), limits.max_depth) {
        return Err(ReplacementCapacityExceeded)
      }
      matches_client_effect_source_read_review(
        run.request,
        capture.materials,
        next,
        authorization,
        review,
      )
    } else {
      validate_client_effect_checkpoint_subject(
        capture.materials.allowed,
        run.definition,
        next,
      )
      is Ok(_)
    }
    guard claims.is_empty() &&
      next.checkpoint.kind == @checkpoint.ReadAccess &&
      next.checkpoint.phase == @checkpoint.Preflight &&
      subject_current &&
      validate_client_effect_checkpoint_lifetime(
        capture.materials.allowed,
        run.definition,
        next,
      )
      is Ok(_) else {
      return Err(ReplacementOriginalChanged)
    }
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
      next_binding.unwrap_or(binding),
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
  guard client_waiting_checkpoint_indexes(
      run.request,
      run.definition,
      next,
      before.revision + 1L,
      at,
    )
    is Ok((next_locator, pending)) else {
    return Err(ReplacementOriginalChanged)
  }
  let mutations : Array[ClientJournalPhysicalMutation] = [
    archived_locator,
    archive_row,
    {
      target: { namespace_name: "client_runs", key: before.key, },
      expected_revision: Some(before.revision),
      body,
    },
    {
      target: {
        namespace_name: "client_checkpoint_id_index",
        key: next_locator.key,
      },
      expected_revision: None,
      body: next_locator.body,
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
      exact_replacement: None,
    },
    lease_expires_ms,
    prior_waiting_revision: waiting_revision,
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
