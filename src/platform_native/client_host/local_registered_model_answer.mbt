///|
pub(all) enum NativeLocalRegisteredModelAnswerIssue {
  RegisteredModelAnswerNotFound
  RegisteredModelAnswerCancelled
  RegisteredModelAnswerInvalidBinding
  RegisteredModelAnswerInvalidProof
  RegisteredModelAnswerUnavailable
  RegisteredModelAnswerOriginal(NativeLocalAdoptionIssue)
  RegisteredModelAnswerCommitUnconfirmed(NativeLocalAdoptionIssue)
  RegisteredModelAnswerReviewer(NativeLocalEffectReviewerBindingIssue)
  RegisteredModelAnswerKey(NativeLocalSigningOriginalIssue)
  RegisteredModelAnswerProof(NativeLocalReviewerProofMaterialsIssue)
  RegisteredModelAnswerIssuer(NativeLocalReviewerSigningGrantIssue)
  RegisteredModelAnswerSigning(NativeLocalInitialResolutionSigningIssue)
}

///|
priv enum NativeLocalRegisteredModelAnswerRead {
  MissingModelAnswerTarget
  MissingModelAnswerInput
  WaitingForModelAnswer(NativeLocalRegisteredModelReview)
  RecordedModelAnswer(@host.ClientClosedModelCheckpointOriginal)
}

///|
priv enum NativeLocalRegisteredModelAnswerInput {
  SignRegisteredModelAnswer(String?, Bool)
  ResolveSignedModelAnswer(String, String?)
}

///|
priv enum NativeLocalRegisteredModelReviewerChoice {
  ChooseLocalModelSigner(String?)
  VerifyModelReviewerProof(String, String)
}

///|
priv struct NativeLocalRegisteredModelReview {
  original : NativeLocalModelSigningOriginal
  waiting : @host.ClientModelWaitingOriginal
}

///|
fn NativeLocalJournalCapture::read_registered_model_review(
  self : Self,
  selected : NativeLocalCheckpointSelection,
  principal : String,
  connection : String,
  namespace_id : String,
  store : @publication_store.Store,
  limits : @checkpoint.WireLimits,
  at : String,
  fund : (Int32, Int32, Int32) -> Result[Unit, NativeClientRunJournalIssue],
  fund_task_read : (Int64) -> Result[Unit, NativeClientRunJournalIssue],
  signed_answer : Bool,
) -> Result[NativeLocalRegisteredModelAnswerRead, NativeLocalAdoptionIssue] {
  self.with_model_checkpoint_original_in_original_read(
    selected,
    principal,
    connection,
    namespace_id,
    store,
    fund,
    fund_task_read,
    (original, queries, current, read_key) => {
      guard current() else { return Err(AuthorizationDenied) }
      if original is @host.ClosedModelReview(recorded) {
        return Ok(RecordedModelAnswer(recorded))
      }
      guard original is @host.ModelReview(waiting) else {
        return Err(CustodyLost)
      }
      let operations = queries.operation_access()
      read_key().bind(key => {
        with_saved_model_read(store, operations.publication_read, read => {
          let binding = if signed_answer &&
            @checkpoint.checkpoint_expired_at(waiting.checkpoint.artifact, at)
            is Ok(true) {
            guard waiting.submission.state_original is Some(state) &&
              state.checkpoint_producer_stopped_revision(waiting.checkpoint) ==
              Some(waiting.waiting_revision) else {
              return Err(CustodyLost)
            }
            read_native_expired_model_answer(
              read,
              waiting.checkpoint,
              limits,
              self.crypto,
              key,
              at,
              current,
              (bytes, nodes, depth) => fund(bytes, nodes, depth) is Ok(_),
              bytes => fund_task_read(bytes) is Ok(_),
            )
          } else {
            guard waiting.run.source_progress is Some(wire) else {
              return Err(CustodyLost)
            }
            @host.decode_authenticated_run_source_progress(
              wire,
              @host.CLIENT_RUN_JOURNAL_BODY_BYTES,
              @host.CLIENT_RUN_JOURNAL_BODY_BYTES,
              (bytes, nodes, depth) => fund(bytes, nodes, depth) is Ok(_),
            )
            .map_err(native_source_progress_issue)
            .bind(progress => {
              read_native_model_checkpoint_holding(
                read,
                waiting.checkpoint.artifact,
                waiting.run.definition,
                progress,
                (waiting.waiting_revision, waiting.waiting_revision),
                limits,
                self.crypto,
                key,
                at,
                current,
                (bytes, nodes, depth) => fund(bytes, nodes, depth) is Ok(_),
                bytes => fund_task_read(bytes) is Ok(_),
              ).map(value => value.map(pair => pair.0))
            })
          }
          binding.bind(result => {
            guard current() else { return Err(AuthorizationDenied) }
            guard result is Some(binding) else {
              return Ok(MissingModelAnswerInput)
            }
            Ok(
              WaitingForModelAnswer({
                waiting,
                original: { capture: self, selection: selected, binding, },
              }),
            )
          })
        })
      })
    },
    missing_review=Some(MissingModelAnswerTarget),
  )
}

///|
fn read_native_expired_model_answer(
  read : @publication_store.NativePublicationRead,
  checkpoint : NativeClientCheckpointRecord,
  limits : @checkpoint.WireLimits,
  crypto : @crypto.Library,
  key : Bytes,
  at : String,
  current : () -> Bool,
  fund : (Int32, Int32, Int32) -> Bool,
  fund_physical : (Int64) -> Bool,
) -> Result[@checkpoint.ModelCheckpointBinding?, NativeClientRunJournalIssue] {
  read
  .read_invocation_waiting_holdings(
    checkpoint.artifact,
    crypto,
    key,
    fund_physical,
  )
  .map_err(issue => PublicationObservation(issue))
  .bind(pair => {
    let failure = Ref(None)
    match
      @host.read_expired_client_model_answer_binding(
        checkpoint,
        pair.0,
        pair.1,
        limits,
        at,
        current,
        fund,
        (receipt, _) => {
          read
          .read_model_captured_input(receipt, crypto, key, fund_physical)
          .map_err(issue => {
            failure.val = Some(issue)
            @host.InvalidMaterial
          })
        },
      ) {
      Ok(binding) => Ok(Some(binding))
      Err(_) if failure.val is Some(Database(@sqlite.NotFound)) => Ok(None)
      Err(_) =>
        Err(
          failure.val
          .map(issue => PublicationObservation(issue))
          .unwrap_or(CustodyLost),
        )
    }
  })
}

///|
fn NativeLocalJournalCapture::select_registered_model_reviewer(
  self : Self,
  authorization : NativeLocalModelAuthorizationOriginal,
  checkpoint : @host.ClientCheckpointJournalRecord,
  principal : String,
  connection : String,
  choice : NativeLocalRegisteredModelReviewerChoice,
) -> Result[
  (NativeLocalSigningInstallationSelection, NativeLocalInstalledEffectReviewer),
  NativeLocalRegisteredModelAnswerIssue,
] {
  guard self.original_host() is Some(host) &&
    self.selected_configuration_in_original_read(authorization.name) is Ok(body) &&
    body == authorization.body else {
    return Err(RegisteredModelAnswerUnavailable)
  }
  let registrations = match
    self.model_checkpoint_registrations_in_original_read() {
    Ok(value) => value
    Err(issue) => return Err(RegisteredModelAnswerOriginal(issue))
  }
  let permitted = authorization.selection.answering_reviewers(registrations)
  guard checkpoint.effect_authorization is Some(original_authorization) else {
    return Err(RegisteredModelAnswerUnavailable)
  }
  let mut selected = None
  for installation in authorization.selection.signing {
    guard installation.checkpoint_kind == @checkpoint.ModelInvocation &&
      installation.reviewer_configuration_file is Some(file) else {
      continue
    }
    let installed = match
      host.install_checkpoint_reviewer(@checkpoint.ModelInvocation, Some(file)) {
      Ok(value) => value
      Err(_) => continue
    }
    let reviewer = installed.reviewer
    let authority : @checkpoint.ReviewerAuthority = {
      key_id: reviewer.key_id,
      reviewer_id: reviewer.reviewer_id,
    }
    if reviewer.principal != principal ||
      reviewer.connection != connection ||
      !permitted.contains(authority) ||
      !original_authorization.authorities.contains(authority) ||
      !host.matches_registered_model_reviewer(installation, installed, choice) {
      continue
    }
    guard selected is None else { return Err(RegisteredModelAnswerUnavailable) }
    selected = Some((installation, installed))
  }
  guard selected is Some((installation, installed)) else {
    return Err(RegisteredModelAnswerUnavailable)
  }
  Ok((installation, installed))
}

///|
fn NativeLocalRegisteredModelReview::registered_reviewer(
  self : Self,
  authorization : NativeLocalModelAuthorizationOriginal,
  principal : String,
  connection : String,
  choice : NativeLocalRegisteredModelReviewerChoice,
  now : () -> Double,
) -> Result[
  (NativeLocalEffectReviewerBinding, NativeLocalSigningKeyOriginal),
  NativeLocalRegisteredModelAnswerIssue,
] {
  let capture = self.original.capture
  guard capture.original_host() is Some(host) else {
    return Err(RegisteredModelAnswerUnavailable)
  }
  let (installation, installed) = match
    capture.select_registered_model_reviewer(
      authorization,
      self.waiting.checkpoint,
      principal,
      connection,
      choice,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let original = self.original
  let binding = match
    host.bind_selected_effect_reviewer(
      capture.crypto,
      principal,
      connection,
      original.selection.reference(),
      original.selection.request(),
      ModelApproval(original),
      now,
      installed,
    ) {
    Ok(value) => value
    Err(issue) => return Err(RegisteredModelAnswerReviewer(issue))
  }
  let account = match
    host.acquire_signing_key_account(
      capture.crypto,
      installation.key_configuration_file,
      @checkpoint.ModelInvocation,
      reviewer=Some(installed),
      capture=Some(capture),
    ) {
    Ok(value) => value
    Err(issue) => return Err(RegisteredModelAnswerKey(SigningAccount(issue)))
  }
  account
  .restore_signing_key_original()
  .map(key => (binding, key))
  .map_err(issue => RegisteredModelAnswerKey(issue))
}

///|
fn NativeLocalRegisteredModelReview::unsigned_model_approval(
  self : Self,
  actor : String,
  at : String,
  limits : @checkpoint.WireLimits,
) -> Result[String, NativeLocalRegisteredModelAnswerIssue] {
  let binding = self.original.binding
  let artifact = binding.checkpoint()
  let expiry = binding.approval_deadline()
  if at >= expiry {
    return Err(RegisteredModelAnswerUnavailable)
  }
  try {
    let writer = @encode.writer(
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    emit_invocation_scope_approval(
      writer,
      artifact,
      binding.signing_target().0,
      actor,
      at,
      expiry,
    )
    Ok(@encode.finish(writer))
  } catch {
    _ => Err(RegisteredModelAnswerUnavailable)
  }
}

///|
fn NativeLocalReviewerProofMaterials::prepare_registered_answer_signer(
  self : Self,
  capture : NativeLocalJournalCapture,
  issuer_file : String,
  operation_id : String,
) -> Result[
  NativeLocalInitialResolutionSigning,
  NativeLocalRegisteredModelAnswerIssue,
] {
  let grant = match
    self.prepare_signing_grant_operation(
      issuer_file, operation_id, operation_id,
    ) {
    Ok(value) => value
    Err(issue) => return Err(RegisteredModelAnswerIssuer(issue))
  }
  // Issue under the actual caller, never a principal copied from issuer data.
  let reviewer = self.reviewer
  let acknowledgement = match
    grant.adopt(reviewer.principal, reviewer.connection) {
    Ok(value) => value
    Err(issue) => return Err(RegisteredModelAnswerIssuer(issue))
  }
  acknowledgement
  .prepare_registered_signing(capture)
  .map_err(issue => RegisteredModelAnswerSigning(issue))
}

///|
priv struct NativeLocalRegisteredModelReviewerAnswer {
  materials : NativeLocalReviewerProofMaterials
  verified : @host.ClientEffectResolutionAttestationOriginal
}

///|
fn NativeLocalRegisteredModelReview::sign_registered_model_reviewer_answer(
  self : Self,
  authorization : NativeLocalModelAuthorizationOriginal,
  principal : String,
  connection : String,
  signer : String?,
  approved : Bool,
  at : String,
  now : () -> Double,
  limits : @checkpoint.WireLimits,
  fund : (Int32, Int32, Int32) -> Result[Unit, NativeClientRunJournalIssue],
) -> Result[
  NativeLocalRegisteredModelReviewerAnswer,
  NativeLocalRegisteredModelAnswerIssue,
] {
  let (reviewer, key) = match
    self.registered_reviewer(
      authorization,
      principal,
      connection,
      ChooseLocalModelSigner(signer),
      now,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let capture = self.original.capture
  let binding = self.original.binding
  let artifact = binding.checkpoint()
  let actor = reviewer.installed.reviewer.reviewer_id
  let issuer_file = authorization.selection.issuer_file_name
  let approval = if approved {
    let unsigned = match self.unsigned_model_approval(actor, at, limits) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let materials = match
      key.prepare_model_approval_proof_materials(reviewer, unsigned, limits) {
      Ok(value) => value
      Err(issue) => return Err(RegisteredModelAnswerProof(issue))
    }
    let signing = match
      materials.prepare_registered_answer_signer(
        capture,
        issuer_file,
        "approval/" + artifact.checkpoint_cid,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let signed = signing.sign_approval_evidence_once()
    let closed = signing.close_checked()
    match (signed, closed) {
      (Ok(value), Ok(_)) => Some(value)
      (Err(issue), _) => return Err(RegisteredModelAnswerSigning(issue))
      (_, Err(issue)) =>
        return Err(RegisteredModelAnswerOriginal(Crypto(issue)))
    }
  } else {
    None
  }
  let decision = if approved { "approved" } else { "rejected" }
  let unsigned = try {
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
      at,
      approval_evidence_cid=approval.map(value => value.1),
    )
    @encode.finish(writer)
  } catch {
    _ => return Err(RegisteredModelAnswerUnavailable)
  }
  let materials = match
    key.prepare_reviewer_proof_materials(reviewer, unsigned, limits) {
    Ok(value) => value
    Err(issue) => return Err(RegisteredModelAnswerProof(issue))
  }
  let signing = match
    materials.prepare_registered_answer_signer(
      capture,
      issuer_file,
      "reviewer/" + artifact.checkpoint_cid,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let signed = signing.sign_candidate_once()
  let closed = signing.close_checked()
  let candidate = match (signed, closed) {
    (Ok(value), Ok(_)) => value
    (Err(issue), _) => return Err(RegisteredModelAnswerSigning(issue))
    (_, Err(issue)) => return Err(RegisteredModelAnswerOriginal(Crypto(issue)))
  }
  self.verify_registered_model_reviewer_answer(
    materials,
    candidate,
    approval.map(value => value.0),
    at,
    limits,
    fund,
  )
}

///|
fn NativeLocalRegisteredModelReview::verify_registered_model_reviewer_answer(
  self : Self,
  materials : NativeLocalReviewerProofMaterials,
  resolution_wire : String,
  approval_wire : String?,
  at : String,
  limits : @checkpoint.WireLimits,
  fund : (Int32, Int32, Int32) -> Result[Unit, NativeClientRunJournalIssue],
) -> Result[
  NativeLocalRegisteredModelReviewerAnswer,
  NativeLocalRegisteredModelAnswerIssue,
] {
  let capture = self.original.capture
  let binding = self.original.binding
  let artifact = binding.checkpoint()
  let current = () => materials.require_current() is Ok(_)
  let registration = materials.registration
  let challenge = match
    @host.prepare_client_configured_checkpoint_resolution(
      artifact.checkpoint_cid,
      resolution_wire,
      approval_wire,
      at,
      current,
      limits,
      (bytes, nodes, depth) => fund(bytes, nodes, depth) is Ok(_),
      key_id => {
        if key_id == registration.key_id {
          Some({
            registration: { key_id, reviewer_id: registration.reviewer_id, },
            policy_cid: registration.policy_cid,
          })
        } else {
          None
        }
      },
      checkpoint_id => {
        if checkpoint_id == artifact.checkpoint.checkpoint_id {
          Ok(@host.ModelResolutionOriginal(self.waiting, binding))
        } else {
          Err(RegisteredModelAnswerUnavailable)
        }
      },
      issue => {
        match issue {
          @host.Resolution(
            @checkpoint.CheckpointBindingMismatch(_)
            | @checkpoint.EvidenceMismatch("prepared_invocation_cid"),
          ) => RegisteredModelAnswerInvalidBinding
          _ => RegisteredModelAnswerUnavailable
        }
      },
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let invalid_proof = Ref(false)
  challenge
  .verified(current, (key_id, preimage, signature) => {
    key_id == registration.key_id &&
    verify_local_checkpoint_reviewer_proof(
      capture.crypto,
      registration.public_key_pem,
      preimage,
      signature,
      invalid_proof,
    )
  })
  .map(verified => { materials, verified, })
  .map_err(_ => {
    if invalid_proof.val {
      RegisteredModelAnswerInvalidProof
    } else {
      RegisteredModelAnswerUnavailable
    }
  })
}

///|
// Caller-supplied proofs go through the same original key-generation,
// Reviewer and Checkpoint checks as locally signed answers. They acquire no
// local Reviewer use and never read the Reviewer's private key for signing.
fn NativeLocalRegisteredModelReview::admit_signed_model_reviewer_answer(
  self : Self,
  authorization : NativeLocalModelAuthorizationOriginal,
  principal : String,
  connection : String,
  resolution_wire : String,
  approval_wire : String?,
  at : String,
  now : () -> Double,
  limits : @checkpoint.WireLimits,
  fund : (Int32, Int32, Int32) -> Result[Unit, NativeClientRunJournalIssue],
) -> Result[
  NativeLocalRegisteredModelReviewerAnswer,
  NativeLocalRegisteredModelAnswerIssue,
] {
  guard @checkpoint.read_checkpoint_resolution_proof_input(
      resolution_wire, limits,
    )
    is Ok(proof) else {
    return Err(RegisteredModelAnswerUnavailable)
  }
  let (reviewer, key) = match
    self.registered_reviewer(
      authorization,
      principal,
      connection,
      VerifyModelReviewerProof(proof.actor, proof.key_id),
      now,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let materials = match
    prepare_local_reviewer_materials(ConfiguredReviewerKey(key), reviewer, (
      artifact,
      _,
    ) => {
      proof
      .prepare_original(artifact)
      .map(value => ResolutionOriginal(value))
      .map_err(issue => ProofBody(issue))
    }) {
    Ok(value) => value
    Err(ProofBody(@checkpoint.CheckpointBindingMismatch(_))) =>
      return Err(RegisteredModelAnswerInvalidBinding)
    Err(issue) => return Err(RegisteredModelAnswerProof(issue))
  }
  self.verify_registered_model_reviewer_answer(
    materials, resolution_wire, approval_wire, at, limits, fund,
  )
}

///|
fn verify_local_checkpoint_reviewer_proof(
  crypto : @crypto.Library,
  public_key_pem : String,
  preimage : String,
  signature : String,
  invalid_proof : Ref[Bool],
) -> Bool {
  let transport = signature
    .replace_all(old="+", new="-")
    .replace_all(old="/", new="_")
    .replace_all(old="=", new="")
  match
    crypto.verify_ed25519(public_key_pem, @utf8.encode(preimage), transport) {
    Ok(true) => true
    Ok(false) => {
      invalid_proof.val = true
      false
    }
    Err(_) => false
  }
}

///|
priv struct NativeLocalAdoptedModelHostAnswer {
  reviewer : NativeLocalRegisteredModelReviewerAnswer
  capture : NativeLocalJournalCapture
  key : NativeLocalSigningKeyOriginal
  original : NativeLocalGrantOriginal
  admitted : @checkpoint.AdmittedResolution
}

///|
fn NativeLocalRegisteredModelReviewerAnswer::adopt_registered_host_answer(
  self : Self,
  authorization : NativeLocalModelAuthorizationOriginal,
) -> Result[
  NativeLocalAdoptedModelHostAnswer,
  NativeLocalRegisteredModelAnswerIssue,
] {
  let reviewer = self.materials.reviewer
  let host = reviewer.host
  guard reviewer.approval_scope is ModelApproval(model) &&
    self.verified.prepared_model_host_answer() is Some(prepared) &&
    model.capture.selected_configuration_in_original_read(authorization.name)
    is Ok(body) &&
    body == authorization.body &&
    authorization.selection.signing
    .iter()
    .find_first(installation => {
      installation.checkpoint_kind == @checkpoint.ModelInvocation &&
      installation.reviewer_configuration_file is None
    })
    is Some(installation) else {
    return Err(RegisteredModelAnswerUnavailable)
  }
  let admitted = prepared.admitted
  let capture = model.capture
  let account = match
    host.acquire_signing_key_account(
      capture.crypto,
      installation.key_configuration_file,
      @checkpoint.ModelInvocation,
      capture=Some(capture),
    ) {
    Ok(value) => value
    Err(issue) => return Err(RegisteredModelAnswerKey(SigningAccount(issue)))
  }
  let key = match account.restore_signing_key_original() {
    Ok(value) => value
    Err(issue) => return Err(RegisteredModelAnswerKey(issue))
  }
  let (_, purpose, principal, _, _, key_id, _, _) = @credential_resource.native_local_signing_key_selection_projection(
    account.selection,
  )
  let operation_id = "host/" + admitted.checkpoint_cid
  let reviewed = match self.materials.prepare_signing_scope(operation_id) {
    Ok(value) => value
    Err(issue) => return Err(RegisteredModelAnswerProof(issue))
  }
  guard purpose == @credential.HostAttestation &&
    key.public_key_cid() != reviewed.key_public_key_cid &&
    reviewed.checkpoint_kind == @checkpoint.ModelInvocation &&
    reviewed.subject is @credential.ModelApprovalSigningSubject(..) &&
    reviewed.checkpoint_cid == admitted.checkpoint_cid else {
    return Err(RegisteredModelAnswerUnavailable)
  }
  let scope : @credential.LocalSigningCredentialScope = {
    ..reviewed,
    account_configuration_cid: account.account_configuration_cid,
    account_id: account.account_id,
    authority_scope_cid: account.scope,
    key_configuration_cid: account.file.content_cid,
    key_generation_cid: key.generation_cid(),
    key_id,
    key_public_key_cid: key.public_key_cid(),
    preimage: admitted.attestation_preimage,
    principal,
    purpose,
  }
  let issuer_name = authorization.selection.issuer_file_name
  guard host.session.settings.files
    .iter()
    .find_first(file => file.name == issuer_name)
    is Some(file) else {
    return Err(RegisteredModelAnswerUnavailable)
  }
  let issuer_wire = @utf8.decode(file.body) catch {
    _ => return Err(RegisteredModelAnswerUnavailable)
  }
  guard admit_native_local_credential_issuer_selection(issuer_wire)
    is Ok(issuer_selection) &&
    issuer_selection.enabled &&
    @values.timestamp_epoch_milliseconds(issuer_selection.expires_at)
    is Some(expires) else {
    return Err(RegisteredModelAnswerUnavailable)
  }
  let grant = match
    @credential.prepare_local_signing_credential_grant(
      issuer_selection.issuer_authority,
      scope,
      expires,
      issuer_selection.max_uses,
    ) {
    Ok(value) => value
    Err(issue) =>
      return Err(RegisteredModelAnswerIssuer(SigningGrantMetadata(issue)))
  }
  let original = match
    local_owned_grant_original(
      capture.crypto,
      operation_id,
      reviewer.request,
      file.content_cid,
      SigningGrant(grant),
    ) {
    Ok(value) => value
    Err(issue) =>
      return Err(RegisteredModelAnswerIssuer(SigningGrantJournal(issue)))
  }
  let issuer = match
    host.acquire_credential_issuer_with_read(
      capture.crypto,
      issuer_name,
      reviewer.principal,
      reviewer.connection,
      original.operation_cid,
      capture=Some(capture),
    ) {
    Ok(value) => value
    Err(issue) =>
      return Err(RegisteredModelAnswerIssuer(SigningGrantIssuer(issue)))
  }
  let stored = capture.with_current_adoption_material_in_original_read((
    actual,
    _,
    operations,
  ) => {
    guard physical_equal(actual, host) else { return Err(CustodyLost) }
    let reads = Some(operations.reads)
    if self.materials.require_current() is Err(_) ||
      key.require_current_key() is Err(_) {
      return Err(Journal(AuthorizationDenied))
    }
    let current = fn() -> Result[Unit, NativeClientRunJournalIssue] {
      if issuer.require_current(
          host,
          original.operation_cid,
          capture=Some(capture),
        )
        is Err(_) ||
        !local_original_grant_matches_issuer(original.grant, issuer.selection) ||
        key.account.require_current_account() is Err(_) ||
        !reviewer.installed.current() {
        return Err(AuthorizationDenied)
      }
      guard scope.run_definition_cid is Some(original_run_cid) else {
        return Err(CustodyLost)
      }
      let actual = local_reviewer_proof_snapshot_locked(
        host.journal,
        reviewer.request,
        original_run_cid,
        scope.checkpoint_cid,
        reads~,
        checkpoint_kind=@checkpoint.ModelInvocation,
      )
      guard actual is Ok(snapshot) &&
        snapshot == self.materials.original &&
        !(snapshot.cancellation_requested &&
        admitted.decision == @checkpoint.Approved) &&
        key.projection.export_original() is Ok(generation) &&
        generation == key.exported else {
        return Err(CustodyLost)
      }
      Ok(())
    }
    host.journal
    .transaction_with_reads(
      () => {
        match current() {
          Ok(_) => ()
          Err(issue) => return Err(issue)
        }
        append_local_owned_grant_original_locked(
          host,
          capture.crypto,
          original,
          current,
          host_prepared=Some(RegisteredModelHostAnswer(prepared)),
          capture=Some(capture),
          operations~,
        )
      },
      reads~,
    )
    .map_err(issue => Journal(issue))
  })
  match stored {
    Err(issue) => Err(RegisteredModelAnswerOriginal(issue))
    Ok(_) => Ok({ reviewer: self, capture, key, original, admitted, })
  }
}

///|
fn NativeLocalAdoptedModelHostAnswer::registered_signing_current(
  self : Self,
  scope : @credential.LocalSigningCredentialScope,
  original_use : (
    NativeLocalGrantOriginal,
    @credential.LocalSigningCredentialUse,
  )?,
) -> Result[
  NativeLocalRegisteredSigningCurrent,
  NativeLocalInitialResolutionSigningIssue,
] {
  let materials = self.reviewer.materials
  let reviewer = materials.reviewer
  let host = reviewer.host
  guard self.capture.original_host() is Some(actual) &&
    physical_equal(host, actual) &&
    physical_equal(host, self.key.account.host) &&
    self.original.grant is SigningGrant(grant) &&
    local_host_preparation_kind(self.original)
    is Some(RegisteredModelHostPreparation) &&
    scope == @credential.local_signing_credential_grant_scope(grant) &&
    scope.purpose == @credential.HostAttestation &&
    scope.checkpoint_cid == self.admitted.checkpoint_cid &&
    self.admitted.attestation_preimage == scope.preimage else {
    return Err(OriginalSigningUnavailable)
  }
  let authority = match
    reviewer.read_signing_run_material_authority(self.capture) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match materials.require_current() {
    Ok(_) => ()
    Err(issue) => return Err(OriginalSigningProof(issue))
  }
  match self.key.require_current_key() {
    Ok(_) => ()
    Err(issue) => return Err(OriginalSigningProof(ProofKey(issue)))
  }
  guard scope.run_definition_cid is Some(original_run_cid) else {
    return Err(OriginalSigningUnavailable)
  }
  guard reviewer.approval_scope.read_original_signing_subject_for(
      reviewer.request,
      Some(original_run_cid),
      scope.checkpoint_cid,
    )
    is Ok(subject) &&
    subject.original_subject_after_current() is Ok(target) &&
    target == scope.subject else {
    return Err(OriginalSigningUnavailable)
  }
  Ok({
    original: self.original,
    key: self.key,
    materials,
    subject,
    prepared_host: Some(self.admitted),
    authority,
    scope,
    original_use,
  })
}

///|
fn NativeLocalAdoptedModelHostAnswer::sign_registered_host_answer(
  self : Self,
) -> Result[(String, String), NativeLocalRegisteredModelAnswerIssue] {
  guard self.original.grant is SigningGrant(grant) else {
    return Err(RegisteredModelAnswerUnavailable)
  }
  let scope = @credential.local_signing_credential_grant_scope(grant)
  let current = match self.registered_signing_current(scope, None) {
    Ok(value) => value
    Err(issue) => return Err(RegisteredModelAnswerSigning(issue))
  }
  let signing = match
    prepare_registered_original_signer(RegisteredHostSigning(self), current) {
    Ok(value) => value
    Err(issue) => return Err(RegisteredModelAnswerSigning(issue))
  }
  let signed = signing.sign_original_once()
  let signature = signing.signature
  let closed = signing.close_checked()
  match (signed, signature, closed) {
    (Ok(wire), Some(signature), Ok(_)) => Ok((wire, signature))
    (Err(issue), _, _) => Err(RegisteredModelAnswerSigning(issue))
    (_, _, Err(issue)) => Err(RegisteredModelAnswerOriginal(Crypto(issue)))
    _ => Err(RegisteredModelAnswerUnavailable)
  }
}

///|
fn NativeLocalAdoptedModelHostAnswer::commit_registered_model_answer(
  self : Self,
  store : @publication_store.Store,
  signature : String,
  fund : (Int32, Int32, Int32) -> Result[Unit, NativeClientRunJournalIssue],
  fund_task_read : (Int64) -> Result[Unit, NativeClientRunJournalIssue],
) -> Result[
  @host.ClientConfiguredCheckpointReply,
  NativeLocalRegisteredModelAnswerIssue,
] {
  let proof = self.reviewer.materials.original
  guard self.original.grant is SigningGrant(grant) else {
    return Err(RegisteredModelAnswerUnavailable)
  }
  let scope = @credential.local_signing_credential_grant_scope(grant)
  guard scope.checkpoint_cid == proof.artifact.checkpoint_cid &&
    scope.run_definition_cid == proof.artifact.checkpoint.run_definition_cid() else {
    return Err(RegisteredModelAnswerUnavailable)
  }
  self.reviewer.commit_model_answer(
    store,
    fund,
    fund_task_read,
    host_signing=Some((self.key, scope.key_id, signature)),
  )
}

///|
fn NativeLocalRegisteredModelReviewerAnswer::commit_model_answer(
  self : Self,
  store : @publication_store.Store,
  fund : (Int32, Int32, Int32) -> Result[Unit, NativeClientRunJournalIssue],
  fund_task_read : (Int64) -> Result[Unit, NativeClientRunJournalIssue],
  host_signing~ : (NativeLocalSigningKeyOriginal, String, String)? = None,
) -> Result[
  @host.ClientConfiguredCheckpointReply,
  NativeLocalRegisteredModelAnswerIssue,
] {
  let materials = self.materials
  let reviewer = materials.reviewer
  let limits = native_checkpoint_limits()
  guard reviewer.approval_scope is ModelApproval(model) else {
    return Err(RegisteredModelAnswerUnavailable)
  }
  let capture = model.capture
  self.verified.finish_configured_answer(attestation => {
    let acknowledged = Ref(false)
    capture
    .with_original_journal_entries(
      (_, _) => Err(OriginalResourceScopePending),
      (host, queries, borrowed) => {
        guard physical_equal(host, reviewer.host) &&
          materials.require_current() is Ok(_) &&
          host_signing
          .map(pair => pair.0.require_current_key() is Ok(_))
          .unwrap_or(true) else {
          return Err(Journal(AuthorizationDenied))
        }
        let operations = queries.operation_access()
        let reads = Some(operations.reads)
        host.journal
        .transaction_with_reads(
          () => {
            guard reviewer.installed.current() &&
              host_signing
              .map(pair => pair.0.account.require_current_account() is Ok(_))
              .unwrap_or(true) &&
              @values.epoch_milliseconds_timestamp(
                @env.now().reinterpret_as_int64(),
              )
              is Some(at) else {
              return Err(AuthorizationDenied)
            }
            let original_run_cid = model.selection.run_definition_cid()
            let checkpoint_cid = model.selection.checkpoint_cid()
            let actual = match
              local_reviewer_proof_snapshot_locked(
                host.journal,
                reviewer.request,
                original_run_cid,
                checkpoint_cid,
                reads~,
                checkpoint_kind=@checkpoint.ModelInvocation,
              ) {
              Ok(value) => value
              Err(issue) => return Err(issue)
            }
            if actual != materials.original {
              return Err(Checkpoint(StaleRevision))
            }
            let pending = match attestation.configured_pending_order() {
              Ok(value) => value
              Err(_) => return Err(Checkpoint(NeedsOriginalContinuation))
            }
            guard run_decode_construction(host.database, reads)
              is Some(before_decode) else {
              return Err(CapacityExceeded)
            }
            let before_encode = (bytes, nodes, depth) => {
              fund(bytes, nodes, depth).map_err(_ => {
                @host.ClientJournalEncodingIssue::CapacityExceeded
              })
            }
            let decision = match host_signing {
              Some((_, host_key, signature)) =>
                attestation.prepare_configured_journal_decision(
                  host_key, signature, at, limits, before_decode, before_encode,
                )
              None =>
                attestation
                .prepare_configured_model_expiry(
                  at, limits, before_decode, before_encode,
                )
                .map(plan => (@host.CloseExpiredCheckpoint, plan))
            }
            let (answer, plan) = match decision {
              Ok(value) => value
              Err(_) => return Err(Checkpoint(NeedsOriginalContinuation))
            }
            if answer is @host.CloseExpiredCheckpoint {
              guard attestation.waiting_checkpoint() is Some(artifact) &&
                artifact.checkpoint_cid == checkpoint_cid else {
                return Err(CustodyLost)
              }
              let (run, checkpoint) = match
                host.journal.retained(reviewer.request, reads~) {
                Ok(Some(run)) if run.checkpoint is Some(checkpoint) =>
                  (run, checkpoint)
                Ok(_) => return Err(CustodyLost)
                Err(issue) => return Err(issue)
              }
              if stage_expired_model_review(
                  host,
                  capture,
                  store,
                  borrowed.rows,
                  operations,
                  run,
                  checkpoint,
                  at,
                  fund,
                  fund_task_read,
                  () => reviewer.installed.current(),
                )
                is Err(issue) {
                return Err(issue)
              }
            }
            match queries.stage_journal_write_plan(plan) {
              Ok(_) => ()
              Err(JournalStageConflict(issue))
              | Err(JournalStageFailed(issue)) => return Err(issue)
            }
            match retire_registered_model_answer_pending(operations, pending) {
              Ok(_) => ()
              Err(issue) => return Err(issue)
            }
            guard reviewer.installed.current() else {
              return Err(AuthorizationDenied)
            }
            if host_signing is Some((key, _, _)) &&
              (
                key.account.require_current_account() is Err(_) ||
                !(key.projection.export_original() is Ok(projected) &&
                projected == key.exported)
              ) {
              return Err(AuthorizationDenied)
            }
            Ok(answer)
          },
          reads~,
        )
        .map(answer => {
          acknowledged.val = true
          answer
        })
        .map_err(issue => Journal(issue))
      },
    )
    .map_err(issue => {
      if acknowledged.val || issue.requires_transaction_reconciliation() {
        RegisteredModelAnswerCommitUnconfirmed(issue)
      } else {
        RegisteredModelAnswerOriginal(issue)
      }
    })
  })
}

///|
// The exact ordered entry exists only while this original Checkpoint is
// waiting. Removing it uses the existing answer Write and its snapshot fence.
fn retire_registered_model_answer_pending(
  operations : NativeClientJournalOperationAccess,
  pending : @host.ClientJournalPhysicalExactRow,
) -> Result[Unit, NativeClientRunJournalIssue] {
  (operations.remove_exact)(
    pending.namespace_name,
    pending.row.key,
    pending.row.revision,
    pending.row.body,
  ).map_err(issue => Physical(issue))
}

///|
/// Answer the original registered Model Checkpoint. A caller may pass the same
/// selected Run to its existing resume driver only after this answer returns.
pub fn NativeLocalJournalCapture::answer_registered_model_checkpoint(
  self : Self,
  selected : NativeLocalCheckpointSelection,
  authorization : NativeLocalModelAuthorizationOriginal,
  principal : String,
  connection : String,
  namespace_id : String,
  store : @publication_store.Store,
  signer : String?,
  approved : Bool,
) -> Result[
  @host.ClientConfiguredCheckpointReply,
  NativeLocalRegisteredModelAnswerIssue,
] {
  self.apply_registered_model_answer(
    selected,
    authorization,
    principal,
    connection,
    namespace_id,
    store,
    SignRegisteredModelAnswer(signer, approved),
  )
}

///|
/// Accept the existing SDK signed answer against the original adopted
/// Model Checkpoint. The Reviewer callback stays with the caller, while
/// the shared Host verifies its proof and owns the Host signature and Write.
pub fn NativeLocalJournalCapture::resolve_signed_model_checkpoint(
  self : Self,
  selected : NativeLocalCheckpointSelection,
  authorization : NativeLocalModelAuthorizationOriginal,
  principal : String,
  connection : String,
  namespace_id : String,
  store : @publication_store.Store,
  resolution_wire : String,
  approval_wire : String?,
) -> Result[
  @host.ClientConfiguredCheckpointReply,
  NativeLocalRegisteredModelAnswerIssue,
] {
  self.apply_registered_model_answer(
    selected,
    authorization,
    principal,
    connection,
    namespace_id,
    store,
    ResolveSignedModelAnswer(resolution_wire, approval_wire),
  )
}

///|
/// Advance the same registered answer under its already entered async Read.
/// Each turn lies between complete synchronous operations, including the
/// grant, signing and answer transactions. The enrolled owner is rechecked
/// before any continuation can use an observation made before that turn.
pub async fn NativeLocalJournalCapture::resolve_signed_model_checkpoint_cooperatively(
  self : Self,
  runtime : NativeLocalPackagedRuntime,
  selected : NativeLocalCheckpointSelection,
  authorization : NativeLocalModelAuthorizationOriginal,
  principal : String,
  connection : String,
  namespace_id : String,
  store : @publication_store.Store,
  resolution_wire : String,
  approval_wire : String?,
  current_account : () -> Bytes?,
  yield_turn : async () -> Bool noraise,
) -> Result[
  @host.ClientConfiguredCheckpointReply,
  NativeLocalRegisteredModelAnswerIssue,
] noraise {
  guard self.async_read is Some(read) else {
    return Err(RegisteredModelAnswerOriginal(OriginalResourceScopePending))
  }
  let scope = @host.client_request_authority_scope_cid(selected.request())
  let first = self.stage_registered_model_answer(
    selected,
    authorization,
    principal,
    connection,
    namespace_id,
    store,
    ResolveSignedModelAnswer(resolution_wire, approval_wire),
  )
  for next = first {
    match next {
      Ok(ModelAnswerDone(reply)) => break Ok(reply)
      Ok(ModelAnswerNext(step)) => {
        if !yield_turn() {
          break Err(RegisteredModelAnswerOriginal(OriginalResourceScopePending))
        }
        // Drop the previous turn's observations before reselecting the
        // current peer and runtime. The next synchronous step can then use
        // observations from this turn of the same physical Read.
        let ready = self
          .refresh_registered_model_answer_read(read)
          .bind(_ => {
            self.bind_configured_checkpoint_resolution_in_original_read(
              runtime,
              principal,
              current_account,
              expected_scope=Some(scope),
            )
          })
          .bind(policy => {
            guard policy.subjects() == (principal, connection) &&
              policy.sdk_publication_store() is Some(installation) &&
              installation.namespace_id == namespace_id else {
              return Err(Journal(AuthorizationDenied))
            }
            self.require_registered_model_answer_read(read).map(_ => ())
          })
        match ready {
          Ok(_) => continue step()
          Err(issue) => break Err(RegisteredModelAnswerOriginal(issue))
        }
      }
      Err(issue) => break Err(issue)
    }
  }
}

///|
/// Yield before selecting a checkpoint, then recheck the physical owner.
pub async fn NativeLocalJournalCapture::yield_before_configured_checkpoint_selection(
  self : Self,
  yield_turn : async () -> Bool noraise,
) -> Result[Unit, NativeLocalAdoptionIssue] noraise {
  guard self.async_read is Some(read) else {
    return Err(OriginalResourceScopePending)
  }
  if !yield_turn() {
    return Err(OriginalResourceScopePending)
  }
  self.refresh_registered_model_answer_read(read)
}

///|
fn NativeLocalJournalCapture::refresh_registered_model_answer_read(
  self : Self,
  read : NativeLocalAsyncRead,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  self
  .require_registered_model_answer_read(read)
  .bind(host => {
    host.journal.invalidate_operation_record()
    host.journal.admitted_adoption = None
    host.epoch.invalidate_custody()
    self.clear_read_operation_observations()
    host.check_binding()
  })
}

///|
fn NativeLocalJournalCapture::require_registered_model_answer_read(
  self : Self,
  read : NativeLocalAsyncRead,
) -> Result[NativeLocalHostConnection, NativeLocalAdoptionIssue] {
  guard self.async_read is Some(owner) &&
    physical_equal(owner, read) &&
    !read.returned &&
    self.read_transfer is None &&
    self.opening is JournalAcquired(host) &&
    physical_equal(host, read.entry.host) &&
    !host.journal.transaction_active else {
    return Err(OriginalResourceScopePending)
  }
  self.check_original_read_lifetime().map(_ => host)
}

///|
/// Reobserve the archived signed answer with the original Reviewer and Host
/// proofs. An archived Checkpoint has no continuation to enter.
pub fn NativeLocalJournalCapture::resolve_archived_signed_model_checkpoint(
  self : Self,
  recorded : @host.ClientClosedModelCheckpointOriginal,
  authorization : NativeLocalModelAuthorizationOriginal,
  principal : String,
  connection : String,
  namespace_id : String,
  resolution_wire : String,
  approval_wire : String?,
) -> Result[
  @host.ClientConfiguredCheckpointReply,
  NativeLocalRegisteredModelAnswerIssue,
] {
  guard @values.epoch_milliseconds_timestamp(@env.now().reinterpret_as_int64())
    is Some(at) else {
    return Err(RegisteredModelAnswerUnavailable)
  }
  let (fund, _) = self.model_review_funding()
  self.observe_recorded_model_answer(
    recorded,
    authorization,
    principal,
    connection,
    ResolveSignedModelAnswer(resolution_wire, approval_wire),
    at,
    fund,
    archived_namespace=Some(namespace_id),
  )
}

///|
fn NativeLocalJournalCapture::model_review_funding(
  self : Self,
  optional_limit~ : Bool = false,
) -> (
  (Int32, Int32, Int32) -> Result[Unit, NativeClientRunJournalIssue],
  (Int64) -> Result[Unit, NativeClientRunJournalIssue],
) {
  let fund = (bytes, nodes, depth) => {
    self
    .prepare_model_entry_construction(
      Some(bytes),
      nodes~,
      depth~,
      optional_limit~,
    )
    .map_err(_ => NativeClientRunJournalIssue::CapacityExceeded)
  }
  let fund_task_read = fn(
    bytes : Int64,
  ) -> Result[Unit, NativeClientRunJournalIssue] {
    if bytes < 0L || bytes > 2147483647L {
      return Err(CapacityExceeded)
    }
    fund(bytes.to_int(), 16, 2)
  }
  (fund, fund_task_read)
}

///|
// The active answer Read owns every step. Each existing operation has
// already returned its journal transaction before the next can run.
priv enum NativeLocalRegisteredModelAnswerStep {
  ModelAnswerDone(@host.ClientConfiguredCheckpointReply)
  ModelAnswerNext(
    () -> Result[
      NativeLocalRegisteredModelAnswerStep,
      NativeLocalRegisteredModelAnswerIssue,
    ],
  )
}

///|
fn NativeLocalJournalCapture::apply_registered_model_answer(
  self : Self,
  selected : NativeLocalCheckpointSelection,
  authorization : NativeLocalModelAuthorizationOriginal,
  principal : String,
  connection : String,
  namespace_id : String,
  store : @publication_store.Store,
  input : NativeLocalRegisteredModelAnswerInput,
) -> Result[
  @host.ClientConfiguredCheckpointReply,
  NativeLocalRegisteredModelAnswerIssue,
] {
  let first = self.stage_registered_model_answer(
    selected, authorization, principal, connection, namespace_id, store, input,
  )
  for next = first {
    match next {
      Ok(ModelAnswerDone(reply)) => break Ok(reply)
      Ok(ModelAnswerNext(step)) => continue step()
      Err(issue) => break Err(issue)
    }
  }
}

///|
fn NativeLocalJournalCapture::stage_registered_model_answer(
  self : Self,
  selected : NativeLocalCheckpointSelection,
  authorization : NativeLocalModelAuthorizationOriginal,
  principal : String,
  connection : String,
  namespace_id : String,
  store : @publication_store.Store,
  input : NativeLocalRegisteredModelAnswerInput,
) -> Result[
  NativeLocalRegisteredModelAnswerStep,
  NativeLocalRegisteredModelAnswerIssue,
] {
  let limits = native_checkpoint_limits()
  let now = () => @env.now().to_double()
  guard @values.epoch_milliseconds_timestamp(@env.now().reinterpret_as_int64())
    is Some(at) else {
    return Err(RegisteredModelAnswerUnavailable)
  }
  let (fund, fund_task_read) = self.model_review_funding()
  let original = match
    self.read_registered_model_review(
      selected,
      principal,
      connection,
      namespace_id,
      store,
      limits,
      at,
      fund,
      fund_task_read,
      input is ResolveSignedModelAnswer(_, _),
    ) {
    Ok(value) => value
    Err(issue) => return Err(RegisteredModelAnswerOriginal(issue))
  }
  let review = match original {
    MissingModelAnswerTarget => return Err(RegisteredModelAnswerNotFound)
    MissingModelAnswerInput => return Err(RegisteredModelAnswerInvalidBinding)
    WaitingForModelAnswer(value) => value
    RecordedModelAnswer(value) =>
      // Replay verifies both proofs in one snapshot. Give pending I/O the
      // same turn as a fresh review before opening that snapshot.
      return Ok(
        ModelAnswerNext(() => {
          self
          .observe_recorded_model_answer(
            value, authorization, principal, connection, input, at, fund,
          )
          .map(reply => ModelAnswerDone(reply))
        }),
      )
  }
  // Measure this answer only. A replay has already returned above.
  let observation = self
    .installed_run_observation()
    .map(observer => (observer, (observer.now)()))
  Ok(
    ModelAnswerNext(() => {
      let answer = match input {
        SignRegisteredModelAnswer(signer, approved) =>
          review.sign_registered_model_reviewer_answer(
            authorization, principal, connection, signer, approved, at, now, limits,
            fund,
          )
        ResolveSignedModelAnswer(resolution, approval) =>
          review.admit_signed_model_reviewer_answer(
            authorization, principal, connection, resolution, approval, at, now,
            limits, fund,
          )
      }
      answer.map(answer => {
        ModelAnswerNext(() => {
          if input is ResolveSignedModelAnswer(_, _) &&
            @checkpoint.checkpoint_expired_at(
              review.original.binding.checkpoint(),
              at,
            )
            is Ok(true) {
            return answer
              .commit_model_answer(store, fund, fund_task_read)
              .map(reply => ModelAnswerDone(reply))
          }
          answer
          .adopt_registered_host_answer(authorization)
          .map(host_answer => {
            ModelAnswerNext(() => {
              host_answer
              .sign_registered_host_answer()
              .map(signed => {
                ModelAnswerNext(() => {
                  host_answer
                  .commit_registered_model_answer(
                    store,
                    signed.1,
                    fund,
                    fund_task_read,
                  )
                  .map(reply => {
                    if reply is @host.CommittedCheckpointAnswer(decision) &&
                      observation is Some((observer, started)) {
                      (observer.emit)(
                        {
                          namespace_id,
                          authority_scope_cid: @host.client_request_authority_scope_cid(
                            decision.request,
                          ),
                          definition_cid: @publication.publication_contract_identity(
                            decision.definition,
                          ),
                        },
                        ObservedCheckpointResolved((observer.now)() - started),
                      )
                    }
                    ModelAnswerDone(reply)
                  })
                })
              })
            })
          })
        })
      })
    }),
  )
}

///|
// Cold replay borrows the same Journal snapshot for both role-specific
// original grants, signing results and key generations. It never leases a key
// for signing or turns a retained result into permission to issue a new use.
fn read_registered_model_signing_result_in_snapshot(
  host : NativeLocalHostConnection,
  request : @host.ClientRequestIdentity,
  run_definition_cid : String,
  checkpoint : @checkpoint.SealedCheckpoint,
  operation_id : String,
  purpose : @credential.LocalSigningPurpose,
  preimage : String,
  signed_wire : String,
  issuer_cid : String,
  issuer : NativeLocalCredentialIssuerSelection,
  operations~ : NativeClientJournalOperationAccess,
) -> Result[
  @credential.LocalSigningCredentialScope,
  NativeClientRunJournalIssue,
] {
  let reads = Some(operations.reads)
  let key = match
    local_grant_original_key(host.epoch.crypto, request, operation_id) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let saved = match
    read_client_journal_value(
      host.database,
      "client_local_grant_originals",
      key,
      reads,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Physical(issue))
  }
  let original = match
    read_local_grant_original(host.epoch.crypto, {
      key,
      body: saved.body,
      revision: saved.revision,
    }) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard original.operation_id == operation_id &&
    original.initial_issue is None &&
    original.issuer_selection_cid == issuer_cid &&
    original.grant is SigningGrant(grant) &&
    local_original_grant_matches_issuer(original.grant, issuer) else {
    return Err(CustodyLost)
  }
  let scope = @credential.local_signing_credential_grant_scope(grant)
  guard scope.purpose == purpose &&
    scope.checkpoint_kind == @checkpoint.ModelInvocation &&
    scope.checkpoint_id == checkpoint.checkpoint.checkpoint_id &&
    scope.checkpoint_cid == checkpoint.checkpoint_cid &&
    scope.subject
    is @credential.ModelApprovalSigningSubject(model_invocation_scope_cid~, ..) &&
    model_invocation_scope_cid == checkpoint.checkpoint.required_artifact_cid &&
    scope.preimage == preimage else {
    return Err(CustodyLost)
  }
  match
    host.check_signing_grant_original_locked(
      grant,
      request,
      run_definition_cid,
      reads~,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  if purpose == @credential.HostAttestation {
    match read_local_host_prepared_in_original_snapshot(host, original, reads) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  let signing_use = match
    local_initial_signing_original_history_locked(host, original, operations~) {
    Ok(value) if value.observed_outcome() == @credential_resource.Succeeded =>
      value.original_use()
    _ => return Err(CustodyLost)
  }
  guard read_local_signing_result_in_original_snapshot(
      host, original, signing_use, reads,
    )
    is Ok((_, Some(candidate))) &&
    candidate == signed_wire else {
    return Err(CustodyLost)
  }
  Ok(scope)
}

///|
// SDK replay validates the adopted Reviewer key in the answer's existing
// snapshot. The caller already produced the signature, so only public
// identity and the physical generation are needed.
fn read_registered_reviewer_key_in_snapshot(
  host : NativeLocalHostConnection,
  installation : NativeLocalSigningInstallationSelection,
  reviewer : NativeLocalInstalledEffectReviewer,
  reads : NativeClientJournalReadAccess?,
) -> Result[
  (@credential.LocalSigningPublicKey, @filesystem.PrivateFileProjection, Bytes),
  NativeClientRunJournalIssue,
] {
  guard host.session.settings.files
    .iter()
    .find_first(file => file.name == installation.key_configuration_file)
    is Some(file) else {
    return Err(CustodyLost)
  }
  let wire = @utf8.decode(file.body) catch { _ => return Err(CustodyLost) }
  guard @credential_resource.admit_native_local_signing_key_selection(wire)
    is Ok(selection) else {
    return Err(CustodyLost)
  }
  let (enabled, purpose, principal, connection, _, key_id, _, pem) = @credential_resource.native_local_signing_key_selection_projection(
    selection,
  )
  guard enabled &&
    installation.reviewer_configuration_file == Some(reviewer.file) &&
    purpose == @credential.ReviewerProof &&
    @credential_resource.native_local_signing_key_selection_allows_kind(
      selection,
      installation.checkpoint_kind,
    ) &&
    principal == reviewer.reviewer.principal &&
    connection == reviewer.reviewer.connection &&
    key_id == reviewer.reviewer.key_id &&
    pem == reviewer.reviewer.public_key_pem else {
    return Err(CustodyLost)
  }
  let row = match
    read_client_journal_value(
      host.database,
      "client_local_installation_originals",
      file.name,
      reads,
    ) {
    Ok(value) if value.revision == 0L => value
    Ok(_) => return Err(CustodyLost)
    Err(issue) => return Err(Physical(issue))
  }
  guard read_local_installation_authenticated_payload(host, row.body, reads~)
    is Ok(payload) &&
    read_local_signing_installation_record(host, file, payload)
    is Ok((original, Some(public_key))) &&
    host
    .signing_installation_root(file.name, installation.checkpoint_kind)
    .restore_private_file_projection(original)
    is Ok(projection) else {
    return Err(CustodyLost)
  }
  Ok((public_key, projection, original))
}

///|
fn NativeLocalJournalCapture::observe_recorded_model_answer(
  self : Self,
  recorded : @host.ClientClosedModelCheckpointOriginal,
  authorization : NativeLocalModelAuthorizationOriginal,
  principal : String,
  connection : String,
  input : NativeLocalRegisteredModelAnswerInput,
  at : String,
  fund : (Int32, Int32, Int32) -> Result[Unit, NativeClientRunJournalIssue],
  archived_namespace~ : String? = None,
) -> Result[
  @host.ClientConfiguredCheckpointReply,
  NativeLocalRegisteredModelAnswerIssue,
] {
  let limits = native_checkpoint_limits()
  let choice = match input {
    SignRegisteredModelAnswer(signer, _) => ChooseLocalModelSigner(signer)
    ResolveSignedModelAnswer(resolution_wire, _) => {
      guard @checkpoint.read_checkpoint_resolution_proof_input(
          resolution_wire, limits,
        )
        is Ok(proof) else {
        return Err(RegisteredModelAnswerUnavailable)
      }
      VerifyModelReviewerProof(proof.actor, proof.key_id)
    }
  }
  let (installation, reviewer) = match
    self.select_registered_model_reviewer(
      authorization,
      recorded.checkpoint,
      principal,
      connection,
      choice,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let checkpoint = recorded.checkpoint
  guard checkpoint.verified_wire is Some(wire) else {
    if checkpoint.is_unapproved_cancellation() {
      return Err(RegisteredModelAnswerCancelled)
    }
    return Ok(@host.ExpiredCheckpointAnswer)
  }
  guard @checkpoint.inspect_stored_checkpoint_decision(wire, limits)
    is Ok(answer) &&
    answer.checkpoint_cid == checkpoint.artifact.checkpoint_cid &&
    checkpoint.resolution_cid == Some(answer.resolution_cid) &&
    @checkpoint.stored_checkpoint_decision_reviewer(wire, limits)
    is Ok(authority) &&
    authority.key_id == reviewer.reviewer.key_id &&
    authority.reviewer_id == reviewer.reviewer.reviewer_id &&
    @checkpoint.signed_resolution_from_verified(wire, limits)
    is Ok(reviewer_wire) &&
    @checkpoint.read_checkpoint_resolution_proof_input(reviewer_wire, limits)
    is Ok(reviewer_proof) &&
    @checkpoint.verified_resolution_attestation_preimage(wire, limits)
    is Ok(host_preimage) else {
    return Err(RegisteredModelAnswerUnavailable)
  }
  let invalid_proof = Ref(false)
  self
  .with_original_journal_queries((host, queries) => {
    if !reviewer.current() || !physical_equal(reviewer.host, host) {
      return Err(Journal(AuthorizationDenied))
    }
    let read_authority = match
      native_local_policy_authority_for(
        host,
        self.crypto,
        principal,
        connection,
        recorded.request,
        ReadRunMaterials,
        capture=Some(self),
        fresh_account=true,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Journal(issue))
    }
    let current = () => {
      read_authority.current_signing_for(host.journal, recorded.request) &&
      reviewer.current()
    }
    guard read_authority.current_material_for(host.journal, recorded.request)
      is Some(material) &&
      @host.client_local_adopted_current_account(material, host.database)
      is Ok(account) else {
      return Err(Journal(AuthorizationDenied))
    }
    let reviewer_policy = account.configuration_cid()
    guard host.session.settings.files
      .iter()
      .find_first(file => file.name == authorization.selection.issuer_file_name)
      is Some(issuer) &&
      self.selected_configuration_in_original_read(issuer.name) is Ok(body) &&
      body == issuer.body else {
      return Err(Journal(CustodyLost))
    }
    let issuer_wire = @utf8.decode(issuer.body) catch {
      _ => return Err(Journal(CustodyLost))
    }
    guard admit_native_local_credential_issuer_selection(issuer_wire)
      is Ok(selected_issuer) else {
      return Err(Journal(CustodyLost))
    }
    let access = queries.access()
    let reads = Some(access)
    let operations = queries.operation_access()
    queries.with_original_journal_snapshot(access, () => {
      if !current() {
        return Err(Journal(AuthorizationDenied))
      }
      let (actual, run_definition_cid) = match archived_namespace {
        Some(namespace_id) => {
          let scope = @host.client_request_authority_scope_cid(recorded.request)
          let id = recorded.checkpoint.artifact.checkpoint.checkpoint_id
          let original = match
            self.read_archived_checkpoint_answer_in_snapshot(
              host,
              queries,
              namespace_id,
              scope,
              id,
              answer.checkpoint_cid,
            ) {
            Ok(Some(ArchivedModelOriginal(value))) => value
            Ok(_) => return Err(Journal(CustodyLost))
            Err(issue) => return Err(issue)
          }
          guard @host.client_request_identity_relation(
              original.request,
              recorded.request,
            )
            is SameRequest &&
            original.checkpoint.artifact.checkpoint.run_definition_cid()
            is Some(run_definition_cid) else {
            return Err(Journal(CustodyLost))
          }
          (original.checkpoint, run_definition_cid)
        }
        None => {
          let live = match host.journal.retained(recorded.request, reads~) {
            Ok(Some(value)) => value
            Ok(None) => return Err(Journal(CustodyLost))
            Err(issue) => return Err(Journal(issue))
          }
          guard live.checkpoint is Some(actual) else {
            return Err(Journal(CustodyLost))
          }
          (actual, @publication.publication_contract_identity(live.definition))
        }
      }
      guard actual.artifact.checkpoint_cid == answer.checkpoint_cid &&
        actual.verified_wire == Some(wire) else {
        return Err(Journal(CustodyLost))
      }
      let external_reviewer = match input {
        SignRegisteredModelAnswer(_, _) => None
        ResolveSignedModelAnswer(_, _) =>
          match
            read_registered_reviewer_key_in_snapshot(
              host, installation, reviewer, reads,
            ) {
            Ok(value) => Some(value)
            Err(issue) => return Err(Journal(issue))
          }
      }
      let reply = match input {
        SignRegisteredModelAnswer(_, approved) =>
          if approved == (answer.decision == @checkpoint.Approved) {
            @host.RepeatAnswer(
              answer.decision,
              answer.checkpoint_cid,
              answer.resolution_cid,
            )
          } else {
            @host.ConflictingAnswer
          }
        ResolveSignedModelAnswer(resolution_wire, approval_wire) => {
          guard external_reviewer is Some(_) else {
            return Err(Journal(CustodyLost))
          }
          let attestation = match
            @host.prepare_client_configured_checkpoint_resolution(
              actual.artifact.checkpoint_cid,
              resolution_wire,
              approval_wire,
              at,
              current,
              limits,
              (bytes, nodes, depth) => fund(bytes, nodes, depth) is Ok(_),
              candidate_key => {
                if candidate_key == reviewer.reviewer.key_id {
                  Some({ registration: authority, policy_cid: reviewer_policy, })
                } else {
                  None
                }
              },
              id => {
                if id == actual.artifact.checkpoint.checkpoint_id {
                  Ok(
                    @host.ClosedModelResolutionOriginal(
                      recorded.request,
                      actual,
                    ),
                  )
                } else {
                  Err(NativeLocalAdoptionIssue::Journal(CustodyLost))
                }
              },
              _ => NativeLocalAdoptionIssue::Journal(AuthorizationDenied),
            ) {
            Ok(value) => value
            Err(issue) => return Err(issue)
          }
          guard attestation.verified(current, (key_id, preimage, signature) => {
              key_id == authority.key_id &&
              verify_local_checkpoint_reviewer_proof(
                self.crypto,
                reviewer.reviewer.public_key_pem,
                preimage,
                signature,
                invalid_proof,
              )
            })
            is Ok(value) &&
            value.closed_answer() is Some(reply) else {
            return Err(Journal(AuthorizationDenied))
          }
          reply
        }
      }
      let read_result = (operation, purpose, preimage, signed_wire) => {
        read_registered_model_signing_result_in_snapshot(
          host,
          recorded.request,
          run_definition_cid,
          actual.artifact,
          operation,
          purpose,
          preimage,
          signed_wire,
          issuer.content_cid,
          selected_issuer,
          operations~,
        ).map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
      }
      let host_scope = match
        read_result(
          "host/" + answer.checkpoint_cid,
          @credential.HostAttestation,
          host_preimage,
          wire,
        ) {
        Ok(scope) => scope
        Err(issue) => return Err(issue)
      }
      match external_reviewer {
        None => {
          let reviewer_scope = match
            read_result(
              "reviewer/" + answer.checkpoint_cid,
              @credential.ReviewerProof,
              reviewer_proof.preimage,
              reviewer_wire,
            ) {
            Ok(scope) => scope
            Err(issue) => return Err(issue)
          }
          guard reviewer_scope.key_id == reviewer.reviewer.key_id &&
            reviewer_scope.principal == principal &&
            reviewer_scope.subject == host_scope.subject &&
            reviewer_scope.key_public_key_cid != host_scope.key_public_key_cid else {
            return Err(Journal(CustodyLost))
          }
        }
        Some((key, _, _)) =>
          if key.cid() == host_scope.key_public_key_cid {
            return Err(Journal(CustodyLost))
          }
      }
      if !current() {
        return Err(Journal(AuthorizationDenied))
      }
      if external_reviewer is Some((_, projection, original)) &&
        !(projection.export_original() is Ok(live) && live == original) {
        return Err(Journal(CustodyLost))
      }
      match reply {
        @host.RepeatAnswer(_, _, _) => ()
        @host.ConflictingAnswer =>
          return Ok(
            @host.ClientConfiguredCheckpointReply::ConflictingCheckpointAnswer,
          )
        @host.ExpiredAnswer =>
          return Ok(
            @host.ClientConfiguredCheckpointReply::ExpiredCheckpointAnswer,
          )
      }
      let pending_resume = if archived_namespace is None &&
        actual.state.status == @publication.Resuming {
        Some((actual.artifact.checkpoint.checkpoint_id, run_definition_cid))
      } else {
        None
      }
      Ok(
        @host.DuplicateCheckpointAnswer(
          answer.decision,
          answer.checkpoint_cid,
          answer.resolution_cid,
          None,
          pending_resume,
          None,
        ),
      )
    })
  })
  .map_err(issue => {
    if invalid_proof.val &&
      issue is NativeLocalAdoptionIssue::Journal(AuthorizationDenied) {
      RegisteredModelAnswerInvalidProof
    } else {
      RegisteredModelAnswerOriginal(issue)
    }
  })
}

///|
/// Both recovery and a late answer retire the same authenticated Review
/// in the transaction that closes its original waiting Run.
fn stage_expired_model_review(
  host : NativeLocalHostConnection,
  capture : NativeLocalJournalCapture,
  store : @publication_store.Store,
  write : @sqlite.NativeStoreWrite,
  operations : NativeClientJournalOperationAccess,
  run : NativeClientRunRecord,
  checkpoint : NativeClientCheckpointRecord,
  at : String,
  fund : (Int32, Int32, Int32) -> Result[Unit, NativeClientRunJournalIssue],
  fund_task_read : (Int64) -> Result[Unit, NativeClientRunJournalIssue],
  current : () -> Bool,
  cancelled_source~ : @host.ClientCompletedModelSourceRetirement? = None,
) -> Result[Unit, NativeClientRunJournalIssue] {
  let artifact = checkpoint.artifact
  let limits = native_checkpoint_limits()
  let key = match native_content_evidence_key(host, operations.reads) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  let marker = match
    store.retire_expired_model_review_in_journal_write(
      write,
      artifact,
      capture.crypto,
      key,
      bytes => fund_task_read(bytes) is Ok(_),
      (continuation, review) => {
        @host.confirm_expired_client_model_review_original(
          checkpoint,
          continuation,
          review,
          limits,
          at,
          (bytes, nodes, depth) => fund(bytes, nodes, depth) is Ok(_),
          current,
          cancelled_source~,
        ).to_option()
      },
    ) {
    Ok(value) => value
    Err(issue) => return Err(PublicationObservation(issue))
  }
  match
    retire_proven_run_sources(
      capture,
      store,
      Some(write),
      run,
      () => Ok(key),
      current,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match apply_client_journal_mutation(host.database, marker, operations) {
    Ok(0L) => ()
    Ok(_) => return Err(CustodyLost)
    Err(issue) => return Err(Physical(issue))
  }
  Ok(())
}
