///|
/// A protected registration must be selected by the current Host. Neither
/// its label nor equal public data proves a current key or approval.
pub(all) struct ClientEffectResolutionReviewer {
  registration : @checkpoint.ReviewerAuthority
  policy_cid : String
}

///|
pub(all) enum ClientEffectResolutionOriginalIssue {
  InvalidOriginal
  ReviewerRefused
  ReviewerActorMismatch
  Resolution(@checkpoint.ResolutionIssue)
  State(@checkpoint.RunStateWireIssue)
  Resume(@checkpoint.ResumeIssue)
  ResumeFenceStale
  Encoding
}

///|
priv enum ClientEffectResolutionSource {
  LocalReview(ClientEffectSavedReviewConfirmation)
  ConfiguredWaiting(ClientEffectWaitingOriginal)
  ConfiguredClosed(ClientEffectClosedOriginal)
  ConfiguredReadWaiting(ClientEffectWaitingOriginal)
  ConfiguredReadClosed(ClientEffectClosedOriginal)
  ConfiguredClosedEffectRecord(
    ClientRequestIdentity,
    ClientCheckpointJournalRecord,
  )
  ConfiguredClosedModel(ClientRequestIdentity, ClientCheckpointJournalRecord)
  ConfiguredModel(
    ClientModelWaitingOriginal,
    @checkpoint.ModelCheckpointBinding,
  )
}

///|
fn ClientEffectResolutionSource::waiting(
  self : Self,
) -> ClientEffectWaitingOriginal? {
  match self {
    LocalReview(review) => Some(review.reference.waiting)
    ConfiguredWaiting(waiting) => Some(waiting)
    ConfiguredClosed(_)
    | ConfiguredReadWaiting(_)
    | ConfiguredReadClosed(_)
    | ConfiguredClosedEffectRecord(_, _)
    | ConfiguredClosedModel(_, _)
    | ConfiguredModel(_, _) => None
  }
}

///|
fn ClientEffectResolutionSource::active(
  self : Self,
) -> (
  ClientRunJournalEncoding,
  ClientCheckpointJournalRecord,
  ClientSavedSubmissionSnapshot,
)? {
  match self {
    LocalReview({ reference: { waiting, .. }, .. })
    | ConfiguredWaiting(waiting)
    | ConfiguredReadWaiting(waiting) =>
      Some((waiting.run, waiting.checkpoint, waiting.submission))
    ConfiguredModel(waiting, _) =>
      Some((waiting.run, waiting.checkpoint, waiting.submission))
    ConfiguredClosed(_)
    | ConfiguredReadClosed(_)
    | ConfiguredClosedEffectRecord(_, _)
    | ConfiguredClosedModel(_, _) => None
  }
}

///|
fn ClientEffectResolutionSource::subject(
  self : Self,
) -> (ClientRequestIdentity, ClientCheckpointJournalRecord) {
  match self {
    LocalReview({ reference: { waiting, .. }, .. })
    | ConfiguredWaiting(waiting)
    | ConfiguredReadWaiting(waiting) =>
      (waiting.run.request, waiting.checkpoint)
    ConfiguredClosed(closed) | ConfiguredReadClosed(closed) =>
      (closed.request, closed.checkpoint)
    ConfiguredClosedEffectRecord(request, checkpoint)
    | ConfiguredClosedModel(request, checkpoint) => (request, checkpoint)
    ConfiguredModel(model, _) => (model.run.request, model.checkpoint)
  }
}

///|
priv enum ClientEffectResolutionCandidate {
  AdmittedAnswer(@checkpoint.AdmittedResolution)
  AnswerToClosedModel(ClientEffectClosedAnswer)
}

///|
/// One candidate signed answer's existing two proof coordinates. Only the
/// trusted Host's exact physical verifier can advance this original.
pub struct ClientEffectResolutionProofChallenge {
  priv original : ClientEffectResolutionSource
  priv candidate : ClientEffectResolutionCandidate
  at : String
  actor : String
  resolution_proof : (String, String, String)
  approval_proof : (String, String, String)?
}

///|
/// Retain the exact waiting Run with the admitted decision before the
/// independent Host attestation role acquires its key.
pub struct ClientEffectResolutionAttestationOriginal {
  priv original : ClientEffectResolutionSource
  priv candidate : ClientEffectResolutionCandidate
  at : String
}

///|
pub struct ClientEffectResolutionJournalDecision {
  before : ClientJournalPhysicalRow
  body : Bytes
  verified : @checkpoint.VerifiedResolution
  state : @checkpoint.RunStateView
  request : ClientRequestIdentity
  definition : @publication.PublicationContract
  checkpoint_id : String
  checkpoint_kind : @checkpoint.CheckpointKind
}

///|
pub(all) enum ClientConfiguredEffectAnswer {
  AnswerDecision(ClientEffectResolutionJournalDecision)
  CloseExpiredCheckpoint
}

///|
pub(all) enum ClientEffectClosedAnswer {
  RepeatAnswer(@checkpoint.ResolutionDecision, String, String)
  ConflictingAnswer
  ExpiredAnswer
}

///|
/// The shared answer progression returns a target only for the retained
/// original decision. A target still needs its own current resume claim.
pub(all) enum ClientConfiguredCheckpointReply {
  CommittedCheckpointAnswer(ClientEffectResolutionJournalDecision)
  DuplicateCheckpointAnswer(
    @checkpoint.ResolutionDecision,
    String,
    String,
    (String, String)?,
    (String, String)?,
    (String, String)?,
  )
  ConflictingCheckpointAnswer
  ExpiredCheckpointAnswer
}

///|
/// The acknowledged Model answer may hand the same Checkpoint and Run to
/// the resume owner. Returning these identities does not acquire a claim.
pub fn ClientConfiguredCheckpointReply::model_resume_target(
  self : Self,
) -> (String, String)? {
  match self {
    CommittedCheckpointAnswer(decision) if decision.checkpoint_kind ==
      @checkpoint.ModelInvocation &&
      decision.verified.decision == @checkpoint.Approved &&
      decision.verified.resume_intent_id is Some(_) &&
      decision.state.status == @publication.Resuming =>
      Some(
        (
          decision.checkpoint_id,
          @publication.publication_contract_identity(decision.definition),
        ),
      )
    DuplicateCheckpointAnswer(@checkpoint.Approved, _, _, _, target, _) =>
      target
    _ => None
  }
}

///|
/// Project the committed or recovered decision to the existing Client wire.
pub fn client_checkpoint_resolution_decision_wire(
  checkpoint_cid : String,
  status : String,
  decision : @checkpoint.ResolutionDecision,
  resolution_cid : String,
) -> String {
  let disposition = if decision == @checkpoint.Approved {
    "approved"
  } else {
    "rejected"
  }
  (
    {
      "checkpointCid": Json(checkpoint_cid),
      "status": Json(status),
      "decision": Json(disposition),
      "resolutionCid": Json(resolution_cid),
    } : Json).stringify()
}

///|
pub fn client_checkpoint_resolution_refusal_wire(
  checkpoint_cid : String,
  status : String,
  reason : String,
) -> String {
  (
    {
      "checkpointCid": Json(checkpoint_cid),
      "status": Json(status),
      "reason": Json(reason),
    } : Json).stringify()
}

///|
/// Preserve the requested identity and the original decision receipt. A
/// mismatched committed or retained receipt cannot acknowledge this item.
pub fn ClientConfiguredCheckpointReply::client_resolution_wire(
  self : Self,
  checkpoint_cid : String,
) -> String? {
  match self {
    CommittedCheckpointAnswer(answer) if answer.verified.checkpoint_cid ==
      checkpoint_cid =>
      Some(
        client_checkpoint_resolution_decision_wire(
          checkpoint_cid,
          "committed",
          answer.verified.decision,
          answer.verified.resolution_cid,
        ),
      )
    DuplicateCheckpointAnswer(decision, checkpoint, resolution, _, _, _) if checkpoint ==
      checkpoint_cid =>
      Some(
        client_checkpoint_resolution_decision_wire(
          checkpoint_cid, "duplicate", decision, resolution,
        ),
      )
    ConflictingCheckpointAnswer =>
      Some(
        client_checkpoint_resolution_refusal_wire(
          checkpoint_cid, "conflicting", "CheckpointResolutionConflict",
        ),
      )
    ExpiredCheckpointAnswer =>
      Some(
        client_checkpoint_resolution_refusal_wire(
          checkpoint_cid, "expired", "CheckpointExpired",
        ),
      )
    _ => None
  }
}

///|
/// Choose between acknowledging the retained decision and applying the
/// existing original Write. The supplied Write owns the physical transaction
/// and returns only after COMMIT or a typed failure.
pub fn[E] ClientEffectResolutionAttestationOriginal::finish_configured_answer(
  self : Self,
  write : (Self) -> Result[ClientConfiguredEffectAnswer, E],
) -> Result[ClientConfiguredCheckpointReply, E] {
  match self.closed_answer() {
    Some(RepeatAnswer(decision, checkpoint, resolution)) =>
      Ok(
        DuplicateCheckpointAnswer(
          decision,
          checkpoint,
          resolution,
          self.pending_approved_resume(),
          self.pending_model_resume(),
          self.pending_read_resume(),
        ),
      )
    Some(ConflictingAnswer) => Ok(ConflictingCheckpointAnswer)
    Some(ExpiredAnswer) => Ok(ExpiredCheckpointAnswer)
    None =>
      write(self).map(answer => {
        match answer {
          AnswerDecision(decision) => CommittedCheckpointAnswer(decision)
          CloseExpiredCheckpoint => ExpiredCheckpointAnswer
        }
      })
  }
}

///|
fn admit_waiting_checkpoint_resolution(
  original : ClientCheckpointJournalRecord,
  signed : @checkpoint.CheckpointResolutionProofInput,
  approval_evidence_wire : String?,
  authentication : @checkpoint.HostAuthentication,
  at : String,
  model_binding? : @checkpoint.ModelCheckpointBinding,
) -> Result[@checkpoint.AdmittedResolution, @checkpoint.ResolutionIssue] {
  let authorities = match original.effect_authorization {
    Some(gate) => gate.authorities
    None =>
      [
        {
          key_id: authentication.key_id,
          reviewer_id: authentication.reviewer_id,
        },
      ]
  }
  signed.admit(
    original.artifact,
    approval_evidence_wire,
    authentication,
    authorities,
    at,
    model_binding?,
  )
}

///|
/// Verify both existing reviewer proof preimages under the same original
/// registration and current waiting checkpoint. No Host key is used here.
pub fn prepare_client_effect_resolution_proof_challenge(
  review : ClientEffectSavedReviewConfirmation,
  resolution_wire : String,
  approval_evidence_wire : String?,
  selected : ClientEffectResolutionReviewer,
  at : String,
  current : () -> Bool,
  limits : @checkpoint.WireLimits,
) -> Result[
  ClientEffectResolutionProofChallenge,
  ClientEffectResolutionOriginalIssue,
] {
  prepare_waiting_effect_resolution_proof(
    LocalReview(review),
    () => {
      @checkpoint.read_checkpoint_resolution_proof_input(
        resolution_wire, limits,
      )
    },
    approval_evidence_wire,
    selected,
    at,
    current,
    limits,
  )
}

///|
pub(all) enum ClientConfiguredResolutionOriginal {
  EffectResolutionOriginal(ClientEffectCheckpointOriginal)
  ReadAccessResolutionOriginal(ClientEffectCheckpointOriginal)
  ClosedEffectResolutionRecord(
    ClientRequestIdentity,
    ClientCheckpointJournalRecord,
  )
  ClosedModelResolutionOriginal(
    ClientRequestIdentity,
    ClientCheckpointJournalRecord,
  )
  ModelResolutionOriginal(
    ClientModelWaitingOriginal,
    @checkpoint.ModelCheckpointBinding,
  )
}

///|
/// The configured gate selects the exact original Checkpoint named by
/// the signed answer using the caller's single physical Read.
pub fn[E] prepare_client_configured_checkpoint_resolution(
  checkpoint_cid : String,
  resolution_wire : String,
  approval_evidence_wire : String?,
  at : String,
  current : () -> Bool,
  limits : @checkpoint.WireLimits,
  fund_input : (Int32, Int32, Int32) -> Bool,
  select_reviewer : (String) -> ClientEffectResolutionReviewer?,
  read_original : (String) -> Result[ClientConfiguredResolutionOriginal, E],
  refuse : (ClientEffectResolutionOriginalIssue) -> E,
  actor_after_original~ : Bool = false,
) -> Result[ClientEffectResolutionProofChallenge, E] {
  if !current() {
    return Err(refuse(ReviewerRefused))
  }
  let approval = approval_evidence_wire.unwrap_or("")
  guard @scalar.admit_utf8_length(resolution_wire, limits.max_wire_bytes)
    is Ok(resolution_bytes) &&
    @scalar.admit_utf8_length(approval, limits.max_wire_bytes)
    is Ok(approval_bytes) else {
    return Err(refuse(Encoding))
  }
  let nodes = Int32::min(resolution_bytes, limits.max_nodes) +
    Int32::min(approval_bytes, limits.max_nodes)
  if !fund_input(resolution_bytes + approval_bytes, nodes, limits.max_depth) {
    return Err(refuse(Encoding))
  }
  let signed = match
    @checkpoint.read_checkpoint_resolution_proof_input(resolution_wire, limits) {
    Ok(value) => value
    Err(issue) => return Err(refuse(Resolution(issue)))
  }
  guard signed.checkpoint_reference() is Some((checkpoint_id, signed_cid)) else {
    return Err(refuse(InvalidOriginal))
  }
  if signed_cid != checkpoint_cid {
    return Err(
      refuse(
        Resolution(@checkpoint.CheckpointBindingMismatch("checkpoint_cid")),
      ),
    )
  }
  guard select_reviewer(signed.key_id) is Some(selected) else {
    return Err(refuse(ReviewerRefused))
  }
  // The installed legacy signed entry matches the key's transport principal
  // before its read and the signed actor during proof authentication.
  if !actor_after_original && signed.actor != selected.registration.reviewer_id {
    return Err(refuse(ReviewerRefused))
  }
  read_original(checkpoint_id).bind(selected_original => {
    let source = match selected_original {
      EffectResolutionOriginal(PendingEffect(waiting)) =>
        ConfiguredWaiting(waiting)
      EffectResolutionOriginal(ClosedEffect(closed)) => ConfiguredClosed(closed)
      ReadAccessResolutionOriginal(PendingEffect(waiting)) =>
        ConfiguredReadWaiting(waiting)
      ReadAccessResolutionOriginal(ClosedEffect(closed)) =>
        ConfiguredReadClosed(closed)
      ClosedEffectResolutionRecord(request, checkpoint) => {
        guard client_effect_run_checkpoint(checkpoint.artifact) &&
          checkpoint.verified_wire is Some(_) else {
          return Err(refuse(InvalidOriginal))
        }
        ConfiguredClosedEffectRecord(request, checkpoint)
      }
      ClosedModelResolutionOriginal(request, checkpoint) =>
        ConfiguredClosedModel(request, checkpoint)
      ModelResolutionOriginal(waiting, binding) =>
        ConfiguredModel(waiting, binding)
    }
    let (_, checkpoint) = source.subject()
    guard checkpoint.artifact.checkpoint_cid == checkpoint_cid &&
      (
        checkpoint.effect_authorization is Some(_) ||
        source is ConfiguredClosedEffectRecord(_, _)
      ) else {
      return Err(refuse(InvalidOriginal))
    }
    prepare_waiting_effect_resolution_proof(
      source,
      () => Ok(signed),
      approval_evidence_wire,
      selected,
      at,
      current,
      limits,
    ).map_err(refuse)
  })
}

///|
fn prepare_waiting_effect_resolution_proof(
  original : ClientEffectResolutionSource,
  load_proof : () -> Result[
    @checkpoint.CheckpointResolutionProofInput,
    @checkpoint.ResolutionIssue,
  ],
  approval_evidence_wire : String?,
  selected : ClientEffectResolutionReviewer,
  at : String,
  current : () -> Bool,
  limits : @checkpoint.WireLimits,
) -> Result[
  ClientEffectResolutionProofChallenge,
  ClientEffectResolutionOriginalIssue,
] {
  let (request, record) = original.subject()
  let checkpoint = record.artifact
  let authority = selected.registration
  let can_authenticate = match
    @checkpoint.checkpoint_expired_at(checkpoint, at) {
    Ok(false) => true
    Ok(true) => !(original is LocalReview(_))
    Err(_) => false
  }
  guard current() &&
    can_authenticate &&
    valid_client_request_cid(selected.policy_cid) &&
    load_proof() is Ok(signed) &&
    signed.key_id == authority.key_id else {
    return Err(ReviewerRefused)
  }
  if signed.actor != authority.reviewer_id {
    return Err(ReviewerActorMismatch)
  }
  if !current() {
    return Err(ReviewerRefused)
  }
  let authentication : @checkpoint.HostAuthentication = {
    key_id: signed.key_id,
    reviewer_id: signed.actor,
    expected_authority_scope_cid: client_request_authority_scope_cid(request),
    authority_context_cid: record.binding.authorization_context_cid,
    policy_cid: selected.policy_cid,
    proof_preimage: signed.preimage,
  }
  let (candidate, approval_proof) = match original {
    ConfiguredClosedModel(_, _) => {
      guard record.effect_authorization is Some(gate) else {
        return Err(InvalidOriginal)
      }
      let proof = match
        signed.closed_model_proof(
          checkpoint,
          approval_evidence_wire,
          authentication,
          gate.authorities,
          at,
          record.verified_wire,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Resolution(issue))
      }
      let reply = classify_closed_checkpoint_answer(
        record,
        proof.decision,
        checkpoint.checkpoint_cid,
        proof.resolution_cid,
      )
      (AnswerToClosedModel(reply), proof.approval_proof)
    }
    _ => {
      let model_binding = match original {
        ConfiguredModel(_, binding) => Some(binding)
        _ => None
      }
      let admitted = match
        admit_waiting_checkpoint_resolution(
          record,
          signed,
          approval_evidence_wire,
          authentication,
          at,
          model_binding?,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Resolution(issue))
      }
      let approval_proof = match admitted.approval_proof_materials(limits) {
        Err(issue) => return Err(Resolution(issue))
        Ok(value) => value
      }
      (AdmittedAnswer(admitted), approval_proof)
    }
  }
  if approval_proof is Some((approval_key, _, _)) &&
    signed.key_id != approval_key {
    return Err(ReviewerRefused)
  }
  if !current() {
    return Err(ReviewerRefused)
  }
  Ok({
    original,
    candidate,
    at,
    actor: signed.actor,
    resolution_proof: (signed.key_id, signed.preimage, signed.signature),
    approval_proof,
  })
}

///|
/// Read the candidate's exact existing unsigned-CID proof coordinates. This
/// is DATA so the physical Reviewer verifier can verify both signatures.
pub fn ClientEffectResolutionProofChallenge::proofs(
  self : ClientEffectResolutionProofChallenge,
) -> (String, (String, String, String), (String, String, String)?) {
  (self.actor, self.resolution_proof, self.approval_proof)
}

///|
/// Restate currentness before and after each physical verification. A refused
/// signature retains this challenge and cannot borrow the Host signing role.
pub fn ClientEffectResolutionProofChallenge::verified(
  self : ClientEffectResolutionProofChallenge,
  current : () -> Bool,
  verify : (String, String, String) -> Bool,
) -> Result[
  ClientEffectResolutionAttestationOriginal,
  ClientEffectResolutionOriginalIssue,
] {
  let (key, cid, signature) = self.resolution_proof
  if !current() || !verify(key, cid, signature) || !current() {
    return Err(ReviewerRefused)
  }
  if self.approval_proof is Some((key, cid, signature)) {
    if !verify(key, cid, signature) || !current() {
      return Err(ReviewerRefused)
    }
  }
  Ok({ original: self.original, candidate: self.candidate, at: self.at, })
}

///|
/// The only CID text the independent Host attestation role may sign here.
pub fn ClientEffectResolutionAttestationOriginal::attestation_preimage(
  self : ClientEffectResolutionAttestationOriginal,
) -> String? {
  self.admitted_answer().map(answer => answer.attestation_preimage)
}

///|
fn ClientEffectResolutionAttestationOriginal::admitted_answer(
  self : Self,
) -> @checkpoint.AdmittedResolution? {
  match self.candidate {
    AdmittedAnswer(answer) => Some(answer)
    AnswerToClosedModel(_) => None
  }
}

///|
/// The prepared Host attestation and the exact Model scope jointly admitted by
/// the original Reviewer proof. Only the common answer path creates it.
pub struct ClientConfiguredModelHostAnswerOriginal {
  admitted : @checkpoint.AdmittedResolution
  priv binding : @checkpoint.ModelCheckpointBinding
}

///|
pub fn ClientConfiguredModelHostAnswerOriginal::signing_target(
  self : Self,
) -> (String, String) {
  self.binding.signing_target()
}

///|
/// Lend the original Model answer for the independent registered Host signer.
pub fn ClientEffectResolutionAttestationOriginal::prepared_model_host_answer(
  self : Self,
) -> ClientConfiguredModelHostAnswerOriginal? {
  guard self.original is ConfiguredModel(_, binding) else { return None }
  self.admitted_answer().map(admitted => { admitted, binding, })
}

///|
/// A signed repeat identifies the acknowledged stored decision. It borrows
/// no new signing key and supplies no new resume intent.
pub fn ClientEffectResolutionAttestationOriginal::closed_answer(
  self : Self,
) -> ClientEffectClosedAnswer? {
  match (self.original, self.candidate) {
    (_, AnswerToClosedModel(answer)) => Some(answer)
    (ConfiguredClosedEffectRecord(_, checkpoint), AdmittedAnswer(answer)) =>
      Some(
        classify_closed_checkpoint_answer(
          checkpoint,
          answer.decision,
          answer.checkpoint_cid,
          answer.resolution_cid,
        ),
      )
    (
      ConfiguredClosed(closed)
      | ConfiguredReadClosed(closed),
      AdmittedAnswer(answer),
    ) =>
      Some(
        classify_closed_checkpoint_answer(
          closed.checkpoint,
          answer.decision,
          answer.checkpoint_cid,
          answer.resolution_cid,
        ),
      )
    _ => None
  }
}

///|
/// The proof was checked on this closed Model checkpoint. The caller still
/// claims its durable intent before preparing or issuing any provider call.
pub fn ClientEffectResolutionAttestationOriginal::pending_model_resume(
  self : Self,
) -> (String, String)? {
  guard self.original is ConfiguredClosedModel(_, checkpoint) &&
    checkpoint.state.status == @publication.Resuming &&
    checkpoint.artifact.checkpoint.subject
    is @checkpoint.RunUnit(run_definition_cid~, ..) else {
    return None
  }
  Some((checkpoint.artifact.checkpoint.checkpoint_id, run_definition_cid))
}

///|
fn classify_closed_checkpoint_answer(
  original : ClientCheckpointJournalRecord,
  decision : @checkpoint.ResolutionDecision,
  checkpoint_cid : String,
  resolution_cid : String,
) -> ClientEffectClosedAnswer {
  match original.resolution_cid {
    Some(cid) if cid == resolution_cid =>
      RepeatAnswer(decision, checkpoint_cid, cid)
    Some(_) => ConflictingAnswer
    None => ExpiredAnswer
  }
}

///|
pub(all) enum ClientCheckpointAnswerMutation {
  RetainCheckpointAnswer
  WriteCheckpointAnswer(ClientCheckpointJournalRecord)
}

///|
pub(all) enum ClientCheckpointAnswerIssue {
  ConflictingCheckpointAnswer
  ExpiredCheckpointAnswer
  CancelledCheckpointApproval
  InvalidCheckpointAnswerTransition
  CheckpointAnswerState(@checkpoint.RunStateWireIssue)
}

///|
/// Decide a verified answer against this original and prepare its complete
/// successor. The caller retains its existing Write and acknowledges that
/// same successor. Configured Writes check their deadline separately because
/// they also close an expired waiting Checkpoint in that Write.
pub fn ClientCheckpointJournalRecord::prepare_verified_answer(
  self : Self,
  verified : @checkpoint.VerifiedResolution,
  at : String,
  limits : @checkpoint.WireLimits,
  check_commit_deadline~ : Bool,
  cancellation_requested~ : Bool,
) -> Result[ClientCheckpointAnswerMutation, ClientCheckpointAnswerIssue] {
  if self.resolution_cid is Some(_) {
    guard verified.checkpoint_cid == self.artifact.checkpoint_cid else {
      return Err(ConflictingCheckpointAnswer)
    }
    return match
      classify_closed_checkpoint_answer(
        self,
        verified.decision,
        verified.checkpoint_cid,
        verified.resolution_cid,
      ) {
      RepeatAnswer(_, _, _) => Ok(RetainCheckpointAnswer)
      ConflictingAnswer => Err(ConflictingCheckpointAnswer)
      ExpiredAnswer => Err(ExpiredCheckpointAnswer)
    }
  }
  match
    @checkpoint.decide_resolution_commit(
      self.artifact,
      @checkpoint.Open,
      verified,
    ) {
    CommitResolution => ()
    ConflictingResolution => return Err(ConflictingCheckpointAnswer)
    CheckpointExpired => return Err(ExpiredCheckpointAnswer)
    DuplicateResolution => return Ok(RetainCheckpointAnswer)
  }
  if check_commit_deadline &&
    @checkpoint.checkpoint_expired_at(self.artifact, at) != Ok(false) {
    return Err(ExpiredCheckpointAnswer)
  }
  if cancellation_requested && verified.decision == @checkpoint.Approved {
    return Err(CancelledCheckpointApproval)
  }
  let approved = verified.decision == @checkpoint.Approved
  guard @checkpoint.resolution_effect(
      self.artifact,
      verified.decision,
      unknown_effects=self.unknown_effects,
    )
    is @checkpoint.MoveRun(next) &&
    @checkpoint.run_transition_allowed(self.state.status, next) else {
    return Err(InvalidCheckpointAnswerTransition)
  }
  let wire = if approved {
    @checkpoint.issue_lifecycle_run_state(
      self.state.run_id,
      next,
      at,
      self.declared_results,
      limits,
    )
  } else {
    @checkpoint.issue_waiting_exit_run_state(
      self.state.run_id,
      at,
      self.declared_results,
      self.unknown_effects,
      limits,
    )
  }
  wire
  .bind(wire => @checkpoint.admit_run_state_wire(wire, limits))
  .map_err(issue => ClientCheckpointAnswerIssue::CheckpointAnswerState(issue))
  .map(state => {
    WriteCheckpointAnswer({
      ..self,
      updated_at: at,
      state,
      resolution_cid: Some(verified.resolution_cid),
      verified_wire: Some(verified.wire),
      resume_intent_id: verified.resume_intent_id,
      resume_intent: verified.resume_intent_id.map(_ => {
        state: @checkpoint.ResumePending,
        generation: 0L,
        claimant: "",
        lease_expires_ms: 0L,
      }),
      settlement_only: false,
    })
  })
}

///|
/// A verified duplicate can identify the same incomplete Run for the existing
/// claim operation. It neither creates an intent nor extends its lease.
pub fn ClientEffectResolutionAttestationOriginal::pending_approved_resume(
  self : Self,
) -> (String, String)? {
  guard self.original is ConfiguredClosed(closed) &&
    self.candidate is AdmittedAnswer(answer) &&
    answer.decision == @checkpoint.Approved &&
    closed.checkpoint.resolution_cid == Some(answer.resolution_cid) else {
    return None
  }
  closed.pending_approved_run().map(value => (value.0, value.2))
}

///|
pub fn ClientEffectResolutionAttestationOriginal::pending_read_resume(
  self : Self,
) -> (String, String)? {
  guard self.original is ConfiguredReadClosed(closed) &&
    self.candidate is AdmittedAnswer(answer) &&
    answer.decision == @checkpoint.Approved &&
    closed.checkpoint.resolution_cid == Some(answer.resolution_cid) else {
    return None
  }
  closed.pending_approved_read_run().map(value => (value.0, value.2))
}

///|
/// Discovery grants no execution authority. The claimant must reopen the
/// same approval and acquire its original resume intent before dispatch.
pub fn ClientEffectClosedOriginal::pending_approved_run(
  self : Self,
) -> (String, String, String)? {
  self.pending_approved_checkpoint_run(@checkpoint.EffectSet)
}

///|
/// Discovery cannot authorize a Target read or reserve an Effect send.
pub fn ClientEffectClosedOriginal::pending_approved_read_run(
  self : Self,
) -> (String, String, String)? {
  guard self.current is Some((_, (run, _, _))) &&
    !run.cancellation_requested() &&
    !self.checkpoint.settlement_only &&
    self.checkpoint.source_read_entered_generation is None else {
    return None
  }
  self.pending_approved_checkpoint_run(@checkpoint.ReadAccess)
}

///|
fn ClientEffectClosedOriginal::pending_approved_checkpoint_run(
  self : Self,
  kind : @checkpoint.CheckpointKind,
) -> (String, String, String)? {
  guard self.checkpoint.artifact.checkpoint.kind == kind &&
    self.approval is Some(_) &&
    self.checkpoint.state.status == @publication.Resuming &&
    self.checkpoint.resume_intent is Some(intent) &&
    intent.state != @checkpoint.ResumeCompleted &&
    self.current is Some((_, (run, _, _))) else {
    return None
  }
  Some(
    (
      self.checkpoint.artifact.checkpoint.checkpoint_id,
      self.checkpoint.artifact.checkpoint_cid,
      @publication.publication_contract_identity(run.definition),
    ),
  )
}

///|
/// Produce the exact successor candidate after Host signing and current
/// reobservation. The caller retains this once across the actual Store CAS
/// and separately confirms the physical successor after COMMIT.
pub fn ClientEffectResolutionAttestationOriginal::prepare_journal_decision(
  self : ClientEffectResolutionAttestationOriginal,
  host_key : String,
  signature : String,
  current : () -> Bool,
  limits : @checkpoint.WireLimits,
  before_decode~ : ((ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])? = None,
  before_encode~ : ((Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ])? = None,
) -> Result[
  ClientEffectResolutionJournalDecision,
  ClientEffectResolutionOriginalIssue,
] {
  guard self.original.waiting() is Some(waiting) &&
    current() &&
    @checkpoint.checkpoint_expired_at(waiting.checkpoint.artifact, self.at) ==
    Ok(false) else {
    return Err(InvalidOriginal)
  }
  self
  .build_journal_decision(
    host_key, signature, limits, before_decode, before_encode,
  )
  .bind(decision => if current() { Ok(decision) } else { Err(Encoding) })
}

///|
fn ClientEffectResolutionAttestationOriginal::build_journal_decision(
  self : Self,
  host_key : String,
  signature : String,
  limits : @checkpoint.WireLimits,
  before_decode : ((ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])?,
  before_encode : ((Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ])?,
) -> Result[
  ClientEffectResolutionJournalDecision,
  ClientEffectResolutionOriginalIssue,
] {
  guard self.original.active() is Some((run, checkpoint, submission)) &&
    self.admitted_answer() is Some(admitted) else {
    return Err(InvalidOriginal)
  }
  let verified = match
    @checkpoint.seal_verified_resolution(admitted, host_key, signature, limits) {
    Ok(value) => value
    Err(issue) => return Err(Resolution(issue))
  }
  let successor = match
    checkpoint.prepare_verified_answer(
      verified,
      self.at,
      limits,
      check_commit_deadline=false,
      cancellation_requested=false,
    ) {
    Ok(WriteCheckpointAnswer(value)) => value
    Err(CheckpointAnswerState(issue)) => return Err(State(issue))
    _ => return Err(InvalidOriginal)
  }
  let encoded = match self.original.waiting() {
    Some(effect) =>
      effect.rewrite_checkpoint(successor, before_decode, before_encode)
    None =>
      rewrite_waiting_run_checkpoint(
        run,
        submission,
        successor,
        before_decode,
        before_encode,
        companion=false,
      )
  }
  encoded.map(row => {
    before: row.0,
    body: row.1,
    verified,
    state: successor.state,
    request: run.request,
    definition: run.definition,
    checkpoint_id: checkpoint.artifact.checkpoint.checkpoint_id,
    checkpoint_kind: checkpoint.artifact.checkpoint.kind,
  })
}

///|
fn ClientEffectWaitingOriginal::rewrite_checkpoint(
  self : Self,
  successor : ClientCheckpointJournalRecord,
  before_decode : ((ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])?,
  before_encode : ((Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ])?,
) -> Result[
  (ClientJournalPhysicalRow, Bytes),
  ClientEffectResolutionOriginalIssue,
] {
  rewrite_waiting_run_checkpoint(
    self.run,
    self.submission,
    successor,
    before_decode,
    before_encode,
    companion=!self.checkpoint.effect_ledger.is_empty(),
  )
}

///|
fn rewrite_waiting_run_checkpoint(
  run : ClientRunJournalEncoding,
  submission : ClientSavedSubmissionSnapshot,
  successor : ClientCheckpointJournalRecord,
  before_decode : ((ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])?,
  before_encode : ((Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ])?,
  companion~ : Bool,
) -> Result[
  (ClientJournalPhysicalRow, Bytes),
  ClientEffectResolutionOriginalIssue,
] {
  guard client_saved_submission_run_row(submission) is Some(before) else {
    return Err(InvalidOriginal)
  }
  guard decode_client_run_journal_row_originals(
      before.body,
      true,
      true,
      retained_identity=Some((run.request, run.definition)),
      require_retained_identity=true,
      checkpoint_companion=if companion { Some(Ref(false)) } else { None },
      before_construction=before_decode,
    )
    is Ok((run, policy, observation)) else {
    return Err(Encoding)
  }
  encode_effect_checkpoint_on_run(
    run,
    policy,
    observation,
    successor,
    before_encode,
    companion~,
  ).map(body => (before, body))
}

///|
fn encode_effect_checkpoint_on_run(
  run : ClientRunJournalEncoding,
  policy : String?,
  observation : String?,
  checkpoint : ClientCheckpointJournalRecord,
  before_encode : ((Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ])?,
  companion~ : Bool = false,
) -> Result[Bytes, ClientEffectResolutionOriginalIssue] {
  let encoded = if companion {
    client_checkpoint_journal_companion_row_body(checkpoint)
  } else {
    client_checkpoint_journal_row_body(checkpoint)
  }
  guard encoded is Ok(wire) else { return Err(Encoding) }
  client_run_journal_row_body(
    { ..run, checkpoint: Some(wire), },
    local_run_policy_originals=policy,
    run_observation_originals=observation,
    checkpoint_companion=companion,
    measure_construction=companion || before_encode is Some(_),
    before_construction=before_encode.map(fund => {
      (bytes, nodes, depth) => {
        if companion && bytes > CLIENT_RUN_JOURNAL_BODY_BYTES {
          Err(CapacityExceeded)
        } else {
          fund(bytes, nodes, depth)
        }
      }
    }),
  ).map_err(_ => Encoding)
}

///|
/// Remove only the still-pending original ordered entry in the decision Write.
pub fn ClientEffectResolutionAttestationOriginal::configured_pending_order(
  self : Self,
) -> Result[ClientJournalPhysicalExactRow, ClientEffectResolutionOriginalIssue] {
  guard !(self.original is LocalReview(_)) &&
    self.original.active() is Some((run, checkpoint, _)) else {
    return Err(InvalidOriginal)
  }
  configured_checkpoint_pending_order(run, checkpoint)
}

///|
fn configured_checkpoint_pending_order(
  run : ClientRunJournalEncoding,
  checkpoint : ClientCheckpointJournalRecord,
) -> Result[ClientJournalPhysicalExactRow, ClientEffectResolutionOriginalIssue] {
  guard client_checkpoint_pending_run_targets(
      run.request,
      run.definition,
      checkpoint.artifact,
    )
    is Some(targets) &&
    client_checkpoint_pending_insert(
      client_request_authority_scope_cid(run.request),
      checkpoint.updated_at,
      checkpoint.artifact,
      targets,
    )
    is Ok(entry) else {
    return Err(InvalidOriginal)
  }
  Ok({
    namespace_name: entry.target.namespace_name,
    row: {
      key: entry.target.key,
      revision: entry.successor_revision(),
      body: entry.body,
    },
  })
}

///|
pub fn ClientCheckpointReviewOriginal::waiting_original(
  self : Self,
) -> (
  ClientRunJournalEncoding,
  ClientCheckpointJournalRecord,
  ClientSavedSubmissionSnapshot,
)? {
  match self {
    ModelReview(waiting) =>
      Some((waiting.run, waiting.checkpoint, waiting.submission))
    EffectReview(PendingEffect(waiting))
    | SourceReadReview(PendingEffect(waiting)) =>
      Some((waiting.run, waiting.checkpoint, waiting.submission))
    _ => None
  }
}

///|
pub fn ClientCheckpointJournalRecord::expiry_milliseconds(
  self : Self,
) -> Int64? {
  @values.timestamp_epoch_milliseconds(self.artifact.checkpoint.expires_at)
}

///|
/// An unanswered Effect expires under the same ledger witness as an answer.
/// Only a cancelled Model can exit on physical stop before its deadline.
pub fn ClientCheckpointReviewOriginal::prepare_exit(
  self : Self,
  at : String,
  physical_stop_confirmed : Bool,
  before_decode : (ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  before_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
) -> Result[
  (ClientJournalPhysicalWritePlan, ClientJournalPhysicalExactRow)?,
  ClientEffectResolutionOriginalIssue,
] {
  guard self.waiting_original() is Some((run, checkpoint, _) as original) else {
    return Ok(None)
  }
  let ready = if run.cancellation_requested() {
    Ok(self is ModelReview(_) && physical_stop_confirmed)
  } else {
    @checkpoint.checkpoint_expired_at(checkpoint.artifact, at)
  }
  match ready {
    Ok(false) => Ok(None)
    Err(_) => Err(InvalidOriginal)
    Ok(true) =>
      self
      .plan_waiting_exit(
        original,
        at,
        client_checkpoint_journal_limits(),
        before_decode,
        before_encode,
      )
      .map(exit => Some(exit))
  }
}

///|
/// Use the same Run successor, locator and pending row when a waiting
/// Checkpoint exits in either recovery or a configured answer Write.
fn ClientCheckpointReviewOriginal::plan_waiting_exit(
  self : Self,
  original : (
    ClientRunJournalEncoding,
    ClientCheckpointJournalRecord,
    ClientSavedSubmissionSnapshot,
  ),
  at : String,
  limits : @checkpoint.WireLimits,
  before_decode : (ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  before_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
) -> Result[
  (ClientJournalPhysicalWritePlan, ClientJournalPhysicalExactRow),
  ClientEffectResolutionOriginalIssue,
] {
  let (run, checkpoint, submission) = original
  let (before, body) = match
    expire_waiting_checkpoint(
      run, checkpoint, submission, at, limits, before_decode, before_encode,
    ) {
    Ok(next) => next
    Err(issue) => return Err(issue)
  }
  let guards = match self {
    EffectReview(PendingEffect(waiting)) =>
      effect_waiting_guards(waiting, before)
    SourceReadReview(PendingEffect(_)) | TargetReadReview(PendingEffect(_)) =>
      checkpoint_waiting_guards(run, checkpoint, submission, before)
    ModelReview(waiting) =>
      checkpoint_waiting_guards(
        run,
        checkpoint,
        submission,
        before,
        waiting_revision=Some(waiting.waiting_revision),
      ).map(rows => {
        FixedArray::from_array(
          rows.iter().concat(waiting.cancellation_guards.iter()).collect(),
        )
      })
    _ => None
  }
  guard guards is Some(checked) else { return Err(InvalidOriginal) }
  configured_checkpoint_pending_order(run, checkpoint).map(pending => {
    (effect_run_checkpoint_plan(before, body, checked), pending)
  })
}

///|
/// Select the exact waiting Checkpoint for retiring its Review when the same
/// answer Write instead confirms expiry.
pub fn ClientEffectResolutionAttestationOriginal::waiting_checkpoint(
  self : Self,
) -> @checkpoint.SealedCheckpoint? {
  self.original.active().map(value => value.1.artifact)
}

///|
/// Close only the original stopped Model Checkpoint after a verified answer.
/// Expiry does not need a Host attestation or a new approval decision.
pub fn ClientEffectResolutionAttestationOriginal::prepare_configured_model_expiry(
  self : Self,
  at : String,
  limits : @checkpoint.WireLimits,
  before_decode : (ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  before_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
) -> Result[ClientJournalPhysicalWritePlan, ClientEffectResolutionOriginalIssue] {
  guard self.original is ConfiguredModel(waiting, _) &&
    self.admitted_answer() is Some(_) &&
    !waiting.run.cancellation_requested() &&
    at >= self.at &&
    @checkpoint.checkpoint_expired_at(waiting.checkpoint.artifact, at)
    is Ok(true) &&
    waiting.submission.state_original is Some(state) &&
    state.checkpoint_producer_stopped_revision(waiting.checkpoint) ==
    Some(waiting.waiting_revision) else {
    return Err(InvalidOriginal)
  }
  let review : ClientCheckpointReviewOriginal = ModelReview(waiting)
  review
  .plan_waiting_exit(
    (waiting.run, waiting.checkpoint, waiting.submission),
    at,
    limits,
    before_decode,
    before_encode,
  )
  .map(exit => exit.0)
}

///|
/// Plan the answer after signing, at the original Write's trusted time.
pub fn ClientEffectResolutionAttestationOriginal::prepare_configured_journal_decision(
  self : Self,
  host_key : String,
  signature : String,
  commit_at : String,
  limits : @checkpoint.WireLimits,
  before_decode : (ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  before_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
) -> Result[
  (ClientConfiguredEffectAnswer, ClientJournalPhysicalWritePlan),
  ClientEffectResolutionOriginalIssue,
] {
  guard !(self.original is LocalReview(_)) &&
    self.original.active() is Some((_, checkpoint, _) as original) else {
    return Err(InvalidOriginal)
  }
  match @checkpoint.checkpoint_expired_at(checkpoint.artifact, commit_at) {
    Ok(false) if self.original is ConfiguredModel(_, _) &&
      @checkpoint.checkpoint_expired_at(checkpoint.artifact, self.at) !=
      Ok(false) => return Err(InvalidOriginal)
    Ok(false) => ()
    Ok(true) if self.original is ConfiguredModel(_, _) =>
      return self
        .prepare_configured_model_expiry(
          commit_at, limits, before_decode, before_encode,
        )
        .map(plan => (CloseExpiredCheckpoint, plan))
    Ok(true) => {
      let review : ClientCheckpointReviewOriginal = match self.original {
        ConfiguredWaiting(waiting) => EffectReview(PendingEffect(waiting))
        ConfiguredReadWaiting(waiting) =>
          if is_source_read_checkpoint_id(
              checkpoint.artifact.checkpoint.checkpoint_id,
            ) {
            SourceReadReview(PendingEffect(waiting))
          } else {
            TargetReadReview(PendingEffect(waiting))
          }
        _ => return Err(InvalidOriginal)
      }
      return review
        .plan_waiting_exit(
          original, commit_at, limits, before_decode, before_encode,
        )
        .map(exit => (CloseExpiredCheckpoint, exit.0))
    }
    Err(_) => return Err(InvalidOriginal)
  }
  self
  .build_journal_decision(
    host_key,
    signature,
    limits,
    Some(before_decode),
    Some(before_encode),
  )
  .bind(decision => {
    let { before, body, .. } = decision
    let guards = match self.original {
      ConfiguredWaiting(waiting) => effect_waiting_guards(waiting, before)
      ConfiguredReadWaiting(waiting) =>
        checkpoint_waiting_guards(
          waiting.run,
          waiting.checkpoint,
          waiting.submission,
          before,
        )
      ConfiguredModel(waiting, _) =>
        checkpoint_waiting_guards(
          waiting.run,
          waiting.checkpoint,
          waiting.submission,
          before,
        )
      _ => None
    }
    guard guards is Some(guards) else { return Err(InvalidOriginal) }
    Ok(
      (
        AnswerDecision(decision),
        effect_run_checkpoint_plan(before, body, guards),
      ),
    )
  })
}

///|
fn effect_run_checkpoint_plan(
  before : ClientJournalPhysicalRow,
  body : Bytes,
  guards : FixedArray[ClientJournalPhysicalExactRow],
) -> ClientJournalPhysicalWritePlan {
  {
    guards,
    exact_replacement: None,
    mutations: [
      {
        target: { namespace_name: "client_runs", key: before.key, },
        expected_revision: Some(before.revision),
        body,
      },
    ],
  }
}

///|
fn expire_waiting_checkpoint(
  run : ClientRunJournalEncoding,
  checkpoint : ClientCheckpointJournalRecord,
  submission : ClientSavedSubmissionSnapshot,
  at : String,
  limits : @checkpoint.WireLimits,
  before_decode : (ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  before_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
) -> Result[
  (ClientJournalPhysicalRow, Bytes),
  ClientEffectResolutionOriginalIssue,
] {
  @checkpoint.issue_waiting_exit_run_state(
    checkpoint.state.run_id,
    at,
    checkpoint.declared_results,
    checkpoint.unknown_effects,
    limits,
  )
  .bind(wire => @checkpoint.admit_run_state_wire(wire, limits))
  .map_err(issue => ClientEffectResolutionOriginalIssue::State(issue))
  .bind(state => {
    rewrite_waiting_run_checkpoint(
      run,
      submission,
      { ..checkpoint, state, updated_at: at, },
      Some(before_decode),
      Some(before_encode),
      companion=!checkpoint.effect_ledger.is_empty(),
    )
  })
}

///|
/// Borrow the original waiting row and its candidate in the same Journal CAS.
pub fn ClientEffectResolutionJournalDecision::rows(
  self : ClientEffectResolutionJournalDecision,
) -> (ClientJournalPhysicalRow, Bytes) {
  (self.before, self.body)
}

///|
/// Exact generation and body confirmation in the original Store reader.
pub fn ClientEffectResolutionJournalDecision::confirmed(
  self : ClientEffectResolutionJournalDecision,
  actual : ClientJournalPhysicalRow,
) -> Bool {
  actual.key == self.before.key &&
  actual.revision == self.before.revision + 1L &&
  actual.body == self.body
}

///|
/// Project the committed answer only for the exact original successor. The
/// physical caller must separately confirm its Read returned before disclosure.
pub fn ClientEffectResolutionJournalDecision::committed_coordinates(
  self : ClientEffectResolutionJournalDecision,
  actual : ClientJournalPhysicalRow,
) -> (String, String, String)? {
  if !self.confirmed(actual) {
    return None
  }
  let decision = self.verified.decision.token()
  Some((self.verified.checkpoint_cid, self.verified.resolution_cid, decision))
}

///|
/// A candidate claim belongs to the exact confirmed decision and one
/// increasing lease generation. Its successor requires its own physical ACK.
pub struct ClientEffectResolutionResumeClaim {
  before : ClientJournalPhysicalRow
  body : Bytes
  claim : @checkpoint.ResumeClaim
  verified : @checkpoint.VerifiedResolution
  lease_expires_ms : Int64
  settlement_only : Bool
}

///|
pub fn ClientEffectResolutionJournalDecision::prepare_resume_claim(
  self : ClientEffectResolutionJournalDecision,
  actual : ClientJournalPhysicalRow,
  claimant : String,
  now_ms : Int64,
  lease_ms : Int64,
  current : @checkpoint.ResumeBinding,
  still_current : () -> Bool,
  before_decode~ : ((ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])? = None,
  before_encode~ : ((Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ])? = None,
) -> Result[
  ClientEffectResolutionResumeClaim,
  ClientEffectResolutionOriginalIssue,
] {
  guard self.verified.decision == @checkpoint.Approved &&
    self.confirmed(actual) &&
    still_current() &&
    decode_client_run_journal_row_with_retained_identity(
      actual.body,
      self.request,
      self.definition,
      require_retained_identity=true,
      before_construction=before_decode,
    )
    is Ok((run, policy, observation)) &&
    run.checkpoint is Some(wire) &&
    decode_client_checkpoint_journal_row(
      wire,
      run.definition,
      client_checkpoint_journal_limits(),
    )
    is Ok(checkpoint) &&
    checkpoint.state.status == @publication.Resuming &&
    checkpoint.resolution_cid == Some(self.verified.resolution_cid) &&
    checkpoint.verified_wire == Some(self.verified.wire) &&
    checkpoint.resume_intent_id == self.verified.resume_intent_id &&
    checkpoint.resume_intent is Some(intent) &&
    intent.state == @checkpoint.ResumePending &&
    intent.generation == 0L else {
    return Err(InvalidOriginal)
  }
  let (claim, expires, successor) = match
    checkpoint.reserve_effect_resume(
      claimant,
      now_ms,
      lease_ms,
      current,
      run.cancellation_requested(),
    ) {
    Ok(EffectResumeReserved(claim, expires, successor)) =>
      (claim, expires, successor)
    Ok(EffectResumeReservationBusy | EffectResumeReservationCompleted) =>
      return Err(InvalidOriginal)
    Err(issue) => return Err(Resume(issue))
  }
  guard encode_effect_checkpoint_on_run(
      run, policy, observation, successor, before_encode,
    )
    is Ok(body) &&
    still_current() else {
    return Err(Encoding)
  }
  Ok({
    before: actual,
    body,
    claim,
    verified: self.verified,
    lease_expires_ms: expires,
    settlement_only: successor.settlement_only,
  })
}

///|
pub(all) enum ClientEffectResumeReservation {
  EffectResumeReserved(
    @checkpoint.ResumeClaim,
    Int64,
    ClientCheckpointJournalRecord,
  )
  EffectResumeReservationBusy
  EffectResumeReservationCompleted
}

///|
/// Compute the next checkpoint for the caller's current Run row. The caller
/// still owns the exact revision check, the Write and its acknowledgement.
pub fn ClientCheckpointJournalRecord::reserve_effect_resume(
  self : Self,
  claimant : String,
  now_ms : Int64,
  lease_ms : Int64,
  binding : @checkpoint.ResumeBinding,
  cancelled : Bool,
) -> Result[ClientEffectResumeReservation, @checkpoint.ResumeIssue] {
  guard self.resume_intent is Some(intent) else {
    return Err(@checkpoint.InvalidIntent)
  }
  let (generation, expires, settlement_only) = match
    @checkpoint.decide_effect_resume_claim(
      intent,
      claimant,
      now_ms,
      lease_ms,
      self.binding,
      binding,
      self.settlement_only || cancelled,
    ) {
    Ok(@checkpoint.ClaimIntent(generation, expires)) =>
      (generation, expires, false)
    Ok(@checkpoint.ClaimSettlement(generation, expires)) =>
      (generation, expires, true)
    Ok(@checkpoint.ClaimBusy) => return Ok(EffectResumeReservationBusy)
    Ok(@checkpoint.ClaimCompleted) =>
      return Ok(EffectResumeReservationCompleted)
    Ok(@checkpoint.ClaimInvalidated(_)) => return Err(@checkpoint.InvalidIntent)
    Err(issue) => return Err(issue)
  }
  let claim : @checkpoint.ResumeClaim = { claimant, generation, }
  Ok(
    EffectResumeReserved(
      claim,
      expires,
      effect_resume_claimed_checkpoint(self, claim, expires, settlement_only),
    ),
  )
}

///|
fn effect_resume_claimed_checkpoint(
  checkpoint : ClientCheckpointJournalRecord,
  claim : @checkpoint.ResumeClaim,
  expires : Int64,
  settlement_only : Bool,
) -> ClientCheckpointJournalRecord {
  {
    ..checkpoint,
    resume_intent: Some({
      state: @checkpoint.ResumeClaimed,
      generation: claim.generation,
      claimant: claim.claimant,
      lease_expires_ms: expires,
    }),
    settlement_only,
  }
}

///|
pub struct ClientConfiguredEffectResumeOffer {
  write : ClientJournalPhysicalWritePlan
  claim : @checkpoint.ResumeClaim
  intent_id : String
  checkpoint : @checkpoint.SealedCheckpoint
  lease_expires_ms : Int64
  settlement_only : Bool
}

///|
pub(all) enum ClientConfiguredEffectResumeStep {
  ReserveEffectResume(ClientConfiguredEffectResumeOffer)
  EffectResumeBusy
  EffectResumeCompleted
}

///|
/// The existing lease decision can be staged against a reopened, exact Run.
/// Returning the proposal does not authorize entering the protected dispatch.
pub fn ClientEffectClosedOriginal::prepare_resume(
  self : Self,
  claimant : String,
  now_ms : Int64,
  lease_ms : Int64,
  current : @checkpoint.ResumeBinding,
  before_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
) -> Result[
  ClientConfiguredEffectResumeStep,
  ClientEffectResolutionOriginalIssue,
] {
  let checkpoint = self.checkpoint
  if checkpoint.source_read_entered_generation is Some(_) {
    return Ok(EffectResumeBusy)
  }
  guard self.current is Some((row, decoded)) else {
    return Ok(EffectResumeCompleted)
  }
  let (run, policy, observation) = decoded
  guard checkpoint.effect_authorization is Some(_) &&
    checkpoint.resume_intent_id is Some(intent_id) &&
    checkpoint.resume_intent is Some(_) else {
    return Err(InvalidOriginal)
  }
  let (claim, expires, successor) = match
    checkpoint.reserve_effect_resume(
      claimant,
      now_ms,
      lease_ms,
      current,
      run.cancellation_requested(),
    ) {
    Ok(EffectResumeReservationBusy) => return Ok(EffectResumeBusy)
    Ok(EffectResumeReservationCompleted) => return Ok(EffectResumeCompleted)
    Ok(EffectResumeReserved(claim, expires, successor)) =>
      (claim, expires, successor)
    Err(issue) => return Err(Resume(issue))
  }
  if checkpoint.state.status != @publication.Resuming {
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
    ReserveEffectResume({
      claim,
      intent_id,
      checkpoint: checkpoint.artifact,
      lease_expires_ms: expires,
      settlement_only: successor.settlement_only,
      write: effect_run_checkpoint_plan(row, body, [
        { namespace_name: "client_runs", row, },
      ]),
    })
  })
}

///|
/// Confirm the current Source Read approval before writing the single entry
/// that fences retries, including after another process acquires the Store.
pub fn ClientEffectClosedOriginal::prepare_source_read_entry(
  self : Self,
  intent_id : String,
  claim : @checkpoint.ResumeClaim,
  binding : @checkpoint.ResumeBinding,
  now_ms : Int64,
  before_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
) -> Result[ClientJournalPhysicalWritePlan, ClientEffectResolutionOriginalIssue] {
  guard self.current is Some((before, (run, policy, observation))) &&
    source_read_identity_matches(self.checkpoint.artifact) &&
    self.checkpoint.source_read_entered_generation is None &&
    self.admit_resume(intent_id, claim, binding, now_ms) is Ok(_) else {
    return Err(ResumeFenceStale)
  }
  let entered = {
    ..self.checkpoint,
    source_read_entered_generation: Some(claim.generation),
  }
  encode_effect_checkpoint_on_run(
    run,
    policy,
    observation,
    entered,
    Some(before_encode),
  ).map(body => {
    effect_run_checkpoint_plan(before, body, [
      { namespace_name: "client_runs", row: before, },
    ])
  })
}

///|
/// Keep the same live Source claim while it owns the admitted physical read.
/// The recorded generation remains fixed across renewals.
pub fn ClientEffectClosedOriginal::renew_source_read(
  self : Self,
  intent_id : String,
  claim : @checkpoint.ResumeClaim,
  binding : @checkpoint.ResumeBinding,
  now_ms : Int64,
  lease_ms : Int64,
  fund : (Int32, Int32, Int32) -> Result[Unit, ClientJournalEncodingIssue],
) -> Result[ClientJournalPhysicalWritePlan, ClientEffectResolutionOriginalIssue] {
  guard self.current is Some((before, (run, policy, observation))) &&
    source_read_identity_matches(self.checkpoint.artifact) &&
    self.admit_resume(intent_id, claim, binding, now_ms) is Ok(_) &&
    @checkpoint.resume_lease_deadline(now_ms, lease_ms) is Ok(expires) else {
    return Err(ResumeFenceStale)
  }
  let next = effect_resume_claimed_checkpoint(
    self.checkpoint,
    claim,
    expires,
    false,
  )
  encode_effect_checkpoint_on_run(run, policy, observation, next, Some(fund)).map(body => {
      effect_run_checkpoint_plan(before, body, [
        { namespace_name: "client_runs", row: before, },
      ])
    },
  )
}

///|
/// Borrow the confirmed resolution row and the exact first claim candidate.
pub fn ClientEffectResolutionResumeClaim::rows(
  self : ClientEffectResolutionResumeClaim,
) -> (ClientJournalPhysicalRow, Bytes) {
  (self.before, self.body)
}

///|
/// The candidate's selected lease role. It supplies no physical acceptance.
pub fn ClientEffectResolutionResumeClaim::permits_application(
  self : ClientEffectResolutionResumeClaim,
) -> Bool {
  !self.settlement_only
}

///|
/// A matching physical successor is required before borrowing this dispatch
/// generation. Settlement-only custody confers no permission to apply.
pub fn ClientEffectResolutionResumeClaim::confirmed(
  self : ClientEffectResolutionResumeClaim,
  actual : ClientJournalPhysicalRow,
) -> @checkpoint.ResumeClaim? {
  if self.settlement_only ||
    actual.key != self.before.key ||
    actual.revision != self.before.revision + 1L ||
    actual.body != self.body {
    None
  } else {
    Some(self.claim)
  }
}

///|
fn checkpoint_waiting_guards(
  run : ClientRunJournalEncoding,
  checkpoint : ClientCheckpointJournalRecord,
  submission : ClientSavedSubmissionSnapshot,
  expected_run : ClientJournalPhysicalRow,
  waiting_revision~ : Int64? = None,
) -> FixedArray[ClientJournalPhysicalExactRow]? {
  let submitted = client_saved_submission_row(submission)
  let artifact = checkpoint.artifact
  let locator = client_checkpoint_locator_key(
    client_request_authority_scope_cid(run.request),
    artifact.checkpoint.checkpoint_id,
  )
  guard client_saved_submission_run_row(submission) is Some(run_row) &&
    client_checkpoint_locator_body(
      run.request,
      artifact,
      waiting_revision.unwrap_or(run_row.revision),
    )
    is Ok(locator_body) else {
    return None
  }
  Some([
    { namespace_name: "client_submitted_intents", row: submitted, },
    { namespace_name: "client_runs", row: expected_run, },
    {
      namespace_name: "client_checkpoint_id_index",
      row: { key: locator, revision: 0L, body: locator_body, },
    },
  ])
}

///|
fn effect_waiting_guards(
  waiting : ClientEffectWaitingOriginal,
  expected_run : ClientJournalPhysicalRow,
) -> FixedArray[ClientJournalPhysicalExactRow]? {
  guard checkpoint_waiting_guards(
      waiting.run,
      waiting.checkpoint,
      waiting.submission,
      expected_run,
    )
    is Some(guards) &&
    client_effect_ledger_base_witness(
      waiting.run.request,
      waiting.run.definition,
      waiting.checkpoint,
    )
    is Some(witness) else {
    return None
  }
  Some([
    guards[0],
    guards[1],
    guards[2],
    {
      namespace_name: "client_effect_custody",
      row: {
        key: client_request_scope_cid(waiting.run.request),
        revision: 0L,
        body: witness,
      },
    },
  ])
}

///|
/// Reobserve the affected ordinary rows under this proof's same waiting
/// original. A new body, revision, locator or witness needs a new admission.
pub fn[E] ClientEffectResolutionProofChallenge::require_waiting(
  self : ClientEffectResolutionProofChallenge,
  read : (String, String, Int32) -> Result[ClientJournalPhysicalRow?, E],
  custody_lost : E,
  observed_run~ : ClientJournalPhysicalRow? = None,
) -> Result[Unit, E] {
  guard self.original.waiting() is Some(waiting) &&
    client_saved_submission_run_row(waiting.submission) is Some(run) else {
    return Err(custody_lost)
  }
  let expected_run = observed_run.unwrap_or(run)
  guard expected_run.key == run.key &&
    (
      expected_run.revision == run.revision ||
      expected_run.revision == run.revision + 1L ||
      expected_run.revision == run.revision + 2L
    ) &&
    effect_waiting_guards(waiting, expected_run) is Some(expected_rows) else {
    return Err(custody_lost)
  }
  for { namespace_name, row: expected, } in expected_rows {
    match read(namespace_name, expected.key, expected.body.length()) {
      Ok(Some(actual)) if actual.key == expected.key &&
        actual.revision == expected.revision &&
        actual.body == expected.body => ()
      Ok(_) => return Err(custody_lost)
      Err(issue) => return Err(issue)
    }
  }
  Ok(())
}
