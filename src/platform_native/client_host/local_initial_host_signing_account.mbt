///|
/// An explicit current Account selection for the original initialized Host
/// key. This view owns no key, grant or permission. Its resource is selected
/// by trusted installation assembly, never inferred from Client Read or Resolve.
struct NativeLocalInitialHostSigningAccount {
  original : NativeLocalInitialHostSigningOriginal
  installed : NativeLocalInstalledEffectReviewer?
  configuration : (String, Bytes)
  principal : String
  connection : String
  resource : String
  authority_scope_cid : String
}

///|
pub fn NativeLocalHostConnection::acquire_initial_host_signing_account(
  self : NativeLocalHostConnection,
  original : NativeLocalInitialHostSigningOriginal,
  installed : NativeLocalInstalledEffectReviewer,
  principal : String,
  connection : String,
  resource : String,
) -> Result[
  NativeLocalInitialHostSigningAccount,
  NativeLocalSigningAccountIssue,
] {
  guard physical_equal(self, installed.host) else {
    return Err(SigningUnavailable)
  }
  self.select_initial_host_signing_account(
    original,
    Some(installed),
    (installed.file, installed.original_bytes),
    principal,
    connection,
    resource,
  )
}

///|
fn NativeLocalHostConnection::select_initial_host_signing_account(
  self : Self,
  original : NativeLocalInitialHostSigningOriginal,
  installed : NativeLocalInstalledEffectReviewer?,
  configuration : (String, Bytes),
  principal : String,
  connection : String,
  resource : String,
) -> Result[
  NativeLocalInitialHostSigningAccount,
  NativeLocalSigningAccountIssue,
] {
  if principal.is_empty() ||
    principal.length() > 256 ||
    principal.contains("\u{0}") ||
    connection.is_empty() ||
    connection.length() > 256 ||
    connection.contains("\u{0}") ||
    resource.is_empty() ||
    resource.length() > 256 ||
    resource.contains("\u{0}") ||
    !physical_equal(self, original.reviewer.host) {
    return Err(SigningUnavailable)
  }
  if original.signing_subject is Some(subject) &&
    subject != (principal, connection, resource) {
    return Err(SigningUnavailable)
  }
  let authority_scope_cid = match
    original.reviewer.authority_scope_cid(principal, connection) {
    Ok(value) => value
    Err(_) => return Err(SigningUnavailable)
  }
  let account : NativeLocalInitialHostSigningAccount = {
    original,
    installed,
    configuration,
    principal,
    connection,
    resource,
    authority_scope_cid,
  }
  account.require_current_account().map(_ => account)
}

///|
/// Role-specific actual Sign authorization, surrounded by the same physical
/// original/configuration checks. Read and Resolve do not substitute for it.
pub fn NativeLocalInitialHostSigningAccount::require_current_account(
  self : NativeLocalInitialHostSigningAccount,
) -> Result[Unit, NativeLocalSigningAccountIssue] {
  guard self.signing_original_current() else { return Err(SigningUnavailable) }
  let decision = self.original.reviewer.authorize({
    principal: self.principal,
    connection: self.connection,
    resource: self.resource,
    operation: "sign",
  })
  // A denial belongs to this operation only while the selected original and
  // its Account scope are still the same on both sides of the decision.
  guard self.signing_original_current() else { return Err(SigningUnavailable) }
  match decision {
    Ok(@authorization.Allow(_)) => Ok(())
    Ok(@authorization.Deny(Explicit(_))) => Err(HostSignDenied)
    _ => Err(SigningUnavailable)
  }
}

///|
fn NativeLocalInitialHostSigningAccount::signing_original_current(
  self : Self,
) -> Bool {
  self.configuration_current() &&
  self.original.require_current() is Ok(_) &&
  self.original.reviewer.authority_scope_cid(self.principal, self.connection)
  is Ok(scope) &&
  scope == self.authority_scope_cid
}

///|
fn NativeLocalInitialHostSigningAccount::configuration_current(
  self : Self,
) -> Bool {
  match self.installed {
    Some(installed) =>
      installed.initial_original is Some(reviewer) &&
      reviewer.control_body == self.original.reviewer.control_body &&
      reviewer.exported == self.original.reviewer.exported &&
      installed.current()
    None =>
      self.original.reviewer.selected_configuration(self.configuration.0)
      is Ok(bytes) &&
      bytes == self.configuration.1
  }
}

///|
fn NativeLocalHostConnection::restore_initial_host_account_for_configured_answer(
  self : Self,
  capture : NativeLocalJournalCapture,
  configuration_file : String,
  registered : NativeLocalInstalledEffectReviewer,
  checkpoint_kind : @checkpoint.CheckpointKind,
) -> Result[
  NativeLocalInitialHostSigningAccount,
  NativeLocalSigningAccountIssue,
] {
  // The stored reviewer binding represents both Effect checkpoints. The
  // operator's allowed kinds must be compared with the actual checkpoint.
  let operator_kind = if checkpoint_kind
    is (@checkpoint.EffectSet | @checkpoint.ReadAccess) {
    checkpoint_kind
  } else {
    registered.checkpoint_kind
  }
  guard self.restore_initial_signing_original(capture=Some(capture))
    is Ok(reviewer) &&
    self.restore_initial_host_signing_original(reviewer_original=Some(reviewer))
    is Ok(original) &&
    original.signing_subject is Some((principal, connection, resource)) &&
    reviewer.selected_configuration(configuration_file) is Ok(bytes) &&
    physical_equal(self, registered.host) &&
    registered.initial_original is None &&
    (
      initial_reviewer_host_configuration(bytes) ||
      (
        registered.operator_effect_selection(operator_kind, None) is Some(_) &&
        registered.current()
      )
    ) else {
    return Err(SigningUnavailable)
  }
  self.select_initial_host_signing_account(
    original,
    None,
    (configuration_file, bytes),
    principal,
    connection,
    resource,
  )
}

///|
fn NativeLocalInitialHostSigningAccount::require_signing_scope(
  self : NativeLocalInitialHostSigningAccount,
  scope : @credential.LocalSigningCredentialScope,
) -> Result[Unit, NativeClientRunJournalIssue] {
  match self.require_current_account() {
    Err(_) => return Err(AuthorizationDenied)
    Ok(_) => ()
  }
  self.require_signing_scope_after_current(scope)
}

///|
// Private continuation of this SAME account observation. The caller may share
// it only across noncallback subject/field comparisons, never a TX or IO cut.
fn NativeLocalInitialHostSigningAccount::require_signing_scope_after_current(
  self : NativeLocalInitialHostSigningAccount,
  scope : @credential.LocalSigningCredentialScope,
) -> Result[Unit, NativeClientRunJournalIssue] {
  let host = self.original.reviewer.host
  guard scope.purpose == @credential.HostAttestation &&
    initial_checkpoint_subject(scope) &&
    scope.principal == self.principal &&
    scope.authority_scope_cid == self.authority_scope_cid &&
    scope.account_id == host.session.configuration.account_id() &&
    scope.account_configuration_cid ==
    host.session.configuration.configuration_cid() &&
    scope.host_adoption_cid == host.adoption_cid &&
    local_adoption_digest(
      host.epoch.crypto,
      self.original.reviewer.control_body,
    )
    is Ok(configuration) &&
    scope.key_configuration_cid == configuration &&
    local_adoption_digest(host.epoch.crypto, self.original.exported)
    is Ok(generation) &&
    scope.key_generation_cid == generation &&
    scope.key_id == self.original.public_key.cid() &&
    scope.key_public_key_cid == self.original.public_key.cid() else {
    return Err(ChangedIntent)
  }
  Ok(())
}

///|
// Private issue arithmetic/authenticated DATA only. Actual paired/current
// fences, full preparation append and its confirmed TX precede any use claim.
fn local_initial_host_signing_grant_original_locked(
  account : NativeLocalInitialHostSigningAccount,
  request : @host.ClientRequestIdentity,
  scope : @credential.LocalSigningCredentialScope,
  operation_id : String,
  sampled_at : Int64,
  earlier_valid_until : Int64?,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[NativeLocalGrantOriginal, NativeClientRunJournalIssue] {
  match account.require_signing_scope(scope) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let key = account.original
  let host = key.reviewer.host
  let issue = match
    key.reviewer.policy.prepare_first_issue(sampled_at, earlier_valid_until) {
    Ok(value) => value
    Err(_) => return Err(AuthorizationDenied)
  }
  let grant = match
    @credential.prepare_local_signing_credential_grant(
      key.reviewer.issuer,
      scope,
      issue.expires_at(),
      key.reviewer.policy.max_uses(),
    ) {
    Ok(value) => value
    Err(_) => return Err(Encoding)
  }
  let original = match
    local_owned_grant_original(
      host.epoch.crypto,
      operation_id,
      request,
      scope.key_configuration_cid,
      SigningGrant(grant),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let configuration = match
    key.reviewer.selected_configuration_cid_after_current(
      account.configuration.0,
      account.configuration.1,
    ) {
    Ok(value) => value
    Err(_) => return Err(Encoding)
  }
  let payload = match
    local_initial_signing_issue_payload(
      original,
      host.session.intent_cid,
      key.reviewer.policy.cid(),
      {
        sampled_at,
        earlier_valid_until,
        host_configuration_file: account.configuration.0,
        host_configuration_cid: configuration,
        connection: account.connection,
        signing_resource: Some(account.resource),
      },
    ) {
    Ok(value) if value.length() <= 2048 => value
    Ok(_) => return Err(CapacityExceeded)
    Err(issue) => return Err(issue)
  }
  let packet = match
    local_installation_packet_in_transaction(
      host.database,
      host.epoch.crypto,
      payload,
    ) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  guard initial_checkpoint_subject(scope) else { return Err(CustodyLost) }
  let retained = { ..original, initial_issue: Some(packet), }
  host
  .check_initial_host_attestation_grant_original_locked(
    retained,
    scope.run_definition_cid,
    capture=key.reviewer.original_read.map(value => value.0),
    reads~,
  )
  .map(_ => retained)
}

///|
/// Restore only the actor tuple authenticated by this same original initial
/// installation. Missing legacy metadata never discovers or installs a role.
/// The existing Account Sign and physical/key/current checks still decide use.
pub fn NativeLocalHostConnection::restore_initial_host_signing_account(
  self : NativeLocalHostConnection,
  installed : NativeLocalInstalledEffectReviewer,
) -> Result[
  NativeLocalInitialHostSigningAccount,
  NativeLocalSigningAccountIssue,
] {
  let reviewer_original = match installed.initial_original {
    Some(original) =>
      if original.original_read is Some(_) {
        Some(original)
      } else {
        None
      }
    None => None
  }
  let original = match
    self.restore_initial_host_signing_original(reviewer_original~) {
    Ok(value) => value
    Err(_) => return Err(SigningUnavailable)
  }
  guard original.signing_subject is Some((principal, connection, resource)) else {
    return Err(SigningUnavailable)
  }
  self.acquire_initial_host_signing_account(
    original, installed, principal, connection, resource,
  )
}
