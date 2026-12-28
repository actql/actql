///|
pub(all) enum ClientEffectResumeAdmissionIssue {
  ResumeOriginalUnavailable
  ResumeClaimStale
  ResumeSettlementOnly
  ResumeApprovalExpired
}

///|
/// The existing claim and original authorized decision on a current Run.
/// A physical dispatch still needs its own original effect journal write.
pub struct ClientEffectResumeAdmission {
  intent_id : String
  claim : @checkpoint.ResumeClaim
  checkpoint : @checkpoint.SealedCheckpoint
  approval : @checkpoint.ResumedApproval
  authorization : ClientEffectCheckpointAuthorization
  lease_expires_ms : Int64
  admitted_at : String
}

///|
/// A reopened decision has no power to resume unless its same active Run
/// still holds the exact claim, with the original policy and unexpired lease.
pub fn ClientEffectClosedOriginal::admit_resume(
  self : Self,
  intent_id : String,
  claim : @checkpoint.ResumeClaim,
  binding : @checkpoint.ResumeBinding,
  now_ms : Int64,
) -> Result[ClientEffectResumeAdmission, ClientEffectResumeAdmissionIssue] {
  let checkpoint = self.checkpoint
  guard self.current is Some((_, (run, _, _))) &&
    checkpoint.resume_intent_id == Some(intent_id) &&
    checkpoint.state.status == @publication.Resuming &&
    checkpoint.resume_intent is Some(intent) &&
    checkpoint.effect_authorization is Some(authorization) &&
    self.approval is Some(approval) else {
    return Err(ResumeOriginalUnavailable)
  }
  if checkpoint.settlement_only {
    return Err(ResumeSettlementOnly)
  }
  guard now_ms >= 0L &&
    !run.cancellation_requested() &&
    checkpoint.binding == binding &&
    @values.epoch_milliseconds_timestamp(now_ms) is Some(at) &&
    @checkpoint.decide_resume_fence(intent, claim, now_ms) ==
    @checkpoint.FenceCurrent else {
    return Err(ResumeClaimStale)
  }
  if !@checkpoint.resumed_approval_current(approval, at) {
    return Err(ResumeApprovalExpired)
  }
  Ok({
    intent_id,
    claim,
    checkpoint: checkpoint.artifact,
    approval,
    authorization,
    lease_expires_ms: intent.lease_expires_ms,
    admitted_at: at,
  })
}

///|
/// Renew the live Effect claim without changing its generation, approval, or
/// execution evidence. The complete before-image remains the Write guard.
pub fn ClientEffectClosedOriginal::renew_effect_resume(
  self : Self,
  intent_id : String,
  claim : @checkpoint.ResumeClaim,
  binding : @checkpoint.ResumeBinding,
  now_ms : Int64,
  lease_ms : Int64,
  fund : (Int32, Int32, Int32) -> Result[Unit, ClientJournalEncodingIssue],
) -> Result[
  (Int64, ClientJournalPhysicalWritePlan?),
  ClientEffectResolutionOriginalIssue,
] {
  if lease_ms <= 0L || lease_ms > 86_400_000L {
    return Err(Resume(@checkpoint.InvalidLease))
  }
  if now_ms < 0L || now_ms > 9_007_199_254_740_991L - lease_ms {
    return Err(Resume(@checkpoint.InvalidClock))
  }
  guard self.checkpoint.artifact.checkpoint.kind == @checkpoint.EffectSet &&
    self.current is Some((row, (run, policy, observation))) else {
    return Err(InvalidOriginal)
  }
  let admitted = match self.admit_resume(intent_id, claim, binding, now_ms) {
    Ok(admitted) => admitted
    Err(ResumeClaimStale) => return Err(ResumeFenceStale)
    Err(_) => return Err(InvalidOriginal)
  }
  let expires = now_ms + lease_ms
  if expires <= admitted.lease_expires_ms {
    return Ok((admitted.lease_expires_ms, None))
  }
  let next = effect_resume_claimed_checkpoint(
    self.checkpoint,
    claim,
    expires,
    self.checkpoint.settlement_only,
  )
  encode_effect_checkpoint_on_run(
    run,
    policy,
    observation,
    next,
    Some(fund),
    companion=self.companion,
  ).map(body => {
    (
      expires,
      Some(
        effect_run_checkpoint_plan(row, body, [
          { namespace_name: "client_runs", row, },
        ]),
      ),
    )
  })
}

///|
/// Retaining the result of a physical send does not extend its lease. The
/// claimed generation must still own the Run when the observation is stored.
pub fn ClientEffectClosedOriginal::owns_resume_claim(
  self : Self,
  intent_id : String,
  claim : @checkpoint.ResumeClaim,
) -> Bool {
  let checkpoint = self.checkpoint
  checkpoint.resume_intent_id == Some(intent_id) &&
  checkpoint.state.status == @publication.Resuming &&
  checkpoint.resume_intent is Some(intent) &&
  intent.state == @checkpoint.ResumeClaimed &&
  intent.claimant == claim.claimant &&
  intent.generation == claim.generation
}

///|
fn ClientCheckpointJournalRecord::read_resume_intent(
  self : Self,
  intent_id : String,
  claim : @checkpoint.ResumeClaim,
) -> @checkpoint.ResumeIntentView? {
  guard self.artifact.checkpoint.kind == @checkpoint.ReadAccess &&
    self.effect_authorization is Some(_) &&
    self.resume_intent_id == Some(intent_id) &&
    self.resume_intent is Some(intent) &&
    intent.claimant == claim.claimant &&
    intent.generation == claim.generation else {
    return None
  }
  Some(intent)
}

///|
fn ClientEffectClosedOriginal::read_resume_time(
  self : Self,
  intent_id : String,
  claim : @checkpoint.ResumeClaim,
  intent : @checkpoint.ResumeIntentView,
  now_ms : Int64,
) -> String? {
  guard self.owns_resume_claim(intent_id, claim) &&
    @checkpoint.decide_resume_fence(intent, claim, now_ms) ==
    @checkpoint.FenceCurrent &&
    @values.epoch_milliseconds_timestamp(now_ms) is Some(at) else {
    return None
  }
  Some(at)
}

///|
/// Retain the stopped ReadAccess continuation for reconciliation. Its owner
/// has returned, but no Effect Set was admitted after the commit decision.
pub fn ClientEffectClosedOriginal::prepare_stopped_read_resume(
  self : Self,
  intent_id : String,
  claim : @checkpoint.ResumeClaim,
  now_ms : Int64,
  fund : (Int32, Int32, Int32) -> Result[Unit, ClientJournalEncodingIssue],
) -> Result[
  ClientJournalPhysicalWritePlan?,
  ClientEffectResolutionOriginalIssue,
] {
  let checkpoint = self.checkpoint
  guard self.current is Some((row, (run, policy, observation))) &&
    checkpoint.read_resume_intent(intent_id, claim) is Some(intent) else {
    return Err(InvalidOriginal)
  }
  if intent.state == @checkpoint.ResumeCompleted {
    return Ok(None)
  }
  guard self.read_resume_time(intent_id, claim, intent, now_ms) is Some(at) else {
    return Err(ResumeFenceStale)
  }
  guard checkpoint.stopped_target_read(at, true) is Some(next) else {
    return Err(InvalidOriginal)
  }
  encode_effect_checkpoint_on_run(run, policy, observation, next, Some(fund)).map(body => {
      Some(
        effect_run_checkpoint_plan(row, body, [
          { namespace_name: "client_runs", row, },
        ]),
      )
    },
  )
}

///|
/// Pair an unpublished target read with its terminal lifecycle. The caller
/// fences the original row and supplies evidence of physical return. An
/// expired entered generation alone can only retain an unknown outcome.
pub fn ClientCheckpointJournalRecord::stopped_target_read(
  self : Self,
  at : String,
  execution_unknown : Bool,
) -> Self? {
  guard self.artifact.checkpoint.kind == @checkpoint.ReadAccess &&
    self.effect_authorization is Some(_) &&
    self.state.status == @publication.Resuming &&
    !self.settlement_only &&
    self.effect_ledger.is_empty() &&
    self.unknown_effects.is_empty() &&
    self.resume_intent is Some(intent) &&
    intent.state == @checkpoint.ResumeClaimed else {
    return None
  }
  let limits = client_checkpoint_journal_limits()
  let wire = if execution_unknown {
    client_resume_reconciliation_wire(
      self.state.run_id,
      at,
      self.declared_results,
      limits,
    ).to_option()
  } else {
    @checkpoint.issue_lifecycle_run_state(
      self.state.run_id,
      Failed,
      at,
      self.declared_results,
      limits,
    ).to_option()
  }
  guard wire is Some(wire) &&
    @checkpoint.admit_run_state_wire(wire, limits) is Ok(state) else {
    return None
  }
  Some({
    ..self,
    updated_at: at,
    state,
    resume_intent: Some({ ..intent, state: @checkpoint.ResumeCompleted, }),
  })
}

///|
/// Close an unsent ReadAccess resume after its physical owner confirms stop.
/// The recorded cancellation and the exact resume fence must both survive.
pub fn[E] ClientEffectClosedOriginal::prepare_cancelled_read_resume(
  self : Self,
  intent_id : String,
  claim : @checkpoint.ResumeClaim,
  now_ms : Int64,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  custody_lost : E,
  before_submission_decode : ((ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])?,
  fund : (Int32, Int32, Int32) -> Result[Unit, ClientJournalEncodingIssue],
) -> Result[
  ClientJournalPhysicalWritePlan?,
  ClientEffectResolutionOriginalIssue,
] {
  let checkpoint = self.checkpoint
  guard self.current is Some((row, (run, policy, observation))) &&
    checkpoint.read_resume_intent(intent_id, claim) is Some(intent) else {
    return Err(InvalidOriginal)
  }
  guard run.cancellation_head is Some(head) &&
    intent.state != @checkpoint.ResumeCompleted &&
    checkpoint.effect_ledger.all(entry => entry.state is @effect.Prepared) &&
    checkpoint.unknown_effects.is_empty() else {
    return Ok(None)
  }
  guard self.read_resume_time(intent_id, claim, intent, now_ms) is Some(at) else {
    return Err(ResumeFenceStale)
  }
  let guards = [{ namespace_name: "client_runs", row, }]
  let read_original = (namespace_name, key) => {
    let original = read(namespace_name, key)
    if original is Ok(Some(row)) {
      guards.push({ namespace_name, row, })
    }
    original
  }
  let submitted = () => {
    let key = client_request_caller_id(run.request)
    match read_original("client_submitted_intents", key) {
      Ok(Some(row)) if row.key == key =>
        decode_client_submitted_journal_row(
          row.body,
          before_construction=before_submission_decode,
        ).map_err(_ => custody_lost)
      Err(issue) => Err(issue)
      _ => Err(custody_lost)
    }
  }
  guard @publication.run_definition_namespace(run.definition)
    is Some(namespace_id) &&
    confirm_client_cancellation_head_original(
      head,
      namespace_id,
      run.request,
      run.definition,
      row.revision,
      submitted,
      read_original,
      custody_lost,
    )
    is Ok(_) else {
    return Err(InvalidOriginal)
  }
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
    return Err(InvalidOriginal)
  }
  let next = {
    ..checkpoint,
    updated_at: at,
    state,
    resume_intent: Some({ ..intent, state: @checkpoint.ResumeCompleted, }),
  }
  encode_effect_checkpoint_on_run(run, policy, observation, next, Some(fund)).map(body => {
      Some(
        effect_run_checkpoint_plan(row, body, FixedArray::from_array(guards)),
      )
    },
  )
}

///|
/// The original submitted input and compilation packet retained with a
/// resumed Checkpoint. The host still owns the authenticated computation.
pub struct ClientEffectResumeSubmission {
  request : ClientRequestIdentity
  definition : @publication.PublicationContract
  intent : ClientSubmittedIntent
  materials : ClientEffectMaterialJournalPacket
  result_policy : ClientEffectResumeResultPolicy?
}

///|
pub struct ClientEffectResumeResultPolicy {
  cid : String
  wire : String
}

///|
fn client_effect_resume_result_policy(
  body : @publication.CapturedEffectDependencyBody,
) -> ClientEffectResumeResultPolicy {
  {
    cid: @publication.captured_effect_dependency_body_cid(body),
    wire: @publication.captured_effect_dependency_body_json(body),
  }
}

///|
pub fn[E] ClientEffectClosedOriginal::read_resume_submission(
  self : Self,
  read_submission : (ClientJournalPhysicalBodyTarget) -> Result[
    ClientJournalPhysicalRow?,
    E,
  ],
  fund : (Int32, Int32, Int32) -> Result[Unit, E],
  fund_policy : (Int64) -> Result[Unit, E],
  before_decode : (ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  changed : E,
  fund_material_read~ : ((Int64) -> Result[Unit, E])? = None,
) -> Result[ClientEffectResumeSubmission, E] {
  guard self.current is Some((row, (run, _, _))) else { return Err(changed) }
  read_effect_resume_submission(
    row,
    run,
    Some(self.checkpoint.effect_ledger),
    read_submission,
    fund,
    fund_policy,
    before_decode,
    changed,
    fund_material_read~,
  )
}

///|
fn[E] read_effect_resume_submission(
  row : ClientJournalPhysicalRow,
  run : ClientRunJournalEncoding,
  checkpoint : Array[@effect.EffectLedgerEntry]?,
  read_submission : (ClientJournalPhysicalBodyTarget) -> Result[
    ClientJournalPhysicalRow?,
    E,
  ],
  fund : (Int32, Int32, Int32) -> Result[Unit, E],
  fund_policy : (Int64) -> Result[Unit, E],
  before_decode : (ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  changed : E,
  fund_material_read~ : ((Int64) -> Result[Unit, E])?,
) -> Result[ClientEffectResumeSubmission, E] {
  guard run.task_materials_cid is None &&
    run.effect_material_originals is Some(wire) else {
    return Err(changed)
  }
  fund_client_run_nested_originals(None, Some(wire), fund).bind(_ => {
    let materials = match
      read_client_effect_material_journal_packet(
        wire,
        (namespace_name, key) => {
          read_submission({
            key: { namespace_name, key, },
            max_body_bytes: CLIENT_TASK_MATERIAL_SLOT_BYTES.to_int64(),
          })
        },
        changed,
        fund_workspace=Some(
          fund_material_read.unwrap_or(bytes => fund(bytes.to_int(), 1, 1)),
        ),
      ) {
      Ok(materials) => materials
      Err(issue) => return Err(issue)
    }
    guard materials.matches_run(
        row.key,
        @publication.publication_contract_identity(run.definition),
      ) &&
      admit_client_submission_reference_record(materials.submission_reference)
      is Ok(reference) else {
      return Err(changed)
    }
    let (submission, max_body_bytes) = client_local_node_values_preparing_point(
      reference,
    )
    read_client_saved_submission(
      reference,
      (namespace_name, key) => {
        if namespace_name == submission.namespace_name && key == submission.key {
          read_submission({ key: submission, max_body_bytes, })
        } else if namespace_name == "client_runs" && key == row.key {
          Ok(Some(row))
        } else {
          Err(changed)
        }
      },
      _ => {
        Ok({
          request: run.request,
          definition: run.definition,
          checkpoint,
          cancellation_head: run.cancellation_head,
          task_materials_cid: None,
        })
      },
      changed,
      before_construction=Some(before_decode),
    ).bind(snapshot => {
      guard snapshot is Some(saved) &&
        saved.run is Some(_) &&
        materials.matches_submission(saved.record) else {
        return Err(changed)
      }
      let policy = match run.publication_policy_originals {
        None => Ok(None)
        Some(wire) =>
          read_client_run_result_policy(wire, fund_policy, changed).map(body => {
            Some(client_effect_resume_result_policy(body))
          })
      }
      policy.map(result_policy => {
        request: run.request,
        definition: run.definition,
        intent: saved.record.intent,
        materials,
        result_policy,
      })
    })
  })
}

///|
pub(all) enum ClientEffectUnsentRefusal {
  ClosedUnsentEffect(@checkpoint.RunStateView)
  EffectAlreadyEntered
  EffectNoLongerResuming
}

///|
/// Finish an approved Target read whose authorization binding changed before
/// any claim. An earlier claimant may have entered physical acquisition.
pub fn ClientEffectClosedOriginal::prepare_unclaimed_target_read_refusal(
  self : Self,
  claimant : String,
  now_ms : Int64,
  lease_ms : Int64,
  current_binding : @checkpoint.ResumeBinding,
  before_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
) -> Result[
  ClientJournalPhysicalWritePlan?,
  ClientEffectResolutionOriginalIssue,
] {
  let checkpoint = self.checkpoint
  guard self.pending_approved_read_run() is Some(_) &&
    self.current is Some((row, (run, policy, observation))) &&
    checkpoint.resume_intent is Some(intent) &&
    intent.state == @checkpoint.ResumePending &&
    checkpoint.effect_ledger.is_empty() &&
    checkpoint.unknown_effects.is_empty() else {
    return Ok(None)
  }
  let generation = match
    @checkpoint.decide_resume_claim(
      intent,
      claimant,
      now_ms,
      lease_ms,
      checkpoint.binding,
      current_binding,
    ) {
    Ok(@checkpoint.ClaimInvalidated(generation)) => generation
    Ok(_) => return Ok(None)
    Err(issue) => return Err(Resume(issue))
  }
  guard @values.epoch_milliseconds_timestamp(now_ms) is Some(at) else {
    return Err(ResumeFenceStale)
  }
  let limits = client_checkpoint_journal_limits()
  @checkpoint.issue_revalidation_failed_run_state(
    checkpoint.state.run_id,
    at,
    checkpoint.declared_results,
    [],
    limits,
  )
  .bind(wire => @checkpoint.admit_run_state_wire(wire, limits))
  .map_err(issue => ClientEffectResolutionOriginalIssue::State(issue))
  .bind(state => {
    let successor = {
      ..checkpoint,
      updated_at: at,
      state,
      resume_intent: Some({
        state: @checkpoint.ResumeCompleted,
        generation,
        claimant,
        lease_expires_ms: now_ms + lease_ms,
      }),
    }
    encode_effect_checkpoint_on_run(
      run,
      policy,
      observation,
      successor,
      Some(before_encode),
      companion=self.companion,
    ).map(body => {
      Some(
        effect_run_checkpoint_plan(row, body, [
          { namespace_name: "client_runs", row, },
        ]),
      )
    })
  })
}

///|
pub struct ClientEffectRevalidationReceipt {
  set : @publication.PublicationContract
  members : Array[@publication.PublicationContract]
}

///|
/// Prepare the failed Set and the terminal Write from the same prior claim.
/// None of the prepared rows may be missing, substituted, or already entered.
pub fn ClientEffectClosedOriginal::prepare_unsent_revalidation_refusal(
  self : Self,
  definition_cid : String,
  intent_id : String,
  claim : @checkpoint.ResumeClaim,
  binding : @checkpoint.ResumeBinding,
  preview : @publication.EffectPreviewIdentity,
  now_ms : Int64,
  before_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
) -> Result[
  (ClientEffectRevalidationReceipt, ClientJournalPhysicalWritePlan)?,
  ClientEffectResolutionOriginalIssue,
] {
  let checkpoint = self.checkpoint
  let preview_cid = @publication.effect_preview_semantic_identity(preview)
  guard checkpoint.settlement_only &&
    checkpoint.binding != binding &&
    self.current is Some((_, (run, _, _))) &&
    !run.cancellation_requested() &&
    preview_cid == checkpoint.artifact.checkpoint.required_artifact_cid else {
    return Err(InvalidOriginal)
  }
  self
  .prepare_unsent_refusal(
    definition_cid,
    intent_id,
    claim,
    now_ms,
    before_encode,
    revoked_binding=Some(binding),
    revalidation=true,
  )
  .bind(result => {
    guard result is (ClosedUnsentEffect(_), Some(plan)) else { return Ok(None) }
    let bounds = client_effect_receipt_wire_limits()
    // Distinct Preview members can use the same row dispatch key.
    let prepared : Set[(String, String)] = Set([])
    for entry in checkpoint.effect_ledger {
      let key = (entry.original_membership_cid, entry.dispatch_key_cid)
      guard entry.effect_preview_cid == preview_cid && !prepared.contains(key) else {
        return Err(InvalidOriginal)
      }
      prepared.insert(key)
    }
    let members = []
    for index in 0..<@publication.effect_preview_member_count(preview) {
      guard @publication.effect_preview_member_identity(preview, index)
        is Some(member_cid) &&
        @publication.effect_preview_row_count(preview, index) is Some(rows) else {
        return Err(InvalidOriginal)
      }
      for row in 0..<rows {
        guard @publication.effect_preview_row_key(preview, index, row)
          is Some(key) &&
          prepared.contains((member_cid, key)) else {
          return Err(InvalidOriginal)
        }
        prepared.remove((member_cid, key))
      }
      if before_encode(
          bounds.max_wire_bytes,
          bounds.max_nodes,
          bounds.max_depth,
        )
        is Err(_) {
        return Err(InvalidOriginal)
      }
      guard @effect.issue_unattempted_effect_member_receipt(
          preview,
          index,
          bounds.max_wire_bytes,
          bounds.max_nodes,
          bounds.max_depth,
        )
        is Ok(receipt) else {
        return Err(InvalidOriginal)
      }
      members.push(receipt)
    }
    guard prepared.is_empty() &&
      before_encode(bounds.max_wire_bytes, bounds.max_nodes, bounds.max_depth)
      is Ok(_) &&
      @publication.issue_effect_set_apply_receipt_from_members(
        preview,
        members,
        Array::make(members.length(), false),
        bounds.max_wire_bytes,
        bounds.max_nodes,
        bounds.max_depth,
      )
      is Ok(set) else {
      return Err(InvalidOriginal)
    }
    Ok(Some(({ set, members, }, plan)))
  })
}

///|
/// A pre-dispatch refusal closes the original intent only while the exact
/// Run and the independent unsent ledger witness still match at the Write.
pub fn ClientEffectClosedOriginal::prepare_unsent_refusal(
  self : Self,
  definition_cid : String,
  intent_id : String,
  claim : @checkpoint.ResumeClaim,
  now_ms : Int64,
  before_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
  revoked_binding~ : @checkpoint.ResumeBinding? = None,
  stop_binding~ : @checkpoint.ResumeBinding? = None,
  revalidation~ : Bool = false,
) -> Result[
  (ClientEffectUnsentRefusal, ClientJournalPhysicalWritePlan?),
  ClientEffectResolutionOriginalIssue,
] {
  let checkpoint = self.checkpoint
  guard checkpoint.effect_authorization is Some(_) &&
    checkpoint.artifact.checkpoint.subject
    is @checkpoint.RunUnit(run_definition_cid~, ..) &&
    run_definition_cid == definition_cid else {
    return Err(InvalidOriginal)
  }
  guard self.current is Some((row, (run, policy, observation))) else {
    return Ok((EffectNoLongerResuming, None))
  }
  let cancelled = run.cancellation_requested()
  // A cancelled intent must carry the original binding and a settlement claim.
  // The exact fence and untouched ledger below still have to prove no send.
  if cancelled {
    guard self.companion &&
      checkpoint.settlement_only &&
      stop_binding == Some(checkpoint.binding) else {
      return Ok((EffectNoLongerResuming, None))
    }
  } else if checkpoint.settlement_only &&
    (revoked_binding is None || revoked_binding == Some(checkpoint.binding)) {
    return Ok((EffectNoLongerResuming, None))
  }
  client_effect_unsent_checkpoint_successor(
    checkpoint, intent_id, claim, now_ms, cancelled, revalidation,
  ).bind(value => {
    let (result, successor) = value
    guard successor is Some(successor) else { return Ok((result, None)) }
    guard client_effect_ledger_base_witness(
        run.request,
        run.definition,
        checkpoint,
      )
      is Some(witness) else {
      return Err(InvalidOriginal)
    }
    encode_effect_checkpoint_on_run(
      run,
      policy,
      observation,
      successor,
      Some(before_encode),
      companion=self.companion,
    ).map(body => {
      (
        result,
        Some(
          effect_run_checkpoint_plan(row, body, [
            { namespace_name: "client_runs", row, },
            {
              namespace_name: "client_effect_custody",
              row: { key: row.key, revision: 0L, body: witness, },
            },
          ]),
        ),
      )
    })
  })
}

///|
priv enum ClientUnsentEffectExit {
  CancelledEffectExit
  RevalidationEffectExit
  FailedEffectExit
  CapacityEffectExit
}

///|
/// Prepare the terminal Checkpoint from the same fenced, unsent rows.
/// The caller owns validation of current authority and the exact custody Write.
pub fn client_effect_unsent_checkpoint_successor(
  checkpoint : ClientCheckpointJournalRecord,
  intent_id : String,
  claim : @checkpoint.ResumeClaim,
  now_ms : Int64,
  cancelled : Bool,
  revalidation : Bool,
) -> Result[
  (ClientEffectUnsentRefusal, ClientCheckpointJournalRecord?),
  ClientEffectResolutionOriginalIssue,
] {
  let exit = if cancelled {
    CancelledEffectExit
  } else if revalidation {
    RevalidationEffectExit
  } else {
    FailedEffectExit
  }
  client_effect_unsent_checkpoint_exit(
    checkpoint, intent_id, claim, now_ms, exit,
  )
}

///|
/// Use the same unsent claim and terminal fence for a proved application
/// capacity refusal. This is separate from revalidation and cancellation.
pub fn client_effect_unsent_capacity_successor(
  checkpoint : ClientCheckpointJournalRecord,
  intent_id : String,
  claim : @checkpoint.ResumeClaim,
  now_ms : Int64,
) -> Result[
  (ClientEffectUnsentRefusal, ClientCheckpointJournalRecord?),
  ClientEffectResolutionOriginalIssue,
] {
  client_effect_unsent_checkpoint_exit(
    checkpoint,
    intent_id,
    claim,
    now_ms,
    CapacityEffectExit,
  )
}

///|
fn client_effect_unsent_checkpoint_exit(
  checkpoint : ClientCheckpointJournalRecord,
  intent_id : String,
  claim : @checkpoint.ResumeClaim,
  now_ms : Int64,
  exit : ClientUnsentEffectExit,
) -> Result[
  (ClientEffectUnsentRefusal, ClientCheckpointJournalRecord?),
  ClientEffectResolutionOriginalIssue,
] {
  guard checkpoint.state.status == @publication.Resuming &&
    checkpoint.resume_intent is Some(intent) else {
    return Ok((EffectNoLongerResuming, None))
  }
  guard checkpoint.resume_intent_id == Some(intent_id) &&
    @checkpoint.decide_resume_fence(intent, claim, now_ms) ==
    @checkpoint.FenceCurrent else {
    return Err(ResumeFenceStale)
  }
  if !checkpoint.effect_ledger.all(entry => entry.state is @effect.Prepared) ||
    !checkpoint.unknown_effects.is_empty() {
    return Ok((EffectAlreadyEntered, None))
  }
  guard now_ms > 0L && @values.epoch_milliseconds_timestamp(now_ms) is Some(at) else {
    return Err(InvalidOriginal)
  }
  let limits = client_checkpoint_journal_limits()
  let run_id = checkpoint.state.run_id
  let results = checkpoint.declared_results
  let state_wire = match exit {
    CancelledEffectExit =>
      @checkpoint.issue_waiting_exit_run_state(run_id, at, results, [], limits)
    RevalidationEffectExit =>
      @checkpoint.issue_revalidation_failed_run_state(
        run_id,
        at,
        results,
        [],
        limits,
      )
    FailedEffectExit =>
      @checkpoint.issue_lifecycle_run_state(run_id, Failed, at, results, limits)
    CapacityEffectExit =>
      @checkpoint.issue_unsent_effect_capacity_run_state(
        run_id, at, results, limits,
      )
  }
  state_wire
  .bind(wire => @checkpoint.admit_run_state_wire(wire, limits))
  .map_err(issue => ClientEffectResolutionOriginalIssue::State(issue))
  .map(state => {
    let successor = {
      ..checkpoint,
      updated_at: at,
      state,
      resume_intent: Some({ ..intent, state: @checkpoint.ResumeCompleted, }),
      settlement_only: false,
    }
    (ClosedUnsentEffect(state), Some(successor))
  })
}
