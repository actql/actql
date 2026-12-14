///|
extern "js" fn scoped_salesforce_http(
  value : JsQueryHttpValue,
  build : (
    String,
    String,
    String,
    String,
    String,
    Int32,
    String,
    String,
    String,
    String,
    String,
  ) -> @catalog.SalesforceHttpScope,
) -> @catalog.SalesforceHttpScope =
  #|(scope, build) => build(scope.operation, scope.namespaceId, scope.principal, scope.environment,
  #|  scope.siteKey, scope.siteGeneration, scope.connectorRegistration, scope.connectorRevision,
  #|  scope.resourceOrigin, scope.runInvocationCid, scope.dispatchRequestCid)

///|
fn node_salesforce_http_scope(
  value : JsQueryHttpValue,
) -> @catalog.SalesforceHttpScope {
  scoped_salesforce_http(value, (
    operation,
    namespace_id,
    principal,
    environment,
    site_key,
    site_generation,
    connector_registration,
    connector_revision,
    resource_origin,
    run_invocation_cid,
    dispatch_request_cid,
  ) => {
    operation,
    namespace_id,
    principal,
    environment,
    site_key,
    site_generation,
    connector_registration,
    connector_revision,
    resource_origin,
    run_invocation_cid,
    dispatch_request_cid,
  })
}

///|
extern "js" fn node_salesforce_org(value : JsQueryHttpValue) -> String? =
  #|credential => typeof credential?.orgId === 'string' ? credential.orgId : undefined

///|
extern "js" fn node_salesforce_resolver_has_org(
  value : JsQueryHttpValue,
) -> Bool =
  #|credential => credential?.resolveSecret?.connectionOrgId !== undefined

///|
extern "js" fn node_salesforce_resolver_org(
  value : JsQueryHttpValue,
) -> String? =
  #|credential => typeof credential?.resolveSecret?.connectionOrgId === 'string' ? credential.resolveSecret.connectionOrgId : undefined

///|
fn admitted_node_salesforce_org(credential : JsQueryHttpValue) -> String {
  guard node_salesforce_org(credential) is Some(org) else { return "" }
  if node_salesforce_resolver_has_org(credential) &&
    node_salesforce_resolver_org(credential) != Some(org) {
    return ""
  }
  org
}

///|
extern "js" fn node_salesforce_http_wire(
  operation : String,
  verb : String,
  path : String,
  body : String?,
) -> JsQueryHttpValue =
  #|(operation, verb, path, body) => Object.freeze({operation, method: verb, path, body})

///|
extern "js" fn node_salesforce_target_http_wire(
  operation : String,
  verb : String,
  path : String,
  retain_original : Bool,
) -> JsQueryHttpValue =
  #|(operation, verb, path, retainOriginal) => Object.freeze({operation, method: verb, path, retainOriginal,
  #|  ...(retainOriginal ? {
  #|    headers: [['accept', 'application/json'], ['accept-encoding', 'identity']],
  #|    responseHeaders: ['etag', 'content-encoding'],
  #|  } : {}),
  #|})

///|
extern "js" fn throw_salesforce_http_error(code : String) -> Unit =
  #|code => { throw Object.assign(new Error(code), {code}); }

///|
fn unwrap_salesforce_http_request(
  result : Result[
    @catalog.SalesforceHttpRequest,
    @catalog.SalesforceHttpAdmissionIssue,
  ],
  foreign_code : String,
) -> @catalog.SalesforceHttpRequest raise SalesforceCatalogBridgeIssue {
  match result {
    Ok(request) => request
    Err(Projection(issue)) => raise WriteProjection(issue)
    Err(other) => {
      throw_salesforce_http_error(
        match other {
          RowLimit => "SalesforceCollectionRowLimitExceeded"
          AccountConditionalUnavailable =>
            "SalesforceAccountConditionalProfileUnavailable"
          _ => foreign_code
        },
      )
      raise InvalidResource
    }
  }
}

///|
#export_name("salesforceAuthorizeSingleWriteHttp")
pub fn salesforce_authorize_single_write_http(
  request : @catalog.SingleWriteRequest,
  current : @catalog.CatalogObservation,
  credential : JsQueryHttpValue,
  scope : JsQueryHttpValue,
) -> JsQueryHttpValue raise SalesforceCatalogBridgeIssue {
  let checked = unwrap_salesforce_http_request(
    @catalog.authorize_single_write_http(
      request,
      current,
      admitted_node_salesforce_org(credential),
      node_salesforce_http_scope(scope),
    ),
    "ForeignSalesforceSingleWrite",
  )
  node_salesforce_http_wire(
    checked.operation,
    checked.verb,
    checked.path,
    checked.body,
  )
}

///|
#export_name("salesforceAuthorizeCollectionWriteHttp")
pub fn salesforce_authorize_collection_write_http(
  request : @catalog.WriteCollectionRequest,
  current : @catalog.CatalogObservation,
  credential : JsQueryHttpValue,
  scope : JsQueryHttpValue,
  max_rows : Int32,
) -> JsQueryHttpValue raise SalesforceCatalogBridgeIssue {
  let checked = unwrap_salesforce_http_request(
    @catalog.authorize_collection_write_http(
      request,
      current,
      admitted_node_salesforce_org(credential),
      node_salesforce_http_scope(scope),
      max_rows,
    ),
    "ForeignSalesforceCollectionWrite",
  )
  node_salesforce_http_wire(
    checked.operation,
    checked.verb,
    checked.path,
    checked.body,
  )
}

///|
#export_name("salesforceAuthorizeTargetObservationHttp")
pub fn salesforce_authorize_target_observation_http(
  request : @catalog.SingleWriteRequest,
  current : @catalog.CatalogObservation,
  credential : JsQueryHttpValue,
  scope : JsQueryHttpValue,
  conditional : Bool,
) -> JsQueryHttpValue raise SalesforceCatalogBridgeIssue {
  let checked = unwrap_salesforce_http_request(
    @catalog.authorize_target_observation_http(
      request,
      current,
      admitted_node_salesforce_org(credential),
      node_salesforce_http_scope(scope),
      conditional,
    ),
    "ForeignSalesforceTargetObservation",
  )
  node_salesforce_target_http_wire(
    checked.operation,
    checked.verb,
    checked.path,
    conditional,
  )
}

///|
#export_name("salesforceHttpWriteLimitsValid")
pub fn salesforce_http_write_limits_valid(
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_rows : Int32,
  collections : Bool,
) -> Bool {
  @catalog.http_write_limits_valid(
    { max_bytes, max_nodes, max_depth, max_rows, },
    collections,
  )
}

///|
#export_name("salesforceHttpWriteRequestBytesValid")
pub fn salesforce_http_write_request_bytes_valid(max_bytes : Int32) -> Bool {
  @catalog.http_write_request_bytes_valid(max_bytes)
}

///|
#export_name("salesforceHttpTargetLimitsValid")
pub fn salesforce_http_target_limits_valid(
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_identity_bytes : Int32,
) -> Bool {
  @catalog.http_target_limits_valid({
    max_bytes,
    max_nodes,
    max_depth,
    max_identity_bytes,
  })
}

///|
extern "js" fn salesforce_target_http_result(
  request : @catalog.SingleWriteRequest,
  response : JsQueryHttpValue,
  record : @catalog.TargetObservation?,
  version_cid : String?,
  before_wire : String?,
) -> JsQueryHttpValue =
  #|(request, {useCid, body, statusCode}, record, versionCid, beforeWire) =>
  #|  Object.freeze({request, useCid, statusCode, body, record, versionCid, beforeWire})

///|
extern "js" fn node_salesforce_target_status(
  response : JsQueryHttpValue,
) -> Int32 =
  #|response => response.statusCode ?? 0

///|
#export_name("salesforceProjectTargetHttpObservation")
pub fn salesforce_project_target_http_observation(
  request : @catalog.SingleWriteRequest,
  response : JsQueryHttpValue,
  bytes : Bytes,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_identity_bytes : Int32,
) -> JsQueryHttpValue raise SalesforceCatalogBridgeIssue {
  match
    @catalog.project_target_http(
      request,
      node_salesforce_target_status(response),
      bytes,
      { max_bytes, max_nodes, max_depth, max_identity_bytes, },
      true,
    ) {
    Ok(record) =>
      salesforce_target_http_result(
        request,
        response,
        record,
        record.map(@catalog.target_observation_version_cid),
        record.map(@catalog.target_observation_before_value_wire),
      )
    Err(ProjectionFailure(issue)) => raise TargetObservation(issue)
    Err(Rejected) => {
      throw_salesforce_http_error("SalesforceTargetObservationRejected")
      raise InvalidResource
    }
  }
}
