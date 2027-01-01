///|
#derive(Eq)
priv struct NativeLocalReviewerProofSnapshot {
  artifact : @checkpoint.SealedCheckpoint
  revision : Int64
  cancellation_requested : Bool
  state : @checkpoint.RunStateView?
  reported_unknown_effect_count : Int32
  settlement_only : Bool
}

///|
/// Original subject and candidate proof metadata in the existing Host assembly.
/// This holds no secret body, grant, credential ordinal or signing permission.
/// The full Checkpoint/unsigned body remain private: this is not an Approval
/// disclosure API and does not replace the existing material disclosure Owner.
struct NativeLocalReviewerProofMaterials {
  key : NativeLocalReviewerProofKey
  reviewer : NativeLocalEffectReviewerBinding
  registration : @effect_resolution.NativeEffectReviewerRegistration
  original : NativeLocalReviewerProofSnapshot
  proof : NativeLocalReviewerOriginalProof
}

///|
pub(all) enum NativeLocalReviewerProofMaterialsIssue {
  ProofUnavailable
  ProofKey(NativeLocalSigningOriginalIssue)
  ProofOriginal(NativeClientRunJournalIssue)
  ProofBody(@checkpoint.ResolutionIssue)
}

///|
// Only the enclosing opaque current binding calls this reader. It supplies no
// Allow. Current Reviewer/key and original Client RunRead are checked outside
// this transaction, because read_current itself owns a journal transaction.
fn local_reviewer_proof_snapshot(
  journal : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  expected_run : String,
  expected_checkpoint : String,
  checkpoint_kind~ : @checkpoint.CheckpointKind = @checkpoint.EffectSet,
) -> Result[NativeLocalReviewerProofSnapshot, NativeClientRunJournalIssue] {
  if journal.operation_active && journal.operation_record is Some(_) {
    match journal.check_transaction_context() {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    // Re-select only after the physical fence. An invalidated slot must take
    // the full read transaction below, never a new unsnapshotted record read.
    if journal.operation_active &&
      !journal.fenced &&
      !journal.transaction_active &&
      !journal.publication_read_locked &&
      journal.operation_record is Some(record) &&
      @host.client_request_identity_relation(record.request, request) ==
      @host.SameRequest {
      if journal.borrow_admitted_run_decode(None) is Err(issue) {
        return Err(issue)
      }
      return local_reviewer_proof_snapshot_from_admitted_record(
        record,
        request,
        expected_run,
        expected_checkpoint,
        checkpoint_kind~,
      ).map_err(issue => {
        journal.invalidate_operation_record()
        issue
      })
    }
  }
  journal.transaction(() => {
    local_reviewer_proof_snapshot_locked(
      journal,
      request,
      expected_run,
      expected_checkpoint,
      checkpoint_kind~,
    )
  })
}

///|
// Same record validator under an already-owned journal TX. It emits only the
// small immutable snapshot; no second codec, permission or transaction exists.
fn local_reviewer_proof_snapshot_locked(
  journal : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  expected_run : String,
  expected_checkpoint : String,
  reads~ : NativeClientJournalReadAccess? = None,
  checkpoint_kind~ : @checkpoint.CheckpointKind = @checkpoint.EffectSet,
) -> Result[NativeLocalReviewerProofSnapshot, NativeClientRunJournalIssue] {
  // Cold retained reads admit the complete checkpoint in read_checkpoint_record;
  // the existing operation/transaction slot reuses only that admitted record,
  // with its row bytes/revision and normal invalidation checks. Keep its opaque
  // sealed artifact here instead of parsing the same immutable wire again.
  let record = match journal.retained(request, reads~) {
    Ok(Some(value)) => value
    Ok(None) => return Err(CustodyLost)
    Err(issue) => return Err(issue)
  }
  local_reviewer_proof_snapshot_from_admitted_record(
    record,
    request,
    expected_run,
    expected_checkpoint,
    checkpoint_kind~,
  )
}

///|
// Pure projection of the same admitted record. Roles/current were observed
// by the caller; this neither reads SQL nor issues a grant or a commit ACK.
fn local_reviewer_proof_snapshot_from_admitted_record(
  record : NativeClientRunRecord,
  request : @host.ClientRequestIdentity,
  expected_run : String,
  expected_checkpoint : String,
  checkpoint_kind~ : @checkpoint.CheckpointKind = @checkpoint.EffectSet,
) -> Result[NativeLocalReviewerProofSnapshot, NativeClientRunJournalIssue] {
  if @host.client_request_identity_relation(record.request, request) !=
    @host.SameRequest ||
    @publication.publication_contract_identity(record.definition) !=
    expected_run {
    return Err(ForeignRun)
  }
  guard record.checkpoint is Some(checkpoint) else {
    return Err(Checkpoint(NeedsOriginalContinuation))
  }
  guard @publication.run_definition_run_id(record.definition) is Ok(run_id) &&
    checkpoint.artifact.checkpoint_cid == expected_checkpoint &&
    checkpoint.artifact.checkpoint.kind == checkpoint_kind &&
    checkpoint.artifact.checkpoint.run_id() == Some(run_id) &&
    checkpoint.artifact.checkpoint.run_definition_cid() == Some(expected_run) &&
    checkpoint.state.run_id == run_id else {
    return Err(ForeignRun)
  }
  // These are captured facts, not an eligibility decision. Unknown Effects,
  // cancellation and settlement do not become a successful signing use.
  Ok({
    artifact: checkpoint.artifact,
    revision: record.revision,
    cancellation_requested: record.cancellation_requested(),
    state: Some(checkpoint.state),
    reported_unknown_effect_count: checkpoint.unknown_effects.length(),
    settlement_only: checkpoint.settlement_only,
  })
}

///|
/// Bind only the exact journal-owned Checkpoint to the candidate unsigned
/// Resolution. No caller Checkpoint/CID, issuer public-key CID, key generation
/// or current Boolean is accepted. Neither this preparation nor its preimage
/// can acquire a signing use or authorize resolution/commit.
pub fn NativeLocalSigningKeyOriginal::prepare_reviewer_proof_materials(
  self : NativeLocalSigningKeyOriginal,
  reviewer : NativeLocalEffectReviewerBinding,
  unsigned_wire : String,
  limits : @checkpoint.WireLimits,
) -> Result[
  NativeLocalReviewerProofMaterials,
  NativeLocalReviewerProofMaterialsIssue,
] {
  prepare_local_reviewer_proof_materials(
    ConfiguredReviewerKey(self),
    reviewer,
    unsigned_wire,
    limits,
  )
}

///|
fn prepare_local_reviewer_proof_materials(
  key : NativeLocalReviewerProofKey,
  reviewer : NativeLocalEffectReviewerBinding,
  unsigned_wire : String,
  limits : @checkpoint.WireLimits,
) -> Result[
  NativeLocalReviewerProofMaterials,
  NativeLocalReviewerProofMaterialsIssue,
] {
  prepare_local_reviewer_original_proof_materials(
    key,
    reviewer,
    unsigned_wire,
    limits,
    ResolutionOriginalKind,
  )
}

///|
fn prepare_local_reviewer_original_proof_materials(
  key : NativeLocalReviewerProofKey,
  reviewer : NativeLocalEffectReviewerBinding,
  unsigned_wire : String,
  limits : @checkpoint.WireLimits,
  kind : NativeLocalReviewerOriginalProofKind,
) -> Result[
  NativeLocalReviewerProofMaterials,
  NativeLocalReviewerProofMaterialsIssue,
] {
  prepare_local_reviewer_materials(key, reviewer, (original, registration) => {
    match kind {
      ResolutionOriginalKind =>
        @checkpoint.prepare_resolution_proof(original, unsigned_wire, limits)
        .map(value => ResolutionOriginal(value))
        .map_err(issue => ProofBody(issue))
      ApprovalOriginalKind if reviewer.approval_scope
        is PreparationApproval(held) &&
        held.active(@env.now().to_double()) &&
        held.material.artifact == original &&
        held.material.signing_subject()
        is @credential.RunScopeSigningSubject(prepared_invocation_cid~, ..) =>
        @checkpoint.prepare_preflight_approval_proof(
          original, prepared_invocation_cid, unsigned_wire, limits,
        )
        .map(value => InvocationApprovalOriginal(value))
        .map_err(issue => ProofBody(issue))
      ApprovalOriginalKind if reviewer.approval_scope is SavedApproval(saved) &&
        saved.target_original is Some(target) &&
        target.subject
        is @credential.ReadAccessSigningSubject(prepared_invocation_cid~, ..) &&
        saved.target_original_live(target) &&
        target.record.artifact == original =>
        @checkpoint.prepare_preflight_approval_proof(
          original, prepared_invocation_cid, unsigned_wire, limits,
        )
        .map(value => InvocationApprovalOriginal(value))
        .map_err(issue => ProofBody(issue))
      ApprovalOriginalKind =>
        @checkpoint.prepare_effect_approval_proof(
          original,
          unsigned_wire,
          registration.approval_authority_scope_cid,
          limits,
        )
        .map(value => ApprovalOriginal(value))
        .map_err(issue => ProofBody(issue))
      ModelApprovalOriginalKind(binding) =>
        match
          @checkpoint.prepare_model_approval_proof(
            binding, unsigned_wire, limits,
          ) {
          Ok(value) if value.checkpoint() == original =>
            Ok(InvocationApprovalOriginal(value))
          Ok(_) => Err(ProofUnavailable)
          Err(issue) => Err(ProofBody(issue))
        }
    }
  })
}

///|
fn prepare_local_reviewer_materials(
  key : NativeLocalReviewerProofKey,
  reviewer : NativeLocalEffectReviewerBinding,
  prepare : (
    @checkpoint.SealedCheckpoint,
    @effect_resolution.NativeEffectReviewerRegistration,
  ) -> Result[
    NativeLocalReviewerOriginalProof,
    NativeLocalReviewerProofMaterialsIssue,
  ],
) -> Result[
  NativeLocalReviewerProofMaterials,
  NativeLocalReviewerProofMaterialsIssue,
] {
  let registration = match key.read_current_reviewer(reviewer) {
    Ok(value) => value
    Err(issue) => return Err(ProofKey(issue))
  }
  let original = match reviewer.original_snapshot() {
    Ok(value) => value
    Err(issue) => return Err(ProofOriginal(issue))
  }
  let proof = match prepare(original.artifact, registration) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if proof.actor() != registration.reviewer_id {
    return Err(ProofUnavailable)
  }
  let materials : NativeLocalReviewerProofMaterials = {
    key,
    reviewer,
    registration,
    original,
    proof,
  }
  materials.require_current().map(_ => materials)
}

///|
/// Re-read current authorization/key custody and the same original journal
/// facts. No cached Allow, fresh Checkpoint or current compilation is used.
/// This is a read consistency fence, not signing eligibility or permission.
pub fn NativeLocalReviewerProofMaterials::require_current(
  self : NativeLocalReviewerProofMaterials,
) -> Result[Unit, NativeLocalReviewerProofMaterialsIssue] {
  let reviewer = self.reviewer
  let before = match self.key.read_current_reviewer(reviewer) {
    Ok(value) => value
    Err(issue) => return Err(ProofKey(issue))
  }
  if before != self.registration ||
    self.proof.actor() != before.reviewer_id ||
    self.proof.checkpoint() != self.original.artifact {
    return Err(ProofUnavailable)
  }
  let actual = match reviewer.original_snapshot() {
    Ok(value) => value
    Err(issue) => return Err(ProofOriginal(issue))
  }
  if actual != self.original {
    return Err(ProofOriginal(Checkpoint(StaleRevision)))
  }
  let has_original_read = match (self.key, reviewer.approval_scope) {
    (InitialReviewerKey(key), SavedApproval(_) | PreparationApproval(_)) =>
      key.original.original_read is Some(_)
    (ConfiguredReviewerKey(key), PreparationApproval(held)) =>
      key.account.capture is Some(capture) &&
      physical_equal(capture, held.capture)
    (ConfiguredReviewerKey(key), ModelApproval(model)) =>
      key.account.capture is Some(capture) &&
      physical_equal(capture, model.capture)
    (ExternalEffectReviewerKey(installed), SavedApproval(saved)) =>
      installed.https_account is Some((capture, _, _)) &&
      physical_equal(capture, saved.capture)
    _ => false
  }
  if has_original_read {
    // The trusted snapshot is the only intervening read. Refresh the key
    // projection here, then check RunRead and revision after the clock.
    match self.key.finish_original_projection() {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  } else {
    match self.key.read_current_reviewer(reviewer) {
      Ok(value) if value == before => ()
      Ok(_) => return Err(ProofUnavailable)
      Err(issue) => return Err(ProofKey(issue))
    }
  }
  // The existing metadata Owner performs its own current RunRead before/after
  // the final original read. A same-Checkpoint callback observation cannot
  // hide an intervening cancellation or another control revision.
  let now = (reviewer.now)()
  if reviewer.approval_scope is PreparationApproval(held) {
    let current_key = match self.key {
      InitialReviewerKey(key) =>
        key.original.original_read is Some((capture, _)) &&
        physical_equal(capture, held.capture) &&
        key.original.check_callback_current() is Ok(_)
      ConfiguredReviewerKey(key) =>
        key.account.capture is Some(capture) &&
        physical_equal(capture, held.capture) &&
        key.require_current_key() is Ok(_)
      _ => false
    }
    guard current_key &&
      held.active(now) &&
      reviewer.original_snapshot() is Ok(current) &&
      current == self.original else {
      return Err(ProofOriginal(Checkpoint(StaleRevision)))
    }
    return self.key.finish_original_projection()
  }
  let metadata = if self.key is InitialReviewerKey(key) &&
    reviewer.approval_scope is SavedApproval(saved) &&
    key.original.original_read is Some((capture, material)) {
    if !physical_equal(saved.capture, capture) {
      return Err(ProofUnavailable)
    }
    // The clock is an actual callback. Reobserve mutable physical originals
    // before entering this SAME captured Read, never another capture or an
    // unscoped metadata/adoption traversal. No cached Account outcome is passed.
    match key.original.check_callback_current() {
      Ok(_) => ()
      Err(issue) => return Err(ProofKey(SigningCustody(issue)))
    }
    match
      capture.with_current_adoption_material_in_original_read((
        host,
        current,
        operations,
      ) => {
        if !physical_equal(host, reviewer.host) ||
          !physical_equal(current, material) {
          return Err(CustodyLost)
        }
        Ok(
          host.lookup_submitted_checkpoint_metadata_with_operations(
            reviewer.crypto,
            reviewer.principal,
            reviewer.connection,
            reviewer.reference,
            reviewer.request,
            now,
            operations~,
            capture=Some(capture),
          ),
        )
      }) {
      Ok(value) => value
      Err(issue) => return Err(ProofKey(SigningCustody(issue)))
    }
  } else if self.key is ExternalEffectReviewerKey(installed) &&
    installed.https_account is Some((capture, _, _)) &&
    reviewer.approval_scope is SavedApproval(saved) &&
    physical_equal(capture, saved.capture) {
    capture.lookup_submitted_checkpoint_metadata_in_original_read(
      reviewer.principal,
      reviewer.connection,
      reviewer.reference,
      reviewer.request,
      now,
    )
  } else if reviewer.approval_scope is ModelApproval(model) {
    // Refresh the Host after the clock callback. The following metadata
    // lookup uses the same adopted Read that selected the Model Checkpoint.
    if reviewer.host.check_binding() is Err(_) {
      return Err(ProofUnavailable)
    }
    model.capture.lookup_submitted_checkpoint_metadata_in_original_read(
      reviewer.principal,
      reviewer.connection,
      reviewer.reference,
      reviewer.request,
      now,
    )
  } else {
    reviewer.host.lookup_submitted_checkpoint_metadata(
      reviewer.crypto,
      reviewer.principal,
      reviewer.connection,
      reviewer.reference,
      reviewer.request,
      now,
    )
  }
  match metadata {
    Ok(Some(value)) if value.revision == self.original.revision &&
      value.cancellation_requested == self.original.cancellation_requested &&
      Some(value.state) == self.original.state &&
      value.checkpoint_cid == self.original.artifact.checkpoint_cid &&
      Some(value.run_definition_cid) == reviewer.original.run_definition_cid =>
      // The last clock/RunRead callback may replace the selected key or Host
      // file. Recheck the same physical originals without another callback.
      self.key.finish_original_projection()
    Ok(_) => Err(ProofOriginal(Checkpoint(StaleRevision)))
    Err(Journal(issue)) => Err(ProofOriginal(issue))
    Err(_) => Err(ProofUnavailable)
  }
}

///|
/// Exact existing Checkpoint-owned unsigned CID text only. Approval body
/// disclosure, grant issuance, credential use and signature require their
/// separate existing Owners and original/current facts.
pub fn NativeLocalReviewerProofMaterials::preimage(
  self : NativeLocalReviewerProofMaterials,
) -> Result[String, NativeLocalReviewerProofMaterialsIssue] {
  self.require_current().map(_ => self.proof.preimage())
}

///|
/// Original Run revision, cancellation, state, reported Checkpoint unknown-count
/// and settlement facts. The reported count does not summarize all Effect
/// Ledger responsibilities and zero never proves settlement.
/// These are never an inferred permission or a completion result.
pub fn NativeLocalReviewerProofMaterials::original_facts(
  self : NativeLocalReviewerProofMaterials,
) -> Result[
  (Int64, Bool, @checkpoint.RunStateView, Int32, Bool),
  NativeLocalReviewerProofMaterialsIssue,
] {
  self
  .require_current()
  .bind(_ => {
    guard self.original.state is Some(state) else {
      return Err(ProofUnavailable)
    }
    Ok(
      (
        self.original.revision,
        self.original.cancellation_requested,
        state,
        self.original.reported_unknown_effect_count,
        self.original.settlement_only,
      ),
    )
  })
}
