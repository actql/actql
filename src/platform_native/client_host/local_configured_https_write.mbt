///|
/// A named write belongs to the authenticated HTTPS request's original Read.
/// Its Account memo cannot authorize a later Read or a different scope.
struct NativeLocalConfiguredHttpsWrite {
  authority : NativeLocalPolicyAuthority
}

///|
pub(all) enum NativeLocalConfiguredHttpsWriteIssue {
  ConfiguredHttpsWriteAdoption(NativeLocalAdoptionIssue)
  ConfiguredHttpsWriteDenied
  ConfiguredHttpsWriteDecision(@authorization.AccountOutcome)
}

///|
/// Project the installed realization's existing write decision. A delegated
/// outcome stays with the authorization caller and supplies no Write.
pub fn NativeLocalJournalCapture::admit_configured_https_write_in_original_read(
  self : Self,
  authenticated_principal : String,
  current_account_wire : Bytes,
  installed_realization : String,
) -> Result[
  NativeLocalConfiguredHttpsWrite,
  NativeLocalConfiguredHttpsWriteIssue,
] {
  if installed_realization.is_empty() {
    return Err(ConfiguredHttpsWriteDenied)
  }
  let (host, policy, account) = match
    self.observe_configured_https_subject(
      authenticated_principal, current_account_wire,
    ) {
    Ok(value) => value
    Err(RunReadScope(issue)) => return Err(ConfiguredHttpsWriteAdoption(issue))
    Err(RunReadDenied | RunReadUnavailable) =>
      return Err(ConfiguredHttpsWriteDenied)
  }
  match
    @host.client_local_node_values_submission_decision(
      policy, account, installed_realization,
    ) {
    Some(@authorization.Allow(_)) => ()
    Some(decision) => return Err(ConfiguredHttpsWriteDecision(decision))
    None => return Err(ConfiguredHttpsWriteDenied)
  }
  let (principal, connection, _) = @host.client_local_node_values_installed_control(
    policy,
  )
  Ok({
    authority: {
      host,
      crypto: self.crypto,
      principal,
      connection,
      scope: @host.client_local_node_values_installed_scope_cid(policy),
      purpose: SubmitOriginals,
      capture: Some(self),
      material: None,
      configured_read_account: Some(self.read_account_memo(account)),
    },
  })
}

///|
fn NativeLocalConfiguredHttpsWrite::current(
  self : Self,
  capture : NativeLocalJournalCapture,
  principal : String,
  connection : String,
  scope : String,
) -> Bool {
  self.authority.principal == principal &&
  self.authority.connection == connection &&
  self.authority.scope == scope &&
  self.authority.belongs_to_original_read(capture)
}
