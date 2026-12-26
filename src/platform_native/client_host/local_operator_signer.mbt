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
fn NativeLocalHostConnection::matches_registered_model_signer(
  self : Self,
  installation : NativeLocalSigningInstallationSelection,
  installed : NativeLocalInstalledEffectReviewer,
  signer : String?,
  proof_key : String?,
) -> Bool {
  let reviewer = installed.reviewer
  let configuration = match self.session.settings.execution_site_host {
    Err(_) => return false
    Ok(Some(configuration)) if configuration.has_explicit_signers() =>
      configuration
    Ok(_) => return signer is None || signer == Some(reviewer.reviewer_id)
  }
  let name = if proof_key is Some(_) { None } else { signer }
  guard operator_signer_selection(
      configuration,
      name,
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
  guard read_registered_model_reviewer_key_in_snapshot(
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
