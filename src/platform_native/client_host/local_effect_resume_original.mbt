///|
fn NativeLocalEffectResumeOriginal::prepare_effect_journal_route(
  self : Self,
) -> Result[NativeLocalJournalCapture?, NativeLocalInitialHostAttestationIssue] {
  match self.subject {
    Some(SavedSigningSubject(read)) => {
      let capture = read.owner.capture
      match capture.retain_effect_journal_route_controls() {
        Ok(_) => Ok(Some(capture))
        Err(issue) => Err(HostAttestationOriginal(issue))
      }
    }
    _ => Ok(None)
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
  settlement_only : Bool
  mut subject : NativeLocalOriginalEffectSigningSubjectRead?
  mut host_key : NativeLocalInitialHostSigningOriginal?
  mut attempted : Bool
  mut prepared : Bool
  mut retired : Bool
  mut action : NativeClientEffectResumeAction?
  mut issue : NativeClientRunJournalIssue?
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
    @publication.publication_contract_identity(record.definition) !=
    preparation.scope.run_definition_cid ||
    checkpoint.artifact.checkpoint_cid != preparation.scope.checkpoint_cid {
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
          reference_slots: 57L,
          scalar_words: 34L,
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
    invocation_cid: preparation.scope.run_invocation_cid,
    unit_definition_cid: preparation.scope.unit_definition_cid,
    settlement_only: false,
    subject: Some(preparation.reviewer_current.subject),
    host_key: Some(preparation.account.original),
    attempted: false,
    prepared: false,
    retired: false,
    action: None,
    issue: None,
  }
  self.resume_original = Some(original)
  if !original.authority_current() {
    return Err(HostAttestationUnavailable)
  }
  original.prepared = true
  Ok(original)
}

///|
/// Recover the same signed approval and adopted verification authorities for
/// observation and settlement. This path cannot acquire TargetIO or sign
/// again. It reads public key originals only.
pub fn NativeLocalSavedEffectReview::restore_effect_settlement_in_original_read(
  self : Self,
  host_configuration_file : String,
) -> Result[
  NativeLocalEffectResumeOriginal,
  NativeLocalSavedEffectResolutionIssue,
] {
  self.restore_effect_resume_in_original_read(
    host_configuration_file,
    settlement_only=true,
  )
}

///|
// The only dispatch-capable cold handoff is the approved intent before its
// first claim. The caller obtained record through the Journal's retained
// read, which also verified the independent Effect custody witness.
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
// Both cold paths reauthenticate the existing Reviewer proof. The exact
// original Host attestation, signed closure and intent are then re-admitted
// by the Journal before its claim CAS. No signing credential is acquired.
fn NativeLocalSavedEffectReview::restore_effect_resume_in_original_read(
  self : Self,
  host_configuration_file : String,
  settlement_only~ : Bool,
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
  if settlement_only {
    if intent.state != @checkpoint.ResumeClaimed {
      return Err(SavedResolutionUnavailable)
    }
  } else if record.request != selected.request ||
    @publication.publication_contract_identity(record.definition) !=
    metadata.run_definition_cid ||
    checkpoint.artifact.wire != approval.checkpoint.artifact.wire ||
    !native_pending_effect_approval(record, {
      authorization_context_cid: @host.client_request_authority_scope_cid(
        selected.request,
      ),
      environment_binding_cid: @host.prepared_client_effect_computation_environment_cid(
        approval.materials.prepared,
      ),
    }) {
    return Err(SavedResolutionUnavailable)
  }
  let nodes = Int::min(bytes, 4096)
  match
    self.capture.prepare_model_entry_construction(
      Some(bytes),
      nodes~,
      depth=64,
      additional_controls=Some({
        // Recovered packet/clock callback and same original public key,
        // authorization, claim and continuation carrier. No signing buffers.
        record_headers: 43L,
        reference_slots: 136L,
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
  let (binding, installed) = match
    self.bind_initial_effect_reviewer(initial, host_configuration_file, () => {
      @env.now().to_double()
    }) {
    Ok(value) => value
    Err(issue) => return Err(SavedResolutionReviewer(issue))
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
    settlement_only,
    subject: Some(SavedSigningSubject({ owner: self, original: approval, })),
    host_key: Some(host_key),
    attempted: false,
    prepared: false,
    retired: false,
    action: None,
    issue: None,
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
fn NativeLocalEffectResumeOriginal::authority_current(
  self : NativeLocalEffectResumeOriginal,
  dispatch? : NativeClientEffectDispatchClaim? = None,
  publication? : NativeLocalPublisherBinding? = None,
) -> Bool {
  guard !self.retired &&
    !self.host.closed &&
    !self.host.journal.fenced &&
    self.subject is Some(subject) &&
    subject.original_subject_after_current() is Ok((invocation, unit)) &&
    invocation == self.invocation_cid &&
    unit == self.unit_definition_cid &&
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
        let owned = match (dispatch, publication) {
          (Some(original), None) => Some(DispatchCheckpoint(original))
          (None, Some(original)) => Some(PublicationCheckpoint(original))
          _ => None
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
              read.owner.capture,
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
            operations=Some(operations),
            capture=Some(read.owner.capture),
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
    self.host.lookup_submitted_checkpoint_metadata(
      self.crypto,
      self.principal,
      self.connection,
      self.reference,
      self.request,
      @env.now().to_double(),
    )
  }
  guard metadata is Ok(Some(actual)) &&
    actual.checkpoint_cid == checkpoint.artifact.checkpoint_cid &&
    actual.run_definition_cid ==
    @publication.publication_contract_identity(self.record.definition) &&
    !self.retired &&
    subject.original_subject_after_current() is Ok((invocation, unit)) &&
    invocation == self.invocation_cid &&
    unit == self.unit_definition_cid else {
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
pub fn NativeLocalEffectResumeOriginal::claim(
  self : NativeLocalEffectResumeOriginal,
  lease_ms : Int64,
) -> Result[
  NativeClientEffectResumeAction,
  NativeLocalInitialHostAttestationIssue,
] {
  if self.settlement_only {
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
  expected_revision? : Int64? = None,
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
  match capture {
    Some(capture) =>
      match
        capture.with_current_adoption_material_in_original_read((
          host,
          _material,
          operations,
        ) => {
          if !physical_equal(host, self.host) {
            return Err(CustodyLost)
          }
          self
          .claim_in_original_journal(
            key,
            checkpoint.binding,
            lease_ms,
            Some(operations),
            expected_revision~,
          )
          .map_err(issue => Journal(issue))
        }) {
        Ok(value) => Ok(value)
        Err(Journal(issue)) => Err(HostAttestationJournal(issue))
        Err(issue) => Err(HostAttestationOriginal(issue))
      }
    None =>
      self
      .claim_in_original_journal(
        key,
        checkpoint.binding,
        lease_ms,
        None,
        expected_revision~,
      )
      .map_err(issue => HostAttestationJournal(issue))
  }
}

///|
/// Observe this same issued claim, never recreate one or upgrade settlement.
pub fn NativeLocalEffectResumeOriginal::fence(
  self : NativeLocalEffectResumeOriginal,
  dispatch? : NativeClientEffectDispatchClaim? = None,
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
  match capture {
    Some(capture) =>
      match
        capture.with_current_adoption_material_in_original_read((
          host,
          _material,
          operations,
        ) => {
          if !physical_equal(host, self.host) {
            return Err(CustodyLost)
          }
          self
          .fence_in_original_journal(claim, Some(operations), dispatch)
          .map_err(issue => Journal(issue))
        }) {
        Ok(value) => Ok(value)
        Err(Journal(issue)) => Err(HostAttestationJournal(issue))
        Err(issue) => Err(HostAttestationOriginal(issue))
      }
    None =>
      self
      .fence_in_original_journal(claim, None, dispatch)
      .map_err(issue => HostAttestationJournal(issue))
  }
}

///|
/// Retain Unknown for the exact already recorded File STORE observation on
/// this owner's existing Journal. Current target authority never permits a
/// second send. A refused Journal return leaves the caller's same child.
pub fn NativeLocalEffectResumeOriginal::record_row_unknown_in_original_read(
  self : Self,
  dispatch : NativeClientEffectDispatchClaim,
) -> Result[@effect.EffectLedgerEntry, NativeLocalInitialHostAttestationIssue] {
  guard !self.retired &&
    physical_equal(dispatch.journal, self.host.journal) &&
    dispatch.request == self.request &&
    dispatch.file_store_response is Some(_) else {
    return Err(HostAttestationUnavailable)
  }
  let capture = match self.prepare_effect_journal_route() {
    Ok(Some(value)) => value
    Ok(None) => return Err(HostAttestationUnavailable)
    Err(issue) => return Err(issue)
  }
  match
    capture.with_current_adoption_material_in_original_read((
      host,
      _material,
      operations,
    ) => {
      if !physical_equal(host, self.host) {
        return Err(CustodyLost)
      }
      host.journal
      .record_effect_row_unknown_with_operations(dispatch, Some(operations))
      .map_err(issue => Journal(issue))
    }) {
    Ok(value) => Ok(value)
    Err(Journal(issue)) => Err(HostAttestationJournal(issue))
    Err(issue) => Err(HostAttestationOriginal(issue))
  }
}

///|
fn native_effect_companion_accepts_approved_rows(
  original : NativeLocalSavedEffectApprovalOriginal,
) -> Bool {
  let (max_items, _) = @host.native_client_checkpoint_companion_bounds()
  let mut remaining = max_items
  for
    member_index in 0..<@publication.effect_preview_member_count(
      original.preview,
    ) {
    guard @publication.effect_preview_row_count(original.preview, member_index)
      is Some(rows) &&
      rows <= remaining &&
      original.row_keys.get(member_index).map(keys => keys.length()) ==
      Some(rows) else {
      return false
    }
    remaining -= rows
  }
  true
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
  member_index : Int,
  row_index : Int,
  locator : @effect.LogicalItemLocator,
  key : @effect.EffectDispatchKey,
  basis : @effect.EffectLedgerBasis,
) -> Result[
  NativeClientEffectRowDispatchAction,
  NativeLocalInitialHostAttestationIssue,
] {
  self.dispatch_original_row(
    preview,
    member_index,
    row_index,
    locator,
    key,
    basis,
    None,
  )
}

///|
/// Pre-fund this exact approved File STORE ACK/receipt on the current original
/// Journal before recording a send. A restored row cannot acquire this grant.
pub fn NativeLocalEffectResumeOriginal::dispatch_file_store_row(
  self : Self,
  preview : @publication.EffectPreviewIdentity,
  member_index : Int,
  row_index : Int,
  locator : @effect.LogicalItemLocator,
  key : @effect.EffectDispatchKey,
  basis : @effect.EffectLedgerBasis,
  path : String,
  max_response_bytes : Int,
) -> Result[
  NativeClientEffectRowDispatchAction,
  NativeLocalInitialHostAttestationIssue,
] {
  guard @publication.effect_preview_member_resolved_contract(
      preview, member_index,
    )
    is Some(@publication.Command(_, _)) &&
    @publication.effect_preview_member_kind(preview, member_index) ==
    Some("command") else {
    return Err(HostAttestationUnavailable)
  }
  let extent = match
    native_file_store_response_extent(path, max_response_bytes) {
    Some(value) => value
    None => return Err(HostAttestationJournal(CapacityExceeded))
  }
  self.dispatch_original_row(
    preview,
    member_index,
    row_index,
    locator,
    key,
    basis,
    Some(extent),
  )
}

///|
fn NativeLocalEffectResumeOriginal::dispatch_original_row(
  self : NativeLocalEffectResumeOriginal,
  preview : @publication.EffectPreviewIdentity,
  member_index : Int,
  row_index : Int,
  locator : @effect.LogicalItemLocator,
  key : @effect.EffectDispatchKey,
  basis : @effect.EffectLedgerBasis,
  file_store_response : NativeFileStoreResponseExtent?,
) -> Result[
  NativeClientEffectRowDispatchAction,
  NativeLocalInitialHostAttestationIssue,
] {
  guard !self.retired &&
    !self.settlement_only &&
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
  let original = match self.application_original_in_original_read() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if !native_effect_companion_accepts_approved_rows(original) {
    return Err(HostAttestationJournal(CapacityExceeded))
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
  match capture {
    Some(capture) =>
      match
        capture.with_current_adoption_material_in_original_read((
          host,
          _material,
          operations,
        ) => {
          if !physical_equal(host, self.host) {
            return Err(CustodyLost)
          }
          self
          .dispatch_in_original_journal(
            claim,
            locator,
            key,
            basis,
            Some(operations),
            file_store_response,
          )
          .map_err(issue => Journal(issue))
        }) {
        Ok(value) => Ok(value)
        Err(Journal(issue)) => Err(HostAttestationJournal(issue))
        Err(issue) => Err(HostAttestationOriginal(issue))
      }
    None =>
      self
      .dispatch_in_original_journal(
        claim,
        locator,
        key,
        basis,
        None,
        file_store_response,
      )
      .map_err(issue => HostAttestationJournal(issue))
  }
}

///|
/// Alias retirement only. Durable intent/generation and consumed work remain.
pub fn NativeLocalEffectResumeOriginal::retire_read_aliases(
  self : NativeLocalEffectResumeOriginal,
) -> Unit {
  self.retired = true
  self.subject = None
  self.host_key = None
  self.action = None
}

///|
fn NativeLocalEffectResumeOriginal::claim_in_original_journal(
  self : Self,
  key : NativeLocalInitialHostSigningOriginal,
  binding : @checkpoint.ResumeBinding,
  lease_ms : Int64,
  operations : NativeClientJournalOperationAccess?,
  expected_revision? : Int64? = None,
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
    () => self.authority_current(),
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
    Err(issue) => {
      self.issue = Some(issue)
      Err(issue)
    }
  }
}

///|
fn NativeLocalEffectResumeOriginal::fence_in_original_journal(
  self : Self,
  claim : NativeClientEffectResumeClaim,
  operations : NativeClientJournalOperationAccess?,
  dispatch : NativeClientEffectDispatchClaim?,
) -> Result[NativeClientEffectResumeFence, NativeClientRunJournalIssue] {
  self.host.journal.effect_resume_fence_with_operations(
    claim,
    () => self.authority_current(),
    () => @env.now().reinterpret_as_int64(),
    operations,
    file_store_dispatch=dispatch,
  )
}

///|
fn NativeLocalEffectResumeOriginal::dispatch_in_original_journal(
  self : Self,
  claim : NativeClientEffectResumeClaim,
  locator : @effect.LogicalItemLocator,
  key : @effect.EffectDispatchKey,
  basis : @effect.EffectLedgerBasis,
  operations : NativeClientJournalOperationAccess?,
  file_store_response : NativeFileStoreResponseExtent?,
) -> Result[NativeClientEffectRowDispatchAction, NativeClientRunJournalIssue] {
  self.host.journal.record_effect_row_dispatch_with_operations(
    claim,
    locator,
    key,
    basis,
    () => self.authority_current(),
    () => @env.now().reinterpret_as_int64(),
    operations,
    file_store_response~,
  )
}
