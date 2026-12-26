///|
/// Current Run observation is independent of submission and publication.
/// The original preflight supplies the admitted principal/connection and scope;
/// the existing Account Owner evaluates the separate run/read tuple.
pub fn validate_local_preflight_run_read_current(
  preflight : LocalPublicationPreflight,
  account : @authorization.AdmittedAccountConfiguration,
  admission~ : @authorization.LocalReadAdmission? = None,
) -> Result[Unit, LocalPublicationIntentIssue] {
  match validate_local_publication_preflight_current(preflight, account) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let read_tuple : @authorization.AccessTuple = {
    ..preflight.intent.plan.tuple,
    resource: "run",
    operation: "read",
  }
  if local_run_read_permitted(
      account,
      read_tuple,
      preflight.intent.plan.request,
      preflight.intent.plan.definition,
      admission,
    ) {
    Ok(())
  } else {
    Err(AuthorizationMismatch)
  }
}

///|
/// A named Result needs its own current Account read decision as well as Run
/// observation. The original checked inventory chooses the resource; a saved
/// publisher, grant, read selection or Run-read Allow cannot replace it.
pub fn validate_local_preflight_result_read_current(
  preflight : LocalPublicationPreflight,
  account : @authorization.AdmittedAccountConfiguration,
  result_name : String,
  admission~ : @authorization.LocalReadAdmission? = None,
) -> Result[Unit, LocalPublicationIntentIssue] {
  local_preflight_result_read_resource(
    preflight,
    account,
    result_name,
    false,
    admission~,
  ).map(_ => ())
}

///|
/// Reuse the original checked membership and Run/read decision before selecting
/// the exact second Account tuple authorized for this retained read purpose.
fn local_preflight_result_read_resource(
  preflight : LocalPublicationPreflight,
  account : @authorization.AdmittedAccountConfiguration,
  result_name : String,
  installed_original_result : Bool,
  admission~ : @authorization.LocalReadAdmission? = None,
) -> Result[String, LocalPublicationIntentIssue] {
  match
    validate_local_preflight_run_read_current(preflight, account, admission~) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let inventory = preflight.intent.inventory
  let mut found = false
  for index in 0..<@publication.checked_publication_inventory_count(inventory) {
    if @publication.checked_publication_inventory_name(inventory, index) ==
      Ok(result_name) {
      found = true
      break
    }
  }
  if !found {
    return Err(MissingResult)
  }
  let read_tuple : @authorization.AccessTuple = {
    ..preflight.intent.plan.tuple,
    resource: "result/" + result_name,
    operation: "read",
  }
  match
    local_result_read_resource(
      account,
      read_tuple,
      preflight.intent.plan.request,
      preflight.intent.plan.definition,
      installed_original_result,
      admission,
    ) {
    Some(resource) => Ok(resource)
    None => Err(AuthorizationMismatch)
  }
}

///|
fn local_run_read_permitted(
  account : @authorization.AdmittedAccountConfiguration,
  tuple : @authorization.AccessTuple,
  request : @host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  admission : @authorization.LocalReadAdmission?,
) -> Bool {
  match admission {
    None => @authorization.evaluate_account(account, tuple) is Allow(_)
    Some(read) =>
      read.permits(
        account,
        tuple,
        @publication.publication_contract_identity(definition),
        @host.client_request_authority_scope_cid(request),
      )
  }
}

///|
fn local_result_read_resource(
  account : @authorization.AdmittedAccountConfiguration,
  tuple : @authorization.AccessTuple,
  request : @host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  installed : Bool,
  admission : @authorization.LocalReadAdmission?,
) -> String? {
  match admission {
    None =>
      @authorization.local_result_read_authority_resource(
        account, tuple, installed,
      )
    Some(read) =>
      read.result_read_resource(
        account,
        tuple,
        @publication.publication_contract_identity(definition),
        @host.client_request_authority_scope_cid(request),
        installed,
      )
  }
}
