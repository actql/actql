// Pure HubSpot projections for the Site's physical adapter. Bytes and limits
// cross this boundary, never a credential, permission or foreign opaque Owner.

///|
fn account_issue_name(issue : @catalog.AccountIdentityIssue) -> String {
  match issue {
    InvalidLimits => "InvalidLimits"
    BudgetExceeded => "BudgetExceeded"
    InvalidResponse => "InvalidResponse"
    ForeignAccount => "ForeignAccount"
  }
}

///|
fn project_bound_account_identity(
  bytes : Bytes,
  original_portal_id : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[@catalog.AccountIdentity, @catalog.AccountIdentityIssue] {
  @catalog.project_account_identity(bytes, {
    max_input_bytes: max_bytes,
    max_nodes,
    max_depth,
  }).bind(observation => {
    @catalog.recheck_account_identity(observation, original_portal_id).map(_ =>
      observation)
  })
}

///|
extern "js" fn hubspot_bound_account_value(
  portal_id : String,
  digest : String,
) -> JsHubSpotHttpValue = "(portalId, responseSha256) => Object.freeze({portalId, responseSha256})"

///|
extern "js" fn throw_hubspot_account_refusal(issue : String) -> Unit =
  #|issue => { throw Object.assign(new Error('HubSpotAccountIdentityRefused'), {code: 'HubSpotAccountIdentityRefused', refusal: {issue}}); }

///|
#export_name("hubspotProjectBoundAccountIdentity")
pub fn hubspot_project_bound_account_identity(
  bytes : Bytes,
  original_portal_id : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> JsHubSpotHttpValue {
  match
    project_bound_account_identity(
      bytes, original_portal_id, max_bytes, max_nodes, max_depth,
    ) {
    Ok(account) =>
      hubspot_bound_account_value(
        account.portal_id.to_string(),
        account.response_sha256,
      )
    Err(issue) => {
      throw_hubspot_account_refusal(account_issue_name(issue))
      panic()
    }
  }
}

///|
extern "js" fn installed_hubspot_account_observation(
  account : Bytes,
  identity : JsHubSpotHttpValue,
) -> JsHubSpotHttpValue = "(account, identity) => Object.freeze({account, identity: {account: identity}})"

///|
#export_name("hubspotRequireInstalledAccountIdentity")
pub fn hubspot_require_installed_account_identity(
  bytes : Bytes,
  original_portal_id : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> JsHubSpotHttpValue {
  match
    project_bound_account_identity(
      bytes, original_portal_id, max_bytes, max_nodes, max_depth,
    ) {
    Ok(account) =>
      installed_hubspot_account_observation(
        bytes,
        hubspot_bound_account_value(
          account.portal_id.to_string(),
          account.response_sha256,
        ),
      )
    Err(_) => {
      throw_hubspot_http_error("InvalidInstalledHubSpotAccount")
      panic()
    }
  }
}
