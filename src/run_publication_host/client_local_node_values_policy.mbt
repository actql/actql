///|
/// The finite profile and original SDK selection from one adopted configuration.
struct ClientLocalNodeValuesInstalledPolicy {
  profile : ClientLocalRunPolicyProfile
  result_policy : @publication.CapturedEffectDependencyBody
  read : @publication.LocalSDKResultReadSelection
  adoption_cid : String
  authority_scope_cid : String
  local_source_scope : String?
  account : ClientLocalNodePolicyAccount
  accountless_checkpoints : Bool
  retained_https_read_only : Bool
  published_result_required : Bool
}

///|
priv enum ClientLocalNodePolicyAccount {
  OriginalConfiguration
  ConfiguredAccount(@authorization.AdmittedAccountConfiguration)
}

///|
pub fn ClientLocalNodeValuesInstalledPolicy::account_file(
  self : ClientLocalNodeValuesInstalledPolicy,
) -> String? {
  match self.account {
    ConfiguredAccount(_) => None
    OriginalConfiguration =>
      if @publication.local_sdk_result_read_selection_uses_requested_named_authority(
          self.read,
        ) {
        Some("account/account.json")
      } else {
        Some("source/account.json")
      }
  }
}

///|
/// The finite installed originals required by the scoped Saved Run reader.
pub fn ClientLocalNodeValuesInstalledPolicy::saved_policy(
  self : ClientLocalNodeValuesInstalledPolicy,
) -> (ClientLocalRunPolicyProfile, String, String) {
  (
    self.profile,
    self.adoption_cid,
    @publication.local_sdk_result_read_selection_cid(self.read),
  )
}

///|
/// Select the Account ID for opening this exact retained HTTPS installation.
/// Opening observes originals. Each operation still evaluates the live Account.
pub fn ClientLocalNodeValuesInstalledPolicy::configured_https_adoption_account(
  self : Self,
  account : @authorization.AdmittedAccountConfiguration,
  adoption_cid : String,
) -> String? {
  guard self.profile.bootstrap is (ConfiguredHttpsHost | StandardLocal) &&
    !self.retained_https_read_only &&
    !self.accountless_checkpoints &&
    self.adoption_cid == adoption_cid &&
    self.account is ConfiguredAccount(original) &&
    original.configuration_cid() == account.configuration_cid() else {
    return None
  }
  Some(account.account_id())
}

///|
pub fn select_client_local_node_values_installed_policy(
  installation : ClientLocalJournalInstallationOriginal,
  originals : ClientLocalProductCommonOriginals,
  profile_wire : Bytes,
  sdk_read_wire : Bytes,
  observed_principal : String,
  expected_connection : String?,
  adoption : Bytes,
  bootstrap~ : ClientLocalProductBootstrapProfile = StandardLocal,
  restore_https_installation~ : Bool = false,
  https_scope~ : String? = None,
  retained_other_transport_scope~ : String? = None,
  local_source_scope~ : String? = None,
  source_submission~ : Bool = false,
  current_account~ : @authorization.AdmittedAccountConfiguration? = None,
  accountless_checkpoints~ : Bool = false,
) -> Result[
  (ClientLocalNodeValuesInstalledPolicy, String),
  ClientLocalRunPolicyProfileIssue,
] {
  guard adoption.length() > 0 &&
    adoption.length() <= 8192 &&
    profile_wire.length() > 0 &&
    profile_wire.length() <= LOCAL_POLICY_JSON_BYTES &&
    sdk_read_wire.length() > 0 &&
    sdk_read_wire.length() <= LOCAL_POLICY_JSON_BYTES &&
    installation.account.retains_original_bytes(originals.account) else {
    return Err(InvalidOriginal)
  }
  let profile_text = @utf8.decode(profile_wire) catch {
    _ => return Err(InvalidOriginal)
  }
  let read_text = @utf8.decode(sdk_read_wire) catch {
    _ => return Err(InvalidOriginal)
  }
  guard !accountless_checkpoints ||
    (
      bootstrap is ConfiguredHttpsHost &&
      expected_connection is Some(_) &&
      current_account is None &&
      !source_submission
    ) else {
    return Err(InvalidOriginal)
  }
  let named_connection = @publication.local_sdk_requested_named_result_read_candidate_connection(
    sdk_read_wire,
  )
  // An existing CLI installation owns the installed-result read and its
  // adoption scope. The configured transport supplies only the live Account.
  let restore_cli = restore_https_installation && named_connection is None
  if restore_cli {
    let (principal, connection) = client_local_product_default_control()
    guard bootstrap is ConfiguredHttpsHost &&
      !accountless_checkpoints &&
      !source_submission &&
      retained_other_transport_scope is None &&
      local_source_scope is None &&
      observed_principal == principal &&
      expected_connection == Some(connection) &&
      installation.account.bootstrap_profile() is None &&
      current_account is Some(current) &&
      current.account_id() == installation.account.account_id() else {
      return Err(InvalidOriginal)
    }
  }
  let bootstrap = if restore_cli { StandardLocal } else { bootstrap }
  let https_scope = if restore_cli { None } else { https_scope }
  // Cross-transport reads can restore the other admitted profile only when
  // the caller already owns the corresponding retained scope.
  let retained_alternate = retained_other_transport_scope.bind(_ => {
    match bootstrap {
      ConfiguredHost => Some(ConfiguredHttpsHost)
      ConfiguredHttpsHost => Some(ConfiguredHost)
      StandardLocal => None
    }
  })
  let (profile, result_policy) = match
    select_client_local_run_policy_profile(
      profile_text, originals, bootstrap, retained_alternate,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let retained_https_read_only = bootstrap is ConfiguredHost &&
    profile.bootstrap is ConfiguredHttpsHost
  let https_scope = match (bootstrap, profile.bootstrap) {
    (ConfiguredHost, ConfiguredHttpsHost) => retained_other_transport_scope
    (ConfiguredHttpsHost, ConfiguredHost) => None
    _ => https_scope
  }
  let bootstrap = profile.bootstrap
  let profile_cid = client_local_run_policy_profile_cid(profile)
  let (principal, connection, read) = match named_connection {
    Some(connection) => {
      guard @publication.admit_local_sdk_result_read_selection(
          read_text,
          profile_cid,
          profile.result_policy_cid,
          principal=observed_principal,
          connection~,
          requested_named=true,
        )
        is Ok(read) else {
        return Err(InvalidOriginal)
      }
      guard client_local_product_named_installation_control(
          installation,
          installation.account,
          read,
          observed_principal,
          bootstrap,
          expected_connection,
          if accountless_checkpoints {
            // Only compare the configured installation's retained subject.
            // This Account is never the live authority for a request.
            Some(installation.account)
          } else {
            current_account
          },
        )
        is Ok((principal, connection)) else {
        return Err(InvalidOriginal)
      }
      (principal, connection, read)
    }
    None => {
      if !(bootstrap is StandardLocal) {
        return Err(InvalidOriginal)
      }
      let (principal, connection) = client_local_product_default_control()
      if expected_connection is Some(expected) && expected != connection {
        return Err(InvalidOriginal)
      }
      guard admit_client_local_product_installed_sdk_read(
          installation,
          read_text,
          profile_cid,
          profile.result_policy_cid,
        )
        is Ok(read) else {
        return Err(InvalidOriginal)
      }
      (principal, connection, read)
    }
  }
  let adoption_cid = "sha256:" + @sha.hex(adoption)
  let local_source_scope = if bootstrap is ConfiguredHttpsHost {
    None
  } else {
    local_source_scope
  }
  if local_source_scope is Some(scope) && !local_run_policy_original_cid(scope) {
    return Err(InvalidOriginal)
  }
  let authority_scope_cid = match
    (bootstrap, https_scope, local_source_scope, source_submission) {
    (ConfiguredHttpsHost, Some(scope), None, _) if local_run_policy_original_cid(
        scope,
      ) => scope
    (StandardLocal | ConfiguredHost, None, Some(scope), true) => scope
    (StandardLocal | ConfiguredHost, None, _, false) =>
      match
        client_local_authority_scope_body(
          installation.account,
          adoption_cid,
          principal,
          connection,
        ) {
        Ok(original) => "sha256:" + @sha.hex(original)
        Err(_) => return Err(InvalidOriginal)
      }
    _ => return Err(InvalidOriginal)
  }
  let account = match bootstrap {
    StandardLocal if !restore_cli => OriginalConfiguration
    StandardLocal | ConfiguredHost | ConfiguredHttpsHost =>
      ConfiguredAccount(installation.account)
  }
  Ok(
    (
      {
        profile,
        result_policy,
        read,
        adoption_cid,
        authority_scope_cid,
        local_source_scope,
        account,
        accountless_checkpoints,
        retained_https_read_only,
        published_result_required: false,
      },
      profile.result_policy_cid,
    ),
  )
}

///|
/// Only a restored Local installation pairs the standard profile and the
/// original Result selector with a transport-supplied current Account.
pub fn ClientLocalNodeValuesInstalledPolicy::uses_restored_local_result_authority(
  self : Self,
) -> Bool {
  self.profile.bootstrap is StandardLocal &&
  self.account is ConfiguredAccount(_) &&
  @publication.local_sdk_result_read_selection_uses_installed_result_authority(
    self.read,
  )
}

///|
/// The immutable scope selected with the original adopted SDK control subject.
pub fn client_local_node_values_installed_scope_cid(
  selected : ClientLocalNodeValuesInstalledPolicy,
) -> String {
  selected.authority_scope_cid
}

///|
#derive(Eq, Debug)
pub(all) enum ClientNodeReferenceScope {
  CurrentScope
  RetainedSourceScope
  ForeignScope
}

///|
/// Select exactly the Scope in a reference. Only the current Scope can issue
/// a new admission. A Local Source Scope can also name an existing admission.
pub fn ClientLocalNodeValuesInstalledPolicy::referenced_scope(
  self : Self,
  scope : String,
) -> ClientNodeReferenceScope {
  if scope == self.authority_scope_cid {
    CurrentScope
  } else if self.local_source_scope == Some(scope) {
    RetainedSourceScope
  } else {
    ForeignScope
  }
}

///|
pub(all) enum ClientNodeReferenceReadAction {
  CheckInstalledRead
  CheckRetainedRunRead
  CheckRetainedResultConnection
  DenyRetainedRead
}

///|
pub fn ClientNodeReferenceScope::read_action(
  self : Self,
  operation : String,
) -> ClientNodeReferenceReadAction {
  if !(self is RetainedSourceScope) {
    return CheckInstalledRead
  }
  match operation {
    "attach"
    | "status"
    | "wait"
    | "inspect-run"
    | "owner-observations"
    | "run-plan"
    | "run-explanation"
    | "run-explanation-context" => CheckRetainedRunRead
    "read" | "result-describe" | "delivery-attempt" =>
      CheckRetainedResultConnection
    _ => DenyRetainedRead
  }
}

///|
pub(all) enum ClientNodeReferenceSubmissionAction {
  CheckCurrentSubmission
  CheckRetainedSubmission
  DenyReferencedSubmission
}

///|
pub fn ClientNodeReferenceScope::submission_action(
  self : Self,
  local_connection : Bool,
) -> ClientNodeReferenceSubmissionAction {
  match self {
    CurrentScope => CheckCurrentSubmission
    RetainedSourceScope => CheckRetainedSubmission
    ForeignScope if local_connection => DenyReferencedSubmission
    // HTTPS already checks the reference against the current authenticated
    // submission epoch. Let that check issue its existing refusal.
    ForeignScope => CheckCurrentSubmission
  }
}

///|
pub fn ClientLocalNodeValuesInstalledPolicy::can_answer_without_account(
  self : Self,
  scope : String,
) -> Bool {
  self.accountless_checkpoints && scope == self.authority_scope_cid
}

///|
/// An HTTPS installation without a current Account can still serve its
/// Checkpoints and static operations.
pub fn ClientLocalNodeValuesInstalledPolicy::retained_https_read_only(
  self : Self,
) -> Bool {
  self.retained_https_read_only
}

///|
/// The Local connection can reconcile by observing the saved HTTPS Run.
/// Submission, recovery and other control operations require their own authority.
pub fn ClientLocalNodeValuesInstalledPolicy::allows_operation(
  self : Self,
  operation : String,
) -> Bool {
  if self.accountless_checkpoints {
    return client_local_node_accountless_https_operation(operation)
  }
  if !self.retained_https_read_only {
    return true
  }
  match operation {
    "connect"
    | "attach"
    | "status"
    | "wait"
    | "reconcile"
    | "result-describe"
    | "delivery-attempt"
    | "read" => true
    _ => false
  }
}

///|
pub fn client_local_node_accountless_https_operation(
  operation : String,
) -> Bool {
  match operation {
    "connect"
    | "check"
    | "plan"
    | "static-explanation"
    | "resources"
    | "resource-inspect"
    | "resource-peek"
    | "checkpoints"
    | "checkpoint-review"
    | "resolve" => true
    _ => false
  }
}

///|
/// Namespace diagnostics and validation-only providers keep the original
/// preparation order on the combined Journal.
pub fn client_local_node_model_prepares_before_write(
  combined_model : Bool,
  retained_effect_root : Bool,
  mock_installation : Bool,
  configured_source_model : Bool,
  explicit_source_namespace : Bool,
  providers_exist : Bool,
  has_validation_only_provider : () -> Bool,
) -> Bool {
  combined_model &&
  (
    (
      !retained_effect_root &&
      !mock_installation &&
      !configured_source_model &&
      explicit_source_namespace
    ) ||
    !providers_exist ||
    has_validation_only_provider()
  )
}

///|
/// The named Result gate evaluates the live Account. The Run scope uses the
/// adopted Account original, so editing grants cannot change the saved scope.
pub fn ClientLocalNodeValuesInstalledPolicy::matches_configured_run_scope(
  self : ClientLocalNodeValuesInstalledPolicy,
  scope : String,
) -> Bool {
  match self.account {
    ConfiguredAccount(_) =>
      self.referenced_scope(scope) is (CurrentScope | RetainedSourceScope)
    OriginalConfiguration => true
  }
}

///|
pub fn ClientLocalNodeValuesInstalledPolicy::require_published_result(
  self : Self,
) -> Self {
  { ..self, published_result_required: true, }
}

///|
pub fn[Cause] ClientLocalNodeValuesInstalledPolicy::unpublished_result_read_issue(
  self : ClientLocalNodeValuesInstalledPolicy,
) -> ClientSavedResultReadIssue[Cause] {
  match self.profile.bootstrap {
    ConfiguredHttpsHost => SavedResultAccessDenied
    StandardLocal | ConfiguredHost if self.published_result_required =>
      SavedResultAccessDenied
    StandardLocal | ConfiguredHost => SavedResultUnavailable
  }
}

///|
/// The restored principal and connection are derived from the admitted SDK read.
pub fn client_local_node_values_installed_control(
  selected : ClientLocalNodeValuesInstalledPolicy,
) -> (String, String, Bool) {
  let (principal, connection, _, _, _, _, _) = @publication.local_sdk_result_read_selection_parameters(
    selected.read,
  )
  (
    principal,
    connection,
    @publication.local_sdk_result_read_selection_uses_requested_named_authority(
      selected.read,
    ),
  )
}

///|
/// Evaluate the current Account at the subject and authority selected by the
/// original installation. The caller supplies the named realization it owns.
pub fn client_local_node_values_allows_submission(
  selected : ClientLocalNodeValuesInstalledPolicy,
  current_account : @authorization.AdmittedAccountConfiguration,
  named_realization : String,
) -> Bool {
  client_local_node_values_submission_decision(
    selected, current_account, named_realization,
  )
  is Some(@authorization.Allow(_))
}

///|
pub fn ClientLocalNodeValuesInstalledPolicy::can_reuse_values_submission(
  self : Self,
) -> Bool {
  self.account is ConfiguredAccount(_) &&
  !self.accountless_checkpoints &&
  !self.retained_https_read_only
}

///|
pub fn client_local_node_values_submission_decision(
  selected : ClientLocalNodeValuesInstalledPolicy,
  current_account : @authorization.AdmittedAccountConfiguration,
  named_realization : String,
) -> @authorization.AccountOutcome? {
  if selected.accountless_checkpoints || selected.retained_https_read_only {
    return None
  }
  if selected.account is ConfiguredAccount(expected) &&
    current_account.account_id() != expected.account_id() {
    return None
  }
  let (principal, connection, named) = client_local_node_values_installed_control(
    selected,
  )
  if named {
    return Some(
      client_named_realization_write_decision(
        current_account, principal, connection, named_realization,
      ),
    )
  }
  Some(
    @authorization.evaluate_account(current_account, {
      principal,
      connection,
      resource: "run",
      operation: "submit",
    }),
  )
}

///|
pub fn client_named_realization_write_decision(
  account : @authorization.AdmittedAccountConfiguration,
  principal : String,
  connection : String,
  realization : String,
) -> @authorization.AccountOutcome {
  @authorization.evaluate_account(account, {
    principal,
    connection,
    resource: realization,
    operation: "write",
  })
}

///|
/// Offer the SDK's original read selection and admitted source policy.
pub fn client_local_node_values_installed_read_originals(
  selected : ClientLocalNodeValuesInstalledPolicy,
) -> (
  @publication.LocalSDKResultReadSelection,
  @publication.CapturedEffectDependencyBody,
  String,
) {
  (selected.read, selected.result_policy, selected.adoption_cid)
}

///|
/// Complete installed Result admission after the public Run-read gate.
/// The selected publication and policy came from the same original Run Read.
pub fn client_local_node_values_authorize_committed_result(
  selected : ClientLocalNodeValuesInstalledPolicy,
  saved : ClientLocalSavedRunOriginal,
  original : CommittedReadContext,
  account : @authorization.AdmittedAccountConfiguration,
  result_name : String,
) -> Bool {
  let choice = selected.read
  guard @publication.local_sdk_result_read_selection_uses_installed_result_authority(
      choice,
    ) &&
    @publication.local_sdk_result_read_selection_accepts_name(
      choice, result_name,
    ) &&
    !@publication.local_sdk_result_read_selection_uses_accepted_run_policy(
      choice,
    ) &&
    client_local_run_policy_original_read_dependencies(saved.policy)
    is Ok((adoption, read_cid)) &&
    adoption == selected.adoption_cid &&
    read_cid == @publication.local_sdk_result_read_selection_cid(choice) else {
    return false
  }
  let (principal, connection, _) = client_local_node_values_installed_control(
    selected,
  )
  guard client_local_authority_scope_body(
      account, adoption, principal, connection,
    )
    is Ok(scope) &&
    "sha256:" + @sha.hex(scope) == original.request.authority_scope_cid else {
    return false
  }
  @authorization.local_result_read_authority_resource(
    account,
    {
      principal,
      connection,
      resource: "result/" + result_name,
      operation: "read",
    },
    true,
  )
  is Some(_)
}

///|
/// Supply the existing managed issuer with the installed profile's dependencies
/// and the exact deadlines from this Run's creation observation.
pub fn client_local_node_values_retention_parameters(
  selected : ClientLocalNodeValuesInstalledPolicy,
  issued_at : String,
) -> (String, String, String, String, String, String, String, String)? {
  client_local_run_policy_retention_deadlines(selected.profile, issued_at).map(deadlines => {
    let (available, deletion, extension, metadata) = deadlines
    let profile = selected.profile
    (
      profile.retention_contract_cid,
      profile.result_policy_cid,
      profile.metadata_retention_policy_cid,
      profile.clock_contract_cid,
      available,
      deletion,
      extension,
      metadata,
    )
  })
}

///|
pub fn bind_client_local_node_values_policy(
  original : ClientLocalNodeValuesAdmission,
  selected : ClientLocalNodeValuesInstalledPolicy,
  retention : @publication.PublicationContract,
) -> Result[ClientLocalRunPolicyOriginal, ClientLocalRunPolicyProfileIssue] {
  guard @publication.run_definition_lifetime(original.definition)
    is Some((issued_at, _)) else {
    return Err(InvalidOriginal)
  }
  bind_client_local_run_policy_original(
    selected.profile,
    original.reference,
    original.request,
    original.definition,
    retention,
    issued_at,
    selected.adoption_cid,
    @publication.local_sdk_result_read_selection_cid(selected.read),
  )
}

///|
fn client_local_node_values_run_lifetime(
  definition : @publication.PublicationContract,
  started_at : String,
) -> Bool {
  guard @values.timestamp_epoch_milliseconds(started_at) is Some(start) &&
    @values.epoch_milliseconds_timestamp(start + 86400000L) is Some(valid_until) else {
    return false
  }
  @publication.run_definition_lifetime(definition) ==
  Some((started_at, valid_until))
}
