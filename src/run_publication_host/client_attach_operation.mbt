///|
#derive(Eq)
pub(all) struct ClientAttachScope {
  namespace_id : String
  authority_scope_cid : String
}

///|
pub(all) struct ClientAttachRequest {
  principal_id : String
  scope : ClientAttachScope
  run_definition_cid : String
}

///|
pub(all) enum ClientAttachIssue[Cause] {
  InvalidClientRunAttach
  ClientRunAttachDenied
  ClientOperationUnavailable
  AttachHostFailure(Cause)
}

///|
pub(all) struct ClientAttachPorts[Original, Cause] {
  authorized_scope : async () -> Result[ClientAttachScope?, Cause]
  lookup : () -> Result[Original?, Cause]
  authorize : async (Original) -> Bool
  is_current : () -> Bool
  operation_unavailable : (Original) -> Bool
}

///|
fn valid_attach_text(value : String) -> Bool {
  if value.is_empty() || value.length() > 256 {
    return false
  }
  for index = 0; index < value.length(); index = index + 1 {
    let unit = value[index].to_int()
    if unit < 32 || unit == 127 {
      return false
    }
  }
  true
}

///|
/// Reattaching reads the saved original without checking or dispatching its
/// Program. Authorization precedes disclosure of an unsupported original.
pub async fn[Original, Cause] client_attach_run(
  request : ClientAttachRequest,
  ports : ClientAttachPorts[Original, Cause],
) -> Result[Original, ClientAttachIssue[Cause]] {
  guard valid_attach_text(request.principal_id) &&
    valid_attach_text(request.scope.namespace_id) &&
    valid_client_request_cid(request.scope.authority_scope_cid) &&
    valid_client_request_cid(request.run_definition_cid) else {
    return Err(InvalidClientRunAttach)
  }
  match (ports.authorized_scope)() {
    Ok(Some(scope)) if scope == request.scope => ()
    Ok(_) => return Err(ClientRunAttachDenied)
    Err(cause) => return Err(AttachHostFailure(cause))
  }
  let original = match (ports.lookup)() {
    Ok(Some(original)) => original
    Ok(None) => return Err(ClientRunAttachDenied)
    Err(cause) => return Err(AttachHostFailure(cause))
  }
  guard (ports.authorize)(original) && (ports.is_current)() else {
    return Err(ClientRunAttachDenied)
  }
  if (ports.operation_unavailable)(original) {
    Err(ClientOperationUnavailable)
  } else {
    Ok(original)
  }
}
