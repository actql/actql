///|
// Identity checks only. The Signing subject's authenticated Submission identity
// is distinct from its logical request scope and from both signer/issuer scopes.
fn local_signing_grant_matches_request(
  grant : @credential.LocalSigningCredentialGrant,
  request : @host.ClientRequestIdentity,
) -> Bool {
  let scope = @credential.local_signing_credential_grant_scope(grant)
  scope.request_cid == @host.client_request_intent_cid(request) &&
  scope.request_scope_cid == @host.client_request_scope_cid(request) &&
  scope.submission_scope_cid == @host.client_request_caller_id(request)
}

///|
// Existing storage accounting remains per logical request. It does not rename
// the public Signing Submission identity or grant permission from a filename.
fn local_original_grant_reservation_scope(
  original : NativeLocalGrantOriginal,
) -> String {
  match original.grant {
    SigningGrant(_) => @host.client_request_scope_cid(original.request)
    _ => local_original_grant_facts(original.grant).submission_scope_cid
  }
}

///|
// Called inside the original journal transaction. Authenticate the original
// Submission/Run join through the existing decoder/epoch Owner, without
// turning its integrity result into a read, signing or new-start permission.
fn NativeLocalHostConnection::check_signing_grant_submission_locked(
  self : NativeLocalHostConnection,
  grant : @credential.LocalSigningCredentialGrant,
  request : @host.ClientRequestIdentity,
  expected_run : String?,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[Unit, NativeClientRunJournalIssue] {
  let scope = @credential.local_signing_credential_grant_scope(grant)
  if !local_signing_grant_matches_request(grant, request) ||
    scope.run_definition_cid != expected_run {
    return Err(CustodyLost)
  }
  // Keep this decoded Submission in its own phase; no large Run record escapes
  // alongside the later key/projection reads.
  let reference = {
    let row = match
      read_client_journal_value(
        self.database,
        "client_submitted_intents",
        scope.submission_scope_cid,
        reads,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Physical(issue))
    }
    let (decoded, record) = match
      self.journal.inspect_submitted_intent_row_with_record(
        {
          key: scope.submission_scope_cid,
          body: row.body,
          revision: row.revision,
        },
        reads~,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    match expected_run {
      Some(run) => {
        guard scope.checkpoint_kind != @checkpoint.RunScope &&
          decoded.run_admission is Some(admission) &&
          @host.client_request_identity_relation(admission.0, request)
          is @host.SameRequest &&
          admission.1 == run else {
          return Err(CustodyLost)
        }
      }
      None => {
        guard scope.checkpoint_kind == @checkpoint.RunScope &&
          scope.subject
          is @credential.RunScopeSigningSubject(
            prepare_attempt_id~,
            prepared_invocation_cid~,
          ) else {
          return Err(CustodyLost)
        }
        let saved = match
          self.journal.held_preparation_locked(
            record,
            scope.checkpoint_cid,
            reads,
          ) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        let gate = saved.artifact.checkpoint
        guard @host.client_request_identity_relation(saved.request, request)
          is @host.SameRequest &&
          gate.kind == @checkpoint.RunScope &&
          gate.checkpoint_id == scope.checkpoint_id &&
          gate.prepare_attempt_id() == Some(prepare_attempt_id) &&
          gate.required_artifact_cid == prepared_invocation_cid else {
          return Err(CustodyLost)
        }
      }
    }
    record.reference
  }
  // Only original epoch authentication is consumed here. Current read/purpose
  // authority is independently required by the eventual history endpoint.
  match
    self.journal.verify_submission_locked(
      self.epoch,
      reference,
      @host.client_request_authority_scope_cid(request),
      true,
      reads~,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  Ok(())
}

///|
fn NativeLocalHostConnection::check_signing_grant_original_locked(
  self : NativeLocalHostConnection,
  grant : @credential.LocalSigningCredentialGrant,
  request : @host.ClientRequestIdentity,
  expected_run : String,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[Unit, NativeClientRunJournalIssue] {
  self.check_registered_grant_locked(grant, request, Some(expected_run), reads~)
}

///|
fn NativeLocalHostConnection::check_registered_grant_locked(
  self : Self,
  grant : @credential.LocalSigningCredentialGrant,
  request : @host.ClientRequestIdentity,
  expected_run : String?,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[Unit, NativeClientRunJournalIssue] {
  let scope = @credential.local_signing_credential_grant_scope(grant)
  if expected_run is None && !registered_signing_scope_supported(scope) {
    return Err(CustodyLost)
  }
  match
    self.check_signing_grant_submission_locked(
      grant,
      request,
      expected_run,
      reads~,
    ) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let key_file = match
    self.session.settings.files
    .iter()
    .find_first(file => file.content_cid == scope.key_configuration_cid) {
    Some(value) => value
    None => return Err(CustodyLost)
  }
  let wire = @utf8.decode(key_file.body) catch { _ => return Err(CustodyLost) }
  let selected = match
    @credential_resource.admit_native_local_signing_key_selection(wire) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  let (_, purpose, principal, connection, _, key_id, _, _) = @credential_resource.native_local_signing_key_selection_projection(
    selected,
  )
  if purpose != scope.purpose ||
    principal != scope.principal ||
    key_id != scope.key_id ||
    !@credential_resource.native_local_signing_key_selection_allows_kind(
      selected,
      scope.checkpoint_kind,
    ) {
    return Err(CustodyLost)
  }
  guard self.authority_scope_cid(principal, connection, self.epoch.crypto)
    is Ok(current_scope) &&
    current_scope == scope.authority_scope_cid else {
    return Err(CustodyLost)
  }
  let row = match
    read_client_journal_value(
      self.database,
      "client_local_installation_originals",
      key_file.name,
      reads,
    ) {
    Ok(value) if value.revision == 0L => value
    Ok(_) => return Err(CustodyLost)
    Err(issue) => return Err(Physical(issue))
  }
  let payload = match
    read_local_installation_authenticated_payload(self, row.body) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  let (projection, public_key) = match
    read_local_signing_installation_record(self, key_file, payload) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  guard public_key is Some(public_key) &&
    public_key.cid() == scope.key_public_key_cid &&
    local_adoption_digest(self.epoch.crypto, projection) is Ok(generation) &&
    generation == scope.key_generation_cid else {
    return Err(CustodyLost)
  }
  // Only current projection metadata is read, never secret key bytes. Missing
  // old originals cannot be backfilled from a fresh stat or current PEM.
  self
  .signing_installation_root(key_file.name, scope.checkpoint_kind)
  .restore_private_file_projection(projection)
  .map(_ => ())
  .map_err(_ => CustodyLost)
}
