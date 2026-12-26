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
  effect_current_account~ : ((String) -> Bytes?)? = None,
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
    match effect_current_account {
      Some(account) => {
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
      None => value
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
  guard installed.matches_registration({
      principal: selected.principal_id,
      connection,
      reviewer_id: Some(reviewer.reviewer_id),
      key_id: Some(reviewer.key_id),
    }) &&
    @checkpoint.signed_resolution_from_verified(wire, limits) is Ok(signed) else {
    return Err(Journal(AuthorizationDenied))
  }
  let live = () => {
    current() &&
    installed.current() &&
    host_key.require_current() is Ok(_) &&
    current()
  }
  let registration = () => {
    installed.current_registration(self.crypto, selected, Some(self), () => {
      if live() {
        Some(scope)
      } else {
        None
      }
    })
  }
  guard registration() is Some(expected) else {
    return Err(Journal(AuthorizationDenied))
  }
  let authentication = match
    @effect_resolution.authenticate_native_effect_wrapper_reviewer(
      {
        crypto: self.crypto,
        current_site: live,
        read_current: (selection, key) => {
          if selected == selection && key == reviewer.key_id {
            registration()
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
  guard registration() == Some(expected) else {
    return Err(Journal(AuthorizationDenied))
  }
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
    current: () => registration() == Some(expected),
  })
}

///|
fn NativeLocalPreflightVerification::verified(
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
