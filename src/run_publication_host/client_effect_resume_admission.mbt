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
