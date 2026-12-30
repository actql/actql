///|
/// The original physical run row and its current claim. Only a verified
/// stored read can precede another gate or the existing direct ledger.
struct ClientEffectTargetResume {
  prior : ClientDirectEffectPredecessor
  permit : ClientEffectReadPermit
  claim : @checkpoint.ResumeClaim
  entered : Bool
  clock : Int64
  binding : String
}

///|
pub fn ClientEffectClosedOriginal::admit_target_resume(
  self : Self,
  request : ClientRequestIdentity,
  permit : ClientEffectReadPermit,
  intent : String,
  claim : @checkpoint.ResumeClaim,
  binding : String,
  clock : Int64,
) -> Result[ClientEffectTargetResume, ClientEffectResumeAdmissionIssue] {
  let review = permit.review
  let owner = review.owner
  let record = self.checkpoint
  guard self.current is Some((before, (run, _, _))) &&
    run.dispatch_reserved &&
    run.physical_start_claimed &&
    run.effect_material_originals is Some(_) &&
    run.publication_binding == Some(binding) &&
    before.key == client_request_scope_cid(request) &&
    self.request == request &&
    run.request == request &&
    request == owner.request &&
    @publication.publication_contract_identity(run.definition) ==
    owner.definition_cid &&
    record.effect_authorization is Some(gate) &&
    gate.authorities is [reviewer] &&
    review.matches_checkpoint(record.artifact, gate, reviewer) &&
    record.effect_ledger.is_empty() &&
    record.unknown_effects.is_empty() &&
    permit.approval is Some(approval) &&
    approval.prepared_invocation_cid == Some(review.scope_cid) &&
    self.approval == Some(approval) else {
    return Err(ResumeOriginalUnavailable)
  }
  self
  .direct_effect_predecessor(intent, claim, review.resume_binding(), clock)
  .map(prior => {
    prior,
    permit,
    claim,
    clock,
    binding,
    entered: record.source_read_entered_generation == Some(claim.generation),
  })
}

///|
/// Keep the original locator and stage the next waiting row in the same
/// guarded journal mutation. Read and commit share the Run binding only.
pub fn ClientEffectTargetResume::prepare_waiting(
  self : Self,
  locator : ClientJournalPhysicalRow,
  next : @checkpoint.SealedCheckpoint,
  next_binding : @checkpoint.ResumeBinding,
  target : ClientEffectReadWaiting?,
  at : String,
  fund : (Int32, Int32, Int32) -> Bool,
  before_decode : (ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
) -> Result[ClientCheckpointReplacement, ClientCheckpointReplacementIssue] {
  let review = self.permit.review
  let owner = review.owner
  guard review.resume_binding() == next_binding &&
    self.permit.approval is Some(approval) &&
    @values.timestamp_epoch_milliseconds(at) is Some(_) else {
    return Err(ReplacementOriginalChanged)
  }
  if !@checkpoint.resumed_approval_current(approval, at) {
    return Err(ReplacementLeaseEnded)
  }
  let authorization = match target {
    Some(waiting) => {
      let ordered = match waiting.review.owner.subject {
        TargetReadSubject(next_inventory) =>
          owner.subject is TargetReadSubject(prior) &&
          prior == next_inventory &&
          client_effect_target_index(owner.run_id, review.checkpoint_id)
          is Some(index) &&
          client_effect_target_index(owner.run_id, waiting.review.checkpoint_id)
          is Some(after) &&
          after > index
        SourceReadSubject(_, Some(prefix)) =>
          self.entered && prefix.advances(review.source_prefix())
        _ => false
      }
      guard ordered &&
        waiting.review.configuration_cid == review.configuration_cid &&
        waiting.matches_run(
          owner.request,
          owner.allowed,
          owner.definition,
          next,
          next_binding,
        ) else {
        return Err(ReplacementOriginalChanged)
      }
      Some(waiting.gate)
    }
    None => {
      guard next.checkpoint.kind == @checkpoint.EffectSet &&
        admit_client_effect_review_checkpoint_binding(
          owner.allowed,
          owner.definition,
          next.wire,
          client_checkpoint_journal_limits(),
        )
        is Ok(_) else {
        return Err(ReplacementOriginalChanged)
      }
      None
    }
  }
  prepare_client_checkpoint_replacement(
    self.prior.before,
    locator,
    self.claim,
    next_binding,
    self.binding,
    self.clock,
    next,
    at,
    fund,
    before_decode,
    effect_authorization=authorization,
  )
}

///|
/// The direct path still needs its own Effect commit authorization and
/// exact dispatch claims. Never authorize a new send from a read answer.
pub fn ClientEffectTargetResume::prepare_direct_ledger(
  self : Self,
  locator : ClientJournalPhysicalRow,
  preview : @publication.EffectPreviewIdentity,
  continuation_cid : String,
  claims : FixedArray[ClientEffectDispatchClaim],
  fund : (Int32, Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
) -> Result[ClientDirectEffectLedgerPlan, ClientEffectRowDispatchIssue] {
  let owner = self.permit.review.owner
  self.prior.stage_direct_effect_ledger(
    owner.request,
    owner.definition,
    self.binding,
    locator,
    preview,
    continuation_cid,
    claims,
    fund,
  )
}

///|
pub fn ClientEffectTargetResume::checkpoint(
  self : Self,
) -> @checkpoint.SealedCheckpoint {
  self.prior.checkpoint
}
