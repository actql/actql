///|
fn emit_local_credential_grant_account(
  writer : @encode.Writer,
  account_configuration_cid : String,
  account_id : String,
  attempt_id : String,
  authority_scope_cid : String,
  connector_registration : String,
  connector_revision : String,
  expires_unix_ms : Int64,
) -> Unit raise @encode.EncodeFailure {
  @encode.key(writer, "account_configuration_cid")
  @encode.string_value(writer, account_configuration_cid)
  @encode.key(writer, "account_id")
  @encode.string_value(writer, account_id)
  @encode.key(writer, "attempt_id")
  @encode.string_value(writer, attempt_id)
  @encode.key(writer, "authority_scope_cid")
  @encode.string_value(writer, authority_scope_cid)
  @encode.key(writer, "connector_registration")
  @encode.string_value(writer, connector_registration)
  @encode.key(writer, "connector_revision")
  @encode.string_value(writer, connector_revision)
  @encode.key(writer, "expires_unix_ms")
  @encode.string_value(writer, expires_unix_ms.to_string())
}

///|
fn emit_local_credential_grant_request(
  writer : @encode.Writer,
  principal : String,
  request_body_cid : String,
  request_cid : String,
  request_method : String,
  request_path : String,
  resource_origin : String,
  run_invocation_cid : String,
  submission_scope_cid : String,
  unit_definition_cid : String,
) -> Unit raise @encode.EncodeFailure {
  @encode.key(writer, "principal")
  @encode.string_value(writer, principal)
  @encode.key(writer, "request_body_cid")
  @encode.string_value(writer, request_body_cid)
  @encode.key(writer, "request_cid")
  @encode.string_value(writer, request_cid)
  @encode.key(writer, "request_method")
  @encode.string_value(writer, request_method)
  @encode.key(writer, "request_path")
  @encode.string_value(writer, request_path)
  @encode.key(writer, "resource_origin")
  @encode.string_value(writer, resource_origin)
  @encode.key(writer, "run_invocation_cid")
  @encode.string_value(writer, run_invocation_cid)
  @encode.key(writer, "submission_scope_cid")
  @encode.string_value(writer, submission_scope_cid)
  @encode.key(writer, "unit_definition_cid")
  @encode.string_value(writer, unit_definition_cid)
}
