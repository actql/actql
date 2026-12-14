///|
pub(all) enum NativeSalesforcePreviewIssue {
  InvalidLimits
  ForeignScope
  Catalog(@catalog.WriteProjectionIssue)
  Credential(@resource.NativeCredentialResourceIssue)
  Observation(@catalog.TargetObservationIssue)
}

///|
/// Read the real target under its separate observe grant and the credential's
/// locally configured org. The checked request must match the current Catalog,
/// Site scope and installed physical path before I/O. Returned Provider facts
/// confer neither Preview approval nor write authority; the caller still owns
/// whole-Preview admission, input pins, Checkpoint persistence and cleanup.
pub fn observe_native_salesforce_effect_target(
  service : @resource.NativeCredentialResourceService,
  grant : @credential.RemoteCredentialGrant,
  use_id : String,
  scope : @resource.NativeCredentialScope,
  credential_org_id : String,
  request : @catalog.SingleWriteRequest,
  current_catalog : @catalog.CatalogObservation,
  limits : @catalog.TargetObservationLimits,
) -> Result[
  (String, @catalog.TargetObservation, @catalog.TargetPreviewRow),
  NativeSalesforcePreviewIssue,
] {
  if !native_salesforce_target_limits_valid(limits) {
    return Err(InvalidLimits)
  }
  let http = match
    @catalog.authorize_target_observation_http(
      request,
      current_catalog,
      credential_org_id,
      native_salesforce_http_scope(scope),
      false,
    ) {
    Ok(value) => value
    Err(Projection(issue)) => return Err(Catalog(issue))
    Err(_) => return Err(ForeignScope)
  }
  let response = match
    @resource.call_native_credential_resource_at_path(
      service,
      grant,
      use_id,
      scope,
      http.path,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Credential(issue))
  }
  native_salesforce_target_preview(request, response, limits)
}

///|
fn native_salesforce_http_scope(
  scope : @resource.NativeCredentialScope,
) -> @catalog.SalesforceHttpScope {
  {
    operation: scope.operation,
    namespace_id: scope.namespace_id,
    principal: scope.principal,
    environment: scope.environment,
    site_key: scope.site_key,
    site_generation: scope.site_generation,
    connector_registration: scope.connector_registration,
    connector_revision: scope.connector_revision,
    resource_origin: scope.resource_origin,
    run_invocation_cid: scope.run_invocation_cid,
    dispatch_request_cid: scope.dispatch_request_cid,
  }
}

///|
fn native_salesforce_target_limits_valid(
  limits : @catalog.TargetObservationLimits,
) -> Bool {
  @catalog.http_target_limits_valid(limits)
}

///|
// Shared projection of the physical original; response retention, whole
// Preview admission and current authority remain with the calling Host Owner.
fn native_salesforce_target_preview(
  request : @catalog.SingleWriteRequest,
  response : @resource.NativeCredentialResponse,
  limits : @catalog.TargetObservationLimits,
) -> Result[
  (String, @catalog.TargetObservation, @catalog.TargetPreviewRow),
  NativeSalesforcePreviewIssue,
] {
  let observation = match
    @catalog.project_target_http(
      request,
      response.status,
      response.body,
      limits,
      false,
    ) {
    Ok(Some(value)) => value
    Err(ProjectionFailure(issue)) => return Err(Observation(issue))
    Ok(None) | Err(Rejected) => return Err(Observation(InvalidRecord))
  }
  let row = match
    @catalog.prepare_observed_target_preview_row(
      request,
      observation,
      limits.max_identity_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Observation(issue))
  }
  Ok((response.use_cid, observation, row))
}
