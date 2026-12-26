///|
pub(all) enum NativeLocalInitialResolutionSigningIssue {
  OriginalSigningUnavailable
  OriginalSigningOriginal(NativeLocalAdoptionIssue)
  OriginalSigningProof(NativeLocalReviewerProofMaterialsIssue)
  OriginalSigningJournal(NativeClientRunJournalIssue)
  OriginalSigningCredential(@credential_resource.NativeCredentialResourceIssue)
  OriginalSigningPhysical(@crypto.NativeSignatureIssue)
}

///|
priv enum NativeLocalReviewerSigningOrigin {
  InitializedReviewerSigning(NativeLocalInitialReviewerSigningKey, Int64?)
  RegisteredReviewerSigning(
    NativeLocalReviewerSigningGrantAcknowledgement,
    NativeLocalJournalCapture,
  )
  RegisteredHostSigning(NativeLocalAdoptedModelHostAnswer)
}

///|
/// One retained signing phase in the original Local Host, not an approval or
/// Host attestation Owner. The Host keeps this same physical receiver through
/// partial failure/close, before its database and Root can be acknowledged.
struct NativeLocalInitialResolutionSigning {
  materials : NativeLocalReviewerProofMaterials
  origin : NativeLocalReviewerSigningOrigin
  scope : @credential.LocalSigningCredentialScope
  physical : @crypto.OriginalKeySigningAttempt
  mut entered : Bool
  mut closed : Bool
  mut original_use : (
    NativeLocalGrantOriginal,
    @credential.LocalSigningCredentialUse,
  )?
  mut signature : String?
}

///|
fn NativeLocalReviewerSigningOrigin::capture(
  self : Self,
) -> NativeLocalJournalCapture? {
  match self {
    InitializedReviewerSigning(key, _) =>
      key.original.original_read.map(value => value.0)
    RegisteredReviewerSigning(_, capture) => Some(capture)
    RegisteredHostSigning(answer) => Some(answer.capture)
  }
}

///|
fn NativeLocalReviewerSigningOrigin::check_callback_current(
  self : Self,
) -> Result[Unit, NativeLocalInitialResolutionSigningIssue] {
  match self {
    InitializedReviewerSigning(key, _) =>
      key.original
      .check_callback_current()
      .map_err(issue => OriginalSigningOriginal(issue))
    RegisteredReviewerSigning(acknowledgement, _) =>
      acknowledgement.operation.key
      .require_current_key()
      .map_err(issue => OriginalSigningProof(ProofKey(issue)))
    RegisteredHostSigning(answer) =>
      answer.key
      .require_current_key()
      .map_err(issue => OriginalSigningProof(ProofKey(issue)))
  }
}

///|
fn NativeLocalReviewerSigningOrigin::check_signing_separation_at_boundary(
  self : Self,
) -> Result[Unit, NativeClientRunJournalIssue] {
  match self {
    InitializedReviewerSigning(key, _) if key.original.signing_separation
      is Some(_) =>
      key.original
      .recheck_signing_separation()
      .map_err(issue => {
        match issue {
          Physical(issue) => Physical(issue)
          _ => AuthorizationDenied
        }
      })
    _ => Ok(())
  }
}

///|
fn NativeLocalReviewerSigningOrigin::host_answer(
  self : Self,
) -> @checkpoint.AdmittedResolution? {
  match self {
    RegisteredHostSigning(answer) => Some(answer.admitted)
    _ => None
  }
}

///|
fn prepare_local_initial_resolution_physical(
  key : NativeLocalInitialReviewerSigningKey,
  scope : @credential.LocalSigningCredentialScope,
) -> Result[
  @crypto.OriginalKeySigningAttempt,
  NativeLocalInitialResolutionSigningIssue,
] {
  match InitialReviewerKey(key).require_signing_key_scope(scope) {
    Err(issue) => return Err(OriginalSigningProof(issue))
    Ok(_) => ()
  }
  prepare_local_initial_resolution_library(key, scope)
}

///|
// This private view has just completed the same key/material/subject current
// checks after fresh authority selection. Keep every scope field and physical
// projection check without re-entering that full traversal before any callback.
// The Library child is still retained before the post-constructor current fence.
fn NativeLocalInitialSigningCurrent::prepare_original_physical(
  self : NativeLocalInitialSigningCurrent,
) -> Result[
  @crypto.OriginalKeySigningAttempt,
  NativeLocalInitialResolutionSigningIssue,
] {
  guard self.materials.key is InitialReviewerKey(key) else {
    return Err(OriginalSigningUnavailable)
  }
  guard self.materials.reviewer.approval_scope is SavedApproval(saved) &&
    key.original.original_read is Some((capture, _)) &&
    physical_equal(saved.capture, capture) else {
    return prepare_local_initial_resolution_physical(key, self.scope)
  }
  match key.require_signing_scope_after_current(self.scope) {
    Err(issue) => return Err(OriginalSigningProof(issue))
    Ok(_) => ()
  }
  prepare_local_initial_resolution_library(key, self.scope)
}

///|
fn prepare_local_initial_resolution_library(
  key : NativeLocalInitialReviewerSigningKey,
  scope : @credential.LocalSigningCredentialScope,
) -> Result[
  @crypto.OriginalKeySigningAttempt,
  NativeLocalInitialResolutionSigningIssue,
] {
  let public_key = match key.original.public_key.raw32() {
    Err(_) => return Err(OriginalSigningUnavailable)
    Ok(value) => value
  }
  key.original.host.epoch.crypto
  .prepare_original_key_signing_attempt(
    key.original.projection,
    public_key,
    @utf8.encode(scope.preimage),
  )
  .map_err(issue => OriginalSigningPhysical(issue))
}

///|
/// Prepare only bounded immutable DATA and the existing physical Library
/// child. No secret read, new signature, claim or issuer-time sample occurs
/// here; independent current Read fences may observe their original clock.
/// Configured signers keep their distinct issuer service; they cannot fall
/// back to this initial Store policy or create another initial key.
pub fn NativeLocalReviewerProofMaterials::prepare_initial_resolution_signing(
  self : NativeLocalReviewerProofMaterials,
  attempt_id : String,
  earlier_valid_until~ : Int64? = None,
) -> Result[
  NativeLocalInitialResolutionSigning,
  NativeLocalInitialResolutionSigningIssue,
] {
  guard self.proof is ResolutionOriginal(_) else {
    return Err(OriginalSigningUnavailable)
  }
  self.prepare_initial_original_signing(attempt_id, earlier_valid_until~)
}

///|
/// The SAME retained Host signer/credential owner, with a different typed
/// original Reviewer artifact. Existing Resolution entry points refuse it.
pub fn NativeLocalReviewerProofMaterials::prepare_initial_approval_signing(
  self : NativeLocalReviewerProofMaterials,
  attempt_id : String,
) -> Result[
  NativeLocalInitialResolutionSigning,
  NativeLocalInitialResolutionSigningIssue,
] {
  guard self.proof is (ApprovalOriginal(_) | InvocationApprovalOriginal(_)) else {
    return Err(OriginalSigningUnavailable)
  }
  self.prepare_initial_original_signing(attempt_id)
}

///|
fn NativeLocalReviewerProofMaterials::prepare_initial_original_signing(
  self : NativeLocalReviewerProofMaterials,
  attempt_id : String,
  earlier_valid_until~ : Int64? = None,
) -> Result[
  NativeLocalInitialResolutionSigning,
  NativeLocalInitialResolutionSigningIssue,
] {
  guard self.key is InitialReviewerKey(key) else {
    return Err(OriginalSigningUnavailable)
  }
  let host = self.reviewer.host
  if host.reviewer_signing_attempt is Some(previous) && !previous.closed {
    return Err(OriginalSigningUnavailable)
  }
  let (materials, key) = match self.bind_initial_signing_separation(key) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  let current = match materials.prepare_initial_signing_current(attempt_id) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  let scope = current.scope
  let physical = match current.prepare_original_physical() {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  let origin = InitializedReviewerSigning(key, earlier_valid_until)
  let original = materials.retain_original_signer(origin, scope, physical)
  original
  .refresh_current(InitializedSigningCurrent(current))
  .map(_ => original)
}

///|
fn NativeLocalReviewerProofMaterials::bind_initial_signing_separation(
  self : Self,
  key : NativeLocalInitialReviewerSigningKey,
) -> Result[
  (Self, NativeLocalInitialReviewerSigningKey),
  NativeLocalInitialResolutionSigningIssue,
] {
  guard key.installed.initial_original is Some(installed_original) &&
    self.reviewer.installed.initial_original is Some(reviewer_original) &&
    physical_equal(installed_original, key.original) &&
    physical_equal(reviewer_original, key.original) else {
    return Ok((self, key))
  }
  let original = match key.original.enter_signing_separation() {
    Err(issue) => return Err(OriginalSigningOriginal(issue))
    Ok(value) => value
  }
  // Only this signer and its own Reviewer views carry the checked separation.
  let key = {
    ..key,
    original,
    installed: { ..key.installed, initial_original: Some(original), },
  }
  let reviewer = {
    ..self.reviewer,
    installed: { ..self.reviewer.installed, initial_original: Some(original), },
  }
  Ok(({ ..self, key: InitialReviewerKey(key), reviewer, }, key))
}

///|
fn NativeLocalReviewerProofMaterials::retain_original_signer(
  self : NativeLocalReviewerProofMaterials,
  origin : NativeLocalReviewerSigningOrigin,
  scope : @credential.LocalSigningCredentialScope,
  physical : @crypto.OriginalKeySigningAttempt,
) -> NativeLocalInitialResolutionSigning {
  let host = self.reviewer.host
  let original : NativeLocalInitialResolutionSigning = {
    materials: self,
    origin,
    scope,
    physical,
    entered: false,
    closed: false,
    original_use: None,
    signature: None,
  }
  // Retain before any subsequent current callback. Failure cannot leave an
  // unowned Library child or make Host.close skip this same physical duty.
  host.reviewer_signing_attempt = Some(original)
  original
}

///|
/// Prepare the same retained Reviewer signer from an explicitly adopted Model
/// grant. The calling Host still owns the answer and discards this signer
/// before entering the acknowledged continuation.
fn NativeLocalReviewerSigningGrantAcknowledgement::prepare_registered_signing(
  self : Self,
  capture : NativeLocalJournalCapture,
) -> Result[
  NativeLocalInitialResolutionSigning,
  NativeLocalInitialResolutionSigningIssue,
] {
  let operation = self.operation
  guard operation.original.grant is SigningGrant(grant) else {
    return Err(OriginalSigningUnavailable)
  }
  let scope = @credential.local_signing_credential_grant_scope(grant)
  let current = match self.registered_signing_current(capture, scope, None) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  prepare_registered_original_signer(
    RegisteredReviewerSigning(self, capture),
    current,
  )
}

///|
fn prepare_registered_original_signer(
  origin : NativeLocalReviewerSigningOrigin,
  current : NativeLocalRegisteredSigningCurrent,
) -> Result[
  NativeLocalInitialResolutionSigning,
  NativeLocalInitialResolutionSigningIssue,
] {
  let materials = current.materials
  let host = materials.reviewer.host
  if host.reviewer_signing_attempt is Some(previous) && !previous.closed {
    return Err(OriginalSigningUnavailable)
  }
  let public_key = match current.key.public_key.raw32() {
    Ok(value) => value
    Err(_) => return Err(OriginalSigningUnavailable)
  }
  let physical = match
    current.key.account.crypto.prepare_original_key_signing_attempt(
      current.key.projection,
      public_key,
      @utf8.encode(current.scope.preimage),
    ) {
    Ok(value) => value
    Err(issue) => return Err(OriginalSigningPhysical(issue))
  }
  let original = materials.retain_original_signer(
    origin,
    current.scope,
    physical,
  )
  original.refresh_current(RegisteredSigningCurrent(current)).map(_ => original)
}

///|
fn local_initial_resolution_signature_standard(
  transport : String,
) -> Result[String, NativeLocalInitialResolutionSigningIssue] {
  // Signature's Native verifier transport is fixed unpadded base64url. The
  // existing Checkpoint proof codec deliberately requires canonical base64.
  if transport.length() != 86 {
    return Err(OriginalSigningUnavailable)
  }
  let standard = transport
    .replace_all(old="-", new="+")
    .replace_all(old="_", new="/") +
    "=="
  let bytes = @base64.decode(standard[:]) catch {
    _ => return Err(OriginalSigningUnavailable)
  }
  if bytes.length() != 64 || @base64.encode(bytes) != standard {
    return Err(OriginalSigningUnavailable)
  }
  Ok(standard)
}

///|
// Intrinsic receiver/lifetime check only. It invokes no caller, current,
// key, Journal or permission callback and cannot issue or renew a use.
fn NativeLocalInitialResolutionSigning::require_original_frame(
  self : NativeLocalInitialResolutionSigning,
) -> Result[Unit, NativeLocalInitialResolutionSigningIssue] {
  match self.physical.require_original_owner() {
    Err(issue) => return Err(OriginalSigningPhysical(issue))
    Ok(_) => ()
  }
  let host = self.materials.reviewer.host
  guard !self.closed &&
    !host.closed &&
    host.reviewer_signing_attempt is Some(actual) &&
    physical_equal(actual, self) else {
    return Err(OriginalSigningUnavailable)
  }
  Ok(())
}

///|
fn NativeLocalInitialResolutionSigning::require_current(
  self : NativeLocalInitialResolutionSigning,
) -> Result[
  NativeLocalReviewerSigningCurrent,
  NativeLocalInitialResolutionSigningIssue,
] {
  match self.require_original_frame() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let current = match self.origin {
    InitializedReviewerSigning(_, _) =>
      self.materials
      .initial_signing_current(self.scope, original_use=self.original_use)
      .map(value => InitializedSigningCurrent(value))
    RegisteredReviewerSigning(acknowledgement, capture) =>
      acknowledgement
      .registered_signing_current(capture, self.scope, self.original_use)
      .map(value => RegisteredSigningCurrent(value))
    RegisteredHostSigning(answer) =>
      answer
      .registered_signing_current(self.scope, self.original_use)
      .map(value => RegisteredSigningCurrent(value))
  }
  let current = match current {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  // A current callback may have closed this SAME signer. A retained successful
  // subject view cannot make the retired physical receiver usable again.
  self.require_original_frame().map(_ => current)
}

///|
// The scope and original subject were admitted once in this same operation.
// Recheck actual mutable material after a TX/physical/caller boundary, then
// the same noncallback subject and signer lifetimes. Each following locked
// gate independently reads current authority, row, use, expiry and cancellation.
// This view is neither a cached Allow nor a replacement signing/cleanup owner.
fn NativeLocalInitialResolutionSigning::refresh_current(
  self : NativeLocalInitialResolutionSigning,
  current : NativeLocalReviewerSigningCurrent,
) -> Result[
  NativeLocalReviewerSigningCurrent,
  NativeLocalInitialResolutionSigningIssue,
] {
  match self.require_original_frame() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  match self.materials.require_current() {
    Err(issue) => return Err(OriginalSigningProof(issue))
    Ok(_) => ()
  }
  match self.require_original_frame() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard current.subject().original_subject_after_current()
    is Ok(signing_subject) &&
    signing_subject == self.scope.subject else {
    return Err(OriginalSigningUnavailable)
  }
  // Only the same acknowledged claim assigns original_use. An unknown COMMIT
  // returns before reaching this continuation; no tentative use can sign.
  Ok(current.with_original_use(self.original_use))
}

///|
/// Confirm the original grant/use TX before actual signing. Repeated/history
/// calls never re-enter the signer, change attempt or choose another ordinal.
/// The returned wire is a signed Resolution candidate only: independent Host
/// attestation, evidence, commit and same-Run continuation remain mandatory.
pub fn NativeLocalInitialResolutionSigning::sign_candidate_once(
  self : NativeLocalInitialResolutionSigning,
) -> Result[String, NativeLocalInitialResolutionSigningIssue] {
  guard self.materials.proof is ResolutionOriginal(_) else {
    return Err(OriginalSigningUnavailable)
  }
  self.sign_original_once()
}

///|
/// Only the typed original Approval proof reaches this SAME one-shot signer.
/// Its returned evidence CID identifies the actual stored signed wire.
pub fn NativeLocalInitialResolutionSigning::sign_approval_evidence_once(
  self : NativeLocalInitialResolutionSigning,
) -> Result[(String, String), NativeLocalInitialResolutionSigningIssue] {
  guard self.materials.proof
    is (ApprovalOriginal(_) | InvocationApprovalOriginal(_)) else {
    return Err(OriginalSigningUnavailable)
  }
  let wire = match self.sign_original_once() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match
    local_adoption_digest(
      self.materials.reviewer.host.epoch.crypto,
      @utf8.encode(wire),
    ) {
    Ok(cid) => Ok((wire, cid))
    Err(issue) => Err(OriginalSigningOriginal(issue))
  }
}

///|
fn NativeLocalInitialResolutionSigning::sign_original_once(
  self : NativeLocalInitialResolutionSigning,
) -> Result[String, NativeLocalInitialResolutionSigningIssue] {
  // Foreign process/thread use cannot consume the original Host's phase.
  // Check even before mutable phase fields; this intrinsic observation has
  // no callbacks, key/current read or grant.
  match self.physical.require_original_owner() {
    Err(issue) => return Err(OriginalSigningPhysical(issue))
    Ok(_) => ()
  }
  native_timing_begin(33)
  defer native_timing_end(33)
  if self.entered || self.closed {
    return Err(OriginalSigningUnavailable)
  }
  self.entered = true
  self.with_original_signing_journal(true)
}

///|
// Fixed owner operations only. The same Read pays all new routing/return
// controls before their closures/Ref/Some wrappers exist; no caller callback,
// permission, replacement signer or second Journal can enter this holder.
fn NativeLocalInitialResolutionSigning::with_original_signing_journal(
  self : NativeLocalInitialResolutionSigning,
  signing : Bool,
) -> Result[String, NativeLocalInitialResolutionSigningIssue] {
  match self.origin.capture() {
    None => {
      let operations = standalone_journal_access(
        self.materials.reviewer.host.database,
      )
      if signing {
        self.sign_original_entered_with_operations(operations)
      } else {
        self.original_wire_with_operations(operations)
      }
    }
    Some(capture) => {
      if self.materials.reviewer.approval_scope is SavedApproval(saved) &&
        !physical_equal(saved.capture, capture) {
        return Err(OriginalSigningUnavailable)
      }
      match self.require_original_frame() {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
      // Extra fixed overlap beyond the existing routing bundle: outcome Ref,
      // its Some/Result handoff, internal work/return closures and captures,
      // and read/operation option handoffs. No payload copy or growing vector.
      match capture.retain_initial_signing_journal_controls() {
        Err(issue) => return Err(OriginalSigningOriginal(issue))
        Ok(_) => ()
      }
      let outcome : Ref[
        Result[String, NativeLocalInitialResolutionSigningIssue]?,
      ] = Ref(None)
      let routed = capture.with_current_adoption_material_in_original_read((
        host,
        _material,
        operations,
      ) => {
        guard physical_equal(host, self.materials.reviewer.host) &&
          physical_equal(host.database, operations.reads.database) else {
          return Err(CustodyLost)
        }
        let result = if signing {
          self.sign_original_entered_with_operations(operations)
        } else {
          self.original_wire_with_operations(operations)
        }
        outcome.val = Some(result)
        match result {
          Ok(_) => Ok(())
          Err(OriginalSigningOriginal(issue)) => Err(issue)
          Err(OriginalSigningJournal(issue))
          | Err(OriginalSigningProof(ProofOriginal(issue))) =>
            Err(Journal(issue))
          Err(_) => Err(Journal(CustodyLost))
        }
      })
      finish_initial_resolution_signing_read(outcome.val, routed)
    }
  }
}

///|
fn NativeLocalInitialResolutionSigning::sign_original_entered_with_operations(
  self : NativeLocalInitialResolutionSigning,
  operations : NativeClientJournalOperationAccess,
) -> Result[String, NativeLocalInitialResolutionSigningIssue] {
  let reads = Some(operations.reads)
  let current = match self.require_current() {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  let host = self.materials.reviewer.host
  let host_answer = self.origin.host_answer()
  let retained_signature = match
    self.claim_or_restore_original_signature(current, operations) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  // No tentative claim/use from an unknown COMMIT can reach the signer. Full
  // subject/current callbacks run again after the actual confirmed TX.
  let current = match self.refresh_current(current) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  // All fallible/current callbacks have finished. Check the actual claimed
  // Credential and its live expiry/revocation in a fresh original snapshot,
  // then enter the no-user-callback physical signer directly.
  if retained_signature is None {
    match self.origin.check_callback_current() {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
  }
  match
    host.journal.transaction_with_reads(
      () => {
        // Physical key/configuration observations can take time; recheck the
        // current Run and grant clock after them before entering the signer.
        let separated = match retained_signature {
          Some(_) => Ok(())
          None => self.origin.check_signing_separation_at_boundary()
        }
        separated.bind(_ => current.require_locked(reads~))
      },
      reads~,
    ) {
    Err(issue) => return Err(OriginalSigningJournal(issue))
    Ok(_) => ()
  }
  match retained_signature {
    Some(signature) => self.signature = Some(signature)
    None => {
      let transport = match self.physical.sign_once() {
        Err(issue) =>
          // Keep the spent original and its physical primary/close state.
          // Absence of a returned signature is not evidence of no signing.
          return Err(OriginalSigningPhysical(issue))
        Ok(value) => value
      }
      match self.origin.check_callback_current() {
        Err(issue) => return Err(issue)
        Ok(_) => ()
      }
      let signature = match
        local_initial_resolution_signature_standard(transport) {
        Err(issue) => return Err(issue)
        Ok(value) => value
      }
      let current = match self.refresh_current(current) {
        Err(issue) => return Err(issue)
        Ok(value) => value
      }
      guard self.original_use is Some((original, signing_use)) else {
        return Err(OriginalSigningUnavailable)
      }
      match
        host.journal.transaction_with_reads(
          () => {
            match current.require_locked(reads~) {
              Err(issue) => return Err(issue)
              Ok(_) => ()
            }
            match
              store_local_initial_resolution_signature_locked(
                host,
                original,
                signing_use,
                signature,
                operations~,
                prepared=match (host_answer, self.materials.proof) {
                  (None, ResolutionOriginal(proof)) => Some(proof)
                  _ => None
                },
                approval=match self.materials.proof {
                  ApprovalOriginal(proof) => Some(proof)
                  ResolutionOriginal(_) | InvocationApprovalOriginal(_) => None
                },
                invocation_approval=match self.materials.proof {
                  InvocationApprovalOriginal(proof) => Some(proof)
                  ResolutionOriginal(_) | ApprovalOriginal(_) => None
                },
                attested=host_answer,
              ) {
              Err(issue) => return Err(issue)
              Ok(_) => ()
            }
            current.require_locked(reads~)
          },
          reads~,
        ) {
        Err(issue) => return Err(OriginalSigningJournal(issue))
        Ok(_) => self.signature = Some(signature)
      }
    }
  }
  let current = match self.refresh_current(current) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  self.original_wire_in_current(current, operations~)
}

///|
// A claim or a retained signature can leave this boundary only after the
// original Journal confirms its transaction. The signer is never called here.
fn NativeLocalInitialResolutionSigning::claim_or_restore_original_signature(
  self : NativeLocalInitialResolutionSigning,
  current : NativeLocalReviewerSigningCurrent,
  operations : NativeClientJournalOperationAccess,
) -> Result[String?, NativeLocalInitialResolutionSigningIssue] {
  let host = self.materials.reviewer.host
  let reads = Some(operations.reads)
  let primary : Ref[NativeLocalInitialResolutionSigningIssue?] = Ref(None)
  let stored = host.journal.transaction_with_reads(
    () => {
      let acquired = match self.origin {
        InitializedReviewerSigning(key, earlier_valid_until) =>
          local_initial_signing_issue_storage_locked(
            key,
            self.materials.reviewer.request,
            self.scope,
            self.scope.attempt_id,
            earlier_valid_until,
            () => @env.now().reinterpret_as_int64(),
            () => current.require_locked(reads~),
            operations~,
            resolution_proof=match self.materials.proof {
              ResolutionOriginal(proof) => Some(proof)
              ApprovalOriginal(_) | InvocationApprovalOriginal(_) => None
            },
          )
        RegisteredReviewerSigning(acknowledgement, capture) =>
          claim_registered_original_signing_locked(
            capture,
            acknowledgement.operation.original,
            self.scope,
            () => current.require_locked(reads~),
            operations,
          )
        RegisteredHostSigning(answer) =>
          claim_registered_original_signing_locked(
            answer.capture,
            answer.original,
            self.scope,
            () => current.require_locked(reads~),
            operations,
          )
      }
      let result = match acquired {
        Err(InitialStorageJournal(issue)) => return Err(issue)
        Err(InitialStorageCredential(issue)) => {
          primary.val = Some(OriginalSigningCredential(issue))
          return Err(CustodyLost)
        }
        Ok(value) => value
      }
      match result {
        // Both claim paths have just checked current after claiming, in this
        // same transaction. Return the claim directly to the COMMIT.
        InitialStorageClaim(original, signing_use) =>
          Ok(((original, signing_use), None))
        InitialStorageHistory(original, history) => {
          // A claimed/Unknown/Failed tag or absent/corrupt signature never signs
          // again. Even Succeeded must have this exact authenticated original.
          if history.observed_outcome() != @credential_resource.Succeeded {
            return Err(CustodyLost)
          }
          let signing_use = history.original_use()
          let signature = match
            local_initial_resolution_signature_locked(
              host,
              original,
              signing_use,
              reads~,
            ) {
            Err(issue) => return Err(issue)
            Ok(value) => value
          }
          current
          .require_locked(reads~)
          .map(_ => ((original, signing_use), Some(signature)))
        }
      }
    },
    reads~,
  )
  match stored {
    Err(CustodyLost) if primary.val is Some(issue) => return Err(issue)
    Err(issue) => return Err(OriginalSigningJournal(issue))
    Ok((original_use, retained_signature)) => {
      self.original_use = Some(original_use)
      Ok(retained_signature)
    }
  }
}

///|
/// Current read of this same completed candidate, never another signature or
/// a cached Allow. Its durable signature/outcome originals are read together.
pub fn NativeLocalInitialResolutionSigning::original_candidate(
  self : NativeLocalInitialResolutionSigning,
) -> Result[String, NativeLocalInitialResolutionSigningIssue] {
  guard self.materials.proof is ResolutionOriginal(_) else {
    return Err(OriginalSigningUnavailable)
  }
  self.original_wire()
}

///|
fn NativeLocalInitialResolutionSigning::original_wire(
  self : NativeLocalInitialResolutionSigning,
) -> Result[String, NativeLocalInitialResolutionSigningIssue] {
  self.with_original_signing_journal(false)
}

///|
fn NativeLocalInitialResolutionSigning::original_wire_with_operations(
  self : NativeLocalInitialResolutionSigning,
  operations : NativeClientJournalOperationAccess,
) -> Result[String, NativeLocalInitialResolutionSigningIssue] {
  let current = match self.require_current() {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  self.original_wire_in_current(current, operations~)
}

///|
fn NativeLocalInitialResolutionSigning::original_wire_in_current(
  self : NativeLocalInitialResolutionSigning,
  current : NativeLocalReviewerSigningCurrent,
  operations~ : NativeClientJournalOperationAccess,
) -> Result[String, NativeLocalInitialResolutionSigningIssue] {
  let reads = Some(operations.reads)
  guard self.signature is Some(signature) &&
    self.original_use is Some((original, signing_use)) &&
    original.grant is SigningGrant(_) else {
    return Err(OriginalSigningUnavailable)
  }
  let host = self.materials.reviewer.host
  let retained : Ref[String?] = Ref(None)
  match
    host.journal.transaction_with_reads(
      () => {
        match current.require_locked(reads~) {
          Err(issue) => return Err(issue)
          Ok(_) => ()
        }
        let history = match
          local_initial_signing_original_history_locked(
            host,
            original,
            operations~,
          ) {
          Err(_) => return Err(CustodyLost)
          Ok(value) if value.observed_outcome() ==
            @credential_resource.Succeeded => value
          Ok(_) => return Err(CustodyLost)
        }
        if @credential.local_signing_credential_use_cid(history.original_use()) !=
          @credential.local_signing_credential_use_cid(signing_use) {
          return Err(CustodyLost)
        }
        match
          local_initial_resolution_result_locked(
            host,
            original,
            signing_use,
            reads~,
          ) {
          Ok((value, Some(wire))) if value == signature =>
            retained.val = Some(wire)
          Ok(_) => return Err(CustodyLost)
          Err(issue) => return Err(issue)
        }
        current.require_locked(reads~)
      },
      reads~,
    ) {
    Err(issue) => return Err(OriginalSigningJournal(issue))
    Ok(_) => ()
  }
  let sealed_result = match self.origin.host_answer() {
    Some(admitted) =>
      @checkpoint.seal_verified_resolution(
        admitted,
        self.scope.key_id,
        signature,
        native_checkpoint_limits(),
      ).map(value => value.wire)
    None => self.materials.proof.seal(self.scope.key_id, signature)
  }
  let wire = match sealed_result {
    Err(_) => return Err(OriginalSigningUnavailable)
    Ok(value) => value
  }
  if retained.val != Some(wire) {
    return Err(OriginalSigningUnavailable)
  }
  let current = match self.refresh_current(current) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  // The last full proof/current callback may revoke the original Credential.
  // Observe it afterwards too; never expose a signature from an earlier gate.
  match
    host.journal.transaction_with_reads(
      () => {
        // Confirm the same installation/key after physical signing and all
        // callbacks, followed by the final Run and grant check.
        self.origin
        .check_signing_separation_at_boundary()
        .bind(_ => current.require_locked(reads~))
      },
      reads~,
    ) {
    Err(issue) => Err(OriginalSigningJournal(issue))
    Ok(_) => self.require_original_frame().map(_ => wire)
  }
}

///|
/// Cleanup only. A consumed/unconfirmed key close remains on this same Host
/// receiver and blocks Host DB/Root closure; no claim/outcome is repaired.
pub fn NativeLocalInitialResolutionSigning::close_checked(
  self : NativeLocalInitialResolutionSigning,
) -> Result[Unit, @crypto.NativeSignatureIssue] {
  // The physical Owner also fences duplicate close by process/thread. A local
  // closed flag must never manufacture an ACK for a foreign caller.
  match self.physical.close_checked() {
    Err(issue) => Err(issue)
    Ok(_) => {
      self.closed = true
      self.signature = None
      Ok(())
    }
  }
}

///|
// Preserve the original combined Read/COMMITUnknown outcome. A successful
// inner signing result cannot authorize return after its original Read failed.
fn finish_initial_resolution_signing_read(
  outcome : Result[String, NativeLocalInitialResolutionSigningIssue]?,
  routed : Result[Unit, NativeLocalAdoptionIssue],
) -> Result[String, NativeLocalInitialResolutionSigningIssue] {
  if routed is Err(issue) && issue is InstallationReadTransactionFailure(_, _) {
    return Err(OriginalSigningOriginal(issue))
  }
  match (outcome, routed) {
    (Some(Err(primary)), _) => Err(primary)
    (Some(Ok(value)), Ok(_)) => Ok(value)
    (_, Err(issue)) => Err(OriginalSigningOriginal(issue))
    _ => Err(OriginalSigningUnavailable)
  }
}
