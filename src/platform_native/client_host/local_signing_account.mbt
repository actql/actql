///|
/// An adopted key configuration's current Account selection only. This is
/// not opaque private-key custody, a signing grant, Checkpoint authorization
/// or a credential claim. The same existing Host/Account Owners are used.
struct NativeLocalSigningAccountBinding {
  host : NativeLocalHostConnection
  capture : NativeLocalJournalCapture?
  crypto : @crypto.Library
  file : NativeLocalSelectedFile
  selection : @credential_resource.NativeLocalSigningKeySelection
  scope : String
  account_id : String
  account_configuration_cid : String
  reviewer : NativeLocalInstalledEffectReviewer?
  kind : @checkpoint.CheckpointKind
}

///|
pub(all) enum NativeLocalSigningAccountIssue {
  SigningUnavailable
  HostSignDenied
  SigningSelection(@credential_resource.NativeLocalSigningKeySelectionIssue)
}

///|
fn NativeLocalSigningAccountBinding::require_account_selection_current(
  self : NativeLocalSigningAccountBinding,
  account : @authorization.AdmittedAccountConfiguration,
) -> Result[Unit, NativeLocalSigningAccountIssue] {
  let (enabled, _, _, _, _, _, _, _) = @credential_resource.native_local_signing_key_selection_projection(
    self.selection,
  )
  // The scope was derived from this Host, Account CID and immutable selection
  // when the binding was created. Use the already observed Account for the role.
  guard enabled &&
    @credential_resource.native_local_signing_key_selection_allows_kind(
      self.selection,
      self.kind,
    ) &&
    account.account_id() == self.account_id &&
    account.configuration_cid() == self.account_configuration_cid &&
    self.host.session.selected_configuration(self.file.name) is Ok(bytes) &&
    bytes == self.file.body else {
    return Err(SigningUnavailable)
  }
  let allows = tuple => {
    @authorization.evaluate_account(account, tuple) is @authorization.Allow(_)
  }
  self.check_current_role(allows, reviewer => {
    reviewer.reviewer.enabled &&
    self.host.session.selected_configuration(reviewer.file) is Ok(body) &&
    body == reviewer.original_bytes &&
    allows({
      principal: reviewer.reviewer.principal,
      connection: reviewer.reviewer.connection,
      resource: "run",
      operation: "resolve",
    })
  })
}

///|
/// Re-evaluate the actual role-specific Account tuple. No cached Allow, Client
/// read scope, verification key or issuer decision is a signing permission.
/// This must additionally be combined with authenticated original key custody
/// and current Checkpoint/request/Run/preimage checks before a use can be claimed.
pub fn NativeLocalSigningAccountBinding::require_current_account(
  self : NativeLocalSigningAccountBinding,
) -> Result[Unit, NativeLocalSigningAccountIssue] {
  let account = match self.capture {
    None =>
      self.host.adopted_current_material().map(material => material.account)
    Some(original) => original.configuration_in_original_read()
  }
  account
  .map_err(_ => SigningUnavailable)
  .bind(account => self.require_account_selection_current(account))
}

///|
fn NativeLocalSigningAccountBinding::check_current_role(
  self : Self,
  allows : (@authorization.AccessTuple) -> Bool,
  reviewer_current : (NativeLocalInstalledEffectReviewer) -> Bool,
) -> Result[Unit, NativeLocalSigningAccountIssue] {
  let (_, purpose, principal, connection, resource, key_id, _, public_key_pem) = @credential_resource.native_local_signing_key_selection_projection(
    self.selection,
  )
  match purpose {
    @credential.ReviewerProof => {
      guard self.reviewer is Some(reviewer) &&
        reviewer.initial_original is None &&
        physical_equal(reviewer.host, self.host) &&
        (reviewer.checkpoint_kind == @checkpoint.ModelInvocation) ==
        (self.kind == @checkpoint.ModelInvocation) &&
        reviewer.reviewer.principal == principal &&
        reviewer.reviewer.connection == connection &&
        reviewer.reviewer.key_id == key_id &&
        reviewer.reviewer.public_key_pem == public_key_pem &&
        reviewer_current(reviewer) else {
        return Err(SigningUnavailable)
      }
    }
    @credential.HostAttestation =>
      if self.reviewer is Some(_) ||
        !allows({ principal, connection, resource, operation: "sign", }) {
        return Err(SigningUnavailable)
      }
  }
  Ok(())
}

///|
/// Explicit trusted installation assembly selects an already-adopted original
/// configuration. It does not inspect a private-key file, adopt a generation,
/// issue a grant or enable a signer. Default read-only Local has no selection.
/// The Reviewer registration is independent from the original Client caller.
pub fn NativeLocalHostConnection::acquire_signing_key_account(
  self : NativeLocalHostConnection,
  crypto : @crypto.Library,
  configuration_file : String,
  kind : @checkpoint.CheckpointKind,
  reviewer~ : NativeLocalInstalledEffectReviewer? = None,
  capture~ : NativeLocalJournalCapture? = None,
) -> Result[NativeLocalSigningAccountBinding, NativeLocalSigningAccountIssue] {
  if capture is Some(original) {
    guard original.original_host() is Some(host) && physical_equal(host, self) else {
      return Err(SigningUnavailable)
    }
  }
  let selected = name => {
    match capture {
      None => self.selected_configuration(name)
      Some(original) => original.selected_configuration_in_original_read(name)
    }
  }
  guard self.session.settings.files
    .iter()
    .find_first(file => file.name == configuration_file)
    is Some(file) &&
    selected(file.name) is Ok(bytes) &&
    bytes == file.body else {
    return Err(SigningUnavailable)
  }
  self
  .select_signing_key_account(
    crypto,
    file,
    kind,
    reviewer,
    (principal, connection) => {
      self.authority_scope_cid(principal, connection, crypto, capture~)
    },
    () => {
      match capture {
        None => self.configuration()
        Some(original) => original.configuration_in_original_read()
      }
    },
    capture~,
  )
  .bind(binding => binding.require_current_account().map(_ => binding))
}

///|
fn NativeLocalHostConnection::select_signing_key_account(
  self : Self,
  crypto : @crypto.Library,
  file : NativeLocalSelectedFile,
  kind : @checkpoint.CheckpointKind,
  reviewer : NativeLocalInstalledEffectReviewer?,
  read_scope : (String, String) -> Result[String, NativeLocalAdoptionIssue],
  read_configuration : () -> Result[
    @authorization.AdmittedAccountConfiguration,
    NativeLocalAdoptionIssue,
  ],
  capture~ : NativeLocalJournalCapture? = None,
) -> Result[NativeLocalSigningAccountBinding, NativeLocalSigningAccountIssue] {
  let wire = @utf8.decode(file.body) catch {
    _ => return Err(SigningUnavailable)
  }
  let selection = match
    @credential_resource.admit_native_local_signing_key_selection(wire) {
    Ok(value) => value
    Err(issue) => return Err(SigningSelection(issue))
  }
  let (_, _, principal, connection, _, _, _, _) = @credential_resource.native_local_signing_key_selection_projection(
    selection,
  )
  let (_, _, _, _, _, _, private_key_file, _) = @credential_resource.native_local_signing_key_selection_projection(
    selection,
  )
  if private_key_file == self.session.source_name ||
    self.session.settings.files.any(file => file.name == private_key_file) {
    return Err(SigningUnavailable)
  }
  let scope = match read_scope(principal, connection) {
    Ok(value) => value
    Err(_) => return Err(SigningUnavailable)
  }
  let configuration = match read_configuration() {
    Ok(value) => value
    Err(_) => return Err(SigningUnavailable)
  }
  Ok({
    host: self,
    capture,
    crypto,
    file,
    selection,
    scope,
    account_id: configuration.account_id(),
    account_configuration_cid: configuration.configuration_cid(),
    reviewer,
    kind,
  })
}
