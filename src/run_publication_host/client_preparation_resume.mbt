///|
/// The caller verifies the reviewer proof, original approval and attestation
/// before this transition. No duplicate can issue another signing use.
pub fn ClientPreparationCheckpoint::answer(
  self : Self,
  verified : @checkpoint.VerifiedResolution,
  at : String,
  cancelled : Bool,
) -> Result[ClientPreparationCheckpoint?, ClientCheckpointAnswerIssue] {
  let limits = client_checkpoint_journal_limits()
  let closure = match self.verified_wire {
    None => @checkpoint.Open
    Some(wire) => {
      guard @checkpoint.inspect_stored_checkpoint_decision(wire, limits)
        is Ok(saved) else {
        return Err(InvalidCheckpointAnswerTransition)
      }
      @checkpoint.Resolved(saved.resolution_cid)
    }
  }
  match @checkpoint.decide_resolution_commit(self.artifact, closure, verified) {
    DuplicateResolution => return Ok(None)
    ConflictingResolution => return Err(ConflictingCheckpointAnswer)
    CheckpointExpired => return Err(ExpiredCheckpointAnswer)
    CommitResolution => ()
  }
  if cancelled {
    return Err(CancelledCheckpointApproval)
  }
  guard @checkpoint.checkpoint_expired_at(self.artifact, at) is Ok(false) else {
    return Err(ExpiredCheckpointAnswer)
  }
  guard self.revision == 0L &&
    verified.checkpoint_cid == self.artifact.checkpoint_cid &&
    @checkpoint.stored_checkpoint_decision_reviewer(verified.wire, limits) ==
    Ok(self.reviewer) else {
    return Err(InvalidCheckpointAnswerTransition)
  }
  let next : @checkpoint.ResumeIntentView? = match
    @checkpoint.resolution_effect(self.artifact, verified.decision) {
    ContinuePreparation if verified.resume_intent_id is Some(_) &&
      verified.resume_intent_id ==
      @checkpoint.resume_intent_id(
        verified.checkpoint_cid,
        verified.resolution_cid,
        limits,
      ) &&
      @checkpoint.resumed_approval(verified.wire, limits) is Ok(approval) &&
      @checkpoint.resumed_approval_current(approval, at) =>
      Some({
        state: ResumePending,
        generation: 0L,
        claimant: "",
        lease_expires_ms: 0L,
      })
    EndPreparation if verified.resume_intent_id is None => None
    _ => return Err(InvalidCheckpointAnswerTransition)
  }
  Ok(
    Some({
      ..self,
      revision: 1L,
      verified_wire: Some(verified.wire),
      resume_intent: next,
    }),
  )
}

///|
/// A lease does not replace the current Account and signature checks. The
/// caller reopens both encrypted originals again on a new connection.
pub struct ClientPreparationLease {
  record : ClientPreparationCheckpoint
  claim : @checkpoint.ResumeClaim
  priv approval : @checkpoint.ResumedApproval
}

///|
pub fn ClientPreparationCheckpoint::claim(
  self : Self,
  original : ClientPreparationMaterial,
  verified : @checkpoint.VerifiedResolution,
  claimant : String,
  now_ms : Int64,
  lease_ms : Int64,
) -> ClientPreparationLease? {
  guard self.artifact == original.artifact &&
    self.request == original.request &&
    self.reviewer == original.reviewer &&
    self.resume_intent is Some(intent) &&
    self.admitted_definition is None &&
    self.verified_wire == Some(verified.wire) &&
    verified.checkpoint_cid == self.artifact.checkpoint_cid &&
    verified.decision == @checkpoint.Approved &&
    @checkpoint.resumed_approval(
      verified.wire,
      client_checkpoint_journal_limits(),
    )
    is Ok(approval) &&
    @values.epoch_milliseconds_timestamp(now_ms) is Some(at) &&
    @checkpoint.resumed_approval_current(approval, at) &&
    @checkpoint.checkpoint_expired_at(self.artifact, at) is Ok(false) &&
    @checkpoint.decide_resume_claim(
      intent,
      claimant,
      now_ms,
      lease_ms,
      self.binding,
      original.binding,
    )
    is Ok(ClaimIntent(generation, deadline)) else {
    return None
  }
  Some({
    record: {
      ..self,
      revision: self.revision + 1L,
      resume_intent: Some({
        state: ResumeClaimed,
        generation,
        claimant,
        lease_expires_ms: deadline,
      }),
    },
    claim: { generation, claimant, },
    approval,
  })
}

///|
pub fn ClientPreparationLease::current(self : Self, now_ms : Int64) -> Bool {
  self.record.resume_intent is Some(intent) &&
  @checkpoint.decide_resume_fence(intent, self.claim, now_ms) ==
  @checkpoint.FenceCurrent &&
  @values.epoch_milliseconds_timestamp(now_ms) is Some(at) &&
  @checkpoint.checkpoint_expired_at(self.record.artifact, at) is Ok(false) &&
  @checkpoint.resumed_approval_current(self.approval, at)
}

///|
/// Only an exact recompile of the original admitted private inputs can
/// complete this intent. Stage this in the same Write as its first Ready.
pub fn ClientPreparationLease::complete(
  self : Self,
  selected : ClientPreparationCheckpoint,
  material : ClientPreparationMaterial,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  now_ms : Int64,
) -> ClientPreparationCheckpoint? {
  guard self.current(now_ms) &&
    self.record == selected &&
    selected.resume_intent is Some(intent) &&
    selected.binding == material.binding &&
    selected.request == material.request &&
    selected.reviewer == material.reviewer &&
    @publication.run_definition_namespace(definition) ==
    Some(material.namespace_id) &&
    selected.artifact == material.artifact &&
    @publication.run_evidence_value_json(compiled.prepared) ==
    @publication.run_evidence_value_json(material.prepared) &&
    check_client_compiled_run_definition(compiled, definition) is Ok(_) &&
    @publication.run_definition_run_id(definition) ==
    Ok(client_request_caller_id(selected.request)) else {
    return None
  }
  Some({
    ..selected,
    revision: selected.revision + 1L,
    admitted_definition: Some(
      @publication.publication_contract_identity(definition),
    ),
    resume_intent: Some({ ..intent, state: ResumeCompleted, }),
  })
}
