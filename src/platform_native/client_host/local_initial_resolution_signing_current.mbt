///|
// A private read view in the existing Host operation, not a current ticket or
// permission cache. Complete callbacks run outside the Journal TX; the closed
// predicate below rereads actual Account/key/row originals inside that TX.
priv struct NativeLocalInitialSigningCurrent {
  materials : NativeLocalReviewerProofMaterials
  scope : @credential.LocalSigningCredentialScope
  authority : NativeLocalPolicyAuthority
  subject : NativeLocalOriginalEffectSigningSubjectRead
  original_use : (
    NativeLocalGrantOriginal,
    @credential.LocalSigningCredentialUse,
  )?
}

///|
fn NativeLocalReviewerProofMaterials::initial_signing_current(
  self : NativeLocalReviewerProofMaterials,
  scope : @credential.LocalSigningCredentialScope,
  original_use~ : (
    NativeLocalGrantOriginal,
    @credential.LocalSigningCredentialUse,
  )? = None,
) -> Result[
  NativeLocalInitialSigningCurrent,
  NativeLocalInitialResolutionSigningIssue,
] {
  let subject = match self.read_original_signing_scope(scope) {
    Err(issue) => return Err(OriginalSigningProof(issue))
    Ok(value) => value
  }
  self.initial_signing_current_after_original_scope(
    scope,
    subject,
    original_use~,
  )
}

///|
// Closed constructor handoff only: these originals just came from this SAME
// material's scope builder. Keep its actual subject instead of discarding it
// and immediately traversing the same Scope/Submission/clock chain again.
fn NativeLocalReviewerProofMaterials::prepare_initial_signing_current(
  self : NativeLocalReviewerProofMaterials,
  attempt_id : String,
  host_key~ : NativeLocalReviewerKeyScopeFields? = None,
) -> Result[
  NativeLocalInitialSigningCurrent,
  NativeLocalInitialResolutionSigningIssue,
] {
  let (scope, subject) = match
    self.prepare_signing_scope_with_original_subject(attempt_id, host_key~) {
    Err(issue) => return Err(OriginalSigningProof(issue))
    Ok(value) => value
  }
  self.initial_signing_current_after_original_scope(scope, subject)
}

///|
fn NativeLocalReviewerProofMaterials::initial_signing_current_after_original_scope(
  self : NativeLocalReviewerProofMaterials,
  scope : @credential.LocalSigningCredentialScope,
  subject : NativeLocalOriginalEffectSigningSubjectRead,
  original_use~ : (
    NativeLocalGrantOriginal,
    @credential.LocalSigningCredentialUse,
  )? = None,
) -> Result[
  NativeLocalInitialSigningCurrent,
  NativeLocalInitialResolutionSigningIssue,
] {
  if self.original.cancellation_requested &&
    self.proof.decision() == @checkpoint.Approved {
    return Err(OriginalSigningJournal(Checkpoint(NeedsOriginalContinuation)))
  }
  guard self.key is (InitialReviewerKey(_) | ExternalEffectReviewerKey(_)) ||
    (
      self.key is ConfiguredReviewerKey(_) &&
      self.reviewer.approval_scope is PreparationApproval(_) &&
      scope.purpose == @credential.HostAttestation
    ) else {
    return Err(OriginalSigningUnavailable)
  }
  let reviewer = self.reviewer
  let authority = match
    native_local_policy_authority_for(
      reviewer.host,
      reviewer.crypto,
      reviewer.principal,
      reviewer.connection,
      reviewer.request,
      ReadRunMaterials,
      fresh_account=true,
      capture=reviewer.approval_scope.capture(),
    ) {
    Err(issue) => return Err(OriginalSigningJournal(issue))
    Ok(value) => value
  }
  // Authority selection may call current after the scope read. Recheck the
  // same material and retain its original subject's terminal lifetime fence;
  // do not discard the read and repeat the whole scope/Submission traversal.
  match self.require_current() {
    Err(issue) => return Err(OriginalSigningProof(issue))
    Ok(_) => ()
  }
  guard subject.original_subject_after_current() is Ok(signing_subject) &&
    signing_subject == scope.subject else {
    return Err(OriginalSigningUnavailable)
  }
  Ok({ materials: self, scope, authority, subject, original_use, })
}

///|
// No nested Journal transaction or caller-supplied Allow is accepted.
// The same immutable subject is checked after every actual current/key/row
// observation. No Store acquisition or renewed capture holding occurs here.
fn NativeLocalInitialSigningCurrent::require_locked(
  self : NativeLocalInitialSigningCurrent,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[Unit, NativeClientRunJournalIssue] {
  let materials = self.materials
  let reviewer = materials.reviewer
  let host = reviewer.host
  if !host.journal.transaction_active ||
    host.journal.fenced ||
    !self.authority.current_signing_for(host.journal, reviewer.request) ||
    !self.attestation_reviewer_key_current(reads) {
    return Err(AuthorizationDenied)
  }
  let actual = match
    reviewer.original_snapshot_locked(
      materials.original.artifact.checkpoint_cid,
      reads~,
    ) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  if self.subject is TargetSigningSubject(owner, target) &&
    (
      !owner.target_original_current(target) ||
      actual.artifact != target.record.artifact ||
      reviewer.installed.reviewer.key_id != target.reviewer.key_id ||
      reviewer.installed.reviewer.reviewer_id != target.reviewer.reviewer_id ||
      target.subject != self.scope.subject
    ) {
    return Err(AuthorizationDenied)
  }
  if actual != materials.original {
    return Err(Checkpoint(StaleRevision))
  }
  if actual.cancellation_requested &&
    materials.proof.decision() == @checkpoint.Approved {
    return Err(Checkpoint(NeedsOriginalContinuation))
  }
  // Each role is fresh: original Client RunRead and independent Reviewer
  // resolve are not interchangeable. The configured registration is immutable
  // only while its actual original selection/key/account remains current.
  if !self.authority.current_signing_for(host.journal, reviewer.request) ||
    !reviewer.installed.current() ||
    !(match materials.key {
      ConfiguredReviewerKey(original) =>
        original.account.require_current_account() is Ok(_) &&
        original.require_live_signing_projection() is Ok(_)
      other => other.finish_original_projection() is Ok(_)
    }) {
    return Err(AuthorizationDenied)
  }
  if self.original_use is Some((original, credential_use)) {
    guard original.grant is SigningGrant(grant) else { return Err(CustodyLost) }
    match
      @credential_resource.check_native_local_original_signing_use_in_transaction(
        host.database,
        grant,
        credential_use,
        self.scope,
        @env.now().reinterpret_as_int64(),
      ) {
      Err(@credential_resource.Journal(issue)) => return Err(Physical(issue))
      Err(_) => return Err(AuthorizationDenied)
      Ok(_) => ()
    }
  }
  // This last original-lifetime observation invokes no callbacks and cannot
  // renew a retired capture even when all immutable CIDs still match.
  guard self.subject.original_subject_after_current() is Ok(signing_subject) &&
    signing_subject == self.scope.subject else {
    return Err(AuthorizationDenied)
  }
  Ok(())
}

///|
fn NativeLocalInitialSigningCurrent::attestation_reviewer_key_current(
  self : Self,
  reads : NativeClientJournalReadAccess?,
) -> Bool {
  let { reviewer, registration, key, .. } = self.materials
  let current = match key {
    InitialReviewerKey(initial) =>
      physical_equal(reviewer.host, initial.original.host) &&
      initial.installed.current() &&
      initial.require_current() is Ok(_) &&
      initial.fields.authority_scope_cid == registration.authority_context_cid &&
      initial.fields.account_configuration_cid == registration.policy_cid
    ExternalEffectReviewerKey(installed) =>
      physical_equal(reviewer.installed, installed) &&
      installed.current() &&
      (
        !installed.host.uses_operator_signers() ||
        installed.operator_effect_selection(self.scope.checkpoint_kind, None)
        is Some(_)
      )
    ConfiguredReviewerKey(original) =>
      reviewer.approval_scope is PreparationApproval(held) &&
      original.account.capture is Some(capture) &&
      physical_equal(capture, held.capture) &&
      original.account.kind == @checkpoint.RunScope &&
      reviewer.installed.current() &&
      original.account.scope == registration.authority_context_cid &&
      original.account.account_configuration_cid == registration.policy_cid &&
      // A full restore opens a new transaction. Borrow the authenticated
      // installation row from this transaction and compare the same generation.
      original.account.require_current_account() is Ok(_) &&
      read_registered_reviewer_key_in_snapshot(
        reviewer.host,
        {
          checkpoint_kind: @checkpoint.RunScope,
          reviewer_configuration_file: Some(reviewer.installed.file),
          key_configuration_file: original.account.file.name,
        },
        reviewer.installed,
        reads,
      )
      is Ok((public_key, _, projection)) &&
      public_key.cid() == original.public_key.cid() &&
      projection == original.exported
  }
  current &&
  reviewer.installed.reviewer.reviewer_id == registration.reviewer_id &&
  reviewer.installed.reviewer.key_id == registration.key_id &&
  reviewer.installed.reviewer.public_key_pem == registration.public_key_pem
}

///|
priv enum NativeLocalReviewerSigningCurrent {
  InitializedSigningCurrent(NativeLocalInitialSigningCurrent)
  RegisteredSigningCurrent(NativeLocalRegisteredSigningCurrent)
}

///|
priv struct NativeLocalRegisteredSigningCurrent {
  original : NativeLocalGrantOriginal
  key : NativeLocalSigningKeyOriginal
  materials : NativeLocalReviewerProofMaterials
  subject : NativeLocalOriginalEffectSigningSubjectRead
  prepared_host : @checkpoint.AdmittedResolution?
  authority : NativeLocalPolicyAuthority
  scope : @credential.LocalSigningCredentialScope
  original_use : (
    NativeLocalGrantOriginal,
    @credential.LocalSigningCredentialUse,
  )?
}

///|
fn NativeLocalReviewerSigningCurrent::subject(
  self : Self,
) -> NativeLocalOriginalEffectSigningSubjectRead {
  match self {
    InitializedSigningCurrent(value) => value.subject
    RegisteredSigningCurrent(value) => value.subject
  }
}

///|
fn NativeLocalReviewerSigningCurrent::with_original_use(
  self : Self,
  original_use : (
    NativeLocalGrantOriginal,
    @credential.LocalSigningCredentialUse,
  )?,
) -> Self {
  match self {
    InitializedSigningCurrent(value) =>
      InitializedSigningCurrent({ ..value, original_use, })
    RegisteredSigningCurrent(value) =>
      RegisteredSigningCurrent({ ..value, original_use, })
  }
}

///|
fn NativeLocalReviewerSigningCurrent::require_locked(
  self : Self,
  reads~ : NativeClientJournalReadAccess?,
) -> Result[Unit, NativeClientRunJournalIssue] {
  match self {
    InitializedSigningCurrent(value) => value.require_locked(reads~)
    RegisteredSigningCurrent(value) => value.require_locked(reads~)
  }
}

///|
fn NativeLocalReviewerSigningGrantAcknowledgement::registered_signing_current(
  self : Self,
  capture : NativeLocalJournalCapture,
  scope : @credential.LocalSigningCredentialScope,
  original_use : (
    NativeLocalGrantOriginal,
    @credential.LocalSigningCredentialUse,
  )?,
) -> Result[
  NativeLocalRegisteredSigningCurrent,
  NativeLocalInitialResolutionSigningIssue,
] {
  let operation = self.operation
  let reviewer = operation.materials.reviewer
  guard capture.original_host() is Some(host) &&
    physical_equal(host, reviewer.host) &&
    registered_signing_scope_supported(scope) &&
    operation.original.grant is SigningGrant(grant) &&
    operation.original.initial_issue is None &&
    scope == @credential.local_signing_credential_grant_scope(grant) else {
    return Err(OriginalSigningUnavailable)
  }
  let authority = match reviewer.read_signing_run_material_authority(capture) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  operation
  .require_current()
  .map_err(issue => {
    match issue {
      SigningGrantMaterials(value) => OriginalSigningProof(value)
      SigningGrantJournal(value) => OriginalSigningJournal(value)
      _ => OriginalSigningUnavailable
    }
  })
  .map(_ => {
    original: operation.original,
    key: operation.key,
    materials: operation.materials,
    subject: operation.subject,
    prepared_host: None,
    authority,
    scope,
    original_use,
  })
}

///|
fn NativeLocalEffectReviewerBinding::read_signing_run_material_authority(
  self : Self,
  capture : NativeLocalJournalCapture,
) -> Result[
  NativeLocalPolicyAuthority,
  NativeLocalInitialResolutionSigningIssue,
] {
  native_local_policy_authority_for(
    self.host,
    self.crypto,
    self.principal,
    self.connection,
    self.request,
    ReadRunMaterials,
    fresh_account=true,
    capture=Some(capture),
  ).map_err(issue => OriginalSigningJournal(issue))
}

///|
fn NativeLocalRegisteredSigningCurrent::require_locked(
  self : Self,
  reads~ : NativeClientJournalReadAccess?,
) -> Result[Unit, NativeClientRunJournalIssue] {
  let materials = self.materials
  let reviewer = materials.reviewer
  let host = reviewer.host
  let request = self.original.request
  if !host.journal.transaction_active ||
    host.journal.fenced ||
    !self.authority.current_signing_for(host.journal, request) ||
    !reviewer.installed.current() ||
    self.key.account.require_current_account() is Err(_) {
    return Err(AuthorizationDenied)
  }
  guard self.scope.run_definition_cid == reviewer.original.run_definition_cid &&
    @host.client_request_identity_relation(request, reviewer.request)
    is @host.SameRequest else {
    return Err(CustodyLost)
  }
  let actual = match
    reviewer.original_snapshot_locked(self.scope.checkpoint_cid, reads~) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if actual != materials.original {
    return Err(Checkpoint(StaleRevision))
  }
  if actual.cancellation_requested &&
    materials.proof.decision() == @checkpoint.Approved {
    return Err(Checkpoint(NeedsOriginalContinuation))
  }
  if reviewer.approval_scope is SavedApproval(saved) &&
    (
      saved.operator_signer is None ||
      reviewer.installed.operator_effect_selection(
        self.scope.checkpoint_kind,
        saved.operator_signer,
      )
      is None
    ) {
    return Err(AuthorizationDenied)
  }
  let deadline = match self.subject {
    PreparationSigningSubject(held) if self.scope.checkpoint_kind ==
      @checkpoint.RunScope &&
      self.key.account.capture is Some(capture) &&
      physical_equal(capture, held.capture) &&
      held.material.signing_subject() == self.scope.subject =>
      actual.artifact.checkpoint.expires_at
    ModelSigningSubject(model) => model.binding.approval_deadline()
    SavedSigningSubject(_) if self.scope.checkpoint_kind ==
      @checkpoint.EffectSet => actual.artifact.checkpoint.expires_at
    TargetSigningSubject(owner, target) if self.scope.checkpoint_kind ==
      @checkpoint.ReadAccess &&
      owner.target_original_current(target) &&
      actual.artifact == target.record.artifact &&
      reviewer.installed.reviewer.key_id == target.reviewer.key_id &&
      reviewer.installed.reviewer.reviewer_id == target.reviewer.reviewer_id =>
      actual.artifact.checkpoint.expires_at
    _ => return Err(AuthorizationDenied)
  }
  guard @values.epoch_milliseconds_timestamp(@env.now().reinterpret_as_int64())
    is Some(at) &&
    at < deadline else {
    return Err(Checkpoint(Expired))
  }
  if self.prepared_host is Some(admitted) {
    let prepared = match
      local_initial_host_prepared_locked(host, self.original, reads~) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    guard admitted.prepared_wire(native_checkpoint_limits()) is Ok(wire) &&
      prepared == @utf8.encode(wire) else {
      return Err(ChangedIntent)
    }
  }
  if self.original_use is Some((original, signing_use)) {
    guard original.operation_cid == self.original.operation_cid &&
      original.grant is SigningGrant(grant) else {
      return Err(CustodyLost)
    }
    let now = @env.now().reinterpret_as_int64()
    let checked = match self.scope.purpose {
      @credential.ReviewerProof =>
        @credential_resource.check_native_local_original_signing_use_in_transaction(
          host.database,
          grant,
          signing_use,
          self.scope,
          now,
        )
      @credential.HostAttestation =>
        @credential_resource.check_native_local_initial_host_signing_use_in_transaction(
          host.database,
          grant,
          signing_use,
          self.scope,
          now,
        )
    }
    match checked {
      Ok(_) => ()
      Err(@credential_resource.Journal(issue)) => return Err(Physical(issue))
      Err(_) => return Err(AuthorizationDenied)
    }
  }
  guard self.authority.current_signing_for(host.journal, request) &&
    reviewer.installed.current() &&
    self.key.account.require_current_account() is Ok(_) &&
    self.key.projection.export_original() is Ok(projection) &&
    projection == self.key.exported &&
    self.subject.original_subject_after_current() is Ok(subject) &&
    subject == self.scope.subject else {
    return Err(AuthorizationDenied)
  }
  Ok(())
}
