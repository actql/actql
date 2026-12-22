///|
pub(all) enum NativeSalesforceNamedCatalogIssue {
  InvalidCatalogConfiguration
  CatalogScopeMismatch
  MetadataAccessDenied
  MetadataAuthorizationChanged(@resource.NativeCredentialResponse)
  CatalogCredential(@resource.NativeCredentialResourceIssue)
  // Physical response evidence is retained even when it cannot form an
  // authorized Catalog. It does not permit retry with another credential use.
  MetadataReadUnavailable(@resource.NativeCredentialResponse)
  CatalogSyncFailure(
    @catalog.CatalogSyncIssue,
    @resource.NativeCredentialResponse,
  )
  CatalogObservationFailure(
    @catalog.CatalogObservationIssue,
    @resource.NativeCredentialResponse,
  )
}

///|
fn native_named_catalog_path(
  scope : @resource.NativeCredentialScope,
  binding : @catalog.CatalogObservationBinding,
  credential_org_id : String,
  api_version : String,
  resource_name : String,
) -> Result[String, NativeSalesforceNamedCatalogIssue] {
  if scope.operation != "salesforce:catalog:describe" ||
    credential_org_id != binding.org_id ||
    scope.namespace_id != binding.namespace_id ||
    scope.principal != binding.principal ||
    scope.environment != binding.environment ||
    scope.site_key != binding.site_key ||
    scope.site_generation != binding.site_generation ||
    scope.connector_registration != binding.connector_registration ||
    scope.connector_revision != binding.connector_revision ||
    scope.resource_origin != binding.resource_origin ||
    scope.run_invocation_cid != binding.run_invocation_cid ||
    scope.dispatch_request_cid != binding.dispatch_request_cid {
    return Err(CatalogScopeMismatch)
  }
  if binding.connection_revision.is_empty() ||
    binding.sync_occurrence.is_empty() ||
    api_version.length() > 32 {
    return Err(InvalidCatalogConfiguration)
  }
  guard @catalog.prepare_catalog_http_endpoint(api_version) is Some(endpoint) else {
    return Err(InvalidCatalogConfiguration)
  }
  match @catalog.catalog_http_path(endpoint, Some(resource_name)) {
    Some(path) => Ok(path)
    None => Err(InvalidCatalogConfiguration)
  }
}

///|
fn native_named_catalog_response(
  binding : @catalog.CatalogObservationBinding,
  resource_name : String,
  limits : @catalog.DescribeLimits,
  max_observation_bytes : Int32,
  response : @resource.NativeCredentialResponse,
) -> Result[@catalog.CatalogObservation, NativeSalesforceNamedCatalogIssue] {
  @catalog.project_named_catalog_http_observation(
    @catalog.SiteCatalog(binding),
    resource_name,
    response.status,
    response.body,
    response.use_cid,
    limits,
    max_observation_bytes,
  ).map_err(issue => {
    match issue {
      InvalidNamedResource => InvalidCatalogConfiguration
      UnavailableDescribe => MetadataReadUnavailable(response)
      InvalidDescribe(issue) => CatalogSyncFailure(issue, response)
      InvalidObservation(issue) => CatalogObservationFailure(issue, response)
    }
  })
}

///|
/// Describe one independently configured Provider Resource using the existing
/// credential service's exact grant, durable use claim and physical transport.
/// The returned Catalog is describe-only, never a complete inventory or write
/// permission. Retain its exact response/use with original Host custody before
/// restart; recover_named_catalog_observation restores without Provider I/O.
/// A failed/uncertain use is reconciled by that service, never automatically
/// repeated here. Provider metadata authority is separate from Effect approval.
pub fn observe_native_salesforce_named_catalog(
  service : @resource.NativeCredentialResourceService,
  grant : @credential.RemoteCredentialGrant,
  use_id : String,
  scope : @resource.NativeCredentialScope,
  binding : @catalog.CatalogObservationBinding,
  credential_org_id : String,
  api_version : String,
  resource_name : String,
  limits : @catalog.DescribeLimits,
  max_observation_bytes : Int32,
  current : () -> Bool,
) -> Result[
  (@catalog.CatalogObservation, @resource.NativeCredentialResponse),
  NativeSalesforceNamedCatalogIssue,
] {
  let path = match
    native_named_catalog_path(
      scope, binding, credential_org_id, api_version, resource_name,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if limits.max_bytes < 1 ||
    limits.max_nodes < 1 ||
    limits.max_depth < 1 ||
    limits.max_fields < 1 ||
    limits.max_name_units < 1 ||
    max_observation_bytes < 1 {
    return Err(InvalidCatalogConfiguration)
  }
  if !current() {
    return Err(MetadataAccessDenied)
  }
  let response = match
    @resource.call_native_credential_resource_guarded_request_at_path(
      service,
      grant,
      use_id,
      scope,
      Get,
      path,
      Bytes::make(0, b'\x00'),
      current,
    ) {
    Ok(value) => value
    Err(issue) => return Err(CatalogCredential(issue))
  }
  // A read can have happened even if authority was revoked during transport.
  // Keep that response and its real use evidence, without issuing a Catalog.
  if !current() {
    return Err(MetadataAuthorizationChanged(response))
  }
  native_named_catalog_response(
    binding, resource_name, limits, max_observation_bytes, response,
  ).map(value => (value, response))
}
