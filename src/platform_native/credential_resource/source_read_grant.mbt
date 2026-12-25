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
struct NativeSourceReadGrant {
  database : @sqlite.Database
  grant : @credential.RemoteCredentialGrant
  key : String
  body : Bytes
  attempts : Map[String, @io.Method?]
  mut revision : Int64?
  mut returned : Bool
}

///|
pub fn NativeSourceReadGrant::grant(
  self : Self,
) -> @credential.RemoteCredentialGrant {
  self.grant
}

///|
/// Keep the existing signed operation grant and use format. Exactly one grant
/// can be issued for an admitted Source dispatch, regardless of its pages.
pub fn NativeSourceReadCredentialIssuer::prepare(
  self : Self,
  scope : NativeCredentialScope,
  max_uses : Int32,
) -> Result[NativeSourceReadGrant, NativeCredentialResourceIssue] {
  let (grant, envelope) = match self.sign_operation_grant(scope, max_uses) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let body = @utf8.encode(
    Json::array(
      Array::from_fixed_array(
        @credential.credential_signature_envelope_projection(envelope),
      ).map(value => Json::string(value)),
    ).stringify(),
  )
  Ok({
    database: self.database,
    grant,
    key: scope.dispatch_request_cid,
    body,
    attempts: Map([]),
    revision: None,
    returned: false,
  })
}

///|
fn NativeSourceReadCredentialIssuer::sign_operation_grant(
  self : Self,
  scope : NativeCredentialScope,
  max_uses : Int32,
  valid_until~ : Int64? = None,
) -> Result[
  (
    @credential.RemoteCredentialGrant,
    @credential.RemoteCredentialSignatureEnvelope,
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
  let expires = now + 900000L
  let expires = valid_until
    .map(limit => Int64::min(expires, limit))
    .unwrap_or(expires)
  guard expires > now else { return Err(AccessDenied) }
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
    expires,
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
  admit_signed_native_credential_grant(self.library, envelope, [authority]).map(grant => {
      (grant, envelope)
    },
  )
}

///|
const SOURCE_READ_GRANTS = "credential-source-read-grants-v1"

///|
/// Lend the grant to a credential use before its ordinal is claimed. Keep
/// the actual use key since interleaved operations share the reader's ordinal.
pub fn NativeSourceReadGrant::retain_for_use(
  self : Self,
  use_id : String,
  verb~ : @http.NativeHttpMethod? = None,
) -> Result[Unit, NativeCredentialResourceIssue] {
  guard !self.returned else { return Err(AccessDenied) }
  let use_verb = match verb {
    None => None
    Some(@http.Get) => Some(@io.Get)
    Some(@http.Post) => Some(@io.Post)
    Some(_) => return Err(AccessDenied)
  }
  if self.attempts.get(use_id) is Some(original) &&
    original.map(value => value.name()) != use_verb.map(value => value.name()) {
    return Err(AccessDenied)
  }
  if self.revision is Some(revision) {
    match self.database.read(SOURCE_READ_GRANTS, self.key) {
      Ok(record) if record.revision == revision && record.body == self.body =>
        ()
      Ok(_) => return Err(Journal(@sqlite.Collision))
      Err(issue) => return Err(Journal(issue))
    }
  } else {
    match self.database.insert(SOURCE_READ_GRANTS, self.key, self.body) {
      Ok(revision) => self.revision = Some(revision)
      Err(@sqlite.Collision) => return Err(UseAlreadyClaimed)
      Err(issue) => return Err(Journal(issue))
    }
  }
  self.attempts[use_id] = use_verb
  Ok(())
}

///|
/// Select the returned physical reader's own grant. The Host lends this token
/// only to the terminal Write of the same Run, after the reader has returned.
struct NativeReturnedSourceReadGrant {
  original : NativeSourceReadGrant
  verb : @io.Method
}

///|
pub fn NativeSourceReadGrant::returned(
  self : Self,
  request_verb : @http.NativeHttpMethod,
) -> NativeReturnedSourceReadGrant? {
  self.returned = true
  guard self.revision is Some(_) else { return None }
  match request_verb {
    @http.Get => Some({ original: self, verb: @io.Get, })
    @http.Post => Some({ original: self, verb: @io.Post, })
    _ => None
  }
}

///|
/// A loan of the Run's original active terminal Write. A refused removal
/// propagates so the same transaction rolls back any earlier removals.
pub(all) struct NativeSourceReadRetirementAccess {
  database : @sqlite.Database
  read : (String, String) -> Result[
    @sqlite.NativeJournalValue,
    @sqlite.NativeSqliteIssue,
  ]
  lookup_claim : (String, String) -> Result[Int64?, @sqlite.NativeSqliteIssue]
  remove_exact : (String, String, Int64, Bytes) -> Result[
    Unit,
    @sqlite.NativeSqliteIssue,
  ]
}

///|
pub fn NativeReturnedSourceReadGrant::retire_in_terminal_write(
  self : Self,
  access : NativeSourceReadRetirementAccess,
) -> Result[Unit, @sqlite.NativeSqliteIssue] {
  let original = self.original
  guard physical_equal(original.database, access.database) else {
    return Err(@sqlite.Collision)
  }
  guard original.revision is Some(revision) else { return Ok(()) }
  match (access.read)(SOURCE_READ_GRANTS, original.key) {
    Ok(row) if row.revision == revision && row.body == original.body => ()
    Ok(_) | Err(@sqlite.NotFound) => return Ok(())
    Err(issue) => return Err(issue)
  }
  let grant_cid = @credential.credential_grant_cid(original.grant)
  let uses = use_scope(grant_cid)
  let outcomes = outcome_scope(grant_cid)
  let mut all_confirmed = true
  for key, use_verb in original.attempts {
    match
      self.retire_use(
        access,
        uses,
        outcomes,
        key,
        use_verb.unwrap_or(self.verb),
      ) {
      Ok(confirmed) => all_confirmed = all_confirmed && confirmed
      Err(issue) => return Err(issue)
    }
  }
  if all_confirmed {
    // The ordinal is the durable consumed-use fence for the signed grant.
    // Removing a response does not make its claimed use or allowance reusable.
    (access.remove_exact)(
      SOURCE_READ_GRANTS,
      original.key,
      revision,
      original.body,
    )
  } else {
    Ok(())
  }
}

///|
fn NativeReturnedSourceReadGrant::retire_use(
  self : Self,
  access : NativeSourceReadRetirementAccess,
  uses : String,
  outcomes : String,
  key : String,
  verb : @io.Method,
) -> Result[Bool, @sqlite.NativeSqliteIssue] {
  let claim = match (access.lookup_claim)(uses, key) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let used = match (access.read)(uses, key) {
    Ok(value) => Some(value)
    Err(@sqlite.NotFound) => None
    Err(issue) => return Err(issue)
  }
  let outcome = match (access.read)(outcomes, key) {
    Ok(value) => Some(value)
    Err(@sqlite.NotFound) => None
    Err(issue) => return Err(issue)
  }
  match (claim, used, outcome) {
    (None, None, None) => Ok(true)
    (Some(ordinal), Some(used), Some(outcome)) if used.revision == 0L &&
      outcome.revision == 0L &&
      admit_owned_credential_use_record(
        RemoteGrant(self.original.grant),
        key,
        used,
      )
      is Ok(value) &&
      owned_credential_use_matches_ordinal(value, ordinal) &&
      is_terminal_source_read_outcome(verb, outcome.body) =>
      (access.remove_exact)(outcomes, key, outcome.revision, outcome.body)
      .bind(_ => (access.remove_exact)(uses, key, used.revision, used.body))
      .map(_ => true)
    _ => Ok(false)
  }
}

///|
fn is_terminal_source_read_outcome(verb : @io.Method, body : Bytes) -> Bool {
  if body == b"failed\n" {
    return true
  }
  let text = @utf8.decode(body) catch { _ => return false }
  guard first_newline(text) is Some(index) else { return false }
  let name = text.unsafe_substring(start=0, end=index)
  let status_text = text.unsafe_substring(start=index + 1, end=text.length())
  guard parse_positive_int(status_text) is Some(status) &&
    status_text == status.to_string() &&
    status >= 100 &&
    status <= 599 else {
    return false
  }
  match @io.classify_credential_http_outcome(verb, Received(status)) {
    Succeeded(_) => name == "succeeded"
    Failed(_) => name == "failed"
    _ => false
  }
}
