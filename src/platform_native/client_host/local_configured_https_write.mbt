///|
pub type NativeLocalSourceHostAnswer = async (@authorization.DecisionRequest) -> @authorization.HostAnswer noraise

///|
/// A named write belongs to the authenticated HTTPS request's original Read.
/// Its Account memo cannot authorize a later Read or a different scope.
struct NativeLocalConfiguredHttpsWrite {
  authority : NativeLocalPolicyAuthority
  source_answer : NativeLocalSourceHostAnswer?
}

///|
pub(all) enum NativeLocalConfiguredHttpsWriteIssue {
  ConfiguredHttpsWriteAdoption(NativeLocalAdoptionIssue)
  ConfiguredHttpsWriteDenied
  ConfiguredHttpsWriteDecision(@authorization.AccountOutcome)
}

///|
pub fn NativeLocalConfiguredHttpsWriteIssue::refusal_code(
  self : Self,
) -> String? {
  match self {
    ConfiguredHttpsWriteDenied => Some("ClientRunStartDenied")
    ConfiguredHttpsWriteDecision(Deny(reason)) =>
      Some(@authorization.deny_reason_error_code(reason))
    _ => None
  }
}

///|
/// Project the installed realization's existing write decision. A delegated
/// outcome stays with the authorization caller and supplies no Write.
pub fn NativeLocalJournalCapture::admit_configured_https_write_in_original_read(
  self : Self,
  authenticated_principal : String,
  current_account : () -> Bytes?,
  installed_realization : String,
  source_answer~ : NativeLocalSourceHostAnswer? = None,
) -> Result[
  NativeLocalConfiguredHttpsWrite,
  NativeLocalConfiguredHttpsWriteIssue,
] {
  if installed_realization.is_empty() {
    return Err(ConfiguredHttpsWriteDenied)
  }
  let (host, (principal, connection, scope), account, decision) = match
    self.configured_https_write_observation(
      authenticated_principal, installed_realization, current_account,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if !(decision is @authorization.Allow(_)) {
    return Err(ConfiguredHttpsWriteDecision(decision))
  }
  Ok({
    source_answer,
    authority: {
      host,
      crypto: self.crypto,
      principal,
      connection,
      scope,
      purpose: WriteConfiguredHttps(
        authenticated_principal, installed_realization, current_account,
      ),
      capture: Some(self),
      material: None,
      configured_read_account: Some(self.read_account_memo(account)),
    },
  })
}

///|
/// Lend the callback only for a DecisionRequest already bound by the installed
/// Host to approved answering authorities. The caller owns the callback wait
/// and enters the original Read again before admitting its answer.
pub fn NativeLocalConfiguredHttpsWrite::prepare_source_decision(
  self : Self,
  original : @host.ClientRequestIdentity,
  source : @host.ClientSourceAcquisitionOriginal,
  decision : @authorization.DecisionRequest,
) -> (
  async () -> @authorization.HostAnswer noraise,
  (@authorization.HostAnswer) -> @authorization.DispatchAuthorization?,
)? {
  let subject = decision.subject()
  let authority = self.authority
  guard self.source_answer is Some(answer) &&
    @host.client_request_authority_scope_cid(original) == authority.scope &&
    @host.client_request_scope_cid(original) == subject.context_cid &&
    subject.boundary is Acquisition &&
    subject.tuple ==
    {
      principal: authority.principal,
      connection: authority.connection,
      resource: source.source_ref,
      operation: "read",
    } &&
    @host.client_source_acquisition_read_tuple_cid(subject.tuple) ==
    Some(source.read_tuple_cid) &&
    @host.client_source_acquisition_subject_cid(source) ==
    Some(subject.subject_cid) &&
    self.current_source_decision_account() is Some(account) &&
    account.account_id() == subject.account_id &&
    account.configuration_cid() == subject.configuration_cid &&
    @authorization.evaluate_account(account, subject.tuple) is Delegate(matched) &&
    matched.entry_id == subject.entry_id else {
    return None
  }
  let invoke : async () -> @authorization.HostAnswer noraise = () => {
    answer(decision)
  }
  Some(
    (
      invoke,
      host_answer => {
        guard self.current_source_decision_account() is Some(current) &&
          current.configuration_cid() == subject.configuration_cid &&
          @authorization.admit_host_answer(decision, host_answer)
          is Ok(AuthorizedForDispatch(HostPermit(_, _, _)) as admitted) else {
          return None
        }
        @authorization.bind_dispatch_authorization(
          current,
          subject.tuple,
          Acquisition,
          subject.subject_cid,
          subject.context_cid,
          delegated_action=Some(admitted),
        ).to_option()
      },
    ),
  )
}

///|
fn NativeLocalConfiguredHttpsWrite::current_source_decision_account(
  self : Self,
) -> @authorization.AdmittedAccountConfiguration? {
  let authority = self.authority
  guard authority.purpose
    is WriteConfiguredHttps(principal, realization, account) &&
    authority.capture is Some(capture) &&
    capture.check_current_in_original_read() is Ok(_) &&
    capture.configured_https_write_observation(principal, realization, account)
    is Ok(
      (host, (subject, connection, scope), current, @authorization.Allow(_)),
    ) &&
    physical_equal(host, authority.host) &&
    subject == authority.principal &&
    connection == authority.connection &&
    scope == authority.scope else {
    return None
  }
  Some(current)
}

///|
fn NativeLocalConfiguredHttpsWrite::current(
  self : Self,
  capture : NativeLocalJournalCapture,
  principal : String,
  connection : String,
  scope : String,
) -> Bool {
  self.matches_original_read(capture, principal, connection, scope) &&
  self.authority.configured_https_write_current()
}

///|
fn NativeLocalConfiguredHttpsWrite::matches_original_read(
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

///|
/// Publication can return its Read while the selected physical task runs.
/// On reentry observe the current Account for the same installed operation.
fn NativeLocalPolicyAuthority::configured_https_write_current(
  self : Self,
) -> Bool {
  self.configured_https_write_account() is Some(_)
}

///|
fn NativeLocalPolicyAuthority::configured_https_write_account(
  self : Self,
) -> @authorization.AdmittedAccountConfiguration? {
  guard self.purpose is WriteConfiguredHttps(principal, realization, account) &&
    self.capture is Some(capture) &&
    capture.check_current_in_original_read() is Ok(_) &&
    capture.configured_https_write_observation(principal, realization, account)
    is Ok((_, _, admitted, @authorization.Allow(_))) else {
    return None
  }
  Some(admitted)
}

///|
fn NativeLocalJournalCapture::configured_https_write_observation(
  self : Self,
  authenticated_principal : String,
  realization : String,
  current_account : () -> Bytes?,
) -> Result[
  (
    NativeLocalHostConnection,
    (String, String, String),
    @authorization.AdmittedAccountConfiguration,
    @authorization.AccountOutcome,
  ),
  NativeLocalConfiguredHttpsWriteIssue,
] {
  guard current_account() is Some(wire) else {
    return Err(ConfiguredHttpsWriteDenied)
  }
  let (host, (principal, connection, _) as subject, account) = match
    self.observe_configured_https_subject(authenticated_principal, wire) {
    Ok(value) => value
    Err(RunReadScope(issue)) => return Err(ConfiguredHttpsWriteAdoption(issue))
    Err(RunReadDenied | RunReadUnavailable) =>
      return Err(ConfiguredHttpsWriteDenied)
  }
  let decision = match host.configured_https_policy {
    Some(policy) => {
      guard @host.client_local_node_values_submission_decision(
          policy, account, realization,
        )
        is Some(decision) else {
        return Err(ConfiguredHttpsWriteDenied)
      }
      decision
    }
    None =>
      @host.client_named_realization_write_decision(
        account, principal, connection, realization,
      )
  }
  Ok((host, subject, account, decision))
}

///|
fn NativeLocalJournalCapture::original_publication_submit_authority(
  self : Self,
  host : NativeLocalHostConnection,
  principal : String,
  connection : String,
  request : @host.ClientRequestIdentity,
  https_write : NativeLocalConfiguredHttpsWrite?,
) -> Result[NativeLocalPolicyAuthority, NativeClientRunJournalIssue] {
  match https_write {
    None =>
      native_local_policy_authority_for(
        host,
        self.crypto,
        principal,
        connection,
        request,
        SubmitOriginals,
        capture=Some(self),
      )
    Some(write) =>
      if write.current(
          self,
          principal,
          connection,
          @host.client_request_authority_scope_cid(request),
        ) {
        Ok(write.authority)
      } else {
        Err(AuthorizationDenied)
      }
  }
}
