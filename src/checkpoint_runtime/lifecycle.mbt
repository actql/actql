///|
/// Classify the immutable Run outcome only. Terminality neither confirms
/// physical cleanup nor releases reservations or retained Result custody.
pub fn run_outcome_terminal(status : @publication.RunOutcomeStatus) -> Bool {
  match status {
    Succeeded | Failed | Cancelled => true
    Preparing | Running | WaitingCheckpoint | Resuming | NeedsReconciliation =>
      false
  }
}

///|
/// Public Run state transition table of the Execution specification.
pub fn run_transition_allowed(
  from : @publication.RunOutcomeStatus,
  to : @publication.RunOutcomeStatus,
) -> Bool {
  match (from, to) {
    (Preparing, Running) => true
    (Preparing | Running | Resuming, WaitingCheckpoint) => true
    (WaitingCheckpoint, Resuming) => true
    (WaitingCheckpoint, Cancelled | NeedsReconciliation) => true
    (Preparing | Running | Resuming, Cancelled) => true
    (Preparing | Running | Resuming, Succeeded | Failed | NeedsReconciliation) =>
      true
    (NeedsReconciliation, NeedsReconciliation | Succeeded | Failed) => true
    _ => false
  }
}

///|
pub fn run_status_token(status : @publication.RunOutcomeStatus) -> String {
  match status {
    Preparing => "preparing"
    Running => "running"
    WaitingCheckpoint => "waiting_checkpoint"
    Resuming => "resuming"
    NeedsReconciliation => "needs_reconciliation"
    Succeeded => "succeeded"
    Failed => "failed"
    Cancelled => "cancelled"
  }
}

///|
pub fn parse_run_status(token : String) -> @publication.RunOutcomeStatus? {
  match token {
    "preparing" => Some(Preparing)
    "running" => Some(Running)
    "waiting_checkpoint" => Some(WaitingCheckpoint)
    "resuming" => Some(Resuming)
    "needs_reconciliation" => Some(NeedsReconciliation)
    "succeeded" => Some(Succeeded)
    "failed" => Some(Failed)
    "cancelled" => Some(Cancelled)
    _ => None
  }
}

///|
/// Decide one Resolution against the Checkpoint closure read in the same
/// store transaction. Dedupe identity is the Resolution CID, which binds the
/// Checkpoint CID: identical redelivery is idempotent, any other Resolution
/// for a closed Checkpoint is a conflict, and an open Checkpoint whose
/// expiration has been reached cannot be resolved.
pub fn decide_resolution_commit(
  checkpoint : SealedCheckpoint,
  closure : CheckpointClosure,
  incoming : VerifiedResolution,
) -> ResolutionCommitAction {
  if incoming.checkpoint_cid != checkpoint.checkpoint_cid {
    return ConflictingResolution
  }
  match closure {
    Resolved(existing) =>
      if existing == incoming.resolution_cid {
        DuplicateResolution
      } else {
        ConflictingResolution
      }
    Expired => CheckpointExpired
    Open =>
      if incoming.verified_at >= checkpoint.checkpoint.expires_at {
        CheckpointExpired
      } else {
        CommitResolution
      }
  }
}

///|
pub fn ResolutionDecision::token(self : ResolutionDecision) -> String {
  match self {
    Approved => "approved"
    Rejected => "rejected"
  }
}

///|
/// Run status entered by committing a verified Resolution.
pub fn resolution_run_status(
  decision : ResolutionDecision,
) -> @publication.RunOutcomeStatus {
  match decision {
    Approved => Resuming
    Rejected => Cancelled
  }
}

///|
fn valid_binding(binding : ResumeBinding) -> Bool {
  valid_cid(binding.authorization_context_cid) &&
  valid_cid(binding.environment_binding_cid)
}

///|
/// A saved claim is busy only while its original lease remains live.
pub fn ResumeIntentView::resume_claim_live_at(
  self : Self,
  now_ms : Int64,
) -> Bool {
  self.state == ResumeClaimed && now_ms < self.lease_expires_ms
}

///|
/// Claim a resume intent with a strictly higher fencing generation. A claim
/// is refused while another claimant holds an unexpired lease. If the bound
/// authorization context or environment binding changed while waiting, the
/// intent is completed with `resuming -> failed` and nothing is dispatched.
pub fn decide_resume_claim(
  intent : ResumeIntentView,
  claimant : String,
  now_ms : Int64,
  lease_ms : Int64,
  bound : ResumeBinding,
  current : ResumeBinding,
) -> Result[ResumeClaimAction, ResumeIssue] {
  if !canonical_text(claimant) {
    return Err(InvalidClaimant)
  }
  let expires = match resume_lease_deadline(now_ms, lease_ms) {
    Ok(expires) => expires
    Err(issue) => return Err(issue)
  }
  if !valid_binding(bound) || !valid_binding(current) {
    return Err(InvalidBinding)
  }
  if intent.generation < 0L {
    return Err(InvalidIntent)
  }
  match intent.state {
    ResumeCompleted => return Ok(ClaimCompleted)
    ResumeClaimed =>
      if intent.resume_claim_live_at(now_ms) {
        return Ok(ClaimBusy)
      }
    ResumePending => ()
  }
  let generation = intent.generation + 1L
  if bound != current {
    return Ok(ClaimInvalidated(generation))
  }
  Ok(ClaimIntent(generation, expires))
}

///|
pub fn resume_lease_deadline(
  now_ms : Int64,
  lease_ms : Int64,
) -> Result[Int64, ResumeIssue] {
  if lease_ms <= 0L || lease_ms > 86_400_000L {
    return Err(InvalidLease)
  }
  if now_ms < 0L || now_ms > 9_007_199_254_740_991L - lease_ms {
    return Err(InvalidClock)
  }
  Ok(now_ms + lease_ms)
}

///|
/// Effect refusal cannot erase already applied or uncertain rows. Preserve
/// the ordinary fence/clock rules, but hold a no-send observation lease before
/// the Set owner decides the terminal outcome. Once recorded, this mode stays
/// observation-only even if the original configuration is restored.
pub fn decide_effect_resume_claim(
  intent : ResumeIntentView,
  claimant : String,
  now_ms : Int64,
  lease_ms : Int64,
  bound : ResumeBinding,
  current : ResumeBinding,
  settlement_only : Bool,
) -> Result[ResumeClaimAction, ResumeIssue] {
  match
    decide_resume_claim(intent, claimant, now_ms, lease_ms, bound, current) {
    Ok(ClaimInvalidated(generation)) =>
      Ok(ClaimSettlement(generation, now_ms + lease_ms))
    Ok(ClaimIntent(generation, expires)) =>
      if settlement_only {
        Ok(ClaimSettlement(generation, expires))
      } else {
        Ok(ClaimIntent(generation, expires))
      }
    result => result
  }
}

///|
/// Fence one mutation of a resume intent or its Run. Only the current
/// claimant, holding the current generation and an unexpired lease, may renew
/// or complete. Everything else is stale and must not change durable state.
pub fn decide_resume_fence(
  intent : ResumeIntentView,
  claim : ResumeClaim,
  now_ms : Int64,
) -> ResumeFenceAction {
  if intent.state == ResumeClaimed &&
    intent.generation == claim.generation &&
    intent.claimant == claim.claimant &&
    now_ms < intent.lease_expires_ms {
    FenceCurrent
  } else {
    FenceStale
  }
}

///|
/// Destinations a resumed Run may reach when its resume intent completes.
/// The transition table has no `resuming -> running`; progress of the
/// resumed continuation stays `resuming` until one of these is committed.
pub fn resume_completion_allowed(to : @publication.RunOutcomeStatus) -> Bool {
  to != Resuming && run_transition_allowed(Resuming, to)
}

///|
/// A refused Effect observation can preserve uncertainty or finish refused
/// work. It cannot cancel away prior outcomes, resume execution, publish a
/// successful Run, or open a fresh Checkpoint.
pub fn effect_settlement_completion_allowed(
  to : @publication.RunOutcomeStatus,
) -> Bool {
  to == Failed || to == NeedsReconciliation
}

///|
/// Exit of a waiting Run whose Checkpoint was rejected or expired, or whose
/// cancellation was admitted, without dispatching the continuation:
/// `cancelled`, or `needs_reconciliation` when earlier Effect outcomes
/// recorded by the Run owner remain unknown.
pub fn waiting_exit_status(
  unknown_effects : Array[String],
) -> @publication.RunOutcomeStatus {
  if unknown_effects.is_empty() {
    Cancelled
  } else {
    NeedsReconciliation
  }
}

///|
/// What committing a verified Resolution does to its Checkpoint's subject. A
/// Run-unit Checkpoint moves its waiting Run (`resuming` on approval; on
/// rejection `cancelled`, or `needs_reconciliation` over the earlier Effect
/// outcomes still unknown). A preparation Checkpoint has no Run: approval
/// continues the same preparation attempt through the resume intent, and
/// rejection ends it without creating a Run.
pub fn resolution_effect(
  checkpoint : SealedCheckpoint,
  decision : ResolutionDecision,
  unknown_effects~ : Array[String] = [],
) -> ResolutionEffect {
  match (checkpoint.checkpoint.subject, decision) {
    (RunUnit(..), Approved) => MoveRun(resolution_run_status(decision))
    (RunUnit(..), Rejected) => MoveRun(waiting_exit_status(unknown_effects))
    (PrepareAttempt(..), Approved) => ContinuePreparation
    (PrepareAttempt(..), Rejected) => EndPreparation
  }
}

///|
/// `terminal_error.code` of a continuation whose bound authorization-context
/// or environment-binding CID no longer revalidates (runtime error phase
/// `admission`).
pub const RESUME_REVALIDATION_FAILED_CODE : String = "ACTQL_E_RESUME_REVALIDATION_FAILED"

///|
/// Exit of a Run-unit continuation whose resume revalidation failed: nothing
/// is dispatched and `resuming` ends `failed`, or `needs_reconciliation` when
/// earlier Effect outcomes remain unknown.
pub fn revalidation_failure_status(
  unknown_effects : Array[String],
) -> @publication.RunOutcomeStatus {
  if unknown_effects.is_empty() {
    Failed
  } else {
    NeedsReconciliation
  }
}
