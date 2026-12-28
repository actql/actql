///|
/// A process-local handle to an existing common resume claim. It is not a
/// Provider-send capability. Every protected mutation must recheck its fence
/// together with the original Effect Ledger row in the same transaction.
struct NativeClientEffectResumeClaim {
  journal : NativeClientRunJournal
  request : @host.ClientRequestIdentity
  checkpoint_cid : String
  resolution_cid : String
  intent_id : String
  claim : @checkpoint.ResumeClaim
  lease_ms : Int64
  mut acknowledged_expiry_ms : Int64
  ledger_tip : Ref[NativeEffectLedgerTip?]
  // The SAME permission parsed after cryptographic admission above. Retain
  // it on this claim rather than reparsing its immutable wire per target/IO.
  approval : @checkpoint.ResumedApproval
}

///|
pub enum NativeClientEffectResumeAction {
  Claimed(NativeClientEffectResumeClaim)
  SettlementOnly(NativeClientEffectResumeClaim)
  Busy
}

///|
#derive(Eq, @debug.Debug)
pub(all) enum NativeClientEffectResumeFence {
  Current
  SettlementOnly
  Stale
}

///|
priv enum NativeClientEffectResumeObservation {
  ResumeCurrent(NativeClientRunRecord)
  ResumeSettlementOnly
  ResumeStale
}

///|
fn NativeClientRunJournal::claim_effect_resume_with_operations(
  self : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  crypto : @crypto.Library,
  authentication : @checkpoint.HostAuthentication,
  reviewers : Array[@checkpoint.ReviewerAuthority],
  keys : Array[@effect_resolution.NativeEffectHostAuthority],
  claimant : String,
  lease_ms : Int64,
  binding : @checkpoint.ResumeBinding,
  current : () -> Bool,
  clock : () -> (String, Int64),
  operations : NativeClientJournalOperationAccess,
  preflight_scope~ : String? = None,
  expected_revision~ : Int64? = None,
) -> Result[NativeClientEffectResumeAction, NativeClientRunJournalIssue] {
  if !physical_equal(self.database, operations.reads.database) {
    return Err(CustodyLost)
  }
  let reads = Some(operations.reads)

  if !current() {
    return Err(AuthorizationDenied)
  }
  let ledger_tip = Ref(None)
  let preflight = if self.publication_read_locked || self.operation_active {
    self.retained(request, reads~)
  } else {
    self.with_effect_ledger_transaction(ledger_tip, None, operations, write => {
      self.retained(request, reads~, ledger_write=Some(write))
    })
  }
  let before = match preflight {
    Ok(Some(value)) => value
    Ok(_) => return Err(CustodyLost)
    Err(issue) => return Err(issue)
  }
  if expected_revision is Some(revision) && before.revision != revision {
    return Err(Checkpoint(StaleRevision))
  }
  guard before.checkpoint is Some(original) &&
    original.verified_wire is Some(wire) &&
    original.source_read_entered_generation is None &&
    original.resume_intent_id is Some(intent_id) &&
    original.resume_intent is Some(_) &&
    original.state.status == @publication.Resuming else {
    return Err(Checkpoint(NeedsOriginalContinuation))
  }
  let verified = match
    @effect_resolution.admit_native_effect_resolution(
      crypto,
      original.artifact,
      wire,
      authentication,
      reviewers,
      keys,
      current,
      native_checkpoint_limits(),
      preflight_scope~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Checkpoint(Signature(issue)))
  }
  let (at, now_ms) = clock()
  if !current() {
    return Err(AuthorizationDenied)
  }
  guard verified.decision == @checkpoint.Approved &&
    verified.resume_intent_id == Some(intent_id) &&
    original.resolution_cid == Some(verified.resolution_cid) &&
    @checkpoint.resumed_approval(wire, native_checkpoint_limits())
    is Ok(approval) &&
    @checkpoint.resumed_approval_current(approval, at) else {
    return Err(Checkpoint(InvalidMaterial))
  }
  self.with_effect_ledger_transaction(ledger_tip, None, operations, write => {
    let ledger_write = Some(write)
    let record = match self.retained(request, reads~, ledger_write~) {
      Ok(Some(value)) => value
      Ok(None) => return Err(CustodyLost)
      Err(issue) => return Err(issue)
    }
    if record.revision != before.revision {
      return Err(Checkpoint(StaleRevision))
    }
    guard record.checkpoint is Some(checkpoint) &&
      checkpoint.resume_intent is Some(intent) else {
      return Err(Checkpoint(InvalidMaterial))
    }
    // Leave room for the common Owner's strictly increasing generation.
    if intent.generation >= 9223372036854775806L {
      return Err(Checkpoint(Resume(InvalidIntent)))
    }
    let action = match
      @checkpoint.decide_effect_resume_claim(
        intent,
        claimant,
        now_ms,
        lease_ms,
        checkpoint.binding,
        binding,
        checkpoint.settlement_only || record.cancellation_requested(),
      ) {
      Ok(action) => action
      Err(issue) => return Err(Checkpoint(Resume(issue)))
    }
    let (generation, expires, settlement_only) = match action {
      ClaimIntent(generation, expires) => (generation, expires, false)
      ClaimSettlement(generation, expires) => (generation, expires, true)
      ClaimBusy => return Ok(Busy)
      _ => return Err(Checkpoint(InvalidMaterial))
    }
    let next : @checkpoint.ResumeIntentView = {
      state: ResumeClaimed,
      generation,
      claimant,
      lease_expires_ms: expires,
    }
    match
      self.save_with_operations(
        {
          ..record,
          checkpoint: Some({
            ..checkpoint,
            resume_intent: Some(next),
            settlement_only,
          }),
        },
        operations~,
        ledger_write~,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    let claim = {
      journal: self,
      request,
      checkpoint_cid: checkpoint.artifact.checkpoint_cid,
      resolution_cid: verified.resolution_cid,
      intent_id,
      claim: { claimant, generation, },
      lease_ms,
      acknowledged_expiry_ms: expires,
      ledger_tip,
      approval,
    }
    Ok(if settlement_only { SettlementOnly(claim) } else { Claimed(claim) })
  })
}

///|
fn NativeClientRunJournal::observe_effect_resume_locked(
  self : NativeClientRunJournal,
  claim : NativeClientEffectResumeClaim,
  now_ms : Int64,
  reads~ : NativeClientJournalReadAccess? = None,
  ledger_write~ : NativeEffectLedgerWrite? = None,
) -> Result[NativeClientEffectResumeObservation, NativeClientRunJournalIssue] {
  if now_ms < 0L || now_ms > 9007199254740991L {
    return Err(Checkpoint(Resume(InvalidClock)))
  }
  if !physical_equal(self, claim.journal) {
    return Ok(ResumeStale)
  }
  let record = match self.retained(claim.request, reads~, ledger_write~) {
    Ok(Some(value)) => value
    Ok(None) => return Err(CustodyLost)
    Err(issue) => return Err(issue)
  }
  Ok(observe_current_effect_resume(record, claim, now_ms))
}

///|
// The caller owns this exact Run in the active Journal transaction.
// A recovered dispatch checks its new lease against the same observation.
fn observe_current_effect_resume(
  record : NativeClientRunRecord,
  claim : NativeClientEffectResumeClaim,
  now_ms : Int64,
) -> NativeClientEffectResumeObservation {
  guard record.checkpoint is Some(checkpoint) &&
    checkpoint.resume_intent is Some(intent) &&
    checkpoint.artifact.checkpoint_cid == claim.checkpoint_cid &&
    checkpoint.resolution_cid == Some(claim.resolution_cid) &&
    checkpoint.resume_intent_id == Some(claim.intent_id) &&
    checkpoint.state.status == @publication.Resuming else {
    return ResumeStale
  }
  if @checkpoint.decide_resume_fence(intent, claim.claim, now_ms) !=
    @checkpoint.FenceCurrent {
    return ResumeStale
  }
  if checkpoint.settlement_only || record.cancellation_requested() {
    ResumeSettlementOnly
  } else {
    ResumeCurrent(record)
  }
}

///|
fn NativeClientRunJournal::effect_resume_fence_locked(
  self : Self,
  claim : NativeClientEffectResumeClaim,
  now_ms : Int64,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[NativeClientEffectResumeFence, NativeClientRunJournalIssue] {
  self
  .observe_effect_resume_locked(claim, now_ms, reads~)
  .map(observed => {
    match observed {
      ResumeCurrent(_) => Current
      ResumeSettlementOnly => SettlementOnly
      ResumeStale => Stale
    }
  })
}

///|
// Return the exact Run admitted by this fence to the original Write. Its
// caller still checks current authority at any later mutation boundary.
fn NativeClientRunJournal::require_current_effect_resume_record_locked(
  self : Self,
  claim : NativeClientEffectResumeClaim,
  now_ms : Int64,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[NativeClientRunRecord, NativeClientRunJournalIssue] {
  self
  .observe_effect_resume_locked(claim, now_ms, reads~)
  .bind(observed => observed.require_current_record())
}

///|
fn NativeClientEffectResumeObservation::require_current_record(
  self : Self,
) -> Result[NativeClientRunRecord, NativeClientRunJournalIssue] {
  match self {
    ResumeCurrent(record) => Ok(record)
    ResumeStale => Err(Checkpoint(StaleRevision))
    ResumeSettlementOnly => Err(AuthorizationDenied)
  }
}

///|
fn NativeClientRunJournal::require_current_effect_resume_fence_locked(
  self : Self,
  claim : NativeClientEffectResumeClaim,
  now_ms : Int64,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[Unit, NativeClientRunJournalIssue] {
  self
  .require_current_effect_resume_record_locked(claim, now_ms, reads~)
  .map(_ => ())
}

///|
/// A diagnostic observation, not a send permit: the caller must not cache a
/// successful result across an await or use it instead of a transactional row
/// claim. Cancellation keeps observation/cleanup responsibility but fences send.
fn NativeClientRunJournal::effect_resume_fence_with_operations(
  self : NativeClientRunJournal,
  claim : NativeClientEffectResumeClaim,
  current : () -> Bool,
  clock : () -> Int64,
  operations : NativeClientJournalOperationAccess,
) -> Result[NativeClientEffectResumeFence, NativeClientRunJournalIssue] {
  if !physical_equal(self.database, operations.reads.database) {
    return Err(CustodyLost)
  }
  let reads = Some(operations.reads)

  if !current() {
    return Err(AuthorizationDenied)
  }
  let at = clock()
  if !current() {
    return Err(AuthorizationDenied)
  }
  self.transaction_with_reads(
    () => self.effect_resume_fence_locked(claim, at, reads~),
    reads~,
  )
}

///|
fn NativeClientEffectResumeClaim::renew_after_ms(self : Self) -> Int64 {
  let interval = Int64::max(1L, self.lease_ms / 3L)
  self.acknowledged_expiry_ms - self.lease_ms + interval
}

///|
fn NativeClientEffectResumeClaim::renewal_due(self : Self, now : Int64) -> Bool {
  now >= self.renew_after_ms()
}

///|
// Advance only the still-current deadline. The exact claim, approval and
// Effect history remain on the original Run. A lost COMMIT acknowledgement
// cannot advance the deadline held by the caller.
fn NativeClientRunJournal::renew_effect_resume_with_operations(
  self : Self,
  claim : NativeClientEffectResumeClaim,
  current : () -> Bool,
  clock : () -> Int64,
  operations : NativeClientJournalOperationAccess,
  target_owner~ : NativeClientWorkFirstStart? = None,
) -> Result[Unit, NativeClientRunJournalIssue] {
  guard physical_equal(self.database, operations.reads.database) else {
    return Err(CustodyLost)
  }
  let reads = Some(operations.reads)
  self
  .transaction_with_reads(
    () => {
      guard current() else { return Err(AuthorizationDenied) }
      let now = clock()
      let record = match self.observe_effect_resume_locked(claim, now, reads~) {
        Ok(ResumeCurrent(record)) => record
        Ok(ResumeSettlementOnly) if target_owner is Some(_) =>
          return Err(AuthorizationDenied)
        Ok(ResumeSettlementOnly) => return Ok(None)
        Ok(ResumeStale) => return Err(Checkpoint(StaleRevision))
        Err(issue) => return Err(issue)
      }
      guard record.checkpoint is Some(checkpoint) &&
        checkpoint.resume_intent is Some(intent) else {
        return Err(CustodyLost)
      }
      match target_owner {
        None => {
          guard checkpoint.artifact.checkpoint.kind == @checkpoint.EffectSet else {
            return Err(CustodyLost)
          }
        }
        Some(start) => {
          guard start.target_claim() is Some(owner) &&
            physical_equal(owner.lease, claim) &&
            checkpoint.artifact.checkpoint.kind == @checkpoint.ReadAccess &&
            @host.client_effect_run_checkpoint(checkpoint.artifact) &&
            intent.lease_expires_ms == claim.acknowledged_expiry_ms &&
            start.owns_target_model_run(record) else {
            return Err(Checkpoint(StaleRevision))
          }
        }
      }
      let expires = match
        @checkpoint.resume_lease_deadline(now, claim.lease_ms) {
        Ok(value) => value
        Err(issue) => return Err(Checkpoint(Resume(issue)))
      }
      if expires <= intent.lease_expires_ms || !claim.renewal_due(now) {
        return Ok(None)
      }
      guard @values.epoch_milliseconds_timestamp(now) is Some(at) &&
        @checkpoint.resumed_approval_current(claim.approval, at) else {
        return Err(Checkpoint(InvalidMaterial))
      }
      let next = {
        ..record,
        checkpoint: Some({
          ..checkpoint,
          resume_intent: Some({ ..intent, lease_expires_ms: expires, }),
        }),
      }
      let revision = match self.save_observed_run(next, record, operations) {
        Ok(saved) => saved.revision
        Err(issue) => return Err(issue)
      }
      let before_commit = clock()
      guard before_commit >= now && before_commit < intent.lease_expires_ms else {
        return Err(Checkpoint(StaleRevision))
      }
      guard current() &&
        @values.epoch_milliseconds_timestamp(before_commit) is Some(at) &&
        @checkpoint.resumed_approval_current(claim.approval, at) else {
        return Err(AuthorizationDenied)
      }
      Ok(Some((expires, revision)))
    },
    reads~,
  )
  .map(acknowledged => {
    if acknowledged is Some((expires, revision)) {
      claim.acknowledged_expiry_ms = expires
      if target_owner is Some(start) {
        start.observed_revision = revision
      }
    }
  })
}
