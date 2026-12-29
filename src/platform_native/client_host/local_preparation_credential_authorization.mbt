///|
// Original request matching for the distinct current read operation. A match
// is not authority, a grant acknowledgement, or a physical use observation.
fn local_preparation_raw_request_matches(
  grant : @credential.LocalPreparationCredentialGrant,
  authorization : @credential_resource.NativeLocalPreparationCredentialAuthorization,
) -> Bool {
  let scope = @credential.local_preparation_credential_grant_scope(grant)
  if authorization.scope != scope ||
    authorization.grant_cid !=
    @credential.local_preparation_credential_grant_cid(grant) ||
    !@credential.local_preparation_operation_matches(
      scope.connector_registration,
      scope.operation,
      @http_effects.installed_effect_preparation_observation,
    ) {
    return false
  }
  match (authorization.stage, authorization.use_cid, authorization.request) {
    ("query", None, None) => true
    ("return", Some(cid), None) => !cid.is_empty()
    ("raw-query" | "raw-return", Some(cid), Some(request)) =>
      !cid.is_empty() &&
      request.verb == @http.Get &&
      request.path == scope.request_path &&
      request.body.length() == 0 &&
      scope.request_method == "GET"
    _ => false
  }
}
