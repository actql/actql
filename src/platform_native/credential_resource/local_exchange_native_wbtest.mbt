///|
async test "Local credential exchange returns the acknowledged use and never invokes it twice" {
  let root = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap()
  let sqlite = @sqlite.load_library(
    @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY").unwrap(),
  ).unwrap()
  let database = sqlite
    .open_database(root + "/local-credential-exchange.sqlite", 65536L)
    .unwrap()
  let body = b"{\"x\":1}"
  let scope : @credential.LocalCredentialScope = {
    ..local_resource_test_scope(),
    request_body_cid: @credential.local_credential_request_body_cid(body).unwrap(),
  }
  let grant = @credential.prepare_local_credential_grant(
    "local-authority-a", scope, 2000000000000L, 2,
  ).unwrap()
  let grant_cid = @credential.local_credential_grant_cid(grant)
  let service = install_native_local_credential_exchange_service(
    database,
    [
      {
        resource_origin: scope.resource_origin,
        operation: scope.operation,
        path: scope.request_path,
        secret_path: root + "/credential-file",
        verb: @http.Patch,
        max_request_bytes: 128,
        request_headers: None,
        response_headers: None,
      },
    ],
    authorization => {
      authorization.scope == scope && authorization.grant_cid == grant_cid
    },
  ).unwrap()
  let sends = Ref(0)
  let use_cid = Ref("")
  let exchange : NativeLocalCredentialExchange[String] = (request, current) => {
    guard request.body == body &&
      request.path == scope.request_path &&
      request.verb is @http.Patch &&
      request.url == scope.resource_origin + scope.request_path &&
      current() &&
      query_native_local_credential_use(service, grant, "use", scope)
      is Ok(claimed) &&
      claimed.use_cid == request.use_cid &&
      claimed.outcome == "claimed" else {
      return Err(@effect.DefinitelyNotSent("the actual use was not recorded"))
    }
    use_cid.val = request.use_cid
    sends.val += 1
    Ok({ status: 204, body: b"", headers: [], })
  }
  let granted = observe_native_local_credential_exchange(
    service,
    grant,
    "use",
    scope,
    body,
    () => true,
    exchange,
  )
  guard granted is Ok(response) else {
    fail("the original use was not returned")
  }
  assert_eq(response.use_cid, use_cid.val)
  assert_eq(response.status, 204)
  assert_eq(response.body, b"")
  assert_true(
    observe_native_local_credential_exchange(
      service,
      grant,
      "use",
      scope,
      body,
      () => true,
      exchange,
    )
    is Err(@effect.PossiblySent(CredentialExchangeOwner(UseAlreadyClaimed))),
  )
  assert_eq(sends.val, 1)
  let saved = query_native_local_credential_use(service, grant, "use", scope).unwrap()
  assert_eq(saved.use_cid, response.use_cid)
  assert_eq(saved.outcome, "succeeded")
  assert_eq(saved.status, Some(204))
  let authorized = Ref(true)
  let refused : NativeLocalCredentialExchange[String] = (_, current) => {
    authorized.val = false
    if current() {
      sends.val += 1
      Ok({ status: 204, body: b"", headers: [], })
    } else {
      Err(@effect.DefinitelyNotSent("no longer current"))
    }
  }
  assert_true(
    observe_native_local_credential_exchange(
      service,
      grant,
      "refused",
      scope,
      body,
      () => authorized.val,
      refused,
    )
    is Err(
      @effect.DefinitelyNotSent(CredentialExchangePhysical("no longer current")),
    ),
  )
  assert_eq(sends.val, 1)
  assert_eq(
    query_native_local_credential_use(service, grant, "refused", scope).unwrap().outcome,
    "failed",
  )
  database.close_checked().unwrap()
}
