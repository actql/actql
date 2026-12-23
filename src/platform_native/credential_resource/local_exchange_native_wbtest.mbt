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
        credential: SecretFile(root + "/credential-file"),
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

///|
async test "an admitted missing target keeps the original credential return checks" {
  assert_missing_target_return(
    @http.Get,
    SecretFile("/private/provider-token"),
    b"",
  )
  assert_missing_target_return(
    @http.Post,
    HostResolver,
    b"{\"target\":\"one\"}",
  )
}

///|
async fn assert_missing_target_return(
  verb : @http.NativeHttpMethod,
  credential : NativeCredentialMaterial,
  body : Bytes,
) -> Unit raise Error {
  let root = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap()
  let sqlite = @sqlite.load_library(
    @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY").unwrap(),
  ).unwrap()
  let verb_name = connector_http_method(verb).name()
  let database = sqlite
    .open_database(
      root + "/local-credential-missing-target-" + verb_name + ".sqlite",
      65536L,
    )
    .unwrap()
  let scope : @credential.LocalCredentialScope = {
    ..local_resource_test_scope(),
    request_method: verb_name,
    request_body_cid: @credential.local_credential_request_body_cid(body).unwrap(),
  }
  let grant = @credential.prepare_local_credential_grant(
    "local-authority-a", scope, 2000000000000L, 3,
  ).unwrap()
  let service = install_native_local_credential_exchange_service(
    database,
    [
      {
        resource_origin: scope.resource_origin,
        operation: scope.operation,
        path: scope.request_path,
        credential,
        verb,
        max_request_bytes: body.length(),
        request_headers: None,
        response_headers: None,
      },
    ],
    authorization => {
      authorization.scope == scope &&
      authorization.grant_cid == @credential.local_credential_grant_cid(grant)
    },
  ).unwrap()
  let sends = Ref(0)
  let missing : NativeLocalCredentialExchange[String] = (request, current) => {
    guard current() &&
      request.path == scope.request_path &&
      request.verb == verb &&
      request.credential == credential &&
      request.local_scope == Some(scope) &&
      request.body == body else {
      return Err(@effect.DefinitelyNotSent("target is no longer current"))
    }
    sends.val += 1
    Ok({ status: 404, body: b"missing", headers: [], })
  }
  let normal = observe_native_local_credential_exchange(
    service,
    grant,
    "normal",
    scope,
    body,
    () => true,
    missing,
  )
  if verb is @http.Get {
    assert_true(
      normal
      is Err(
        @effect.PossiblySent(CredentialExchangeOwner(ResourceRejected(404))),
      ),
    )
  } else {
    // A registered POST delivers the provider rejection for classification.
    assert_eq(normal.unwrap().status, 404)
  }
  let admitted = observe_native_local_credential_exchange(
    service,
    grant,
    "missing",
    scope,
    body,
    () => true,
    missing,
    allow_missing_target=true,
  ).unwrap()
  let saved = query_native_local_credential_use(
    service, grant, "missing", scope,
  ).unwrap()
  assert_eq(admitted.status, 404)
  assert_eq(admitted.body, b"missing")
  assert_eq(admitted.use_cid, saved.use_cid)
  assert_eq(saved.outcome, "failed")
  assert_eq(saved.status, Some(404))
  let revoke_after_send : NativeLocalCredentialExchange[String] = (
    request,
    current,
  ) => {
    let response = missing(request, current)
    revoke_native_local_credential_grant(service, grant).unwrap()
    response
  }
  let revoked = observe_native_local_credential_exchange(
    service,
    grant,
    "revoked",
    scope,
    body,
    () => true,
    revoke_after_send,
    allow_missing_target=true,
  )
  assert_true(revoked is Err(@effect.PossiblySent(CredentialExchangeOwner(_))))
  assert_eq(sends.val, 3)
  database.close_checked().unwrap()
}
