///|
pub(all) struct NativeSourceReadCredentialIssuer {
  database : @sqlite.Database
  library : @signature.Library
  authority : NativeCredentialAuthority
  sign : (Bytes) -> Result[String, @signature.NativeSignatureIssue]
}

///|
/// Both platforms borrow the existing checked key projection. Its returned
/// close observes the same unfinished signing attempt if the file could not
/// be returned, including when signing itself failed.
pub fn bind_native_source_read_original_key(
  database : @sqlite.Database,
  library : @signature.Library,
  authority : NativeCredentialAuthority,
  key : @filesystem.PrivateFileProjection,
) -> Result[
  (NativeSourceReadCredentialIssuer, () -> Bool),
  NativeCredentialResourceIssue,
] {
  let public_key = match
    library.ed25519_public_key_raw32(authority.public_key_pem) {
    Ok(value) => value
    Err(issue) => return Err(Signature(issue))
  }
  let pending : Ref[@signature.OriginalKeySigningAttempt?] = Ref(None)
  let close = () => {
    match pending.val {
      None => true
      Some(original) if original.close_checked() is Ok(_) => {
        pending.val = None
        true
      }
      Some(_) => false
    }
  }
  let issuer : NativeSourceReadCredentialIssuer = {
    database,
    library,
    authority,
    sign: preimage => {
      if pending.val is Some(_) {
        return Err(CleanupPending)
      }
      library
      .prepare_original_key_signing_attempt(key, public_key, preimage)
      .bind(attempt => {
        pending.val = Some(attempt)
        let signature = attempt.sign_once()
        if close() {
          signature
        } else {
          Err(CleanupPending)
        }
      })
    },
  }
  Ok((issuer, close))
}

///|
/// Keep the existing signed operation grant and use format. Exactly one grant
/// can be issued for an admitted Source dispatch, regardless of its pages.
pub fn NativeSourceReadCredentialIssuer::prepare(
  self : Self,
  scope : NativeCredentialScope,
  max_uses : Int32,
) -> Result[
  (
    @credential.RemoteCredentialGrant,
    () -> Result[Unit, NativeCredentialResourceIssue],
  ),
  NativeCredentialResourceIssue,
] {
  guard max_uses > 0 && self.authority.admit_new_grants else {
    return Err(AccessDenied)
  }
  let now = match
    observe_credential_journal_clock(
      self.database,
      @env.now().reinterpret_as_int64(),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard now >= 0L && now <= 9223372036853875807L else {
    return Err(TrustedClockRollback)
  }
  let authority = self.authority
  let pending = @credential.prepare_grant(
    authority.issuer_authority,
    scope.principal,
    scope.namespace_id,
    scope.environment,
    scope.site_key,
    scope.site_generation,
    scope.runtime_bundle_cid,
    scope.connector_registration,
    scope.connector_revision,
    scope.resource_origin,
    scope.operation,
    scope.run_invocation_cid,
    scope.task_attempt,
    scope.dispatch_request_cid,
    now + 900000L,
    max_uses,
  ).map_err(issue => Credential(issue))
  let signed = pending.bind(grant => {
    @credential.credential_grant_signature_preimage(grant)
    .map_err(issue => Credential(issue))
    .bind(preimage => (self.sign)(preimage).map_err(issue => Signature(issue)))
    .bind(signature => {
      @credential.prepare_credential_signature_envelope(
        grant,
        authority.key_id,
        signature,
      ).map_err(issue => Credential(issue))
    })
  })
  let envelope = match signed {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let grant = match
    admit_signed_native_credential_grant(self.library, envelope, [authority]) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let journal_scope = "credential-source-read-grants-v1"
  let key = scope.dispatch_request_cid
  let body = @utf8.encode(
    Json::array(
      Array::from_fixed_array(
        @credential.credential_signature_envelope_projection(envelope),
      ).map(value => Json::string(value)),
    ).stringify(),
  )
  let original = Ref(None)
  let retain = () => {
    if original.val is Some(revision) {
      return match self.database.read(journal_scope, key) {
        Ok(record) if record.revision == revision && record.body == body =>
          Ok(())
        Ok(_) => Err(Journal(@sqlite.Collision))
        Err(issue) => Err(Journal(issue))
      }
    }
    match self.database.insert(journal_scope, key, body) {
      Ok(revision) => {
        original.val = Some(revision)
        Ok(())
      }
      Err(@sqlite.Collision) => Err(UseAlreadyClaimed)
      Err(issue) => Err(Journal(issue))
    }
  }
  Ok((grant, retain))
}
