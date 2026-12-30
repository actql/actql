///|
pub(all) enum NativeLocalSavedEffectResolutionIssue {
  SavedResolutionUnavailable
  SavedResolutionOriginal(NativeLocalAdoptionIssue)
  SavedResolutionReviewer(NativeLocalEffectReviewerBindingIssue)
  SavedResolutionKey(NativeLocalSigningOriginalIssue)
  SavedResolutionProof(NativeLocalReviewerProofMaterialsIssue)
  SavedResolutionSigning(NativeLocalInitialResolutionSigningIssue)
  SavedResolutionAccount(NativeLocalSigningAccountIssue)
  SavedResolutionHost(NativeLocalInitialHostAttestationIssue)
  SavedResolutionEncoding
}

///|
// The SAME caller-owned field tuples/Array and returned decision controls
// overlap each real text emission. A preceding measurement peak is not an
// additive reservation, so both text phases name this one immutable inventory.
let saved_effect_decision_emission_controls : @execution.PreparationRepresentationUnits = {
  record_headers: 42L,
  reference_slots: 68L,
  scalar_words: 401L,
  owned_utf16_units: 256L,
  owned_wire_bytes: 192L,
}

///|
// The existing Checkpoint codec admits this unsigned body and independently
// derives its proof preimage. No text replacement, signature placeholder,
// incoming authority, current Boolean or caller-selected key is accepted.
fn emit_saved_effect_resolution(
  writer : @encode.Writer,
  artifact : @checkpoint.SealedCheckpoint,
  actor : String,
  decision : String,
  decided_at : String,
  approval_evidence_cid~ : String? = None,
  resolution_id~ : String? = None,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  for
    (name, value) in [
      ("version", "actql-checkpoint-resolution/0.1"),
      ("actor", actor),
      ("checkpoint_id", artifact.checkpoint.checkpoint_id),
      ("checkpoint_cid", artifact.checkpoint_cid),
      ("decided_at", decided_at),
      ("decision", decision),
      ("required_artifact_cid", artifact.checkpoint.required_artifact_cid),
      ("review_projection_cid", artifact.checkpoint.review_projection_cid),
      ("resolution_id", resolution_id.unwrap_or(artifact.checkpoint_cid)),
    ] {
    @encode.key(writer, name)
    @encode.string_value(writer, value)
  }
  if artifact.checkpoint.prepare_attempt_id() is Some(attempt) {
    @encode.key(writer, "prepare_attempt_id")
    @encode.string_value(writer, attempt)
  } else {
    @encode.key(writer, "run_id")
    @encode.string_value(writer, artifact.checkpoint.run_id().unwrap())
    @encode.key(writer, "run_definition_cid")
    @encode.string_value(
      writer,
      artifact.checkpoint.run_definition_cid().unwrap(),
    )
  }
  if approval_evidence_cid is Some(cid) {
    @encode.key(writer, "approval_evidence_cid")
    @encode.string_value(writer, cid)
  }
  @encode.end_object(writer)
}

///|
fn emit_saved_effect_approval(
  writer : @encode.Writer,
  artifact : @checkpoint.SealedCheckpoint,
  actor : String,
  authority : String,
  approved_at : String,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  for
    (name, value) in [
      ("version", "actql-approval-attestation/0.1"),
      ("effect_preview_cid", artifact.checkpoint.required_artifact_cid),
      ("review_projection_cid", artifact.checkpoint.review_projection_cid),
      ("approver", actor),
      ("approved_at", approved_at),
      ("authority_scope_cid", authority),
    ] {
    @encode.key(writer, name)
    @encode.string_value(writer, value)
  }
  @encode.key(writer, "claims")
  @encode.begin_array(writer)
  // The existing Native checked Effect checkpoint admits exactly this claim;
  // no member-count rule or fabricated partial-application acceptance exists.
  @encode.string_value(writer, "effect_scope_approved")
  @encode.end_array(writer)
  @encode.end_object(writer)
}

///|
/// Invoke the existing Reviewer and independent Host signing owners under the
/// same original Journal Read. Every physical attempt is retained by that Host
/// before fallible current/claim work. Failure leaves those original duties;
/// successful Resolution admission alone never claims an Effect was applied.
fn NativeLocalSavedEffectReview::resolve_initial_original(
  self : NativeLocalSavedEffectReview,
  action : String,
  host_configuration_file : String,
  retain_resume : Bool,
) -> Result[
  (NativeClientRunRecord, NativeLocalEffectResumeOriginal?),
  NativeLocalSavedEffectResolutionIssue,
] {
  if retain_resume && action != "approve" {
    return Err(SavedResolutionUnavailable)
  }
  self
  .sign_initial_effect_answer(action, host_configuration_file)
  .bind(signed => {
    self.commit_saved_effect_reviewer_resolution(
      signed.authenticated,
      signed.materials,
      signed.approval_wire,
      retain_resume,
      signed_attempt=None,
    )
  })
}

///|
priv struct NativeLocalSignedEffectCandidate {
  authenticated : NativeLocalAuthenticatedEffectReviewer
  materials : NativeLocalReviewerProofMaterials
  resolution_wire : String
  approval_wire : String?
}

///|
fn NativeLocalSavedEffectReview::sign_initial_effect_answer(
  self : Self,
  action : String,
  host_configuration_file : String,
) -> Result[
  NativeLocalSignedEffectCandidate,
  NativeLocalSavedEffectResolutionIssue,
] {
  guard self.live_signing_artifact() is Some((artifact, authority)) &&
    self._retained_original is Some(metadata) &&
    artifact.checkpoint.run_id() is Some(_) &&
    artifact.checkpoint.run_definition_cid() ==
    Some(metadata.run_definition_cid) else {
    return Err(SavedResolutionUnavailable)
  }
  self.capture.sign_initial_checkpoint_answer(
    SavedApproval(self),
    self.selected.reference,
    self.selected.request,
    self.principal,
    self.connection,
    artifact,
    authority,
    metadata.revision,
    action,
    host_configuration_file,
  )
}

///|
// Only an explicit denial on a fresh answer may precede the Reviewer.
// Unavailable material keeps its original failure point at Host signing.
// A replay uses its stored proofs without a second preliminary observation.
fn initial_checkpoint_host_sign_denied(
  replay : String?,
  observe : () -> Result[
    NativeLocalInitialHostSigningAccount,
    NativeLocalSigningAccountIssue,
  ],
) -> Bool {
  replay is None && observe() is Err(HostSignDenied)
}

///|
/// One selected key, proof preimage and durable operation per original
/// checkpoint. The preparation branch has no Run or Run state to borrow.
fn NativeLocalJournalCapture::sign_initial_checkpoint_answer(
  self : Self,
  original_scope : NativeLocalOriginalEffectApprovalScope,
  reference : NativeClientSubmissionReference,
  request : @host.ClientRequestIdentity,
  principal : String,
  connection : String,
  artifact : @checkpoint.SealedCheckpoint,
  authority : String,
  revision : Int64,
  action : String,
  host_configuration_file : String,
) -> Result[
  NativeLocalSignedEffectCandidate,
  NativeLocalSavedEffectResolutionIssue,
] {
  let decision = match action {
    "approve" => "approved"
    "reject" => "rejected"
    _ => return Err(SavedResolutionUnavailable)
  }
  guard self.opening is JournalAcquired(host) else {
    return Err(SavedResolutionUnavailable)
  }
  let limits = native_checkpoint_limits()
  // Both unsigned emitters are closed flat records (at most twelve fields,
  // with one claim Array). Back this non-text measurement frame first; the
  // SAME emitter then supplies actual bytes/nodes/depth for its text writer.
  match self.fund_saved_resolution_construction(limits, None) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  guard original_scope.read_original_signing_subject_for(
      request,
      artifact.checkpoint.run_definition_cid(),
      artifact.checkpoint_cid,
    )
    is Ok(read) &&
    read.original_subject_after_current() is Ok(subject) else {
    return Err(SavedResolutionUnavailable)
  }
  let replay = match
    self.initial_checkpoint_signing_time(
      request,
      artifact,
      subject,
      action == "approve",
    ) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  let decided_at = match replay {
    Some(value) => value
    None =>
      match
        @values.epoch_milliseconds_timestamp(@env.now().reinterpret_as_int64()) {
        Some(value) => value
        None => return Err(SavedResolutionUnavailable)
      }
  }
  let (binding, key, issuer) = match
    self.checkpoint_answer_key(
      host,
      original_scope,
      reference,
      request,
      principal,
      connection,
      artifact.checkpoint.kind,
      host_configuration_file,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if initial_checkpoint_host_sign_denied(replay, () => {
      binding.checkpoint_attestation_account(key, artifact.checkpoint.kind)
    }) {
    return Err(SavedResolutionAccount(HostSignDenied))
  }
  let actor = if issuer is Some(_) {
    binding.installed.reviewer.reviewer_id
  } else {
    principal
  }
  let emit_approval = fn(
    writer : @encode.Writer,
  ) -> Unit raise @encode.EncodeFailure {
    if preflight_approval_scope(subject) is Some(prepared_invocation_cid) {
      emit_invocation_scope_approval(
        writer,
        artifact,
        prepared_invocation_cid,
        actor,
        decided_at,
        artifact.checkpoint.expires_at,
      )
    } else {
      emit_saved_effect_approval(writer, artifact, actor, authority, decided_at)
    }
  }
  let approval = if action == "approve" {
    let unsigned = try {
      let measure = @encode.measuring_writer(
        limits.max_wire_bytes,
        limits.max_nodes,
        limits.max_depth,
      )
      emit_approval(measure)
      let (bytes, nodes, depth) = @encode.finish_measurement_usage(measure)
      match
        self.prepare_model_entry_construction(
          Some(bytes),
          nodes~,
          depth~,
          additional_controls=Some(saved_effect_decision_emission_controls),
        ) {
        Ok(_) => ()
        Err(issue) => return Err(SavedResolutionOriginal(issue))
      }
      let writer = @encode.writer(
        limits.max_wire_bytes,
        limits.max_nodes,
        limits.max_depth,
      )
      emit_approval(writer)
      @encode.finish(writer)
    } catch {
      _ => return Err(SavedResolutionEncoding)
    }
    let materials = match
      prepare_local_reviewer_original_proof_materials(
        key,
        binding,
        unsigned,
        limits,
        ApprovalOriginalKind,
      ) {
      Ok(value) => value
      Err(issue) => return Err(SavedResolutionProof(issue))
    }
    // The first signing scope must still see the waiting revision selected
    // by this same approve command. A racing stored answer cannot become a
    // new signing candidate. Its caller must reopen the original intent.
    guard materials.original.matches_waiting(artifact, revision) else {
      return Err(SavedResolutionUnavailable)
    }
    let signing = match
      materials.prepare_effect_answer_signer(
        self,
        issuer,
        "approval/" + artifact.checkpoint_cid,
        true,
      ) {
      Ok(value) => value
      Err(issue) => return Err(SavedResolutionSigning(issue))
    }
    let evidence = match signing.sign_approval_evidence_once() {
      Ok(value) => value
      Err(issue) => return Err(SavedResolutionSigning(issue))
    }
    match signing.close_checked() {
      Ok(_) => ()
      Err(issue) => return Err(SavedResolutionOriginal(Crypto(issue)))
    }
    Some(evidence)
  } else {
    None
  }
  let unsigned = try {
    let resolution_id = @checkpoint_document.checkpoint_answer_resolution_id(
      artifact.checkpoint.checkpoint_id,
      decision,
    )
    let measure = @encode.measuring_writer(
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    emit_saved_effect_resolution(
      measure,
      artifact,
      actor,
      decision,
      decided_at,
      approval_evidence_cid=approval.map(value => value.1),
      resolution_id=Some(resolution_id),
    )
    let (bytes, nodes, depth) = @encode.finish_measurement_usage(measure)
    match
      self.prepare_model_entry_construction(
        Some(bytes),
        nodes~,
        depth~,
        additional_controls=Some(saved_effect_decision_emission_controls),
      ) {
      Ok(_) => ()
      Err(issue) => return Err(SavedResolutionOriginal(issue))
    }
    let writer = @encode.writer(
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    emit_saved_effect_resolution(
      writer,
      artifact,
      actor,
      decision,
      decided_at,
      approval_evidence_cid=approval.map(value => value.1),
      resolution_id=Some(resolution_id),
    )
    @encode.finish(writer)
  } catch {
    _ => return Err(SavedResolutionEncoding)
  }
  let materials = match
    prepare_local_reviewer_proof_materials(key, binding, unsigned, limits) {
    Ok(value) => value
    Err(issue) => return Err(SavedResolutionProof(issue))
  }
  guard materials.original.matches_waiting(artifact, revision) else {
    return Err(SavedResolutionUnavailable)
  }
  // These identifiers select only the exact existing original operation rows.
  // They are neither authority nor a second request/physical attempt budget.
  let reviewer_operation = "reviewer/" + artifact.checkpoint_cid
  let signing = match
    materials.prepare_effect_answer_signer(
      self, issuer, reviewer_operation, false,
    ) {
    Ok(value) => value
    Err(issue) => return Err(SavedResolutionSigning(issue))
  }
  let candidate = match signing.sign_candidate_once() {
    Ok(value) => value
    Err(issue) => return Err(SavedResolutionSigning(issue))
  }
  let (authenticated, materials) = if issuer is Some(_) {
    guard @checkpoint.read_checkpoint_resolution_proof_input(candidate, limits)
      is Ok(proof) else {
      return Err(SavedResolutionEncoding)
    }
    match
      binding.admit_signed_answer(
        if original_scope is PreparationApproval(_) {
          key
        } else {
          ExternalEffectReviewerKey(binding.installed)
        },
        proof,
        candidate,
        limits,
      ) {
      Ok((authenticated, verified)) if verified.original.matches_waiting(
          artifact, revision,
        ) => (authenticated, verified)
      Ok(_) => return Err(SavedResolutionUnavailable)
      Err(issue) => return Err(issue)
    }
  } else {
    match binding.authenticate_resolution(candidate, limits) {
      Ok(value) => (value, materials)
      Err(issue) => return Err(SavedResolutionReviewer(issue))
    }
  }
  Ok({
    authenticated,
    materials,
    resolution_wire: candidate,
    approval_wire: approval.map(value => value.0),
  })
}

///|
/// Return the original reviewer's signed answer before resolving the Checkpoint.
fn NativeLocalSavedEffectReview::local_effect_answer_candidate_in_original_read(
  self : Self,
  journal : NativeLocalStoreOperation,
  action : String,
  now : Double,
  remember_return : (NativeLocalStoreOperationIssue) -> Unit,
) -> Result[(String, String), NativeLocalEffectCheckpointActionIssue] {
  self.with_restored_effect_approval(journal, () => now, remember_return, () => {
    self
    .sign_initial_effect_answer(action, "host.json")
    .bind(signed => signed.return_documents())
    .map_err(issue => Resolution(issue))
  })
}

///|
fn NativeLocalSignedEffectCandidate::return_documents(
  self : Self,
) -> Result[(String, String), NativeLocalSavedEffectResolutionIssue] {
  self.authenticated.binding.host
  .close_original_signing_attempts()
  .map_err(issue => SavedResolutionOriginal(issue))
  .map(_ => (self.resolution_wire, self.approval_wire.unwrap_or("")))
}

///|
fn NativeLocalReviewerProofSnapshot::matches_waiting(
  self : Self,
  artifact : @checkpoint.SealedCheckpoint,
  revision : Int64,
) -> Bool {
  if self.revision != revision || self.artifact != artifact {
    return false
  }
  match (self.state, artifact.checkpoint.subject) {
    (None, @checkpoint.PrepareAttempt(..)) =>
      revision == 0L && !self.cancellation_requested
    (Some(state), @checkpoint.RunUnit(..)) =>
      state.status == @publication.WaitingCheckpoint
    _ => false
  }
}

///|
fn NativeLocalJournalCapture::fund_saved_resolution_construction(
  self : Self,
  limits : @checkpoint.WireLimits,
  signed_extent : Int32?,
) -> Result[Unit, NativeLocalSavedEffectResolutionIssue] {
  let measurement = @encode.text_writer_construction_inventory(0, 12, 2).unwrap()
  self
  .prepare_model_entry_construction(
    signed_extent,
    nodes=Int32::min(signed_extent.unwrap_or(0), limits.max_nodes),
    depth=if signed_extent is Some(_) { limits.max_depth } else { 0 },
    additional_controls=Some({
      // Reuse the existing Native review emitter's larger fixed frame:
      // twelve borrowed field tuples, Writer controls and two digest slots.
      // This emitter has eleven pairs and two shorter original operation IDs.
      // Two retained slots plus the acknowledged record option/map frame.
      // One scoped signing tuple borrows the same capture and material;
      // its option/tuple headers and references are retained before restore.
      // Three initial scope constructors (approval, resolution, Host) also
      // hand off their existing scope/subject pair without a second read.
      // Fund those transient pair headers/references before any constructor.
      // The Submission continuation adds one borrowed capture option and a
      // closure slot; strict Account selection adds only transient scalars.
      // The SAME admitted control now retains one optional Host public-key
      // pair. Its full-reader result, legacy wrapper and correspondence
      // matcher overlap with that pair and four scoped forwarding options.
      // The retained PublicKey owns encoded44/body<=256/CID71 characters;
      // its SAME canonical PEM has113. Back all484 retained UTF16 units
      // and their string/object controls, even where the reader aliases
      // existing storage. No EVP/private key or wire buffer is retained.
      // Two control/Result frames plus four borrowed references/scalars
      // cover same-operation HMAC and boundary custody refresh. The key is
      // already retained by the existing Epoch operation's custody slot.
      // The SAME signing constructor now retains private immutable DATA
      // through this original Read: at most three payload/tag byte pairs
      // (2048+32 each) and the Host key projection (106+30 bytes). Its
      // bounded field strings fit within those three 2048-byte payloads;
      // the existing public-key/string allowance above remains additive.
      // Thirty-two headers, sixty-four references and eight scalar words
      // conservatively cover its private record, field/option/packet tuples,
      // byte objects and temporary packet Array. The control body aliases
      // the original row; no Header, wire copy or permission is retained.
      record_headers: saved_effect_decision_emission_controls.record_headers +
      measurement.record_headers +
      28L +
      32L,
      reference_slots: saved_effect_decision_emission_controls.reference_slots +
      measurement.reference_slots +
      46L +
      64L,
      scalar_words: saved_effect_decision_emission_controls.scalar_words +
      measurement.scalar_words +
      16L +
      8L,
      owned_utf16_units: saved_effect_decision_emission_controls.owned_utf16_units +
      measurement.owned_utf16_units +
      484L +
      3L * 2048L,
      owned_wire_bytes: saved_effect_decision_emission_controls.owned_wire_bytes +
      3L * (2048L + 32L) +
      136L,
    }),
  )
  .map_err(issue => SavedResolutionOriginal(issue))
}

///|
fn NativeLocalJournalCapture::read_signed_checkpoint_proof(
  self : Self,
  resolution_wire : String,
  approval_evidence_wire : String?,
) -> Result[
  @checkpoint.CheckpointResolutionProofInput,
  NativeLocalSavedEffectResolutionIssue,
] {
  let limits = native_checkpoint_limits()
  let units = resolution_wire.length()
  let approval_units = approval_evidence_wire
    .map(wire => wire.length())
    .unwrap_or(0)
  if units > limits.max_wire_bytes || approval_units > limits.max_wire_bytes {
    return Err(SavedResolutionEncoding)
  }
  match
    self.fund_saved_resolution_construction(
      limits,
      Some((units + approval_units) * 3),
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  guard @checkpoint.read_checkpoint_resolution_proof_input(
      resolution_wire, limits,
    )
    is Ok(proof) else {
    return Err(SavedResolutionEncoding)
  }
  Ok(proof)
}

///|
fn NativeLocalEffectReviewerBinding::admit_signed_answer(
  binding : Self,
  key : NativeLocalReviewerProofKey,
  proof : @checkpoint.CheckpointResolutionProofInput,
  resolution_wire : String,
  limits : @checkpoint.WireLimits,
) -> Result[
  (NativeLocalAuthenticatedEffectReviewer, NativeLocalReviewerProofMaterials),
  NativeLocalSavedEffectResolutionIssue,
] {
  let authenticated = match
    binding.authenticate_resolution(resolution_wire, limits) {
    Ok(value) => value
    Err(issue) => return Err(SavedResolutionReviewer(issue))
  }
  let materials = match
    prepare_local_reviewer_materials(key, binding, (checkpoint, _) => {
      proof
      .prepare_original(checkpoint)
      .map(value => ResolutionOriginal(value))
      .map_err(issue => ProofBody(issue))
    }) {
    Ok(value) => value
    Err(issue) => return Err(SavedResolutionProof(issue))
  }
  Ok((authenticated, materials))
}

///|
priv enum NativeLocalPresentedEffectReviewer {
  RegisteredEffectProofReviewer(NativeLocalInstalledEffectReviewer)
  InitialEffectProofReviewer
}

///|
// A newly presented proof is admitted under the authenticated presenter.
// Recovery instead has the already recorded Reviewer identity and calls the
// same configured registration check with that original identity.
fn NativeLocalJournalCapture::select_presented_effect_reviewer(
  self : Self,
  answer_origin : NativeLocalCheckpointAnswerOrigin,
  principal : String,
  connection : String,
  kind : @checkpoint.CheckpointKind,
  request : @host.ClientRequestIdentity,
) -> Result[
  NativeLocalPresentedEffectReviewer,
  NativeLocalSavedEffectResolutionIssue,
] {
  guard self.opening is JournalAcquired(host) else {
    return Err(SavedResolutionOriginal(CustodyLost))
  }
  let scope = @host.client_request_authority_scope_cid(request)
  let operator = host.uses_operator_signers()
  let installed = if answer_origin
    is ConfiguredHttpsCheckpointAnswer(authenticated, account, _) &&
    (authenticated != principal || operator) {
    match
      self.configured_effect_answer_reviewer(authenticated, account, scope) {
      Ok(value) => value
      Err(issue) => return Err(SavedResolutionOriginal(issue))
    }
  } else if operator {
    guard self.operator_effect_reviewer(kind, principal, connection)
      is Some(value) else {
      return Err(SavedResolutionReviewer(ReviewerUnavailable))
    }
    value
  } else {
    return Ok(InitialEffectProofReviewer)
  }
  Ok(RegisteredEffectProofReviewer(installed))
}

///|
/// Resolve a caller-signed answer under the same saved checkpoint and
/// initialized Reviewer registration. Only the Host attestation is signed here.
fn NativeLocalSavedEffectReview::resolve_signed_original_in_original_read(
  self : Self,
  resolution_wire : String,
  approval_evidence_wire : String?,
  host_configuration_file : String,
  signed_attempt : Ref[Bool]?,
) -> Result[
  (NativeClientRunRecord, NativeLocalEffectResumeOriginal?),
  NativeLocalSavedEffectResolutionIssue,
] {
  guard self.live_signing_artifact() is Some(_) &&
    self._retained_original is Some(metadata) &&
    self.capture.opening is JournalAcquired(host) &&
    metadata.state.status == @publication.WaitingCheckpoint else {
    return Err(SavedResolutionUnavailable)
  }
  let limits = native_checkpoint_limits()
  let proof = match
    self.capture.read_signed_checkpoint_proof(
      resolution_wire, approval_evidence_wire,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let now = () => @env.now().to_double()
  let (binding, key) = match
    self.capture.select_presented_effect_reviewer(
      self.answer_origin,
      self.principal,
      self.connection,
      self.selected.kind,
      self.selected.request,
    ) {
    Ok(RegisteredEffectProofReviewer(installed)) => {
      let binding = match
        self.bind_configured_effect_answer_reviewer(installed, now) {
        Ok(value) => value
        Err(issue) => return Err(SavedResolutionReviewer(issue))
      }
      (binding, ExternalEffectReviewerKey(binding.installed))
    }
    Ok(InitialEffectProofReviewer) => {
      let initial = match
        host.restore_initial_signing_original(capture=Some(self.capture)) {
        Ok(value) => value
        Err(issue) => return Err(SavedResolutionOriginal(issue))
      }
      let (binding, installed) = match
        self.bind_initial_effect_reviewer(initial, host_configuration_file, now) {
        Ok(value) => value
        Err(issue) => return Err(SavedResolutionReviewer(issue))
      }
      let key = match
        host.acquire_initial_reviewer_signing_key(initial, installed) {
        Ok(value) => value
        Err(issue) => return Err(SavedResolutionKey(issue))
      }
      (binding, InitialReviewerKey(key))
    }
    Err(issue) => return Err(issue)
  }
  guard binding.installed.effect_answer_kind_current(self.selected.kind) else {
    return Err(SavedResolutionReviewer(ReviewerUnavailable))
  }
  let (authenticated, materials) = match
    binding.admit_signed_answer(key, proof, resolution_wire, limits) {
    Ok(pair) => pair
    Err(issue) => return Err(issue)
  }
  guard materials.original.revision == metadata.revision &&
    materials.original.state is Some(state) &&
    state.status == @publication.WaitingCheckpoint else {
    return Err(SavedResolutionUnavailable)
  }
  self.commit_saved_effect_reviewer_resolution(
    authenticated,
    materials,
    approval_evidence_wire,
    materials.proof.decision() == @checkpoint.Approved,
    signed_attempt~,
  )
}

///|
// Host Sign has a separate subject even when the Reviewer is configured.
fn NativeLocalEffectReviewerBinding::checkpoint_attestation_account(
  self : Self,
  key : NativeLocalReviewerProofKey,
  checkpoint_kind : @checkpoint.CheckpointKind,
) -> Result[
  NativeLocalInitialHostSigningAccount,
  NativeLocalSigningAccountIssue,
] {
  if key is (ExternalEffectReviewerKey(_) | ConfiguredReviewerKey(_)) &&
    self.approval_scope.capture() is Some(capture) {
    self.host.restore_initial_host_account_for_configured_answer(
      capture,
      "host.json",
      self.installed,
      checkpoint_kind,
    )
  } else {
    self.host.restore_initial_host_signing_account(self.installed)
  }
}

///|
fn prepare_saved_checkpoint_attestation(
  authenticated : NativeLocalAuthenticatedEffectReviewer,
  materials : NativeLocalReviewerProofMaterials,
  approval_evidence_wire : String?,
) -> Result[
  NativeLocalInitialHostAttestationSigning,
  NativeLocalSavedEffectResolutionIssue,
] {
  let account = match
    authenticated.binding.checkpoint_attestation_account(
      materials.key,
      materials.original.artifact.checkpoint.kind,
    ) {
    Ok(value) => value
    Err(issue) => return Err(SavedResolutionAccount(issue))
  }
  let host_operation = "host/" + materials.original.artifact.checkpoint_cid
  let attestation = match
    authenticated.prepare_initial_host_attestation(
      account,
      materials,
      host_operation,
      approval_evidence_wire~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(SavedResolutionHost(issue))
  }
  attestation.prepare_signing().map_err(issue => SavedResolutionHost(issue))
}

///|
/// Source and Effect answers both rely on the original owner's Account.
/// A configured Reviewer authenticates their own proof independently.
fn NativeLocalSavedEffectReview::saved_effect_answer_owner_current(
  self : Self,
  host : NativeLocalHostConnection,
  scope : String,
) -> Bool {
  guard self.capture.configuration_in_original_read() is Ok(original) else {
    return false
  }
  let current = match self.answer_origin {
    AdoptedLocalCheckpointAnswer => Some(original)
    ConfiguredHttpsCheckpointAnswer(_, observe, _) =>
      observe(self.principal).bind(wire => {
        self.capture
        .configured_effect_original_account(host, self.principal, scope, wire)
        .to_option()
      })
  }
  current.map_or(false, account => {
    account.configuration_cid() == original.configuration_cid()
  })
}

///|
fn NativeLocalSavedEffectReview::commit_saved_effect_reviewer_resolution(
  self : Self,
  authenticated : NativeLocalAuthenticatedEffectReviewer,
  materials : NativeLocalReviewerProofMaterials,
  approval_evidence_wire : String?,
  retain_resume : Bool,
  signed_attempt~ : Ref[Bool]?,
) -> Result[
  (NativeClientRunRecord, NativeLocalEffectResumeOriginal?),
  NativeLocalSavedEffectResolutionIssue,
] {
  let host = authenticated.binding.host
  let scope = @host.client_request_authority_scope_cid(self.selected.request)
  // Keep the same owner Account that authenticated the retained review.
  // The transport may withdraw that authority between review and answer.
  guard self.saved_effect_answer_owner_current(host, scope) else {
    return Err(SavedResolutionReviewer(ReviewerUnavailable))
  }
  if signed_attempt is Some(may_have_answered) {
    may_have_answered.val = true
  }
  let signing = match
    prepare_saved_checkpoint_attestation(
      authenticated, materials, approval_evidence_wire,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let observation = self.capture
    .installed_run_observation()
    .map(observer => (observer, (observer.now)()))
  let record = match signing.sign_and_admit_original_resolution() {
    Ok(value) => value
    Err(issue) => return Err(SavedResolutionHost(issue))
  }
  if observation is Some((observer, started)) {
    (observer.emit)(
      {
        namespace_id: self.namespace_id,
        authority_scope_cid: @host.client_request_authority_scope_cid(
          record.request,
        ),
        definition_cid: @publication.publication_contract_identity(
          record.definition,
        ),
      },
      ObservedCheckpointResolved((observer.now)() - started),
    )
  }
  let continuation = if retain_resume &&
    materials.original.artifact.checkpoint.kind == @checkpoint.EffectSet {
    match signing.prepare_effect_resume_original(self.answer_origin) {
      Ok(value) => Some(value)
      Err(issue) => return Err(SavedResolutionHost(issue))
    }
  } else {
    None
  }
  // The actual wrapper retains the view before this fallible physical close.
  // A failed close exposes no fresh continuation and retains original custody.
  match host.close_original_signing_attempts() {
    Ok(_) => Ok((record, continuation))
    Err(issue) => Err(SavedResolutionOriginal(issue))
  }
}

///|
fn NativeLocalSavedEffectReview::resolve_initial_in_original_read(
  self : NativeLocalSavedEffectReview,
  action : String,
  host_configuration_file : String,
) -> Result[NativeClientRunRecord, NativeLocalSavedEffectResolutionIssue] {
  self
  .resolve_initial_original(action, host_configuration_file, false)
  .map(value => value.0)
}

///|
/// Sign an open Checkpoint, or continue its already recorded first pending
/// approval. The existing Read retains the original before any claim.
fn NativeLocalSavedEffectReview::resolve_initial_resume_in_original_read(
  self : NativeLocalSavedEffectReview,
  host_configuration_file : String,
) -> Result[
  (NativeClientRunRecord, NativeLocalEffectResumeOriginal),
  NativeLocalSavedEffectResolutionIssue,
] {
  guard self._retained_original is Some(metadata) else {
    return Err(SavedResolutionUnavailable)
  }
  if metadata.state.status == @publication.Resuming {
    return self
      .restore_effect_resume_in_original_read(
        host_configuration_file,
        settlement_only=Some(false),
      )
      .map(original => (original.record, original))
  }
  if metadata.state.status != @publication.WaitingCheckpoint {
    return Err(SavedResolutionUnavailable)
  }
  match
    self.resolve_initial_original("approve", host_configuration_file, true) {
    Ok((record, Some(original))) => Ok((record, original))
    Ok(_) => Err(SavedResolutionUnavailable)
    Err(issue) => Err(issue)
  }
}

///|
pub(all) enum NativeLocalEffectCheckpointAction {
  Approve
  Reject
  Reconcile
  SignedResolution(String, String?)
}

///|
pub(all) enum NativeLocalEffectCheckpointActionIssue {
  Observation(NativeLocalAdoptionIssue)
  Restoration(NativeLocalAdoptionIssue)
  JournalEntry(NativeLocalStoreOperationIssue)
  JournalReturn
  Resolution(NativeLocalSavedEffectResolutionIssue)
  StateUnavailable
}

///|
fn checkpoint_answer_action_allowed(
  origin : NativeLocalCheckpointAnswerOrigin,
  action : NativeLocalEffectCheckpointAction,
) -> Bool {
  match (origin, action) {
    (ConfiguredHttpsCheckpointAnswer(_, _, _), Approve | Reject) => false
    _ => true
  }
}

///|
/// Resolve or recover the same restored checkpoint under its original Read.
/// Preserve the acknowledged continuation before returning the Journal flight.
fn NativeLocalSavedEffectReview::resolve_configured_effect_in_original_read(
  self : Self,
  journal : NativeLocalStoreOperation,
  action : NativeLocalEffectCheckpointAction,
  host_configuration_file : String,
  now : () -> Double,
  retain_resume : (NativeLocalEffectResumeOriginal) -> Unit,
  remember_return : (NativeLocalStoreOperationIssue) -> Unit,
  project_file_store_only~ : Bool,
  retain_record? : (NativeClientRunRecord) -> Unit,
  resume_pending~ : Bool = false,
  signed_attempt~ : Ref[Bool]?,
) -> Result[String?, NativeLocalEffectCheckpointActionIssue] {
  self.with_restored_effect_approval(journal, now, remember_return, () => {
    // The constructor prepares the candidate. Only the original Checkpoint
    // Read authenticates and installs approval_original. Check every member
    // here, before signing, rejecting, or reopening any saved answer.
    if project_file_store_only {
      guard self.selected.kind == @checkpoint.EffectSet &&
        self.approval_original is Some(approval) &&
        approval.is_registered_store_set() else {
        return Err(Restoration(Journal(ForeignRun)))
      }
    }
    let record = match action {
      Reconcile | Approve if self.target_original is Some(original) &&
        original.record.state.status == @publication.Resuming =>
        match self.reopen_target_answer(original, now()) {
          Ok(record) => record
          Err(issue) => return Err(Resolution(issue))
        }
      Approve if self.target_original is Some(_) =>
        match
          self.resolve_initial_in_original_read(
            "approve", host_configuration_file,
          ) {
          Ok(record) => record
          Err(issue) => return Err(Resolution(issue))
        }
      Reconcile =>
        match
          self.restore_effect_resume_in_original_read(
            host_configuration_file,
            settlement_only=if resume_pending { None } else { Some(true) },
          ) {
          Ok(continuation) => {
            retain_resume(continuation)
            return Ok(None)
          }
          Err(issue) => return Err(Resolution(issue))
        }
      Approve =>
        match
          self.resolve_initial_resume_in_original_read(host_configuration_file) {
          Ok((record, continuation)) => {
            retain_resume(continuation)
            record
          }
          Err(issue) => return Err(Resolution(issue))
        }
      SignedResolution(resolution, approval) =>
        match
          self.resolve_signed_original_in_original_read(
            resolution, approval, host_configuration_file, signed_attempt,
          ) {
          Ok((record, continuation)) => {
            if continuation is Some(original) {
              retain_resume(original)
            }
            record
          }
          Err(issue) => return Err(Resolution(issue))
        }
      Reject =>
        match
          self.resolve_initial_in_original_read(
            "reject", host_configuration_file,
          ) {
          Ok(record) => record
          Err(issue) => return Err(Resolution(issue))
        }
    }
    if retain_record is Some(retain) {
      retain(record)
    }
    match native_client_run_checkpoint_state(record) {
      Some(state) => Ok(Some(state.wire))
      None => Err(StateUnavailable)
    }
  })
}

///|
fn[T] NativeLocalSavedEffectReview::with_restored_effect_approval(
  self : Self,
  journal : NativeLocalStoreOperation,
  now : () -> Double,
  remember_return : (NativeLocalStoreOperationIssue) -> Unit,
  perform : () -> Result[T, NativeLocalEffectCheckpointActionIssue],
) -> Result[T, NativeLocalEffectCheckpointActionIssue] {
  match self.observe_checkpoint_before_approval_read(journal) {
    Ok(_) => ()
    Err(issue) => return Err(Observation(issue))
  }
  journal.with_original_checkpoint_read(
    read => {
      self
      .complete_approval_restoration_in_original_read(now(), read)
      .map_err(issue => Restoration(issue))
      .bind(_ => perform())
    },
    issue => JournalEntry(issue),
    issue => {
      remember_return(issue)
      JournalReturn
    },
  )
}

///|
/// Read an existing Effect answer under the same Run and reviewer authority.
/// Proof validation and duplicate/conflict classification use the common
/// Checkpoint path and cannot acquire an Effect execution claim.
fn NativeLocalJournalCapture::observe_recorded_effect_answer(
  self : Self,
  candidate : NativeLocalRecordedEffect,
  principal : String,
  connection : String,
  resolution_wire : String,
  approval_wire : String?,
  now : Double,
  answer_origin~ : NativeLocalCheckpointAnswerOrigin,
  control~ : NativeLocalStoreOperation?,
) -> Result[NativeLocalSavedEffectAnswerResult, NativeLocalAdoptionIssue] {
  self.with_current_adoption_material_in_original_read((host, material, access) => {
    let request = match candidate {
      ActiveEffectRecord(selected) => selected.request
      ArchivedTargetRecord(closed) => closed.request
    }
    let record = match
      host.journal.retained(request, reads=Some(access.reads)) {
      Ok(Some(value)) => value
      Ok(None) => return Err(CustodyLost)
      Err(issue) => return Err(Journal(issue))
    }
    let checkpoint = match candidate {
      ActiveEffectRecord(selected) => {
        guard record.checkpoint is Some(checkpoint) &&
          checkpoint.artifact.checkpoint_cid == selected.checkpoint_cid &&
          @publication.publication_contract_identity(record.definition) ==
          selected.run_definition_cid else {
          return Err(CustodyLost)
        }
        checkpoint
      }
      ArchivedTargetRecord(closed) => {
        guard closed.current is None &&
          closed.checkpoint.artifact.checkpoint.run_definition_cid() ==
          Some(@publication.publication_contract_identity(record.definition)) else {
          return Err(CustodyLost)
        }
        closed.checkpoint
      }
    }
    guard @host.client_effect_run_checkpoint(checkpoint.artifact) &&
      checkpoint.verified_wire is Some(_) else {
      return Err(CustodyLost)
    }
    let checkpoint_cid = checkpoint.artifact.checkpoint_cid
    let checkpoint_id = checkpoint.artifact.checkpoint.checkpoint_id
    let scope = @host.client_request_authority_scope_cid(record.request)
    if control is Some(operation) {
      // The running target owns dispatch. Its control Read can only
      // authenticate a recorded preflight for this same Run.
      guard checkpoint.artifact.checkpoint.kind == @checkpoint.ReadAccess &&
        physical_equal(operation.receiver.capture, self) &&
        @publication.run_definition_namespace(record.definition)
        is Some(namespace_id) &&
        operation.reading_run(namespace_id, scope, record.definition) else {
        return Err(OriginalResourceScopePending)
      }
    }
    guard self.operation_scope(host, material, principal, connection)
      is Ok(scope_current) &&
      scope_current == scope &&
      @host.client_local_adopted_current_account(material, host.database)
      is Ok(account) &&
      @values.epoch_milliseconds_timestamp(now.to_int64()) is Some(at) else {
      return Err(Journal(AuthorizationDenied))
    }
    let reviewer = match
      self.select_presented_effect_reviewer(
        answer_origin,
        principal,
        connection,
        checkpoint.artifact.checkpoint.kind,
        request,
      ) {
      Ok(RegisteredEffectProofReviewer(reviewer)) => reviewer
      Ok(InitialEffectProofReviewer) => {
        let initial = match
          host.restore_initial_signing_original(capture=Some(self)) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        match
          host.install_initial_effect_reviewer(
            initial, principal, connection, "host.json",
          ) {
          Ok(value) => value
          Err(_) => return Err(Journal(AuthorizationDenied))
        }
      }
      Err(SavedResolutionOriginal(issue)) => return Err(issue)
      Err(_) => return Err(Journal(AuthorizationDenied))
    }
    guard reviewer.effect_answer_kind_current(
      checkpoint.artifact.checkpoint.kind,
    ) else {
      return Err(Journal(AuthorizationDenied))
    }
    let current = () => reviewer.current()
    let challenge : Result[
      @host.ClientEffectResolutionProofChallenge,
      NativeLocalAdoptionIssue,
    ] = @host.prepare_client_configured_checkpoint_resolution(
      checkpoint_cid,
      resolution_wire,
      approval_wire,
      at,
      current,
      native_checkpoint_limits(),
      (bytes, nodes, depth) => {
        self.prepare_model_entry_construction(Some(bytes), nodes~, depth~)
        is Ok(_)
      },
      key => {
        if key == reviewer.reviewer.key_id {
          Some({
            registration: {
              key_id: key,
              reviewer_id: reviewer.reviewer.reviewer_id,
            },
            policy_cid: account.configuration_cid(),
          })
        } else {
          None
        }
      },
      id => {
        if id != checkpoint_id {
          return Err(CustodyLost)
        }
        Ok(@host.ClosedEffectResolutionRecord(record.request, checkpoint))
      },
      _ => Journal(AuthorizationDenied),
    )
    let invalid_proof = Ref(false)
    let verified = challenge.bind(proof => {
      proof
      .verified(current, (key, preimage, signature) => {
        key == reviewer.reviewer.key_id &&
        verify_local_checkpoint_reviewer_proof(
          self.crypto,
          reviewer.reviewer.public_key_pem,
          preimage,
          signature,
          invalid_proof,
        )
      })
      .map_err(_ => Journal(AuthorizationDenied))
    })
    let closed = match verified {
      Ok(value) => value.closed_answer()
      Err(_) =>
        return Ok(
          SavedEffectAnswered(
            @host.client_checkpoint_resolution_refusal_wire(
              checkpoint_cid, "invalid", "ResolutionAuthenticationFailed",
            ),
          ),
        )
    }
    let reply = match closed {
      Some(@host.RepeatAnswer(decision, cid, resolution)) =>
        @host.DuplicateCheckpointAnswer(
          decision,
          cid,
          resolution,
          None,
          None,
          None,
        )
      Some(@host.ConflictingAnswer) => @host.ConflictingCheckpointAnswer
      Some(@host.ExpiredAnswer) => @host.ExpiredCheckpointAnswer
      None => return Err(CustodyLost)
    }
    guard reply.client_resolution_wire(checkpoint_cid) is Some(wire) else {
      return Err(CustodyLost)
    }
    if control is None &&
      candidate is ActiveEffectRecord(selected) &&
      closed is Some(@host.RepeatAnswer(@checkpoint.Approved, cid, resolution)) &&
      selected.kind == @checkpoint.ReadAccess &&
      cid == checkpoint_cid &&
      checkpoint.resolution_cid == Some(resolution) &&
      checkpoint.state.status == @publication.Resuming &&
      checkpoint.source_read_entered_generation is None &&
      !record.cancellation_requested() &&
      current() {
      return Ok(SavedEffectApprovedForDispatch(wire, selected))
    }
    Ok(SavedEffectAnswered(wire))
  })
}

///|
/// Project only the decision that the shared Effect answer actually committed.
pub fn NativeClientRunRecord::signed_effect_checkpoint_reply(
  self : Self,
  checkpoint_cid : String,
) -> String? {
  guard self.checkpoint is Some(checkpoint) &&
    @host.client_effect_run_checkpoint(checkpoint.artifact) &&
    checkpoint.artifact.checkpoint_cid == checkpoint_cid &&
    checkpoint.verified_wire is Some(wire) &&
    @checkpoint.inspect_stored_checkpoint_decision(
      wire,
      native_checkpoint_limits(),
    )
    is Ok(verified) &&
    verified.checkpoint_cid == checkpoint_cid &&
    checkpoint.resolution_cid == Some(verified.resolution_cid) else {
    return None
  }
  Some(
    @host.client_checkpoint_resolution_decision_wire(
      checkpoint_cid,
      "committed",
      verified.decision,
      verified.resolution_cid,
    ),
  )
}

///|
fn NativeLocalJournalCapture::checkpoint_answer_key(
  self : Self,
  host : NativeLocalHostConnection,
  original_scope : NativeLocalOriginalEffectApprovalScope,
  reference : NativeClientSubmissionReference,
  request : @host.ClientRequestIdentity,
  principal : String,
  connection : String,
  kind : @checkpoint.CheckpointKind,
  host_configuration_file : String,
) -> Result[
  (NativeLocalEffectReviewerBinding, NativeLocalReviewerProofKey, String?),
  NativeLocalSavedEffectResolutionIssue,
] {
  if original_scope is SavedApproval(saved) &&
    saved.operator_signer is Some(name) {
    guard kind is (@checkpoint.EffectSet | @checkpoint.ReadAccess) &&
      physical_equal(saved.capture, self) &&
      saved.operator_answer_key(name, kind) is Some((binding, original, file)) else {
      return Err(SavedResolutionUnavailable)
    }
    Ok(
      (
        binding,
        NativeLocalReviewerProofKey::ConfiguredReviewerKey(original),
        Some(file),
      ),
    )
  } else {
    if original_scope is PreparationApproval(held) {
      guard kind == @checkpoint.RunScope &&
        physical_equal(held.capture, self) &&
        self.retained_operator_settings() is Some((settings, _, _)) else {
        return Err(SavedResolutionUnavailable)
      }
      if settings.reviewer_file is Some(_) {
        guard self.operator_effect_reviewer(kind, principal, connection)
          is Some(installed) &&
          host.bind_selected_effect_reviewer(
            self.crypto,
            principal,
            connection,
            reference,
            request,
            original_scope,
            () => @env.now().to_double(),
            installed,
          )
          is Ok(binding) &&
          self.registered_answer_key(binding, settings, kind, None)
          is Some((_, key, issuer)) else {
          return Err(SavedResolutionUnavailable)
        }
        return Ok((binding, ConfiguredReviewerKey(key), Some(issuer)))
      }
    }
    if host.uses_operator_signers() {
      return Err(SavedResolutionUnavailable)
    }
    let initial = match
      host.restore_initial_signing_original(capture=Some(self)) {
      Ok(value) => value
      Err(issue) => return Err(SavedResolutionOriginal(issue))
    }
    let (binding, installed) = match
      self.bind_initial_checkpoint_reviewer(
        host,
        initial,
        host_configuration_file,
        principal,
        connection,
        reference,
        request,
        original_scope,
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
    Ok((binding, NativeLocalReviewerProofKey::InitialReviewerKey(key), None))
  }
}
