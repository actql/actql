///|
/// Credentials are selected only from the adopted installation. The
/// authentication is consumed on the same read, never stored as a permit.
priv struct NativeLocalPreflightVerification {
  crypto : @crypto.Library
  artifact : @checkpoint.SealedCheckpoint
  approval_scope_cid : String
  resolution : String
  wire : String
  authentication : @checkpoint.HostAuthentication
  reviewer : @checkpoint.ReviewerAuthority
  host : @effect_resolution.NativeEffectHostAuthority
  current : () -> Bool
}

///|
/// Admission, replay and later Effect application agree on the exact stored
/// decision and acquisition. Only a present and matching approval can lend
/// these materials to the signature verifier or original claim transaction.
fn NativeLocalJournalCapture::authenticate_read_approval(
  self : Self,
  request : @host.ClientRequestIdentity,
  review : @host.ClientEffectReadReview,
  connection : String,
  account : @authorization.AdmittedAccountConfiguration,
  record : NativeClientCheckpointRecord,
  read_scope_cid : String,
  at : String,
  current : () -> Bool,
  answer_origin~ : NativeLocalCheckpointAnswerOrigin,
) -> Result[
  (NativeLocalPreflightVerification, @host.ClientEffectReadPermit),
  NativeLocalAdoptionIssue,
] {
  guard record.effect_authorization is Some({ authorities: [reviewer], .. }) &&
    record.verified_wire is Some(wire) &&
    record.resolution_cid is Some(resolution) &&
    record.resume_intent_id is Some(_) &&
    review.scope_cid == read_scope_cid &&
    review.context_cid == @host.client_request_authority_scope_cid(request) &&
    review.restore_permit(account, reviewer, record, at) is Ok(permit) else {
    return Err(Journal(AuthorizationDenied))
  }
  self
  .preflight_verification(
    review.tuple.principal,
    connection,
    request,
    record.artifact,
    read_scope_cid,
    resolution,
    wire,
    reviewer,
    current,
    answer_origin~,
  )
  .map(verification => (verification, permit))
}

///|
/// Reopen the same two roles under the current account and verify the
/// reviewer proof embedded in the saved Host wrapper before any resume.
fn NativeLocalJournalCapture::preflight_verification(
  self : Self,
  principal : String,
  connection : String,
  request : @host.ClientRequestIdentity,
  artifact : @checkpoint.SealedCheckpoint,
  approval_scope_cid : String,
  resolution : String,
  wire : String,
  reviewer : @checkpoint.ReviewerAuthority,
  current : () -> Bool,
  answer_origin~ : NativeLocalCheckpointAnswerOrigin,
) -> Result[NativeLocalPreflightVerification, NativeLocalAdoptionIssue] {
  let limits = native_checkpoint_limits()
  guard current() &&
    self.original_host() is Some(host) &&
    self.retained_operator_settings() is Some((settings, _, _)) &&
    @scalar.admit_utf8_length(wire, limits.max_wire_bytes) is Ok(bytes) &&
    bytes > 0 else {
    return Err(Journal(AuthorizationDenied))
  }
  match
    self.prepare_model_entry_construction(
      Some(bytes),
      nodes=bytes.min(limits.max_nodes),
      depth=limits.max_depth,
      additional_controls=Some({
        record_headers: 43L,
        reference_slots: 137L,
        scalar_words: 60L,
        owned_utf16_units: 940L + bytes.to_int64(),
        owned_wire_bytes: 0L,
      }),
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let initial = match
    host.restore_initial_signing_original(capture=Some(self)) {
    Ok(original) => original
    Err(issue) => return Err(issue)
  }
  let host_key = match
    host.restore_initial_host_signing_original(reviewer_original=Some(initial)) {
    Ok(original) => original
    Err(issue) => return Err(issue)
  }
  let scope = @host.client_request_authority_scope_cid(request)
  let installed = if settings.reviewer_file is Some(file) {
    guard self.selected_configuration_in_original_read(file) is Ok(bytes) &&
      host.selected_checkpoint_reviewer(artifact.checkpoint.kind, file, bytes)
      is Ok(value) else {
      return Err(Journal(AuthorizationDenied))
    }
    match answer_origin {
      ConfiguredHttpsCheckpointAnswer(_, account, _) => {
        let actor = value.reviewer.principal
        guard self.configured_effect_answer_reviewer(
            actor,
            () => account(actor),
            scope,
          )
          is Ok(current) &&
          current.reviewer == value.reviewer else {
          return Err(Journal(AuthorizationDenied))
        }
        current
      }
      AdoptedLocalCheckpointAnswer => value
    }
  } else {
    guard host.install_initial_effect_reviewer(
        initial, principal, connection, "host.json",
      )
      is Ok(installed) else {
      return Err(Journal(AuthorizationDenied))
    }
    installed
  }
  let selected : @effect_resolution.NativeEffectReviewerSelection = {
    principal_id: installed.reviewer.principal,
    checkpoint_cid: artifact.checkpoint_cid,
  }
  guard (
      artifact.checkpoint.kind != @checkpoint.ReadAccess ||
      !host.uses_operator_signers() ||
      installed.operator_effect_selection(@checkpoint.ReadAccess, None)
      is Some(_)
    ) &&
    installed.matches_registration({
      principal: selected.principal_id,
      connection,
      reviewer_id: Some(reviewer.reviewer_id),
      key_id: Some(reviewer.key_id),
    }) &&
    @checkpoint.signed_resolution_from_verified(wire, limits) is Ok(signed) else {
    return Err(Journal(AuthorizationDenied))
  }
  // The original control and Host key were authenticated by restoration.
  // Keep one registration for this approval, and fence the exact same
  // public subject and Account on each physical use.
  guard installed.current() &&
    installed.current_registration(self.crypto, selected, Some(self), () => {
      if current() {
        Some(scope)
      } else {
        None
      }
    })
    is Some(expected) &&
    self.read_material is Some(material) else {
    return Err(Journal(AuthorizationDenied))
  }
  let observed = Ref(material)
  let control = initial.control_body
  let live = () => {
    current() &&
    installed.preflight_current(self, expected, observed, control) &&
    current()
  }
  let authentication = match
    @effect_resolution.authenticate_native_effect_wrapper_reviewer(
      {
        crypto: self.crypto,
        current_site: live,
        read_current: (selection, key) => {
          if selected == selection && key == reviewer.key_id && live() {
            Some(expected)
          } else {
            None
          }
        },
      },
      selected,
      wire,
      signed,
      limits,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Journal(Checkpoint(Signature(issue))))
  }
  guard live() else { return Err(Journal(AuthorizationDenied)) }
  Ok({
    crypto: self.crypto,
    artifact,
    approval_scope_cid,
    wire,
    resolution,
    reviewer,
    authentication,
    host: {
      key_id: host_key.public_key.cid(),
      public_key_pem: host_key.public_key_pem,
    },
    current: live,
  })
}

///|
fn NativeLocalPreflightVerification::verified_resolution(
  self : Self,
) -> Result[@checkpoint.VerifiedResolution, NativeLocalAdoptionIssue] {
  let verified = match
    @effect_resolution.admit_native_effect_resolution(
      self.crypto,
      self.artifact,
      self.wire,
      self.authentication,
      [self.reviewer],
      [self.host],
      self.current,
      native_checkpoint_limits(),
      preflight_scope=Some(self.approval_scope_cid),
    ) {
    Ok(value) => value
    Err(issue) => return Err(Journal(Checkpoint(Signature(issue))))
  }
  guard verified.resolution_cid == self.resolution &&
    verified.checkpoint_cid == self.artifact.checkpoint_cid else {
    return Err(Journal(CustodyLost))
  }
  Ok(verified)
}

///|
fn NativeLocalPreflightVerification::verify_approval(
  self : Self,
  intent : String?,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  let verified = match self.verified_resolution() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard intent is Some(_) &&
    verified.resume_intent_id == intent &&
    verified.decision == @checkpoint.Approved else {
    return Err(Journal(CustodyLost))
  }
  Ok(())
}

///|
/// Recheck the same installation's revocation and Account fences. A Model
/// wait may have returned the Read. On re-entry compare the authenticated
/// control bytes once before using the new Read's admitted material.
fn NativeLocalInstalledEffectReviewer::preflight_current(
  self : Self,
  capture : NativeLocalJournalCapture,
  registration : @effect_resolution.NativeEffectReviewerRegistration,
  observed : Ref[NativeLocalAdoptionMaterial],
  control : Bytes,
) -> Bool {
  guard self.reviewer.enabled &&
    capture.selected_configuration_in_original_read(self.file) is Ok(bytes) &&
    bytes == self.original_bytes else {
    return false
  }
  let tuple : @authorization.AccessTuple = {
    principal: self.reviewer.principal,
    connection: self.reviewer.connection,
    resource: "run",
    operation: "resolve",
  }
  if self.https_account is Some((owner, scope, account)) {
    guard physical_equal(owner, capture) &&
      scope == registration.approval_authority_scope_cid &&
      account() is Some(wire) &&
      capture.configured_https_account_in_original_read(self.host, wire)
      is Ok(live) &&
      capture.evaluate_read_account(live, tuple) is @authorization.Allow(_) else {
      return false
    }
  }
  capture.with_current_adoption_material_in_original_read((
    host,
    material,
    operations,
  ) => {
    guard physical_equal(host, self.host) &&
      material.account.configuration_cid() == registration.policy_cid &&
      capture.operation_account(host, material, tuple)
      is Ok(@authorization.Allow(_)) &&
      host.epoch.crypto.require_current() is Ok(_) else {
      return Err(Journal(AuthorizationDenied))
    }
    if !physical_equal(observed.val, material) {
      guard (operations.reads.read_bounded)(
          "client_local_installation_custody",
          "host",
          control.length().to_int64(),
        )
        is Ok(row) &&
        row.revision == 0L &&
        row.body == control &&
        capture.operation_scope(
          host,
          material,
          tuple.principal,
          tuple.connection,
        )
        is Ok(context) &&
        context == registration.authority_context_cid else {
        return Err(CustodyLost)
      }
      observed.val = material
    }
    Ok(())
  })
  is Ok(_)
}
