///|
pub let local_original_result_read_entry_id : String = "local-result-original-read"

///|
pub let local_original_result_read_resource : String = "result"

///|
let local_result_file_bootstrap_profile : BootstrapProfile = local_standard_profile_identity()

///|
/// Evaluate the exact second tuple of the Local read decision. A caller must
/// separately prove the original Run, requested Result and installed purpose.
/// No broad selector can stand in for the fresh installer's single role.
pub fn local_result_read_authority_resource(
  account : AdmittedAccountConfiguration,
  named_tuple : AccessTuple,
  installed_original_result : Bool,
) -> String? {
  project_local_result_read_authority(
    account,
    named_tuple,
    installed_original_result,
    tuple => evaluate_account(account, tuple),
  )
}

///|
pub fn AccountDecisionMemo::local_result_read_authority_resource(
  self : Self,
  named_tuple : AccessTuple,
  installed_original_result : Bool,
) -> String? {
  project_local_result_read_authority(
    self.account,
    named_tuple,
    installed_original_result,
    tuple => self.evaluate(tuple),
  )
}

///|
fn project_local_result_read_authority(
  account : AdmittedAccountConfiguration,
  named_tuple : AccessTuple,
  installed_original_result : Bool,
  decide : (AccessTuple) -> AccountOutcome,
  accepted~ : Bool = false,
) -> String? {
  if named_tuple.operation != "read" ||
    !named_tuple.resource.has_prefix("result/") ||
    named_tuple.resource == "result/" {
    return None
  }
  let named = decide(named_tuple)
  let permitted = named is Allow(_) || (named is Delegate(_) && accepted)
  if !installed_original_result {
    return if permitted { Some(named_tuple.resource) } else { None }
  }
  guard (permitted || named is Deny(NoMatch)) &&
    local_account_has_installed_original_result_read_role(
      account,
      named_tuple.principal,
      named_tuple.connection,
    ) else {
    return None
  }
  let scoped = { ..named_tuple, resource: local_original_result_read_resource, }
  if decide(scoped) is Allow(_) {
    Some(scoped.resource)
  } else {
    None
  }
}

///|
/// The selected Account declares the exact installed original Result role.
/// Named Result authorization and the current Account still belong to the read.
pub fn local_account_has_installed_original_result_read_role(
  account : AdmittedAccountConfiguration,
  principal : String,
  connection : String,
) -> Bool {
  if account.account_id != "local-cli" ||
    principal != "local-cli" ||
    (
      connection != "local" &&
      account.bootstrap != Some(local_result_file_bootstrap_profile)
    ) {
    return false
  }
  account.entries.any(entry => {
    entry.entry_id == local_original_result_read_entry_id &&
    entry.outcome == Allow &&
    entry.exclusions.is_empty() &&
    entry.scope.dims[0] is Finite(["local-cli"]) &&
    entry.scope.dims[1] is Finite([selected_connection]) &&
    selected_connection == connection &&
    entry.scope.dims[2] is Finite([resource]) &&
    resource == local_original_result_read_resource &&
    entry.scope.dims[3] is Finite(["read"])
  })
}
