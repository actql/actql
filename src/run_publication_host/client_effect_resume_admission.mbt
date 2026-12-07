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
pub(all) enum ClientEffectUnsentRefusal {
  ClosedUnsentEffect(@checkpoint.RunStateView)
  EffectAlreadyEntered
  EffectNoLongerResuming
}

///|
/// A pre-dispatch refusal closes the original intent only while the exact
/// Run and the independent empty ledger witness still match at the Write.
pub fn ClientEffectClosedOriginal::prepare_unsent_refusal(
  self : Self,
  definition_cid : String,
  now_ms : Int64,
  before_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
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
  guard self.current is Some((row, (run, policy, observation))) &&
    checkpoint.state.status == @publication.Resuming &&
    checkpoint.resume_intent is Some(intent) &&
    !run.cancellation_requested() &&
    !checkpoint.settlement_only else {
    return Ok((EffectNoLongerResuming, None))
  }
  if !checkpoint.effect_ledger.is_empty() ||
    !checkpoint.unknown_effects.is_empty() {
    return Ok((EffectAlreadyEntered, None))
  }
  guard now_ms > 0L &&
    intent.generation < 9223372036854775806L &&
    @values.epoch_milliseconds_timestamp(now_ms) is Some(at) &&
    client_effect_ledger_base_witness(run.request, run.definition, checkpoint)
    is Some(witness) else {
    return Err(InvalidOriginal)
  }
  let limits = client_checkpoint_journal_limits()
  @checkpoint.issue_lifecycle_run_state(
    checkpoint.state.run_id,
    Failed,
    at,
    checkpoint.declared_results,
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
        generation: intent.generation + 1L,
        claimant: "preparation-refusal",
        lease_expires_ms: now_ms,
      }),
    }
    encode_effect_checkpoint_on_run(
      run,
      policy,
      observation,
      successor,
      Some(before_encode),
    ).map(body => {
      (
        ClosedUnsentEffect(state),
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
