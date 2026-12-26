///|
pub(all) struct SalesforceHttpScope {
  operation : String
  namespace_id : String
  principal : String
  environment : String
  site_key : String
  site_generation : Int32
  connector_registration : String
  connector_revision : String
  resource_origin : String
  run_invocation_cid : String
  dispatch_request_cid : String
}

///|
pub(all) struct SalesforceHttpRequest {
  operation : String
  verb : String
  path : String
  body : String?
}

///|
pub(all) enum SalesforceHttpAdmissionIssue {
  ForeignRequest
  Projection(WriteProjectionIssue)
  RowLimit
  AccountConditionalUnavailable
}

///|
fn SalesforceHttpScope::matches_single(
  scope : SalesforceHttpScope,
  request : SingleWriteRequest,
) -> Bool {
  single_write_request_matches_site_scope(
    request,
    scope.namespace_id,
    scope.principal,
    scope.environment,
    scope.site_key,
    scope.site_generation,
    scope.connector_registration,
    scope.connector_revision,
    scope.resource_origin,
    scope.run_invocation_cid,
    scope.dispatch_request_cid,
  )
}

///|
pub fn authorize_single_write_http(
  request : SingleWriteRequest,
  current : CatalogObservation,
  credential_org : String,
  scope : SalesforceHttpScope,
) -> Result[SalesforceHttpRequest, SalesforceHttpAdmissionIssue] {
  let operation = single_write_request_grant_operation(request)
  if scope.operation != operation ||
    credential_org != single_write_request_org_id(request) ||
    !scope.matches_single(request) {
    return Err(ForeignRequest)
  }
  recheck_single_write_request(request, current)
  .map_err(issue => Projection(issue))
  .map(_ => {
    operation,
    verb: single_write_request_method(request),
    path: single_write_request_path(request),
    body: Some(single_write_request_body(request)),
  })
}

///|
pub fn authorize_collection_write_http(
  request : WriteCollectionRequest,
  current : CatalogObservation,
  credential_org : String,
  scope : SalesforceHttpScope,
  max_rows : Int32,
) -> Result[SalesforceHttpRequest, SalesforceHttpAdmissionIssue] {
  let rows = write_collection_request_row_count(request)
  if rows < 1 || rows > max_rows {
    return Err(RowLimit)
  }
  let operation = write_collection_request_grant_operation(request)
  if scope.operation != operation ||
    credential_org != write_collection_request_org_id(request) ||
    !write_collection_request_matches_site_scope(
      request,
      scope.namespace_id,
      scope.principal,
      scope.environment,
      scope.site_key,
      scope.site_generation,
      scope.connector_registration,
      scope.connector_revision,
      scope.resource_origin,
      scope.run_invocation_cid,
      scope.dispatch_request_cid,
    ) {
    return Err(ForeignRequest)
  }
  recheck_write_collection_request(request, current)
  .map_err(issue => Projection(issue))
  .map(_ => {
    operation,
    verb: write_collection_request_method(request),
    path: write_collection_request_path(request),
    body: Some(write_collection_request_body(request)),
  })
}

///|
pub let target_observation_grant_operation : String = "salesforce:record:observe"

///|
#derive(Eq, Debug)
pub struct RegisteredMissingTargetRead {
  operation : String
  path : String
}

///|
/// Only the GET of the same external-ID UPSERT path can project a 404 as an
/// absent Record. The Host still authenticates and funds the actual read.
pub fn registered_missing_target_read(
  write_operation : String,
  write_path : String,
) -> RegisteredMissingTargetRead? {
  if write_operation == write_upsert_grant_operation {
    Some({ operation: target_observation_grant_operation, path: write_path, })
  } else {
    None
  }
}

///|
pub fn authorize_target_observation_http(
  request : SingleWriteRequest,
  current : CatalogObservation,
  credential_org : String,
  scope : SalesforceHttpScope,
  account_conditional : Bool,
) -> Result[SalesforceHttpRequest, SalesforceHttpAdmissionIssue] {
  let operation = target_observation_grant_operation
  if single_write_request_method(request) != "PATCH" ||
    scope.operation != operation ||
    credential_org != single_write_request_org_id(request) ||
    !scope.matches_single(request) {
    return Err(ForeignRequest)
  }
  match recheck_single_write_request(request, current) {
    Ok(_) => ()
    Err(issue) => return Err(Projection(issue))
  }
  if account_conditional {
    guard single_write_request_kind(request) is SingleUpdateById(_) &&
      single_write_request_resource(request) == "Account" &&
      single_write_request_grant_operation(request) ==
      "salesforce:record:update" else {
      return Err(AccountConditionalUnavailable)
    }
  }
  Ok({
    operation,
    verb: "GET",
    path: single_write_request_path(request),
    body: None,
  })
}

///|
pub fn http_write_limits_valid(
  limits : WriteCollectionResponseLimits,
  collections : Bool,
) -> Bool {
  limits.max_bytes > 0 &&
  limits.max_bytes <= 1000000 &&
  limits.max_nodes > 0 &&
  limits.max_nodes <= 1000 &&
  limits.max_depth > 0 &&
  limits.max_depth <= 32 &&
  (if collections {
    limits.max_rows > 0 && limits.max_rows <= 200
  } else {
    limits.max_rows == 1
  })
}

///|
pub fn http_write_request_bytes_valid(max_request_bytes : Int32) -> Bool {
  max_request_bytes > 0 && max_request_bytes <= 1000000
}

///|
pub fn http_target_limits_valid(limits : TargetObservationLimits) -> Bool {
  limits.max_bytes >= 1 &&
  limits.max_bytes <= 1000000 &&
  limits.max_nodes >= 1 &&
  limits.max_nodes <= 100000 &&
  limits.max_depth >= 1 &&
  limits.max_depth <= 64 &&
  limits.max_identity_bytes >= 1 &&
  limits.max_identity_bytes <= 1000000
}

///|
pub(all) enum TargetHttpProjectionIssue {
  Rejected
  ProjectionFailure(TargetObservationIssue)
}

///|
pub fn project_target_http(
  request : SingleWriteRequest,
  status : Int32,
  body : Bytes,
  limits : TargetObservationLimits,
  allow_unresolved : Bool,
) -> Result[TargetObservation?, TargetHttpProjectionIssue] {
  if status == 404 && allow_unresolved {
    return Ok(None)
  }
  if status != 200 && allow_unresolved {
    return Err(Rejected)
  }
  prepare_target_observation(request, status, body, limits)
  .map(value => Some(value))
  .map_err(issue => ProjectionFailure(issue))
}
