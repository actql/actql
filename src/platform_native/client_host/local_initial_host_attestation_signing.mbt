///|
/// Retained physical child of the same Local Host. The already committed
/// preparation cannot be changed by this operation or a later history read.
struct NativeLocalInitialHostAttestationSigning {
  preparation : NativeLocalInitialHostAttestationPreparation
  physical : @crypto.OriginalKeySigningAttempt
  mut entered : Bool
  mut closed : Bool
  mut original_use : @credential.LocalSigningCredentialUse?
  mut signature : String?
  mut admitted_record : NativeClientRunRecord?
  mut resume_original : NativeLocalEffectResumeOriginal?
  mut resume_entered : Bool
}

///|
fn NativeLocalInitialHostAttestationPreparation::require_current_locked(
  self : NativeLocalInitialHostAttestationPreparation,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[Unit, NativeClientRunJournalIssue] {
  let binding = self.authenticated.binding
  let host = binding.host
  match
    local_initial_host_attestation_current_locked(
      self.reviewer_current,
      self.account,
      reads~,
    ) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  // The helper just observed this account and then the same subject through
  // a noncallback fence. Compare its immutable scope without invoking all
  // Account/key/current callbacks a second time at this one boundary.
  match self.account.require_signing_scope_after_current(self.scope) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let key = match
    local_grant_original_key(
      host.epoch.crypto,
      binding.request,
      self.original.operation_id,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let packet = match local_grant_original_packet(self.original) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard read_client_journal_value(
      host.database,
      "client_local_grant_originals",
      key,
      reads,
    )
    is Ok(row) &&
    row.revision == 0L &&
    row.body == packet else {
    return Err(CustodyLost)
  }
  guard initial_checkpoint_subject(self.scope) else { return Err(CustodyLost) }
  match
    host.check_initial_host_attestation_grant_original_locked(
      self.original,
      self.scope.run_definition_cid,
      capture=self.account.original.reviewer.original_read.map(value => value.0),
      reads~,
    ) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  match local_initial_host_prepared_locked(host, self.original, reads~) {
    Ok(value) if value == @utf8.encode(self.wire) => ()
    Ok(_) => return Err(ChangedIntent)
    Err(issue) => return Err(issue)
  }
  guard self.reviewer_current.subject.original_subject_after_current()
    is Ok(signing_subject) &&
    signing_subject == self.scope.subject else {
    return Err(AuthorizationDenied)
  }
  Ok(())
}

///|
fn NativeLocalInitialHostAttestationPreparation::require_current(
  self : NativeLocalInitialHostAttestationPreparation,
) -> Result[Unit, NativeLocalInitialHostAttestationIssue] {
  match self.account.original.reviewer.original_read {
    None => self.require_current_with_reads()
    Some((capture, _)) => {
      if self.authenticated.binding.approval_scope is SavedApproval(saved) &&
        !physical_equal(saved.capture, capture) {
        return Err(HostAttestationUnavailable)
      }
      match capture.retain_initial_signing_journal_controls() {
        Err(issue) => return Err(HostAttestationOriginal(issue))
        Ok(_) => ()
      }
      capture.with_initial_host_signing_operations(
        self.authenticated.binding.host,
        operations => {
          self.require_current_with_reads(reads=Some(operations.reads))
        },
      )
    }
  }
}

///|
fn NativeLocalInitialHostAttestationPreparation::require_current_with_reads(
  self : NativeLocalInitialHostAttestationPreparation,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[Unit, NativeLocalInitialHostAttestationIssue] {
  let authenticated = self.authenticated
  let binding = authenticated.binding
  match self.reviewer_current.materials.require_current() {
    Err(issue) => return Err(HostAttestationProof(OriginalSigningProof(issue)))
    Ok(_) => ()
  }
  if self.account.original.reviewer.original_read is Some(_) &&
    self.reviewer_current.materials.key
    is (InitialReviewerKey(_) | ExternalEffectReviewerKey(_)) &&
    self.reviewer_current.materials.reviewer.approval_scope is SavedApproval(_) {
    // require_current just completed this SAME material's registration read
    // and terminal key/current checks. Only these identity/data comparisons
    // intervene; do not add another whole caller/clock traversal. Independent
    // Host Sign and the actual transaction/physical gates remain below.
    if !physical_equal(self.reviewer_current.materials.reviewer, binding) ||
      self.reviewer_current.materials.registration != authenticated.registration {
      return Err(HostAttestationUnavailable)
    }
  } else if binding.read_current(
      authenticated.registration.selection,
      authenticated.registration.key_id,
    ) !=
    Some(authenticated.registration) {
    return Err(HostAttestationUnavailable)
  }
  binding.host.journal
  .transaction_with_reads(() => self.require_current_locked(reads~), reads~)
  .map_err(issue => HostAttestationJournal(issue))
}

///|
/// Prepare the original Library child after full preparation COMMIT returns.
/// No secret is read and no use is claimed until sign_once. The parent retains
/// this same child before any following fallible callback/operation.
pub fn NativeLocalInitialHostAttestationPreparation::prepare_signing(
  self : NativeLocalInitialHostAttestationPreparation,
) -> Result[
  NativeLocalInitialHostAttestationSigning,
  NativeLocalInitialHostAttestationIssue,
] {
  match self.require_current() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let host = self.authenticated.binding.host
  if host.host_attestation_signing_attempt is Some(previous) && !previous.closed {
    return Err(HostAttestationUnavailable)
  }
  let key = self.account.original
  let public_key = match key.public_key.raw32() {
    Ok(value) => value
    Err(_) => return Err(HostAttestationUnavailable)
  }
  let physical = match
    host.epoch.crypto.prepare_original_key_signing_attempt(
      key.projection,
      public_key,
      @utf8.encode(self.scope.preimage),
    ) {
    Ok(value) => value
    Err(issue) => return Err(HostAttestationPhysical(issue))
  }
  let signing : NativeLocalInitialHostAttestationSigning = {
    preparation: self,
    physical,
    entered: false,
    closed: false,
    original_use: None,
    signature: None,
    admitted_record: None,
    resume_original: None,
    resume_entered: false,
  }
  host.host_attestation_signing_attempt = Some(signing)
  self.require_current().map(_ => signing)
}

///|
fn NativeLocalInitialHostAttestationSigning::require_current(
  self : NativeLocalInitialHostAttestationSigning,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[Unit, NativeLocalInitialHostAttestationIssue] {
  match self.require_original_frame() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  match reads {
    None => self.preparation.require_current()
    Some(_) => self.preparation.require_current_with_reads(reads~)
  }
}

///|
// Intrinsic receiver/lifetime checks only. The actual role/current/row checks
// remain separate; a valid receiver alone cannot authorize any protected work.
fn NativeLocalInitialHostAttestationSigning::require_original_frame(
  self : NativeLocalInitialHostAttestationSigning,
) -> Result[Unit, NativeLocalInitialHostAttestationIssue] {
  match self.physical.require_original_owner() {
    Err(issue) => return Err(HostAttestationPhysical(issue))
    Ok(_) => ()
  }
  let host = self.preparation.authenticated.binding.host
  guard !self.closed &&
    !host.closed &&
    host.host_attestation_signing_attempt is Some(actual) &&
    physical_equal(actual, self) else {
    return Err(HostAttestationUnavailable)
  }
  Ok(())
}

///|
fn NativeLocalInitialHostAttestationSigning::require_use_locked(
  self : NativeLocalInitialHostAttestationSigning,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[Unit, NativeClientRunJournalIssue] {
  let preparation = self.preparation
  match preparation.require_current_locked(reads~) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let host = preparation.authenticated.binding.host
  guard self.original_use is Some(signing_use) &&
    preparation.original.grant is SigningGrant(grant) else {
    return Err(CustodyLost)
  }
  match
    @credential_resource.check_native_local_initial_host_signing_use_in_transaction(
      host.database,
      grant,
      signing_use,
      preparation.scope,
      @env.now().reinterpret_as_int64(),
    ) {
    Err(@credential_resource.Journal(issue)) => return Err(Physical(issue))
    Err(_) => return Err(AuthorizationDenied)
    Ok(_) => ()
  }
  guard preparation.reviewer_current.subject.original_subject_after_current()
    is Ok(signing_subject) &&
    signing_subject == preparation.scope.subject else {
    return Err(AuthorizationDenied)
  }
  Ok(())
}

///|
/// Claim the fixed original use in a separate confirmed TX after preparation.
/// Uncertain or entered history cannot re-enter the actual physical signer.
pub fn NativeLocalInitialHostAttestationSigning::sign_once(
  self : NativeLocalInitialHostAttestationSigning,
) -> Result[String, NativeLocalInitialHostAttestationIssue] {
  match self.physical.require_original_owner() {
    Err(issue) => return Err(HostAttestationPhysical(issue))
    Ok(_) => ()
  }
  native_timing_begin(34)
  defer native_timing_end(34)
  if self.entered || self.closed {
    return Err(HostAttestationUnavailable)
  }
  self.entered = true
  match self.preparation.account.original.reviewer.original_read {
    None =>
      self.sign_once_with_operations(
        operations=standalone_journal_access(
          self.preparation.authenticated.binding.host.database,
        ),
      )
    Some((capture, _)) => {
      if self.preparation.authenticated.binding.approval_scope
        is SavedApproval(saved) &&
        !physical_equal(saved.capture, capture) {
        return Err(HostAttestationUnavailable)
      }
      match capture.retain_initial_signing_journal_controls() {
        Err(issue) => return Err(HostAttestationOriginal(issue))
        Ok(_) => ()
      }
      capture.with_initial_host_signing_operations(
        self.preparation.authenticated.binding.host,
        operations => self.sign_once_with_operations(operations~),
      )
    }
  }
}

///|
fn NativeLocalInitialHostAttestationSigning::sign_once_with_operations(
  self : NativeLocalInitialHostAttestationSigning,
  operations~ : NativeClientJournalOperationAccess,
) -> Result[String, NativeLocalInitialHostAttestationIssue] {
  let reads = Some(operations.reads)
  match self.require_current(reads~) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let preparation = self.preparation
  let host = preparation.authenticated.binding.host
  guard preparation.original.grant is SigningGrant(grant) else {
    return Err(HostAttestationUnavailable)
  }
  let retained_signature : Ref[String?] = Ref(None)
  let credential_failure : Ref[
    @credential_resource.NativeCredentialResourceIssue?,
  ] = Ref(None)
  let claimed = host.journal.transaction_with_reads(
    () => {
      match preparation.require_current_locked(reads~) {
        Err(issue) => return Err(issue)
        Ok(_) => ()
      }
      match
        host.local_grant_custody(
          host.epoch.crypto,
          capture=preparation.account.original.reviewer.original_read.map(value => {
            value.0
          }),
          operations~,
        ) {
        Err(issue) => return Err(issue)
        Ok(_) => ()
      }
      let history = @credential_resource.prepare_native_local_initial_host_signing_history_candidate(
        host.database,
        grant,
      )
      let signing_use = match history {
        Ok(value) if value.observed_outcome() == @credential_resource.Succeeded => {
          let signing_use = value.original_use()
          match
            local_initial_resolution_result_locked(
              host,
              preparation.original,
              signing_use,
              reads~,
            ) {
            Ok((signature, Some(_))) => retained_signature.val = Some(signature)
            Ok(_) => return Err(CustodyLost)
            Err(issue) => return Err(issue)
          }
          signing_use
        }
        Ok(_) => return Err(CustodyLost)
        Err(@credential_resource.Journal(@sqlite.NotFound)) =>
          // This role-specific claim reader independently refuses any existing
          // ordinal, missing use, orphan outcome or other earlier attempt.
          match
            @credential_resource.claim_native_local_initial_host_signing_use_in_transaction(
              host.database,
              grant,
              preparation.scope,
              @env.now().reinterpret_as_int64(),
            ) {
            Ok(value) => value
            Err(issue) => {
              credential_failure.val = Some(issue)
              return Err(CustodyLost)
            }
          }
        Err(issue) => {
          credential_failure.val = Some(issue)
          return Err(CustodyLost)
        }
      }
      self.original_use = Some(signing_use)
      self.require_use_locked(reads~)
    },
    reads~,
  )
  match claimed {
    Err(CustodyLost) if credential_failure.val is Some(issue) =>
      return Err(HostAttestationCredential(issue))
    Err(issue) => return Err(HostAttestationJournal(issue))
    Ok(_) => ()
  }
  match self.require_current(reads~) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if retained_signature.val is None {
    match preparation.account.original.reviewer.check_callback_current() {
      Err(issue) => return Err(HostAttestationOriginal(issue))
      Ok(_) => ()
    }
  }
  match
    host.journal.transaction_with_reads(
      () => self.require_use_locked(reads~),
      reads~,
    ) {
    Err(issue) => return Err(HostAttestationJournal(issue))
    Ok(_) => ()
  }
  let signature = match retained_signature.val {
    Some(value) => value
    None => {
      let transport = match self.physical.sign_once() {
        Ok(value) => value
        Err(issue) => return Err(HostAttestationPhysical(issue))
      }
      match preparation.account.original.reviewer.check_callback_current() {
        Err(issue) => return Err(HostAttestationOriginal(issue))
        Ok(_) => ()
      }
      let signature = match
        local_initial_resolution_signature_standard(transport) {
        Ok(value) => value
        Err(_) => return Err(HostAttestationUnavailable)
      }
      match self.require_current(reads~) {
        Err(issue) => return Err(issue)
        Ok(_) => ()
      }
      guard self.original_use is Some(signing_use) else {
        return Err(HostAttestationUnavailable)
      }
      match
        host.journal.transaction_with_reads(
          () => {
            match self.require_use_locked(reads~) {
              Err(issue) => return Err(issue)
              Ok(_) => ()
            }
            match
              store_local_initial_resolution_signature_locked(
                host,
                preparation.original,
                signing_use,
                signature,
                operations~,
                attested=Some(preparation.admitted),
                attested_limits=preparation.authenticated.limits,
              ) {
              Err(issue) => return Err(issue)
              Ok(_) => ()
            }
            self.require_use_locked(reads~)
          },
          reads~,
        ) {
        Err(issue) => return Err(HostAttestationJournal(issue))
        Ok(_) => signature
      }
    }
  }
  self.signature = Some(signature)
  self.original_verified_resolution_with_operations(operations~)
}

///|
/// Return only this same complete stored wrapper, through fresh current and
/// live-use checks. A succeeded tag alone supplies no wire or admission.
pub fn NativeLocalInitialHostAttestationSigning::original_verified_resolution(
  self : NativeLocalInitialHostAttestationSigning,
) -> Result[String, NativeLocalInitialHostAttestationIssue] {
  match self.preparation.account.original.reviewer.original_read {
    None =>
      self.original_verified_resolution_with_operations(
        operations=standalone_journal_access(
          self.preparation.authenticated.binding.host.database,
        ),
      )
    Some((capture, _)) => {
      if self.preparation.authenticated.binding.approval_scope
        is SavedApproval(saved) &&
        !physical_equal(saved.capture, capture) {
        return Err(HostAttestationUnavailable)
      }
      match capture.retain_initial_signing_journal_controls() {
        Err(issue) => return Err(HostAttestationOriginal(issue))
        Ok(_) => ()
      }
      capture.with_initial_host_signing_operations(
        self.preparation.authenticated.binding.host,
        operations => {
          self.original_verified_resolution_with_operations(operations~)
        },
      )
    }
  }
}

///|
fn NativeLocalInitialHostAttestationSigning::original_verified_resolution_with_operations(
  self : NativeLocalInitialHostAttestationSigning,
  operations~ : NativeClientJournalOperationAccess,
) -> Result[String, NativeLocalInitialHostAttestationIssue] {
  let reads = Some(operations.reads)
  match self.require_current(reads~) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard self.original_use is Some(signing_use) &&
    self.signature is Some(signature) else {
    return Err(HostAttestationUnavailable)
  }
  let preparation = self.preparation
  let host = preparation.authenticated.binding.host
  let retained = host.journal.transaction_with_reads(
    () => {
      match self.require_use_locked(reads~) {
        Err(issue) => return Err(issue)
        Ok(_) => ()
      }
      let history = match
        local_initial_signing_original_history_locked(
          host,
          preparation.original,
          operations~,
        ) {
        Ok(value) if value.observed_outcome() == @credential_resource.Succeeded =>
          value
        _ => return Err(CustodyLost)
      }
      if @credential.local_signing_credential_use_cid(history.original_use()) !=
        @credential.local_signing_credential_use_cid(signing_use) {
        return Err(CustodyLost)
      }
      match
        local_initial_resolution_result_locked(
          host,
          preparation.original,
          signing_use,
          reads~,
        ) {
        Ok((actual, Some(wire))) if actual == signature => Ok(wire)
        Ok(_) => Err(CustodyLost)
        Err(issue) => Err(issue)
      }
    },
    reads~,
  )
  let wire = match retained {
    Ok(value) => value
    Err(issue) => return Err(HostAttestationJournal(issue))
  }
  match
    @checkpoint.seal_verified_resolution(
      preparation.admitted,
      preparation.scope.key_id,
      signature,
      preparation.authenticated.limits,
    ) {
    Ok(value) if value.wire == wire => ()
    _ => return Err(HostAttestationUnavailable)
  }
  match self.require_current(reads~) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  host.journal
  .transaction_with_reads(() => self.require_use_locked(reads~), reads~)
  .map(_ => wire)
  .map_err(issue => HostAttestationJournal(issue))
}

///|
pub fn NativeLocalInitialHostAttestationSigning::close_checked(
  self : NativeLocalInitialHostAttestationSigning,
) -> Result[Unit, @crypto.NativeSignatureIssue] {
  self.physical
  .close_checked()
  .map(_ => {
    self.closed = true
    self.signature = None
  })
}

///|
/// Apply this same physical initial-Host wrapper through the existing full
/// Native verifier and Resolution transaction. No caller authority/key array,
/// replacement timestamp, resume claim or Effect send is accepted here.
pub fn NativeLocalInitialHostAttestationSigning::admit_original_resolution(
  self : NativeLocalInitialHostAttestationSigning,
) -> Result[NativeClientRunRecord, NativeLocalInitialHostAttestationIssue] {
  native_timing_begin(35)
  defer native_timing_end(35)
  let wire = match self.original_verified_resolution() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  self
  .admit_verified_resolution_in_same_call(wire)
  .bind(answer => answer.run_record())
}

///|
// Only the existing saved-approval caller within its original Read uses this
// closed handoff. sign_once returns the fully checked original wrapper; no
// callback, clock sample or physical action intervenes before admission. Keep
// independent public/history admission on the complete reader above.
fn NativeLocalInitialHostAttestationSigning::sign_and_admit_original_resolution(
  self : NativeLocalInitialHostAttestationSigning,
) -> Result[NativeClientRunRecord, NativeLocalInitialHostAttestationIssue] {
  guard self.preparation.account.original.reviewer.original_read is Some(_) &&
    self.preparation.authenticated.binding.approval_scope is SavedApproval(_) else {
    return Err(HostAttestationUnavailable)
  }
  let wire = match self.sign_once() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  native_timing_begin(35)
  defer native_timing_end(35)
  self
  .admit_verified_resolution_in_same_call(wire)
  .bind(answer => answer.run_record())
}

///|
priv enum NativeLocalInitialCheckpointCommit {
  RunAnswer(NativeClientRunRecord)
  PreparationAnswer(@checkpoint.VerifiedResolution)
}

///|
fn NativeLocalInitialCheckpointCommit::run_record(
  self : Self,
) -> Result[NativeClientRunRecord, NativeLocalInitialHostAttestationIssue] {
  match self {
    RunAnswer(record) => Ok(record)
    PreparationAnswer(_) => Err(HostAttestationUnavailable)
  }
}

///|
// Private continuation of the same successful original-wire read. This has no
// retained proof/cache slot: all current, signature and commit gates below
// still execute against the actual receiver and original mutable Journal.
fn NativeLocalInitialHostAttestationSigning::admit_verified_resolution_in_same_call(
  self : NativeLocalInitialHostAttestationSigning,
  wire : String,
) -> Result[
  NativeLocalInitialCheckpointCommit,
  NativeLocalInitialHostAttestationIssue,
] {
  match self.preparation.account.original.reviewer.original_read {
    None =>
      self.admit_verified_resolution_with_operations(
        wire,
        operations=standalone_journal_access(
          self.preparation.authenticated.binding.host.database,
        ),
      )
    Some((capture, _)) => {
      if self.preparation.authenticated.binding.approval_scope.capture()
        is Some(owner) &&
        !physical_equal(owner, capture) {
        return Err(HostAttestationUnavailable)
      }
      match capture.retain_initial_signing_journal_controls() {
        Err(issue) => return Err(HostAttestationOriginal(issue))
        Ok(_) => ()
      }
      capture.with_initial_host_signing_operations(
        self.preparation.authenticated.binding.host,
        operations => {
          self.admit_verified_resolution_with_operations(wire, operations~)
        },
        write_work=Some((operations, write) => {
          self.admit_verified_resolution_with_operations(
            wire,
            operations~,
            write=Some(write),
          )
        }),
      )
    }
  }
}

///|
fn NativeLocalInitialHostAttestationSigning::admit_verified_resolution_with_operations(
  self : NativeLocalInitialHostAttestationSigning,
  wire : String,
  operations~ : NativeClientJournalOperationAccess,
  write~ : @sqlite.NativeStoreWrite? = None,
) -> Result[
  NativeLocalInitialCheckpointCommit,
  NativeLocalInitialHostAttestationIssue,
] {
  let reads = Some(operations.reads)
  let preparation = self.preparation
  let authenticated = preparation.authenticated
  let binding = authenticated.binding
  let host = binding.host
  let original = preparation.account.original
  let current = () => {
    if original.reviewer.original_read is Some(_) &&
      binding.approval_scope is (SavedApproval(_) | PreparationApproval(_)) {
      // original_verified_resolution just completed this SAME material and
      // retained subject. The verifier/commit callbacks must reobserve real
      // physical originals and every mutable role/key/revision/cancel/use row,
      // not restart the pure Scope/Submission/clock construction each time.
      // original_current retains this actual clock and epoch expiry/watermark
      // through the existing captured metadata Owner; a locked use alone does
      // not replace that independent Submission lifetime check.
      // No Account outcome is retained: require_use_locked evaluates Client
      // RunRead, Reviewer resolve and independent Host Sign on every entry.
      if self.require_original_frame() is Err(_) ||
        !binding.original_current() ||
        self.require_original_frame() is Err(_) {
        return false
      }
      let checked = host.journal.transaction_with_reads(
        () => self.require_use_locked(reads~),
        reads~,
      )
      // A physical/current/Account callback cannot retire this SAME receiver
      // and leave its earlier successful mutable-row observation reusable.
      checked is Ok(_) && self.require_original_frame() is Ok(_)
    } else {
      self.require_current(reads~) is Ok(_) &&
      host.journal.transaction_with_reads(
        () => self.require_use_locked(reads~),
        reads~,
      )
      is Ok(_)
    }
  }
  if !current() {
    return Err(HostAttestationUnavailable)
  }
  let authentication = match
    @effect_resolution.authenticate_native_effect_wrapper_reviewer(
      {
        crypto: binding.crypto,
        current_site: current,
        read_current: (selection, key) => binding.read_current(selection, key),
      },
      authenticated.registration.selection,
      wire,
      authenticated.resolution_wire,
      authenticated.limits,
    ) {
    Ok(value) => value
    Err(issue) =>
      return Err(HostAttestationReviewer(ReviewerAuthentication(issue)))
  }
  if authentication != authenticated.authentication || !current() {
    return Err(HostAttestationUnavailable)
  }
  // require_current has rechecked the original paired keys and explicit Sign
  // Account. Verification consumes only this actual original Host public key.
  // The existing commit owner samples after physical verification. A saved
  // verification instant cannot extend the actual open-Checkpoint deadline.
  let now = () => {
    @values.epoch_milliseconds_timestamp(@env.now().reinterpret_as_int64()).unwrap_or(
      "",
    )
  }
  if binding.approval_scope is PreparationApproval(held) {
    return self
      .commit_preparation_resolution(
        held, wire, authentication, current, now, operations,
      )
      .map(value => PreparationAnswer(value))
      .map_err(issue => HostAttestationJournal(issue))
  }
  self
  .commit_verified_resolution_with_operations(
    wire, authentication, current, now, operations, write,
  )
  .map(value => RunAnswer(value))
  .map_err(issue => HostAttestationJournal(issue))
}

///|
fn NativeLocalInitialHostAttestationSigning::commit_verified_resolution_with_operations(
  self : NativeLocalInitialHostAttestationSigning,
  wire : String,
  authentication : @checkpoint.HostAuthentication,
  current : () -> Bool,
  now : () -> String,
  operations : NativeClientJournalOperationAccess,
  write : @sqlite.NativeStoreWrite?,
) -> Result[NativeClientRunRecord, NativeClientRunJournalIssue] {
  let preparation = self.preparation
  let authenticated = preparation.authenticated
  let binding = authenticated.binding
  let host = binding.host
  let original = preparation.account.original
  let retire_expired = match (binding.approval_scope, write) {
    (SavedApproval(saved), Some(rows)) =>
      Some((
        record : NativeClientRunRecord,
        checkpoint : NativeClientCheckpointRecord,
        at : String,
      ) => {
        guard saved._retained_store_location is Some((authority, device, inode)) &&
          installed_publication_binding(
            saved.namespace_id,
            authority,
            device,
            inode,
          )
          is Ok(original_binding) &&
          record.publication_binding == Some(original_binding) else {
          return Err(NativeClientRunJournalIssue::CustodyLost)
        }
        host.close_expired_effect_review_in_transaction(
          saved.capture,
          saved.store,
          authority,
          record,
          checkpoint,
          at,
          operations,
          rows,
        )
      })
    _ => None
  }
  match
    host.journal.resolve_effect_checkpoint_with_operations(
      binding.request,
      binding.crypto,
      wire,
      authentication,
      [
        {
          key_id: authenticated.registration.key_id,
          reviewer_id: authenticated.registration.reviewer_id,
        },
      ],
      [
        {
          key_id: original.public_key.cid(),
          public_key_pem: original.public_key_pem,
        },
      ],
      current,
      now,
      operations,
      preflight_scope=preflight_approval_scope(preparation.scope.subject),
      retire_expired~,
    ) {
    Ok(record) => {
      // Preserve the SAME actual acknowledged commit before the enclosing
      // captured-Read physical-failure/cleanup handoff.
      self.admitted_record = Some(record)
      Ok(record)
    }
    Err(issue) => Err(issue)
  }
}

///|
fn[T] NativeLocalJournalCapture::with_initial_host_signing_operations(
  self : NativeLocalJournalCapture,
  expected : NativeLocalHostConnection,
  work : (NativeClientJournalOperationAccess) -> Result[
    T,
    NativeLocalInitialHostAttestationIssue,
  ],
  write_work~ : ((NativeClientJournalOperationAccess, @sqlite.NativeStoreWrite) -> Result[
    T,
    NativeLocalInitialHostAttestationIssue,
  ])? = None,
) -> Result[T, NativeLocalInitialHostAttestationIssue] {
  let outcome : Ref[Result[T, NativeLocalInitialHostAttestationIssue]?] = Ref(
    None,
  )
  let run = (host, operations : NativeClientJournalOperationAccess, write) => {
    guard physical_equal(host, expected) &&
      physical_equal(host.database, operations.reads.database) else {
      return Err(NativeLocalAdoptionIssue::CustodyLost)
    }
    let result = match (write_work, write) {
      (Some(run), Some(rows)) => run(operations, rows)
      _ => work(operations)
    }
    outcome.val = Some(result)
    match result {
      Ok(_) => Ok(())
      Err(HostAttestationOriginal(issue)) => Err(issue)
      Err(HostAttestationJournal(issue)) => Err(Journal(issue))
      Err(HostAttestationProof(OriginalSigningJournal(issue))) =>
        Err(Journal(issue))
      Err(_) => Err(Journal(CustodyLost))
    }
  }
  let routed = self.with_original_journal_entries(
    (host, queries) => {
      self
      .current_original_adoption_material(host, queries)
      .bind(_ => run(host, queries.operation_access(), None))
    },
    (host, queries, write) => {
      self
      .current_original_adoption_material(host, queries)
      .bind(_ => run(host, queries.operation_access(), Some(write.rows)))
    },
  )
  finish_initial_host_signing_read(outcome.val, routed)
}

///|
fn[T] finish_initial_host_signing_read(
  outcome : Result[T, NativeLocalInitialHostAttestationIssue]?,
  routed : Result[Unit, NativeLocalAdoptionIssue],
) -> Result[T, NativeLocalInitialHostAttestationIssue] {
  if routed is Err(issue) && issue is InstallationReadTransactionFailure(_, _) {
    return Err(HostAttestationOriginal(issue))
  }
  match (outcome, routed) {
    (Some(Err(primary)), _) => Err(primary)
    (Some(Ok(value)), Ok(_)) => Ok(value)
    (_, Err(issue)) => Err(HostAttestationOriginal(issue))
    _ => Err(HostAttestationUnavailable)
  }
}
