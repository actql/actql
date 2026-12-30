///|
// A CLI selector is a Host name. An SDK proof already names the registered
// actor and key. Neither supplies a new Reviewer, scope or key original.
fn operator_signer_selection(
  configuration : @host.ClientHostSignerConfiguration,
  name : String?,
  principal : String,
  key_id : String,
  kind : @checkpoint.CheckpointKind,
) -> @host.ClientHostSignerSelection? {
  let mut selected = None
  for index in 0..<configuration.signer_count() {
    guard configuration.signer_at(index) is Some(candidate) else { return None }
    if (name is Some(expected) && expected != candidate.name()) ||
      candidate.principal() != principal ||
      candidate.key_id() != key_id ||
      !candidate.allows_kind(kind) {
      continue
    }
    guard selected is None else { return None }
    selected = Some(candidate)
  }
  selected
}

///|
fn NativeLocalHostConnection::matches_registered_model_reviewer(
  self : Self,
  installation : NativeLocalSigningInstallationSelection,
  installed : NativeLocalInstalledEffectReviewer,
  choice : NativeLocalRegisteredModelReviewerChoice,
) -> Bool {
  let reviewer = installed.reviewer
  guard self.session.settings.execution_site_host is Ok(configuration) else {
    return false
  }
  // Supplied proof must name this adopted Reviewer. The operator's named PEM
  // selector applies when this Host needs to produce the Reviewer proof.
  let signer = match choice {
    VerifyModelReviewerProof(actor, key_id) =>
      return actor == reviewer.reviewer_id && key_id == reviewer.key_id
    ChooseLocalModelSigner(name) => name
  }
  guard configuration is Some(configuration) &&
    configuration.has_explicit_signers() else {
    return signer is None || signer == Some(reviewer.reviewer_id)
  }
  guard operator_signer_selection(
      configuration,
      signer,
      reviewer.principal,
      reviewer.key_id,
      @checkpoint.ModelInvocation,
    )
    is Some(selected) &&
    registered_project_installation_file(selected.private_key_file())
    is Some(private_file) &&
    registered_project_installation_file(selected.public_key_file())
    is Some(public_file) &&
    private_file != public_file else {
    return false
  }
  let root = match self.session.settings.operator_host {
    Some(original) => original.root
    None => self.session.source_root
  }
  // Compare the Host's references to the authenticated installation record.
  // The established signing flow still restores and consumes its own key.
  guard read_registered_reviewer_key_in_snapshot(
      self,
      installation,
      installed,
      None,
    )
    is Ok((_, _, projection)) &&
    @filesystem.private_file_projection_name_matches(projection, private_file) &&
    root.restore_private_file_projection(projection) is Ok(_) else {
    return false
  }
  let pem = @utf8.encode(reviewer.public_key_pem)
  local_adoption_read(root, public_file, pem.length().to_int64())
  is Ok((body, _)) &&
  body == pem
}

///|
fn NativeLocalHostConnection::uses_operator_signers(self : Self) -> Bool {
  match self.session.settings.execution_site_host {
    Ok(Some(config)) => config.has_explicit_signers()
    Ok(None) => false
    Err(_) => true
  }
}

///|
// A signed SDK answer brings only a proof. Its registration and public
// verification material must still belong to this adopted Host and kind.
fn NativeLocalInstalledEffectReviewer::operator_effect_selection(
  self : Self,
  kind : @checkpoint.CheckpointKind,
  name : String?,
) -> @host.ClientHostSignerSelection? {
  let settings = self.host.session.settings
  guard kind is (@checkpoint.EffectSet | @checkpoint.ReadAccess) &&
    self.initial_original is None &&
    settings.execution_site_host is Ok(Some(config)) else {
    return None
  }
  let root = match settings.operator_host {
    Some(original) => original.root
    None => self.host.session.source_root
  }
  operator_answer_selection(
    config,
    root,
    name,
    self.reviewer.principal,
    self.reviewer.key_id,
    self.reviewer.public_key_pem,
    kind,
  )
}

///|
fn NativeLocalInstalledEffectReviewer::effect_answer_kind_current(
  self : Self,
  kind : @checkpoint.CheckpointKind,
) -> Bool {
  !self.host.uses_operator_signers() ||
  self.operator_effect_selection(kind, None) is Some(_)
}

///|
fn operator_answer_selection(
  config : @host.ClientHostSignerConfiguration,
  root : @filesystem.Root,
  name : String?,
  principal : String,
  key : String,
  public_key : String,
  kind : @checkpoint.CheckpointKind,
) -> @host.ClientHostSignerSelection? {
  guard kind is (@checkpoint.EffectSet | @checkpoint.ReadAccess) &&
    operator_signer_selection(config, name, principal, key, kind)
    is Some(selected) &&
    registered_project_installation_file(selected.public_key_file())
    is Some(public_file) else {
    return None
  }
  let pem = @utf8.encode(public_key)
  guard local_adoption_read(root, public_file, pem.length().to_int64())
    is Ok((body, _)) &&
    body == pem else {
    return None
  }
  Some(selected)
}

///|
fn NativeLocalJournalCapture::operator_effect_reviewer(
  self : Self,
  kind : @checkpoint.CheckpointKind,
  principal : String,
  connection : String,
) -> NativeLocalInstalledEffectReviewer? {
  guard self.original_host() is Some(host) &&
    host.session.effect_reviewer_file() is Some(file) &&
    self.selected_configuration_in_original_read(file) is Ok(bytes) &&
    host.selected_checkpoint_reviewer(kind, file, bytes) is Ok(installed) &&
    (kind == @checkpoint.RunScope || installed.reviewer.principal == principal) &&
    installed.reviewer.connection == connection &&
    installed.current() else {
    return None
  }
  Some(installed)
}

///|
// Only an already adopted ReviewerProof installation can sign. Do not
// bootstrap a key from the operator's PEM locator or fall back to Store keys.
fn NativeLocalSavedEffectReview::operator_answer_key(
  self : Self,
  name : String,
  kind : @checkpoint.CheckpointKind,
) -> (NativeLocalEffectReviewerBinding, NativeLocalSigningKeyOriginal, String)? {
  guard self.capture.operator_effect_reviewer(
      kind,
      self.principal,
      self.connection,
    )
    is Some(installed) &&
    installed.operator_effect_selection(kind, Some(name)) is Some(selected) &&
    self.capture.retained_operator_settings() is Some((settings, _, _)) &&
    self.bind_configured_effect_answer_reviewer(installed, () => {
      @env.now().to_double()
    })
    is Ok(binding) &&
    registered_project_installation_file(selected.private_key_file())
    is Some(private_file) &&
    private_file !=
    registered_project_installation_file(selected.public_key_file()).unwrap_or(
      "",
    ) else {
    return None
  }
  self.capture.registered_answer_key(
    binding,
    settings,
    kind,
    Some(private_file),
  )
}

///|
// A retained reviewer_file selects an existing key, never a new installation.
// Both the signer and the verifier use this same original and Account.
fn NativeLocalJournalCapture::registered_answer_key(
  self : Self,
  binding : NativeLocalEffectReviewerBinding,
  settings : LocalHostSettings,
  kind : @checkpoint.CheckpointKind,
  private_file : String?,
) -> (NativeLocalEffectReviewerBinding, NativeLocalSigningKeyOriginal, String)? {
  let installed = binding.installed
  let host = installed.host
  let (installation, issuer_file) = if kind == @checkpoint.RunScope {
    guard host.session.preparation_signer is Some((selection, issuer)) &&
      selection.reviewer_configuration_file == Some(installed.file) &&
      selection.checkpoint_kind == kind else {
      return None
    }
    (selection, issuer)
  } else {
    guard host.session.selected_effect_answer_installation(
        settings,
        installed.file,
        installed.reviewer,
        kind,
      )
      is Some(selection) else {
      return None
    }
    selection
  }
  guard read_registered_reviewer_key_in_snapshot(
      host,
      installation,
      installed,
      None,
    )
    is Ok((_, _, projection)) &&
    (
      private_file is None ||
      (
        private_file is Some(file) &&
        @filesystem.private_file_projection_name_matches(projection, file)
      )
    ) else {
    return None
  }
  let root = match host.session.settings.operator_host {
    Some(original) => original.root
    None => host.session.source_root
  }
  guard (
      private_file is None ||
      root.restore_private_file_projection(projection) is Ok(_)
    ) &&
    host.acquire_signing_key_account(
      self.crypto,
      installation.key_configuration_file,
      kind,
      reviewer=Some(binding.installed),
      capture=Some(self),
    )
    is Ok(account) &&
    // Preparation authorizes the original caller and the independent
    // reviewer separately. read_current_reviewer compares the key Account
    // against the latter's authority_context_cid before signing.
    (
      kind == @checkpoint.RunScope ||
      account.scope == @host.client_request_authority_scope_cid(binding.request)
    ) &&
    account.restore_signing_key_original() is Ok(key) else {
    return None
  }
  Some((binding, key, issuer_file))
}

///|
fn NativeLocalAdoptionSession::selected_effect_answer_installation(
  self : Self,
  settings : LocalHostSettings,
  reviewer_file : String,
  reviewer : NativeLocalEffectReviewerSelection,
  kind : @checkpoint.CheckpointKind,
) -> (NativeLocalSigningInstallationSelection, String)? {
  guard kind is (@checkpoint.EffectSet | @checkpoint.ReadAccess) &&
    settings.effect_http_installation is Some(effects) else {
    return None
  }
  let mut issuer = None
  for effect in effects {
    guard effect.issuer is Some(file) &&
      (issuer is None || issuer == Some(file)) else {
      return None
    }
    issuer = Some(file)
  }
  guard issuer is Some(_) else { return None }
  self.selected_answer_installation(
    settings, reviewer_file, reviewer, kind, issuer,
  )
}

///|
// Match the operator's named key to the adopted registration. The Key
// declaration belongs to Source, while its physical file belongs to the Host
// configuration's retained root.
fn NativeLocalHostConnection::configured_effect_signing_installations(
  self : Self,
) -> Array[NativeLocalSigningInstallationSelection] {
  let session = self.session
  guard session.operator_settings is Some((settings, _, _)) &&
    settings.initial_host_signing is Some(_) &&
    settings.reviewer_file is Some(file) &&
    session.selected_configuration(file) is Ok(body) &&
    session.settings.execution_site_host is Ok(Some(signers)) &&
    signers.has_explicit_signers() else {
    return []
  }
  let operator_root = match session.settings.operator_host {
    Some(original) => {
      guard original.check_current() is Ok(_) else { return [] }
      original.root
    }
    None => session.source_root
  }
  guard session.source_root.private_ownership() is Ok(_) &&
    operator_root.private_ownership() is Ok(_) else {
    return []
  }
  let installations : Array[NativeLocalSigningInstallationSelection] = []
  for kind in [@checkpoint.EffectSet, @checkpoint.ReadAccess] {
    guard self.selected_checkpoint_reviewer(kind, file, body) is Ok(installed) &&
      installed.reviewer.principal == settings.principal &&
      installed.reviewer.connection == settings.connection &&
      session.selected_effect_answer_installation(
        settings,
        file,
        installed.reviewer,
        kind,
      )
      is Some((installation, _)) &&
      !installations.any(item => {
        item.key_configuration_file == installation.key_configuration_file
      }) &&
      session.selected_configuration(installation.key_configuration_file)
      is Ok(original) else {
      continue
    }
    let wire = @utf8.decode(original) catch { _ => continue }
    guard @credential_resource.admit_native_local_signing_key_selection(wire)
      is Ok(registration) else {
      continue
    }
    let (_, _, _, _, _, _, private_file, _) = @credential_resource.native_local_signing_key_selection_projection(
      registration,
    )
    for index in 0..<signers.signer_count() {
      guard signers.signer_at(index) is Some(candidate) &&
        registered_project_installation_file(candidate.private_key_file()) ==
        Some(private_file) &&
        registered_project_installation_file(candidate.public_key_file())
        is Some(public_file) &&
        private_file != public_file &&
        installed.operator_effect_selection(kind, Some(candidate.name()))
        is Some(_) else {
        continue
      }
      installations.push(installation)
      break
    }
  }
  installations
}

///|
// Both capture and restore use the root retained by the already adopted Host
// selector. The authenticated file projection still binds its exact root and
// generation, including when the operator and Source roots are separate.
fn NativeLocalHostConnection::configured_effect_signing_root(
  self : Self,
  configuration_file : String,
) -> @filesystem.Root? {
  guard self.session.settings.operator_host is Some(operator) &&
    self
    .configured_effect_signing_installations()
    .any(selection => selection.key_configuration_file == configuration_file) else {
    return None
  }
  Some(operator.root)
}

///|
fn NativeLocalHostConnection::signing_installation_root(
  self : Self,
  configuration_file : String,
  kind : @checkpoint.CheckpointKind,
) -> @filesystem.Root {
  if kind is (@checkpoint.EffectSet | @checkpoint.ReadAccess) {
    return self
      .configured_effect_signing_root(configuration_file)
      .unwrap_or(self.session.source_root)
  }
  self.session.source_root
}

///|
// Separation checks an already authenticated peer, never selects a new key.
// The retained projection must restore its exact physical original in one of
// the roots already selected for that registration.
fn NativeLocalHostConnection::signing_peer_projection_current(
  self : Self,
  configuration_file : String,
  projection : Bytes,
) -> Bool {
  self.session.source_root.restore_private_file_projection(projection) is Ok(_) ||
  (
    self.configured_effect_signing_root(configuration_file) is Some(root) &&
    root.restore_private_file_projection(projection) is Ok(_)
  )
}

///|
fn NativeLocalReviewerProofMaterials::prepare_effect_answer_signer(
  self : Self,
  capture : NativeLocalJournalCapture,
  issuer : String?,
  operation : String,
  approval : Bool,
) -> Result[
  NativeLocalInitialResolutionSigning,
  NativeLocalInitialResolutionSigningIssue,
] {
  match issuer {
    Some(file) =>
      self
      .prepare_registered_answer_signer(capture, file, operation)
      .map_err(issue => {
        match issue {
          RegisteredModelAnswerSigning(original) => original
          _ => OriginalSigningUnavailable
        }
      })
    None if approval => self.prepare_initial_approval_signing(operation)
    None => self.prepare_initial_resolution_signing(operation)
  }
}

///|
fn NativeLocalAdoptionSession::selected_answer_installation(
  self : Self,
  settings : LocalHostSettings,
  name : String,
  reviewer : NativeLocalEffectReviewerSelection,
  kind : @checkpoint.CheckpointKind,
  explicit_issuer : String?,
) -> (NativeLocalSigningInstallationSelection, String)? {
  let mut issuer = explicit_issuer
  // The Model installation list is not an Effect registry. Restrict the
  // lookup to the selected installation files and the existing authenticated
  // key rows. Do not discover a file or install a key on demand.
  let mut candidate : NativeLocalSigningInstallationSelection? = None
  for file in self.settings.files {
    if !settings.installation_files.contains(file.name) {
      continue
    }
    let wire = @utf8.decode(file.body) catch { _ => continue }
    if kind == @checkpoint.RunScope &&
      admit_native_local_credential_issuer_selection(wire) is Ok(value) &&
      value.enabled &&
      value.principal == settings.principal &&
      value.connection == settings.connection {
      guard issuer is None else { return None }
      issuer = Some(file.name)
      continue
    }
    guard @credential_resource.admit_native_local_signing_key_selection(wire)
      is Ok(registration) else {
      continue
    }
    let (enabled, purpose, principal, connection, _, id, _, pem) = @credential_resource.native_local_signing_key_selection_projection(
      registration,
    )
    if !enabled ||
      purpose != @credential.ReviewerProof ||
      principal != reviewer.principal ||
      connection != reviewer.connection ||
      id != reviewer.key_id ||
      !@credential_resource.native_local_signing_key_selection_allows_kind(
        registration, kind,
      ) {
      continue
    }
    guard candidate is None && pem == reviewer.public_key_pem else {
      return None
    }
    candidate = Some({
      checkpoint_kind: kind,
      reviewer_configuration_file: Some(name),
      key_configuration_file: file.name,
    })
  }
  guard issuer is Some(file) else { return None }
  candidate.map(key => (key, file))
}

///|
// Only explicitly selected originals participate. A public reviewer alone
// cannot create a waiting Run, nor can it cause a missing key to be generated.
fn NativeLocalAdoptionSession::preparation_signing_selection(
  self : Self,
) -> (NativeLocalSigningInstallationSelection, String)? {
  guard self.operator_settings is Some((settings, _, _)) &&
    settings.initial_host_signing is Some(_) &&
    settings.reviewer_file is Some(file) &&
    self.selected_configuration(file) is Ok(body) else {
    return None
  }
  let wire = @utf8.decode(body) catch { _ => return None }
  guard admit_native_local_effect_reviewer_selection(wire) is Ok(reviewer) &&
    reviewer.enabled &&
    reviewer.connection == settings.connection else {
    return None
  }
  self.selected_answer_installation(
    settings,
    file,
    reviewer,
    @checkpoint.RunScope,
    None,
  )
}
