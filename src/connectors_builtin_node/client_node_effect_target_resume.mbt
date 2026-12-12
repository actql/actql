///|
pub struct ClientNodeTargetReadResume {
  input : ClientNodeEffectResumeAdmissionInput
  original : @publication_host.ClientEffectResumeSubmission
  continuation : String
  priv admission : @publication_host.ClientEffectResumeAdmission
  priv points : @publication_host.ClientJournalPointSelection
}

///|
pub(all) struct ClientNodeTargetCheckpointReplacement {
  opened : ClientNodeTargetReadResume?
  model : ClientNodeModelEffectReplacement?
  capture : @publication_host.ClientEffectCaptureOriginal
}

///|
fn read_node_closed_target_checkpoint(
  loan : @node_sqlite.SqliteRecordLoan,
  target : ClientNodeCheckpointResumeTarget,
  binding : @publication_host.ClientEffectWaitingBinding,
  access : ClientNodeEffectJournalAccess,
  selected? : @publication_host.ClientJournalPointSelection,
) -> Result[
  @publication_host.ClientEffectClosedOriginal?,
  ClientNodeEffectResolutionIssue,
] {
  read_node_closed_target_by_locator(
    loan,
    target.scope,
    target.checkpoint_id,
    target.run_definition_cid,
    binding,
    access,
    selected?,
  ).bind(closed => {
    if closed.checkpoint.artifact.checkpoint_cid != target.checkpoint_cid {
      Err(Changed)
    } else {
      Ok(Some(closed))
    }
  })
}

///|
fn read_node_closed_target_by_locator(
  loan : @node_sqlite.SqliteRecordLoan,
  scope : ClientNodeEffectCheckpointScope,
  checkpoint_id : String,
  run_definition_cid : String,
  binding : @publication_host.ClientEffectWaitingBinding,
  access : ClientNodeEffectJournalAccess,
  selected? : @publication_host.ClientJournalPointSelection,
) -> Result[
  @publication_host.ClientEffectClosedOriginal,
  ClientNodeEffectResolutionIssue,
] {
  read_node_configured_checkpoint_from_loan(
    loan,
    scope,
    checkpoint_id,
    access,
    binding,
    false,
    selected?,
  ).bind(value => {
    guard value is Some(TargetReadReview(ClosedEffect(closed))) &&
      closed.checkpoint.artifact.checkpoint.subject
      is @checkpoint.RunUnit(run_definition_cid=actual, ..) &&
      actual == run_definition_cid else {
      return Err(Changed)
    }
    Ok(closed)
  })
}

///|
fn read_node_target_continuation(
  rows : @node_journal.ReadRows,
  checkpoint : @checkpoint.SealedCheckpoint,
  storage : ClientNodeModelEvidenceStorage,
) -> Result[String, ClientNodeEffectResolutionIssue] {
  let cid = checkpoint.checkpoint_cid
  let original_cid = checkpoint.checkpoint.continuation_state_cid
  guard @publication.private_evidence_aad("continuation_record", original_cid)
    is Some(aad) &&
    read_node_private_evidence_bytes(
      rows,
      effect_checkpoint_continuation_key(cid),
      effect_checkpoint_continuation_reservation(cid),
      aad,
      storage,
      storage.fund,
    )
    is Ok(Some(bytes)) else {
    return Err(Changed)
  }
  decode_node_target_continuation(bytes, original_cid)
}

///|
fn decode_node_target_continuation(
  bytes : Bytes,
  original_cid : String,
) -> Result[String, ClientNodeEffectResolutionIssue] {
  if "sha256:" + @sha.hex(bytes) != original_cid {
    return Err(Changed)
  }
  Ok(@utf8.decode(bytes)) catch {
    _ => Err(Changed)
  }
}

///|
/// Claim only a Target approval on this original Run. No Effect evidence or
/// send witness is required or issued by this operation.
#export_name("clientOpenNodeTargetReadResume")
pub fn client_open_node_target_read_resume(
  journal : @node_journal.Journal,
  target : ClientNodeCheckpointResumeTarget,
  claimant : String,
  lease_ms : Int64,
  binding : @checkpoint.ResumeBinding,
  access : ClientNodeEffectJournalAccess,
  fund_submission : ClientNodeJournalDecodeFunding,
  storage : ClientNodeModelEvidenceStorage,
  clock : () -> Int64,
) -> Result[ClientNodeTargetReadResume?, ClientNodeEffectResolutionIssue] {
  let mut reserved = None
  let mut failure = None
  let outcome = journal.commit_run_write(
    rows => {
      let sampled_at = clock()
      guard read_node_closed_target_checkpoint(
          rows.record_reader(),
          target,
          @publication_host.ConfiguredMetadata,
          access,
        )
        is Ok(Some(closed)) &&
        closed.pending_approved_target_run() is Some(_) &&
        closed.approval is Some(approval) &&
        @admitted.epoch_milliseconds_timestamp(sampled_at) is Some(at) &&
        @checkpoint.resumed_approval_current(approval, at) else {
        return None
      }
      if closed.checkpoint.binding != binding {
        match
          closed.prepare_unclaimed_target_read_refusal(
            claimant,
            sampled_at,
            lease_ms,
            binding,
            (bytes, nodes, depth) => access.fund_output(bytes, nodes, depth),
          ) {
          Ok(plan) => return plan
          Err(issue) => {
            failure = Some(issue)
            @node_journal.abort_write(
              node_effect_journal_error("CheckpointResumeOriginalUnavailable"),
            )
            panic()
          }
        }
      }
      guard closed.prepare_resume(claimant, sampled_at, lease_ms, binding, (
          bytes,
          nodes,
          depth,
        ) => access.fund_output(bytes, nodes, depth))
        is Ok(step) else {
        return None
      }
      match step {
        @publication_host.ReserveEffectResume(offer) => {
          reserved = Some({
            scope: target.scope,
            checkpoint_id: target.checkpoint_id,
            checkpoint_cid: target.checkpoint_cid,
            intent_id: offer.intent_id,
            claim: offer.claim,
            resume_binding: binding,
          })
          Some(offer.write)
        }
        @publication_host.EffectResumeBusy
        | @publication_host.EffectResumeCompleted => None
      }
    },
    () => access.assert_current(),
  )
  if failure is Some(issue) {
    return Err(Resolution(issue))
  }
  @node_journal.attempt(() => {
    require_node_effect_journal_commit(outcome, "TargetReadResumeCommitUnknown")
  })
  .map_err(cause => ClientNodeEffectResolutionIssue::Commit(cause))
  .bind(_ => {
    guard reserved is Some(input) else { return Ok(None) }
    journal
    .read_snapshot(rows => {
      access.assert_current()
      let points = @publication_host.new_client_journal_point_selection()
      guard read_node_closed_target_checkpoint(
          rows.record_reader(),
          target,
          @publication_host.ExactResumeBinding(binding),
          access,
          selected=points,
        )
        is Ok(Some(closed)) &&
        closed.admit_resume(input.intent_id, input.claim, binding, clock())
        is Ok(admission) else {
        return Err(Changed)
      }
      let records = client_bind_node_publication_read(
        rows.record_reader(),
        access.fund_body,
        None,
      )
      closed
      .read_resume_submission(
        selected => {
          records
          .point(
            selected.key.namespace_name,
            selected.key.key,
            selected.max_body_bytes,
          )
          .map_err(issue => Read(issue))
        },
        (bytes, nodes, depth) => {
          access.fund_output(bytes, nodes, depth).map_err(_ => Capacity)
        },
        peak => access.fund_saved_task(peak),
        stage => {
          client_fund_node_submitted_journal_decode(stage, fund_submission)
        },
        Changed,
        fund_material_read=Some(peak => access.fund_saved_task(peak)),
      )
      .bind(original => {
        read_node_target_continuation(rows, closed.checkpoint.artifact, storage).map(continuation => {
            Some({ input, original, continuation, admission, points, })
          },
        )
      })
    })
    .map_err(cause => Loan(cause))
    .bind(result => result)
  })
}

///|
/// The admitted claim is tied to the exact selected rows. Provider guards
/// match them under a fresh Read and recheck the lease and approval clock.
#export_name("clientNodeTargetReadResumeCurrent")
pub fn client_node_target_read_resume_current(
  journal : @node_journal.Journal,
  opened : ClientNodeTargetReadResume,
  access : ClientNodeEffectJournalAccess,
  clock : () -> Int64,
) -> @node_journal.HostError? {
  match
    journal.read_snapshot(rows => {
      let sampled = clock()
      if sampled >= opened.admission.lease_expires_ms {
        return Some(node_effect_journal_error("ResumeClaimStale"))
      }
      guard @admitted.epoch_milliseconds_timestamp(sampled) is Some(at) else {
        return Some(node_effect_journal_error("ResumeClaimStale"))
      }
      node_target_approval_current_issue(
        rows.record_reader(),
        opened.points,
        opened.admission.approval,
        at,
        access.current,
      )
    }) {
    Ok(issue) => issue
    Err(cause) => Some(cause)
  }
}

///|
#export_name("clientRecordStoppedNodeTargetReadResume")
pub fn client_record_stopped_node_target_read_resume(
  journal : @node_journal.Journal,
  opened : ClientNodeTargetReadResume,
  access : ClientNodeEffectJournalAccess,
  clock : () -> Int64,
) -> Result[Unit, ClientNodeEffectResolutionIssue] {
  let input = opened.input
  let target = {
    scope: input.scope,
    checkpoint_id: input.checkpoint_id,
    checkpoint_cid: input.checkpoint_cid,
    run_definition_cid: @publication.publication_contract_identity(
      opened.original.definition,
    ),
  }
  let mut issue = None
  let outcome = journal.commit_run_write(
    rows => {
      let proposed = read_node_closed_target_checkpoint(
        rows.record_reader(),
        target,
        @publication_host.ExactResumeBinding(input.resume_binding),
        access,
      ).bind(closed => {
        guard closed is Some(original) else { return Err(Changed) }
        original
        .prepare_stopped_read_resume(input.intent_id, input.claim, clock(), (
          bytes,
          nodes,
          depth,
        ) => access.fund_output(bytes, nodes, depth))
        .map_err(cause => Resolution(cause))
      })
      match proposed {
        Ok(plan) => plan
        Err(failure) => {
          issue = Some(failure)
          @node_journal.abort_write(
            node_effect_journal_error("TargetReadResumeStopUnavailable"),
          )
          None
        }
      }
    },
    () => access.assert_current(),
  )
  if issue is Some(cause) {
    return Err(cause)
  }
  @node_journal.attempt(() => {
    require_node_effect_journal_commit(
      outcome, "TargetReadResumeStopCommitUnknown",
    )
  }).map_err(cause => Commit(cause))
}

///|
#export_name("clientBindNodeTargetEffectCapture")
pub fn client_bind_node_target_effect_capture(
  journal : @node_journal.Journal,
  opened : ClientNodeTargetReadResume,
  restored : @publication_host.ClientEffectRunMaterials,
  selected : @publication_host.ClientLocalNodeValuesPublicationBinding,
  installed : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  access : ClientNodeEffectJournalAccess,
  clock : () -> Int64,
) -> Result[
  @publication_host.ClientEffectCaptureOriginal,
  ClientNodeEffectResolutionIssue,
] {
  let input = opened.input
  let target = {
    scope: input.scope,
    checkpoint_id: input.checkpoint_id,
    checkpoint_cid: input.checkpoint_cid,
    run_definition_cid: @publication.publication_contract_identity(
      opened.original.definition,
    ),
  }
  journal
  .read_snapshot(rows => {
    access.assert_current()
    guard read_node_closed_target_checkpoint(
        rows.record_reader(),
        target,
        @publication_host.ExactResumeBinding(input.resume_binding),
        access,
      )
      is Ok(Some(closed)) &&
      closed.target_capture_original(
        input.intent_id,
        input.claim,
        input.resume_binding,
        clock(),
        opened.original,
        restored,
        selected,
        installed,
      )
      is Some(original) else {
      return Err(Changed)
    }
    Ok(original)
  })
  .map_err(cause => Loan(cause))
  .bind(result => result)
}

///|
fn prepare_node_target_checkpoint_replacement(
  loan : @node_sqlite.SqliteRecordLoan,
  opened : ClientNodeTargetReadResume,
  capture : @publication_host.ClientEffectCaptureOriginal,
  next : @checkpoint.SealedCheckpoint,
  approval : @publication_host.ClientEffectCheckpointAuthorization,
  claims : FixedArray[@publication_host.ClientEffectDispatchClaim],
  at : String,
  access : ClientNodeEffectJournalAccess,
  clock : () -> Int64,
) -> Result[
  (
    @publication_host.ClientJournalPhysicalWritePlan,
    @publication_host.ClientCheckpointJournalRecord,
  ),
  ClientNodeEffectResolutionIssue,
] {
  let input = opened.input
  let original = opened.original
  let read = node_checkpoint_reader(loan, access)
  let key = @publication_host.client_request_scope_cid(original.request)
  let locator_key = @publication_host.client_checkpoint_locator_key(
    input.scope.authority_scope_cid,
    input.checkpoint_id,
  )
  guard read("client_runs", key) is Ok(Some(row)) &&
    read("client_checkpoint_id_index", locator_key) is Ok(Some(locator)) else {
    return Err(Changed)
  }
  @publication_host.prepare_client_checkpoint_replacement(
    row,
    locator,
    input.claim,
    input.resume_binding,
    input.scope.store_binding,
    clock(),
    next,
    at,
    access.fund_nested,
    stage => client_fund_node_run_journal_decode(stage, access.fund_run),
    effect_authorization=Some(approval),
    target_capture=Some((capture, claims)),
  )
  .bind(prepared => {
    prepared.write_plan(clock()).map(plan => (plan, prepared.next))
  })
  .map_err(issue => Replacement(issue))
}

///|
fn prepare_node_effect_checkpoint_replacement(
  loan : @node_sqlite.SqliteRecordLoan,
  replacement : ClientNodeTargetCheckpointReplacement,
  next : @checkpoint.SealedCheckpoint,
  next_binding : @checkpoint.ResumeBinding,
  approval : @publication_host.ClientEffectCheckpointAuthorization,
  claims : FixedArray[@publication_host.ClientEffectDispatchClaim],
  at : String,
  access : ClientNodeEffectJournalAccess,
  clock : () -> Int64,
) -> Result[
  (
    @publication_host.ClientJournalPhysicalWritePlan,
    @publication_host.ClientCheckpointJournalRecord,
  ),
  ClientNodeEffectResolutionIssue,
] {
  match (replacement.opened, replacement.model) {
    (Some(opened), None) =>
      prepare_node_target_checkpoint_replacement(
        loan,
        opened,
        replacement.capture,
        next,
        approval,
        claims,
        at,
        access,
        clock,
      )
    (None, Some(model)) => {
      let target = model.target
      let read = node_checkpoint_reader(loan, access)
      let locator_key = @publication_host.client_checkpoint_locator_key(
        target.scope.authority_scope_cid,
        target.checkpoint_id,
      )
      guard read("client_checkpoint_id_index", locator_key) is Ok(Some(row)) &&
        @publication_host.decode_client_checkpoint_locator(row) is Ok(locator) &&
        locator.checkpoint_cid == target.checkpoint_cid &&
        read(
          "client_runs",
          @publication_host.client_request_scope_cid(locator.request),
        )
        is Ok(Some(run)) else {
        return Err(Changed)
      }
      @publication_host.prepare_client_checkpoint_replacement(
        run,
        row,
        model.lease.claim,
        model.binding,
        target.scope.store_binding,
        clock(),
        next,
        at,
        access.fund_nested,
        stage => client_fund_node_run_journal_decode(stage, access.fund_run),
        effect_authorization=Some(approval),
        model_lease=Some(model.lease),
        next_binding=Some(next_binding),
        target_capture=Some((replacement.capture, claims)),
      )
      .bind(prepared => {
        prepared.write_plan(clock()).map(plan => (plan, prepared.next))
      })
      .map_err(issue => Replacement(issue))
    }
    _ => Err(Changed)
  }
}

///|
pub struct ClientNodeTargetApprovalView {
  checkpoint_cid : String
  scope_cid : String
  unit_id : String
  approved : Bool
}

///|
pub struct ClientNodeTargetReadApproval {
  view : ClientNodeTargetApprovalView
  continuation : String
  priv approval : @checkpoint.ResumedApproval
  priv points : @publication_host.ClientJournalPointSelection
}

///|
/// Consult only a declared Target ID of this Run. Archive rows do not grant
/// another resume claim. Their committed approval still has to be current.
#export_name("clientReadNodeTargetApproval")
pub fn client_read_node_target_approval(
  journal : @node_journal.Journal,
  scope : ClientNodeEffectCheckpointScope,
  run_id : String,
  run_definition_cid : String,
  index : Int32,
  binding : @checkpoint.ResumeBinding,
  at : String,
  access : ClientNodeEffectJournalAccess,
  storage : ClientNodeModelEvidenceStorage,
) -> Result[ClientNodeTargetReadApproval?, ClientNodeEffectResolutionIssue] {
  journal
  .read_snapshot(rows => {
    access.assert_current()
    let points = @publication_host.new_client_journal_point_selection()
    match
      read_node_closed_target_by_locator(
        rows.record_reader(),
        scope,
        @checkpoint.effect_target_read_checkpoint_id(run_id, index),
        run_definition_cid,
        @publication_host.ExactResumeBinding(binding),
        access,
        selected=points,
      ) {
      Err(NotFound) => Ok(None)
      Err(issue) => Err(issue)
      Ok(closed) => {
        guard closed.approval is Some(approval) else { return Err(Changed) }
        if !@checkpoint.resumed_approval_current(approval, at) {
          return Err(ExpiredAnswer)
        }
        let checkpoint = closed.checkpoint.artifact
        guard checkpoint.checkpoint.subject
          is @checkpoint.RunUnit(run_id=actual, unit_id~, ..) &&
          actual == run_id else {
          return Err(Changed)
        }
        read_node_target_continuation(rows, checkpoint, storage).map(continuation => {
          Some({
            view: {
              checkpoint_cid: checkpoint.checkpoint_cid,
              scope_cid: checkpoint.checkpoint.required_artifact_cid,
              unit_id,
              approved: true,
            },
            continuation,
            approval,
            points,
          })
        })
      }
    }
  })
  .map_err(cause => Loan(cause))
  .bind(result => result)
}

///|
/// Recheck the same authenticated approval without decoding its rows again.
#export_name("clientNodeTargetApprovalCurrent")
pub fn client_node_target_approval_current(
  journal : @node_journal.Journal,
  retained : ClientNodeTargetReadApproval,
  at : String,
  current : () -> Bool,
) -> @node_journal.HostError? {
  match
    journal.read_snapshot(rows => {
      node_target_approval_current_issue(
        rows.record_reader(),
        retained.points,
        retained.approval,
        at,
        current,
      )
    }) {
    Ok(issue) => issue
    Err(cause) => Some(cause)
  }
}

///|
fn node_target_approval_current_issue(
  rows : @node_sqlite.SqliteRecordLoan,
  points : @publication_host.ClientJournalPointSelection,
  approval : @checkpoint.ResumedApproval,
  at : String,
  current : () -> Bool,
) -> @node_journal.HostError? {
  if !current() {
    return Some(node_effect_journal_error("CheckpointAuthorityChanged"))
  }
  if !client_node_journal_points_match(rows, points) {
    return Some(node_effect_journal_error("EffectTargetBindingChanged"))
  }
  if !@checkpoint.resumed_approval_current(approval, at) {
    return Some(node_effect_journal_error("ApprovalExpired"))
  }
  None
}

///|
fn node_target_submission(
  request : @publication_host.ClientRequestIdentity,
  binding : Map[String, Json],
) -> Result[Json, ClientNodeEffectResolutionIssue] {
  guard binding.get("submission") is Some(Object(fields) as submission) &&
    fields.get("requestId") is Some(String(id)) &&
    id == @publication_host.client_request_caller_id(request) else {
    return Err(Changed)
  }
  Ok(submission)
}

///|
/// The continuation was opened against its authenticated Checkpoint CID.
#export_name("clientNodeTargetResumeSubmission")
pub fn client_node_target_resume_submission(
  opened : ClientNodeTargetReadResume,
) -> Result[String, ClientNodeEffectResolutionIssue] {
  let saved = @json.parse(opened.continuation, reject_duplicate_keys=true) catch {
    _ => return Err(Changed)
  }
  guard saved is Object(fields) else { return Err(Changed) }
  node_target_submission(opened.original.request, fields).map(submission => {
    submission.stringify()
  })
}

///|
#export_name("clientNodeCapturedTargetSubmission")
pub fn client_node_captured_target_submission(
  opened : ClientNodeEffectOpenedResume,
  observed : String?,
) -> Result[String?, ClientNodeEffectResolutionIssue] {
  let wire = @utf8.decode(opened.material.continuation) catch {
    _ => return Err(Changed)
  }
  let saved = @json.parse(wire, reject_duplicate_keys=true) catch {
    _ => return Err(Changed)
  }
  guard saved is Object(envelope) else { return Err(Changed) }
  guard envelope.get("target_read_binding") is Some(Object(fields) as binding) else {
    return if observed is None { Ok(None) } else { Err(Changed) }
  }
  guard fields.get("version")
    is Some(String("actql-effect-target-read-binding/0.1")) &&
    fields.get("inventory_cid") is Some(String(_)) &&
    fields.get("targets") is Some(Array(targets)) &&
    !targets.is_empty() else {
    return Err(Changed)
  }
  if observed is Some(candidate) {
    let value = @json.parse(candidate, reject_duplicate_keys=true) catch {
      _ => return Err(Changed)
    }
    if value != binding {
      return Err(Changed)
    }
  }
  node_target_submission(opened.material.original.request, fields).map(submission => {
    Some(submission.stringify())
  })
}
