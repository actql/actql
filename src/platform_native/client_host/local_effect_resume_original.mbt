///|
// with_effect_journal_route retains the operation while the original Read
// checks ownership. Charge its wrapper (code, receiver and operation) only
// on this route, before constructing either closure.
let effect_resume_route_callback_cost : Int64 = @execution.preparation_representation_cost({
    record_headers: 1L,
    reference_slots: 3L,
    scalar_words: 0L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  },
).unwrap()

///|
fn NativeLocalEffectResumeOriginal::prepare_effect_journal_route(
  self : Self,
) -> Result[NativeLocalJournalCapture?, NativeLocalInitialHostAttestationIssue] {
  match self.subject {
    Some(SavedSigningSubject(read)) => {
      let capture = read.owner.capture
      match
        capture.retain_effect_journal_route_controls(
          additional_controls=effect_resume_route_callback_cost,
        ) {
        Ok(_) => Ok(Some(capture))
        Err(issue) => Err(HostAttestationOriginal(issue))
      }
    }
    _ => Ok(None)
  }
}

///|
priv enum NativeLocalEffectResumeMode {
  SettleSavedEffect
  ApplyInlineEffect
  ApplyRegisteredEffect
}

///|
fn NativeLocalSavedEffectApprovalOriginal::resume_application_mode(
  self : Self,
) -> NativeLocalEffectResumeMode {
  if self.connector_recovery.is_empty() {
    ApplyInlineEffect
  } else {
    ApplyRegisteredEffect
  }
}

///|
// Original acknowledged Resolution material in the existing Local Host.
// This is not another signer, Run, grant, Resource or cleanup Owner. The
// existing Journal alone issues/fences the durable continuation lease.
struct NativeLocalEffectResumeOriginal {
  host : NativeLocalHostConnection
  crypto : @crypto.Library
  principal : String
  connection : String
  reference : NativeClientSubmissionReference
  request : @host.ClientRequestIdentity
  installed : NativeLocalInstalledEffectReviewer
  authentication : @checkpoint.HostAuthentication
  registration : @effect_resolution.NativeEffectReviewerRegistration
  record : NativeClientRunRecord
  invocation_cid : String
  unit_definition_cid : String
  mode : NativeLocalEffectResumeMode
  store_publication_over_capacity : Bool
  mut subject : NativeLocalOriginalEffectSigningSubjectRead?
  mut configured_effect_account : (String, () -> Bytes?)?
  mut host_key : NativeLocalInitialHostSigningOriginal?
  mut attempted : Bool
  mut prepared : Bool
  mut retired : Bool
  mut action : NativeClientEffectResumeAction?
  mut registered_grant_accounting_open : Bool
}

///|
fn NativeLocalEffectResumeOriginal::settlement_only(self : Self) -> Bool {
  self.mode is SettleSavedEffect
}

///|
/// Retain only the original successful Resolution commit and its actual
/// authorities. Never reopen the pre-answer signing scope after its revision
/// changes, re-sign, issue a key, or accept caller-supplied authority arrays.
pub fn NativeLocalInitialHostAttestationSigning::prepare_effect_resume_original(
  self : NativeLocalInitialHostAttestationSigning,
) -> Result[
  NativeLocalEffectResumeOriginal,
  NativeLocalInitialHostAttestationIssue,
] {
  if self.resume_original is Some(original) {
    if original.retired || !original.prepared {
      return Err(HostAttestationUnavailable)
    }
    return Ok(original)
  }
  guard self.entered &&
    !self.resume_entered &&
    !self.closed &&
    self.signature is Some(_) &&
    self.admitted_record is Some(record) &&
    record.checkpoint is Some(checkpoint) &&
    checkpoint.state.status == @publication.Resuming &&
    checkpoint.resolution_cid is Some(_) &&
    checkpoint.verified_wire is Some(_) &&
    checkpoint.resume_intent_id is Some(_) else {
    return Err(HostAttestationUnavailable)
  }
  self.resume_entered = true
  let preparation = self.preparation
  let binding = preparation.authenticated.binding
  let host = binding.host
  if !physical_equal(
      host.journal,
      preparation.account.original.reviewer.host.journal,
    ) ||
    record.request != binding.request ||
    Some(@publication.publication_contract_identity(record.definition)) !=
    preparation.scope.run_definition_cid ||
    checkpoint.artifact.checkpoint_cid != preparation.scope.checkpoint_cid {
    return Err(HostAttestationUnavailable)
  }
  guard preparation.scope.subject
    is @credential.RunInvocationSigningSubject(
      run_invocation_cid~,
      unit_definition_cid~,
    ) else {
    return Err(HostAttestationUnavailable)
  }
  // The current original already backed the preceding signer/commit. Add this
  // view, optional/result/authority array and callback/clock/claim controls
  // before constructing them. The already admitted record/verified wire are
  // borrowed originals here: this constructor emits/parses no wire and must
  // not reserve another copy sized by the Checkpoint admission ceiling.
  if binding.approval_scope is SavedApproval(owner) {
    match
      owner.capture.prepare_model_entry_construction(
        None,
        additional_controls=Some({
          // The claim retains its SAME already parsed approval: its record,
          // claims Array/backing, up to six scalar Strings and the new claim
          // reference. No second verified-wire parse or signature is issued.
          record_headers: 29L,
          reference_slots: 58L,
          scalar_words: 35L,
          owned_utf16_units: 32L +
          3L * 71L +
          binding.installed.reviewer.reviewer_id.length().to_int64() +
          49L,
          owned_wire_bytes: 0L,
        }),
      ) {
      Ok(_) => ()
      Err(issue) => return Err(HostAttestationOriginal(issue))
    }
  }
  let store_publication_over_capacity = match
    preparation.reviewer_current.subject {
    SavedSigningSubject(read) =>
      read.owner.registered_store_exceeds_public_result_capacity(read.original)
    _ => false
  }
  let original : NativeLocalEffectResumeOriginal = {
    host,
    crypto: binding.crypto,
    principal: binding.principal,
    connection: binding.connection,
    reference: binding.reference,
    request: binding.request,
    installed: binding.installed,
    authentication: preparation.authenticated.authentication,
    registration: preparation.authenticated.registration,
    record,
    invocation_cid: run_invocation_cid,
    unit_definition_cid,
    mode: match preparation.reviewer_current.subject {
      SavedSigningSubject(read) => read.original.resume_application_mode()
      _ => ApplyInlineEffect
    },
    store_publication_over_capacity,
    registered_grant_accounting_open: false,
    configured_effect_account: None,
    subject: Some(preparation.reviewer_current.subject),
    host_key: Some(preparation.account.original),
    attempted: false,
    prepared: false,
    retired: false,
    action: None,
  }
  self.resume_original = Some(original)
  if !original.authority_current() {
    return Err(HostAttestationUnavailable)
  }
  original.prepared = true
  Ok(original)
}

///|
/// Recover the same signed approval and adopted verification authorities.
/// Recover the saved intent in the ordinary settlement path.
pub fn NativeLocalSavedEffectReview::restore_effect_settlement_in_original_read(
  self : Self,
  host_configuration_file : String,
  resume_pending~ : Bool = false,
) -> Result[
  NativeLocalEffectResumeOriginal,
  NativeLocalSavedEffectResolutionIssue,
] {
  self.restore_effect_resume_in_original_read(
    host_configuration_file,
    settlement_only=if resume_pending { None } else { Some(true) },
  )
}

///|
// The original first claim must start from a pristine approved intent. The
// caller obtained the record through the retained Journal witness.
fn native_pending_effect_approval(
  record : NativeClientRunRecord,
  binding : @checkpoint.ResumeBinding,
) -> Bool {
  record.checkpoint is Some(checkpoint) &&
  checkpoint.state.status == @publication.Resuming &&
  checkpoint.resolution_cid is Some(_) &&
  checkpoint.resume_intent_id is Some(_) &&
  checkpoint.resume_intent ==
  Some({
    state: @checkpoint.ResumePending,
    generation: 0L,
    claimant: "",
    lease_expires_ms: 0L,
  }) &&
  checkpoint.binding == binding &&
  !record.cancellation_requested() &&
  !checkpoint.settlement_only &&
  checkpoint.unknown_effects.is_empty() &&
  checkpoint.effect_ledger.is_empty()
}

///|
fn NativeLocalSavedEffectReview::original_effect_resume_binding_matches(
  self : Self,
  record : NativeClientRunRecord,
  approval : NativeLocalSavedEffectApprovalOriginal,
  reclaimed : Bool,
) -> Bool {
  let binding : @checkpoint.ResumeBinding = {
    authorization_context_cid: @host.client_request_authority_scope_cid(
      self.selected.request,
    ),
    environment_binding_cid: @host.prepared_client_effect_computation_environment_cid(
      approval.materials.prepared,
    ),
  }
  if reclaimed {
    record.checkpoint is Some(checkpoint) && checkpoint.binding == binding
  } else {
    native_pending_effect_approval(record, binding)
  }
}

///|
// Both cold paths reauthenticate the existing Reviewer proof. The exact
// original Host attestation, signed closure and intent are then re-admitted
// by the Journal before its claim CAS. No signing credential is acquired.
fn NativeLocalSavedEffectReview::restore_effect_resume_in_original_read(
  self : Self,
  host_configuration_file : String,
  settlement_only~ : Bool?,
  configured_reviewer~ : (String, () -> Bytes?)? = None,
  effect_current_account~ : ((String) -> Bytes?)? = None,
) -> Result[
  NativeLocalEffectResumeOriginal,
  NativeLocalSavedEffectResolutionIssue,
] {
  guard self.approval_original is Some(approval) &&
    self._retained_original is Some(metadata) &&
    self.capture.opening is JournalAcquired(host) &&
    self.saved_approval_original_live(approval) &&
    metadata.state.status == @publication.Resuming &&
    !metadata.cancellation_requested else {
    return Err(SavedResolutionUnavailable)
  }
  let selected = self.selected
  let record = match
    self.capture.with_current_adoption_material_in_original_read((
      actual,
      _material,
      operations,
    ) => {
      if !physical_equal(actual, host) {
        return Err(CustodyLost)
      }
      match
        host.journal.retained(selected.request, reads=Some(operations.reads)) {
        Ok(Some(value)) if value.revision == metadata.revision => Ok(value)
        Ok(_) => Err(Journal(CustodyLost))
        Err(issue) => Err(Journal(issue))
      }
    }) {
    Ok(value) => value
    Err(issue) => return Err(SavedResolutionOriginal(issue))
  }
  guard record.checkpoint is Some(checkpoint) &&
    checkpoint.artifact.checkpoint_cid == selected.checkpoint_cid &&
    checkpoint.verified_wire is Some(verified_wire) &&
    checkpoint.resume_intent is Some(intent) &&
    !checkpoint.settlement_only &&
    !record.cancellation_requested() &&
    @scalar.admit_utf8_length(verified_wire, 65536) is Ok(bytes) &&
    bytes > 0 else {
    return Err(SavedResolutionUnavailable)
  }
  let store_publication_over_capacity = self.registered_store_exceeds_public_result_capacity(
    approval,
  )
  // The current claim is still required for dispatch. Expiry enables a new
  // claim only for the original incomplete Set or an unsent capacity refusal.
  let application_mode = approval.resume_application_mode()
  let resume_registered = application_mode is ApplyRegisteredEffect &&
    settlement_only is None &&
    intent.state == @checkpoint.ResumeClaimed &&
    intent.lease_expires_ms <= @env.now().reinterpret_as_int64() &&
    (
      (
        store_publication_over_capacity &&
        checkpoint.has_only_unsent_effect_rows()
      ) ||
      (
        checkpoint.unknown_effects.is_empty() &&
        registered_effect_set_row_count(
          approval.preview,
          approval.connector_recovery,
          approval.row_keys,
        )
        is Ok(count) &&
        checkpoint.effect_ledger
        .iter()
        .filter(entry => entry.state is @effect.Applied)
        .count() <
        count
      )
    )
  let settling = intent.state == @checkpoint.ResumeClaimed && !resume_registered
  if self.refused_result_payload() is Some(issue) &&
    (
      settling ||
      !checkpoint.unknown_effects.is_empty() ||
      !checkpoint.effect_ledger.all(entry => entry.state is @effect.Prepared)
    ) {
    return Err(SavedResolutionOriginal(Journal(PublicationObservation(issue))))
  }
  if settlement_only is Some(required) && required != settling {
    return Err(SavedResolutionUnavailable)
  }
  if !settling &&
    (
      record.request != selected.request ||
      @publication.publication_contract_identity(record.definition) !=
      metadata.run_definition_cid ||
      checkpoint.artifact.wire != approval.checkpoint.artifact.wire ||
      !self.original_effect_resume_binding_matches(
        record, approval, resume_registered,
      )
    ) {
    return Err(SavedResolutionUnavailable)
  }
  let nodes = Int32::min(bytes, 4096)
  match
    self.capture.prepare_model_entry_construction(
      Some(bytes),
      nodes~,
      depth=64,
      additional_controls=Some({
        // Recovered packet/clock callback and same original public key,
        // authorization, claim and continuation carrier. No signing buffers.
        record_headers: 43L,
        reference_slots: 137L,
        scalar_words: 60L,
        owned_utf16_units: 940L + bytes.to_int64(),
        owned_wire_bytes: 0L,
      }),
    ) {
    Ok(_) => ()
    Err(issue) => return Err(SavedResolutionOriginal(issue))
  }
  let limits = native_checkpoint_limits()
  let signed = match
    @checkpoint.signed_resolution_from_verified(verified_wire, limits) {
    Ok(value) => value
    Err(_) => return Err(SavedResolutionUnavailable)
  }
  let initial = match
    host.restore_initial_signing_original(capture=Some(self.capture)) {
    Ok(value) => value
    Err(issue) => return Err(SavedResolutionOriginal(issue))
  }
  let host_key = match
    host.restore_initial_host_signing_original(reviewer_original=Some(initial)) {
    Ok(value) => value
    Err(issue) => return Err(SavedResolutionOriginal(issue))
  }
  let now = () => @env.now().to_double()
  guard @checkpoint.read_checkpoint_resolution_proof_input(signed, limits)
    is Ok(proof) else {
    return Err(SavedResolutionUnavailable)
  }
  let (binding, installed) = if host.uses_operator_signers() ||
    proof.key_id != initial.public_key.cid() {
    let scope = @host.client_request_authority_scope_cid(selected.request)
    let original = match
      host.install_effect_reviewer(
        configuration_file=host.session.effect_reviewer_file(),
      ) {
      Ok(value) => value
      Err(issue) => return Err(SavedResolutionReviewer(issue))
    }
    let principal = original.reviewer.principal
    guard (
        !host.uses_operator_signers() ||
        original.operator_effect_selection(selected.kind, None) is Some(_)
      ) &&
      proof.key_id == original.reviewer.key_id &&
      proof.actor == original.reviewer.reviewer_id else {
      return Err(SavedResolutionUnavailable)
    }
    let installed = match (effect_current_account, configured_reviewer) {
      (Some(current), _) =>
        match
          self.capture.configured_effect_answer_reviewer(
            principal,
            () => current(principal),
            scope,
          ) {
          Ok(value) => value
          Err(issue) => return Err(SavedResolutionOriginal(issue))
        }
      (None, Some((authenticated, current))) if principal == authenticated =>
        match
          self.capture.configured_effect_answer_reviewer(
            principal, current, scope,
          ) {
          Ok(value) => value
          Err(issue) => return Err(SavedResolutionOriginal(issue))
        }
      (None, Some(_)) =>
        return Err(SavedResolutionOriginal(Journal(AuthorizationDenied)))
      (None, None) => original
    }
    match self.bind_configured_effect_answer_reviewer(installed, now) {
      Ok(binding) => (binding, installed)
      Err(issue) => return Err(SavedResolutionReviewer(issue))
    }
  } else {
    match
      self.bind_initial_effect_reviewer(initial, host_configuration_file, now) {
      Ok(value) => value
      Err(issue) => return Err(SavedResolutionReviewer(issue))
    }
  }
  let authenticated = match binding.authenticate_resolution(signed, limits) {
    Ok(value) => value
    Err(issue) => return Err(SavedResolutionReviewer(issue))
  }
  let original : NativeLocalEffectResumeOriginal = {
    host,
    crypto: binding.crypto,
    principal: binding.principal,
    connection: binding.connection,
    reference: selected.reference,
    request: selected.request,
    installed,
    authentication: authenticated.authentication,
    registration: authenticated.registration,
    record,
    invocation_cid: @publication.publication_contract_identity(
      approval.invocation,
    ),
    unit_definition_cid: approval.unit_definition_cid,
    mode: if settling {
      SettleSavedEffect
    } else {
      application_mode
    },
    store_publication_over_capacity,
    registered_grant_accounting_open: false,
    configured_effect_account: None,
    subject: Some(SavedSigningSubject({ owner: self, original: approval, })),
    host_key: Some(host_key),
    attempted: false,
    prepared: false,
    retired: false,
    action: None,
  }
  // The existing Journal claim re-admits this same Host attestation and
  // Reviewer-signed Resolution before recording a new generation.
  if !original.authority_current() {
    return Err(SavedResolutionUnavailable)
  }
  original.prepared = true
  Ok(original)
}

///|
// The Journal still requires a current claim and independent proof on return.
fn NativeLocalEffectResumeOriginal::needs_unsent_store_publication_capacity_refusal(
  self : Self,
) -> Bool {
  self.store_publication_over_capacity &&
  !self.settlement_only() &&
  self.record.checkpoint is Some(checkpoint) &&
  checkpoint.has_only_unsent_effect_rows()
}

///|
fn NativeLocalEffectResumeOriginal::approval_history(
  self : Self,
  dispatch~ : NativeClientEffectDispatchClaim? = None,
) -> NativeEffectApprovalHistory? {
  match dispatch {
    Some(value) if physical_equal(value.journal, self.host.journal) &&
      value.request == self.request =>
      Some({
        journal: value.journal,
        slot: value.ledger_tip,
        locator: Some(value.dispatching.logical_item_locator_cid),
      })
    Some(_) => None
    None =>
      match self.action {
        Some(Claimed(claim) | SettlementOnly(claim)) =>
          Some({
            journal: claim.journal,
            slot: claim.ledger_tip,
            locator: None,
          })
        _ => None
      }
  }
}

///|
fn NativeLocalEffectResumeOriginal::authority_current(
  self : NativeLocalEffectResumeOriginal,
  resume_write~ : Bool = false,
  dispatch~ : NativeClientEffectDispatchClaim? = None,
  publication~ : NativeLocalPublisherBinding? = None,
  require_uncancelled~ : Bool = false,
) -> Bool {
  guard !self.retired &&
    !self.host.closed &&
    !self.host.journal.fenced &&
    self.subject is Some(subject) &&
    subject.original_subject_after_current()
    is Ok(
      @credential.RunInvocationSigningSubject(
        run_invocation_cid~,
        unit_definition_cid~,
      ),
    ) &&
    run_invocation_cid == self.invocation_cid &&
    unit_definition_cid == self.unit_definition_cid &&
    self.host_key is Some(key) &&
    key.require_current() is Ok(_) &&
    self.installed.current() &&
    self.installed.reviewer.key_id == self.registration.key_id &&
    self.installed.reviewer.reviewer_id == self.registration.reviewer_id &&
    self.installed.reviewer.public_key_pem == self.registration.public_key_pem &&
    self.record.checkpoint is Some(checkpoint) else {
    return false
  }
  // Current Client Read, Reviewer registration and adopted Host key are
  // independent. Signing-use permission is not renewed for continuation.
  let owned = match (dispatch, publication) {
    (Some(original), None) => Some(DispatchCheckpoint(original))
    (None, Some(original)) => Some(PublicationCheckpoint(original))
    (None, None) if resume_write => Some(ResumeCheckpoint(self))
    _ => None
  }
  let approval_history = self.approval_history(dispatch~)
  let metadata = if subject is SavedSigningSubject(read) {
    // Carry the same original Read through the continuation too. The paired
    // key/Reviewer checks above and terminal subject check below stay fresh;
    // immutable scope/configuration is not readmitted by each nested getter.
    match
      read.owner.capture.with_current_adoption_material_in_original_read((
        host,
        material,
        operations,
      ) => {
        if !physical_equal(host, self.host) {
          return Err(CustodyLost)
        }
        guard read.owner.capture.operation_scope(
            host,
            material,
            self.principal,
            self.connection,
          )
          is Ok(authority) &&
          authority == @host.client_request_authority_scope_cid(self.request) &&
          read.owner.capture.operation_scope(
            host,
            material,
            self.installed.reviewer.principal,
            self.installed.reviewer.connection,
          )
          is Ok(context) &&
          context == self.authentication.authority_context_cid &&
          @host.client_local_adopted_current_account(material, host.database)
          is Ok(configuration) &&
          configuration.configuration_cid() == self.authentication.policy_cid else {
          return Err(CustodyLost)
        }
        if self.host.journal.transaction_active && owned is Some(original) {
          return Ok(
            host.lookup_effect_checkpoint_metadata_in_owned_transaction(
              original,
              self.crypto,
              self.principal,
              self.connection,
              self.reference,
              self.request,
              @env.now().to_double(),
              operations,
              capture=Some(read.owner.capture),
            ),
          )
        }
        Ok(
          host.lookup_submitted_checkpoint_metadata_with_operations(
            self.crypto,
            self.principal,
            self.connection,
            self.reference,
            self.request,
            @env.now().to_double(),
            operations~,
            capture=Some(read.owner.capture),
            approval_history~,
          ),
        )
      }) {
      Ok(value) => value
      Err(_) => return false
    }
  } else {
    guard self.host.authority_scope_cid(
        self.principal,
        self.connection,
        self.crypto,
      )
      is Ok(authority) &&
      authority == @host.client_request_authority_scope_cid(self.request) &&
      self.host.authority_scope_cid(
        self.installed.reviewer.principal,
        self.installed.reviewer.connection,
        self.crypto,
      )
      is Ok(context) &&
      context == self.authentication.authority_context_cid else {
      return false
    }
    guard self.host.configuration() is Ok(configuration) &&
      configuration.configuration_cid() == self.authentication.policy_cid else {
      return false
    }
    if resume_write &&
      self.host.journal.transaction_active &&
      owned is Some(original) {
      self.host.lookup_effect_checkpoint_metadata_in_owned_transaction(
        original,
        self.crypto,
        self.principal,
        self.connection,
        self.reference,
        self.request,
        @env.now().to_double(),
        standalone_journal_access(self.host.database),
      )
    } else {
      self.host.lookup_submitted_checkpoint_metadata_with_operations(
        self.crypto,
        self.principal,
        self.connection,
        self.reference,
        self.request,
        @env.now().to_double(),
        operations=standalone_journal_access(self.host.database),
        approval_history~,
      )
    }
  }
  guard metadata is Ok(Some(actual)) &&
    (!require_uncancelled || !actual.cancellation_requested) &&
    actual.checkpoint_cid == checkpoint.artifact.checkpoint_cid &&
    actual.run_definition_cid ==
    @publication.publication_contract_identity(self.record.definition) &&
    !self.retired &&
    subject.original_subject_after_current()
    is Ok(
      @credential.RunInvocationSigningSubject(
        run_invocation_cid~,
        unit_definition_cid~,
      ),
    ) &&
    run_invocation_cid == self.invocation_cid &&
    unit_definition_cid == self.unit_definition_cid else {
    return false
  }
  // Mutable revisions belong to the Journal's claim/fence, not the old
  // Waiting signing scope. Never overwrite that scope to make it current.
  true
}

///|
/// One actual existing Journal claim. A second call, failure or Unknown never
/// reissues it. The original action remains DATA for the caller's observation;
/// every dispatch still requires the Journal's same-generation row fence.
/// Re-enter the saved Run's captured Read for a synchronous operation and
/// return it before the result can reach a physical Effect sender.
fn[T] NativeLocalEffectResumeOriginal::with_approved_effect_read(
  self : Self,
  work : () -> Result[T, NativeLocalInitialHostAttestationIssue],
  controlled? : NativeLocalStoreOperation,
) -> Result[T, NativeLocalInitialHostAttestationIssue] {
  guard self.prepared && !self.retired else {
    return Err(HostAttestationUnavailable)
  }
  match self.subject {
    Some(SavedSigningSubject(read)) => {
      let capture = read.owner.capture
      let enter = host => {
        if physical_equal(host, self.host) {
          work()
        } else {
          Err(HostAttestationUnavailable)
        }
      }
      let result = match controlled {
        None => capture.with_original_read(enter)
        Some(operation) => {
          guard physical_equal(operation.receiver.capture, capture) else {
            return Err(HostAttestationUnavailable)
          }
          operation.with_original_source_control_read(capture => {
            match capture.opening {
              JournalAcquired(host) => enter(host)
              _ => Err(HostAttestationUnavailable)
            }
          })
        }
      }
      result
      .map_err(issue => HostAttestationOriginal(issue))
      .bind(result => result)
    }
    Some(ResidentSigningSubject(_)) => work()
    Some(
      ModelSigningSubject(_)
      | TargetSigningSubject(_, _)
      | PreparationSigningSubject(_),
    )
    | None => Err(HostAttestationUnavailable)
  }
}

///|
/// Acquire the existing Run's claim after the caller returned its approval
/// Read. For saved Runs, the same Host rejects a nested or failed return.
pub fn NativeLocalEffectResumeOriginal::claim_after_review_return(
  self : Self,
  lease_ms : Int64,
) -> Result[
  NativeClientEffectResumeAction,
  NativeLocalInitialHostAttestationIssue,
] {
  self.with_approved_effect_read(() => self.claim(lease_ms))
}

///|
pub fn NativeLocalEffectResumeOriginal::claim(
  self : NativeLocalEffectResumeOriginal,
  lease_ms : Int64,
) -> Result[
  NativeClientEffectResumeAction,
  NativeLocalInitialHostAttestationIssue,
] {
  if self.settlement_only() {
    return Err(HostAttestationUnavailable)
  }
  self.claim_original_resume(
    lease_ms,
    expected_revision=Some(self.record.revision),
  )
}

///|
fn NativeLocalEffectResumeOriginal::claim_original_resume(
  self : Self,
  lease_ms : Int64,
  expected_revision~ : Int64? = None,
  registered_grants~ : Bool = false,
) -> Result[
  NativeClientEffectResumeAction,
  NativeLocalInitialHostAttestationIssue,
] {
  if self.retired || !self.prepared || self.attempted {
    return Err(HostAttestationUnavailable)
  }
  self.attempted = true
  let capture = match self.prepare_effect_journal_route() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard self.record.checkpoint is Some(checkpoint) &&
    self.host_key is Some(key) &&
    self.authority_current() else {
    return Err(HostAttestationUnavailable)
  }
  if registered_grants && capture is None {
    return Err(HostAttestationUnavailable)
  }
  self.with_effect_journal_route(capture, operations => {
    if registered_grants {
      match
        self.host.journal.transaction_with_reads(
          () => {
            self.host
            .local_grant_custody(self.crypto, capture~, operations~)
            .map(_ => ())
          },
          reads=Some(operations.reads),
        ) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
    }
    let result = self.claim_in_original_journal(
      key,
      checkpoint.binding,
      lease_ms,
      operations,
      expected_revision~,
    )
    if capture is Some(_) && result is Ok(action) {
      self.registered_grant_accounting_open = registered_grants &&
        action is Claimed(_)
    }
    result
  })
}

///|
/// Observe this same issued claim, never recreate one or upgrade settlement.
pub fn NativeLocalEffectResumeOriginal::fence(
  self : NativeLocalEffectResumeOriginal,
) -> Result[
  NativeClientEffectResumeFence,
  NativeLocalInitialHostAttestationIssue,
] {
  if self.retired {
    return Err(HostAttestationUnavailable)
  }
  let claim = match self.action {
    Some(Claimed(value)) | Some(SettlementOnly(value)) => value
    _ => return Err(HostAttestationUnavailable)
  }
  let capture = match self.prepare_effect_journal_route() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  self.with_effect_journal_route(capture, operations => {
    self.fence_in_original_journal(claim, operations)
  })
}

///|
/// Record custody for this approved original row through the existing Journal.
/// A successful dispatch is not target authorization, a physical send, response
/// evidence or a cleanup ACK. The installed write caller must retain its exact
/// request and check its current target/authorization before entering physical IO.
/// Settlement-only, foreign Preview/Unit/row and retired originals cannot send.
pub fn NativeLocalEffectResumeOriginal::dispatch_row(
  self : NativeLocalEffectResumeOriginal,
  preview : @publication.EffectPreviewIdentity,
  member_index : Int32,
  row_index : Int32,
  locator : @effect.LogicalItemLocator,
  key : @effect.EffectDispatchKey,
  basis : @effect.EffectLedgerBasis,
) -> Result[
  NativeClientEffectRowDispatchAction,
  NativeLocalInitialHostAttestationIssue,
] {
  self.dispatch_row_with_resume_grant(
    preview, member_index, row_index, locator, key, basis,
  )
}

///|
fn NativeLocalEffectResumeOriginal::dispatch_row_with_resume_grant(
  self : NativeLocalEffectResumeOriginal,
  preview : @publication.EffectPreviewIdentity,
  member_index : Int32,
  row_index : Int32,
  locator : @effect.LogicalItemLocator,
  key : @effect.EffectDispatchKey,
  basis : @effect.EffectLedgerBasis,
  retain_resume_grant? : NativeResumeEffectGrantRetention,
) -> Result[
  NativeClientEffectRowDispatchAction,
  NativeLocalInitialHostAttestationIssue,
] {
  guard !self.retired &&
    !self.settlement_only() &&
    self.refused_saved_result_payload() is None &&
    self.prepared &&
    self.action is Some(Claimed(claim)) &&
    self.record.checkpoint is Some(checkpoint) &&
    basis.unit_definition_cid == self.unit_definition_cid &&
    basis.effect_preview_cid ==
    checkpoint.artifact.checkpoint.required_artifact_cid &&
    @publication.effect_preview_semantic_identity(preview) ==
    basis.effect_preview_cid &&
    @publication.effect_preview_run_identity(preview) ==
    @publication.publication_contract_identity(self.record.definition) &&
    @publication.effect_preview_member_kind(preview, member_index) is Some(kind) &&
    @publication.effect_preview_ordered_row_identity(
      preview, member_index, row_index,
    )
    is Some(row) else {
    return Err(HostAttestationUnavailable)
  }
  // Preserve the already admitted Preview; do not re-author or recompile it.
  // Common's original single-row binding checks scope, locator, key and order.
  if @effect.admit_effect_single_row(
      preview,
      member_index,
      row_index,
      kind,
      @host.client_request_logical_scope(self.request),
      row,
      locator,
      key,
    )
    is Err(_) {
    return Err(HostAttestationUnavailable)
  }
  // Journal rechecks the actual lease generation and current original around
  // its clock observation and commits prepared+dispatching with the Run witness.
  let capture = match self.prepare_effect_journal_route() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  self.with_effect_journal_route(capture, operations => {
    self.dispatch_in_original_journal(
      claim,
      locator,
      key,
      basis,
      operations,
      retain_resume_grant?,
    )
  })
}

///|
/// Alias retirement only. Durable intent/generation and consumed work remain.
pub fn NativeLocalEffectResumeOriginal::retire_read_aliases(
  self : NativeLocalEffectResumeOriginal,
) -> Unit {
  self.retired = true
  self.subject = None
  self.configured_effect_account = None
  self.host_key = None
  self.action = None
}

///|
fn NativeLocalEffectResumeOriginal::claim_in_original_journal(
  self : Self,
  key : NativeLocalInitialHostSigningOriginal,
  binding : @checkpoint.ResumeBinding,
  lease_ms : Int64,
  operations : NativeClientJournalOperationAccess,
  expected_revision~ : Int64? = None,
) -> Result[NativeClientEffectResumeAction, NativeClientRunJournalIssue] {
  let result = self.host.journal.claim_effect_resume_with_operations(
    self.request,
    self.crypto,
    self.authentication,
    [
      {
        key_id: self.registration.key_id,
        reviewer_id: self.registration.reviewer_id,
      },
    ],
    [{ key_id: key.public_key.cid(), public_key_pem: key.public_key_pem, }],
    key.public_key.cid(),
    lease_ms,
    binding,
    () => self.authority_current(resume_write=true),
    () => {
      let now = @env.now().reinterpret_as_int64()
      (@values.epoch_milliseconds_timestamp(now).unwrap_or(""), now)
    },
    operations,
    expected_revision~,
  )
  match result {
    Ok(action) => {
      self.action = Some(action)
      Ok(action)
    }
    Err(issue) => Err(issue)
  }
}

///|
fn NativeLocalEffectResumeOriginal::fence_in_original_journal(
  self : Self,
  claim : NativeClientEffectResumeClaim,
  operations : NativeClientJournalOperationAccess,
) -> Result[NativeClientEffectResumeFence, NativeClientRunJournalIssue] {
  self.host.journal.effect_resume_fence_with_operations(
    claim,
    () => self.authority_current(),
    () => @env.now().reinterpret_as_int64(),
    operations,
  )
}

///|
fn NativeLocalEffectResumeOriginal::renew_registered_resume_if_due(
  self : Self,
  operation : NativeLocalStoreOperation,
) -> Result[Unit, NativeLocalInitialHostAttestationIssue] {
  guard self.action is Some(Claimed(claim)) else {
    return Err(HostAttestationUnavailable)
  }
  let clock = () => @env.now().reinterpret_as_int64()
  if !claim.renewal_due(clock()) {
    return Ok(())
  }
  self.with_approved_effect_read(
    () => {
      operation.receiver.capture
      .with_original_journal_queries((host, queries) => {
        guard physical_equal(host, self.host) else { return Err(CustodyLost) }
        host.journal
        .renew_effect_resume_with_operations(
          claim,
          () => self.authority_current(resume_write=true),
          clock,
          queries.operation_access(),
        )
        .map_err(issue => Journal(issue))
      })
      .map_err(registered_effect_read_issue)
    },
    controlled=operation,
  )
}

///|
fn NativeLocalEffectResumeOriginal::dispatch_in_original_journal(
  self : Self,
  claim : NativeClientEffectResumeClaim,
  locator : @effect.LogicalItemLocator,
  key : @effect.EffectDispatchKey,
  basis : @effect.EffectLedgerBasis,
  operations : NativeClientJournalOperationAccess,
  retain_resume_grant? : NativeResumeEffectGrantRetention,
) -> Result[NativeClientEffectRowDispatchAction, NativeClientRunJournalIssue] {
  self.host.journal.record_effect_row_dispatch_with_operations(
    claim,
    locator,
    key,
    basis,
    () => self.authority_current(resume_write=true),
    () => @env.now().reinterpret_as_int64(),
    operations,
    retain_resume_grant?,
  )
}

///|
/// Route an already prepared journal operation. Claim checks its key and
/// authority after preparation and before entering the original read.
fn[T] NativeLocalEffectResumeOriginal::with_effect_journal_route(
  self : NativeLocalEffectResumeOriginal,
  capture : NativeLocalJournalCapture?,
  operation : (NativeClientJournalOperationAccess) -> Result[
    T,
    NativeClientRunJournalIssue,
  ],
) -> Result[T, NativeLocalInitialHostAttestationIssue] {
  match capture {
    Some(capture) =>
      match
        capture.with_current_adoption_material_in_original_read((
          host,
          _,
          operations,
        ) => {
          if !physical_equal(host, self.host) {
            return Err(CustodyLost)
          }
          operation(operations).map_err(issue => Journal(issue))
        }) {
        Ok(value) => Ok(value)
        Err(Journal(issue)) => Err(HostAttestationJournal(issue))
        Err(issue) => Err(HostAttestationOriginal(issue))
      }
    None =>
      operation(standalone_journal_access(self.host.database)).map_err(issue => {
        HostAttestationJournal(issue)
      })
  }
}
