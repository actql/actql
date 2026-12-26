///|
/// The signer is selected from the sealed attempt, never from the proposal.
fn NativeLocalPreparationSigningOriginal::sign_answer(
  self : Self,
  approve : Bool,
) -> Result[
  NativeLocalSignedEffectCandidate,
  NativeLocalSavedEffectResolutionIssue,
] {
  if !self.active(@env.now().to_double()) {
    return Err(SavedResolutionUnavailable)
  }
  self.capture.sign_initial_checkpoint_answer(
    PreparationApproval(self),
    self.selection.reference,
    self.selection.request,
    self.context.principal,
    self.context.connection,
    self.record.artifact,
    @host.client_request_authority_scope_cid(self.selection.request),
    self.record.revision,
    if approve {
      "approve"
    } else {
      "reject"
    },
    "host.json",
  )
}

///|
/// Produce only the two signed documents. Admission and the start lease are
/// separate, so a returned candidate does not authorize a Run.
pub fn NativeLocalJournalCapture::sign_preparation_checkpoint_in_original_read(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  selection : NativeLocalPreparationSelection,
  store : @publication_store.Store,
  approve : Bool,
) -> Result[(String, String), NativeLocalSavedEffectResolutionIssue] {
  self
  .preparation_signing_original(policy, selection, store)
  .map_err(issue => SavedResolutionOriginal(issue))
  .bind(original => original.sign_answer(approve))
  .bind(signed => signed.return_documents())
}

///|
/// The same locator and generation are advanced for answer, claim and Ready.
/// Each caller has just authenticated the previous row under this Write.
fn NativeClientRunJournal::advance_preparation_locked(
  self : Self,
  capture : NativeLocalJournalCapture,
  previous : @host.ClientPreparationCheckpoint,
  next : @host.ClientPreparationCheckpoint,
  operations : NativeClientJournalOperationAccess,
) -> Result[Unit, NativeClientRunJournalIssue] {
  guard self.transaction_active &&
    !self.fenced &&
    next.revision == previous.revision + 1L &&
    next.waiting_revision == previous.waiting_revision &&
    next.request == previous.request &&
    next.binding == previous.binding &&
    next.artifact == previous.artifact &&
    next.reviewer == previous.reviewer else {
    return Err(CustodyLost)
  }
  guard next.mutation((bytes, nodes, depth) => {
      capture.prepare_model_entry_construction(Some(bytes), nodes~, depth~)
      is Ok(_)
    })
    is Some(mutation) else {
    return Err(CapacityExceeded)
  }
  match apply_client_journal_mutation(self.database, mutation, operations) {
    Ok(revision) if revision == next.revision => Ok(())
    Ok(_) | Err(@sqlite.Collision) => Err(Checkpoint(StaleRevision))
    Err(issue) => Err(Physical(issue))
  }
}

///|
/// The reviewer and Host have already signed and completed their original
/// ledger operations. A failed or ambiguous Write cannot grant a start.
fn NativeLocalInitialHostAttestationSigning::commit_preparation_resolution(
  self : Self,
  held : NativeLocalPreparationSigningOriginal,
  wire : String,
  authentication : @checkpoint.HostAuthentication,
  current : () -> Bool,
  now : () -> String,
  operations : NativeClientJournalOperationAccess,
) -> Result[@checkpoint.VerifiedResolution, NativeClientRunJournalIssue] {
  let attestation = self.preparation
  let reviewer = attestation.authenticated
  let binding = reviewer.binding
  let host = binding.host
  let key = attestation.account.original
  let record = held.record
  guard key.reviewer.original_read is Some((capture, _)) &&
    physical_equal(held.capture, capture) &&
    physical_equal(host.database, operations.reads.database) &&
    reviewer.registration.key_id == record.reviewer.key_id &&
    reviewer.registration.reviewer_id == record.reviewer.reviewer_id &&
    attestation.scope.subject == held.material.signing_subject() &&
    held.active(@env.now().to_double()) &&
    current() else {
    return Err(AuthorizationDenied)
  }
  let verified = match
    @effect_resolution.admit_native_effect_resolution(
      binding.crypto,
      record.artifact,
      wire,
      authentication,
      [record.reviewer],
      [{ key_id: key.public_key.cid(), public_key_pem: key.public_key_pem, }],
      current,
      native_checkpoint_limits(),
      preflight_scope=preflight_approval_scope(attestation.scope.subject),
    ) {
    Ok(value) => value
    Err(issue) => return Err(Checkpoint(Signature(issue)))
  }
  let reads = Some(operations.reads)
  host.journal.transaction_with_reads(
    () => {
      // This reselects the saved attempt, cancellation, signer, Account and
      // revision in this transaction. No external callback selects a record.
      if self.require_use_locked(reads~) is Err(issue) {
        return Err(issue)
      }
      let next = match record.answer(verified, now(), held.cancelled) {
        Ok(Some(value)) => value
        Ok(None) | Err(ConflictingCheckpointAnswer) =>
          return Err(Checkpoint(ConflictingResolution))
        Err(ExpiredCheckpointAnswer) => return Err(Checkpoint(Expired))
        Err(CancelledCheckpointApproval) =>
          return Err(Checkpoint(NeedsOriginalContinuation))
        Err(InvalidCheckpointAnswerTransition) =>
          return Err(Checkpoint(InvalidMaterial))
        Err(CheckpointAnswerState(issue)) =>
          return Err(Checkpoint(State(issue)))
      }
      guard record.pending_entry() is Ok(pending) else { return Err(Encoding) }
      if host.journal.remove_pending_checkpoint_locked(pending, operations)
        is Err(issue) {
        return Err(issue)
      }
      host.journal
      .advance_preparation_locked(capture, record, next, operations)
      .map(_ => verified)
    },
    reads~,
  )
}

///|
fn NativeLocalPreparationSigningOriginal::admit_signed_answer(
  self : Self,
  resolution_wire : String,
  approval_wire : String?,
) -> Result[
  NativeLocalSignedEffectCandidate,
  NativeLocalSavedEffectResolutionIssue,
] {
  guard self.active(@env.now().to_double()) &&
    self.capture.original_host() is Some(host) else {
    return Err(SavedResolutionUnavailable)
  }
  let proof = match
    self.capture.read_signed_checkpoint_proof(resolution_wire, approval_wire) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let initial = match
    host.restore_initial_signing_original(capture=Some(self.capture)) {
    Ok(value) => value
    Err(issue) => return Err(SavedResolutionOriginal(issue))
  }
  let (binding, installed) = match
    self.capture.bind_initial_checkpoint_reviewer(
      host,
      initial,
      "host.json",
      self.context.principal,
      self.context.connection,
      self.selection.reference,
      self.selection.request,
      PreparationApproval(self),
      () => @env.now().to_double(),
    ) {
    Ok(value) => value
    Err(issue) => return Err(SavedResolutionReviewer(issue))
  }
  let key = match
    host.acquire_initial_reviewer_signing_key(initial, installed) {
    Ok(value) => value
    Err(issue) => return Err(SavedResolutionKey(issue))
  }
  let (authenticated, materials) = match
    binding.admit_signed_answer(
      InitialReviewerKey(key),
      proof,
      resolution_wire,
      native_checkpoint_limits(),
    ) {
    Ok(pair) => pair
    Err(issue) => return Err(issue)
  }
  guard materials.original.matches_waiting(
    self.record.artifact,
    self.record.revision,
  ) else {
    return Err(SavedResolutionUnavailable)
  }
  Ok({ authenticated, materials, resolution_wire, approval_wire, })
}

///|
fn NativeLocalPreparationSigningOriginal::commit_signed_answer(
  self : Self,
  signed : NativeLocalSignedEffectCandidate,
  may_have_answered : Ref[Bool],
) -> Result[
  @checkpoint.VerifiedResolution,
  NativeLocalSavedEffectResolutionIssue,
] {
  let signing = match
    prepare_saved_checkpoint_attestation(
      signed.authenticated,
      signed.materials,
      signed.approval_wire,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard signed.authenticated.binding.approval_scope is PreparationApproval(held) &&
    physical_equal(self, held) else {
    return Err(SavedResolutionUnavailable)
  }
  let wire = match signing.sign_once() {
    Ok(value) => value
    Err(issue) => return Err(SavedResolutionHost(issue))
  }
  may_have_answered.val = true
  let verified = match signing.admit_verified_resolution_in_same_call(wire) {
    Ok(PreparationAnswer(value)) => value
    Ok(_) => return Err(SavedResolutionUnavailable)
    Err(issue) => return Err(SavedResolutionHost(issue))
  }
  signed.authenticated.binding.host
  .close_original_signing_attempts()
  .map_err(issue => SavedResolutionOriginal(issue))
  .map(_ => verified)
}

///|
/// The saved signature is evidence of an earlier decision. Re-entry needs
/// the original approved tuple and current authority on this same Read.
fn NativeLocalPreparationSigningOriginal::current(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  starting : Bool,
) -> Bool {
  let context = self.context
  policy.https_write is None &&
  policy.principal == context.principal &&
  policy.connection == context.connection &&
  policy.current_local_account_in_original_read(
    self.capture,
    Some(context.request),
    starting,
  )
  is Some(account) &&
  account.configuration_cid() == context.account.configuration_cid() &&
  account.configuration_cid() == self.record.binding.environment_binding_cid &&
  @authorization.evaluate_account(account, {
    principal: context.principal,
    connection: context.connection,
    resource: "source-free-values",
    operation: "write",
  })
  is @authorization.Delegate(_) &&
  self.capture.effect_decision_answerer(context.principal) ==
  Some(self.record.reviewer.reviewer_id)
}

///|
fn NativeLocalPreparationSigningOriginal::verified_answer(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  starting : Bool,
) -> Result[@checkpoint.VerifiedResolution, NativeLocalAdoptionIssue] {
  let record = self.record
  guard record.verified_wire is Some(wire) &&
    @checkpoint.inspect_stored_checkpoint_decision(
      wire,
      native_checkpoint_limits(),
    )
    is Ok(saved) &&
    preflight_approval_scope(self.material.signing_subject()) is Some(scope) &&
    record.artifact.checkpoint.required_artifact_cid == scope else {
    return Err(CustodyLost)
  }
  self.capture
  .preflight_verification(
    self.context.principal,
    self.context.connection,
    record.request,
    record.artifact,
    scope,
    saved.resolution_cid,
    wire,
    record.reviewer,
    () => self.current(policy, starting),
  )
  .bind(approval => approval.verified_resolution())
}

///|
fn NativeLocalPreparationSigningOriginal::repeat_answer(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  action : NativeLocalEffectCheckpointAction,
) -> Result[
  @checkpoint.VerifiedResolution?,
  NativeLocalSavedEffectResolutionIssue,
] {
  let verified = match self.verified_answer(policy, false) {
    Ok(value) => value
    Err(issue) => return Err(SavedResolutionOriginal(issue))
  }
  let matches = match action {
    Approve => verified.decision == @checkpoint.Approved
    Reject => verified.decision == @checkpoint.Rejected
    SignedResolution(resolution, approval) => {
      let limits = native_checkpoint_limits()
      if resolution.length() > limits.max_wire_bytes ||
        approval.map(value => value.length()).unwrap_or(0) >
        limits.max_wire_bytes {
        return Err(SavedResolutionEncoding)
      }
      if self.capture.fund_saved_resolution_construction(
          limits,
          Some(
            (
              resolution.length() +
              approval.map(value => value.length()).unwrap_or(0)
            ) *
            3,
          ),
        )
        is Err(issue) {
        return Err(issue)
      }
      verified.matches_signed_answer(resolution, approval, limits)
    }
    Reconcile => return Err(SavedResolutionUnavailable)
  }
  Ok(if matches { Some(verified) } else { None })
}

///|
/// A committed approval returns the same scoped selection, never a Run
/// reference or permission to execute without an independent live claim.
pub fn NativeLocalJournalCapture::answer_preparation_in_original_read(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  selection : NativeLocalPreparationSelection,
  store : @publication_store.Store,
  action : NativeLocalEffectCheckpointAction,
  may_have_answered : Ref[Bool],
) -> Result[
  (String, NativeLocalPreparationSelection?),
  NativeLocalSavedEffectResolutionIssue,
] {
  let saved = match
    self.preparation_signing_original(policy, selection, store) {
    Ok(value) => value
    Err(issue) => return Err(SavedResolutionOriginal(issue))
  }
  let cid = selection.checkpoint_cid
  let refused = (status, reason) => {
    Ok(
      (
        @host.client_checkpoint_resolution_refusal_wire(cid, status, reason),
        None,
      ),
    )
  }
  if !saved.current(policy, false) {
    return Err(SavedResolutionOriginal(Journal(AuthorizationDenied)))
  }
  if saved.record.verified_wire is Some(_) {
    let decision = match saved.repeat_answer(policy, action) {
      Ok(Some(verified)) => verified
      Ok(None) => return refused("conflicting", "CheckpointResolutionConflict")
      Err(issue) => return Err(issue)
    }
    let pending = if decision.decision == @checkpoint.Approved &&
      saved.record.admitted_definition is None &&
      !saved.cancelled {
      Some(selection)
    } else {
      None
    }
    return Ok(
      (
        @host.client_checkpoint_resolution_decision_wire(
          cid,
          "duplicate",
          decision.decision,
          decision.resolution_cid,
        ),
        pending,
      ),
    )
  }
  if saved.cancelled {
    return refused("cancelled", "CheckpointCancelled")
  }
  if !saved.active(@env.now().to_double()) {
    return refused("expired", "CheckpointExpired")
  }
  let candidate = match action {
    Approve => saved.sign_answer(true)
    Reject => saved.sign_answer(false)
    SignedResolution(wire, approval) =>
      saved.admit_signed_answer(wire, approval)
    Reconcile => return Err(SavedResolutionUnavailable)
  }
  let signed = match candidate {
    Ok(value) => value
    Err(
      SavedResolutionReviewer(ReviewerAuthentication(_))
      | SavedResolutionEncoding
      | SavedResolutionProof(ProofBody(_)),
    ) => return refused("invalid", "ResolutionAuthenticationFailed")
    Err(issue) => return Err(issue)
  }
  let verified = match saved.commit_signed_answer(signed, may_have_answered) {
    Ok(value) => value
    Err(SavedResolutionHost(HostAttestationBody(_))) =>
      return refused("invalid", "ResolutionAuthenticationFailed")
    Err(issue) => return Err(issue)
  }
  Ok(
    (
      @host.client_checkpoint_resolution_decision_wire(
        cid,
        "committed",
        verified.decision,
        verified.resolution_cid,
      ),
      if verified.decision == @checkpoint.Approved {
        Some(selection)
      } else {
        None
      },
    ),
  )
}
