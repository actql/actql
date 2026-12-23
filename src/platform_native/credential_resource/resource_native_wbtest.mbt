///|
fn credential_test_cid(digit : String) -> String {
  "sha256:" + digit.repeat(64)
}

///|
fn credential_test_scope(origin : String) -> NativeCredentialScope {
  {
    principal: "principal-a",
    namespace_id: "namespace-a",
    environment: "test",
    site_key: "site-a",
    site_generation: 2,
    runtime_bundle_cid: credential_test_cid("a"),
    connector_registration: "http-source",
    connector_revision: "http-source/1",
    resource_origin: origin,
    operation: "records:read",
    run_invocation_cid: credential_test_cid("b"),
    task_attempt: 3,
    dispatch_request_cid: credential_test_cid("c"),
  }
}

///|
test "native credential resource installation requires an HTTPS authority" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_LIBRARY") is Some(http_path) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY") is Some(sqlite_path) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_CA") is Some(ca) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_CERT") is Some(cert) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_KEY") is Some(key) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_CREDENTIAL_JOURNAL")
    is Some(journal_path) else {
    return
  }
  let sqlite = @sqlite.load_library(sqlite_path).unwrap()
  let database = sqlite
    .open_database(journal_path + ".origins", 65536L)
    .unwrap()
  let http = @http.load_library(http_path).unwrap()
  let client = http.create_client(ca, cert, key, 1024L, 2000, 5000).unwrap()
  let install = origin => {
    install_native_credential_resource_service(
      database,
      client,
      [
        {
          resource_origin: origin,
          operation: "records:read",
          path: "/records",
          verb: @http.Get,
          max_request_bytes: 0,
          request_headers: None,
          response_headers: None,
          credential: SecretFile("/unused"),
        },
      ],
      _ => true,
    )
  }
  assert_true(install("https://resource.example:8443") is Ok(_))
  for
    invalid in [
      "https://", "http://resource.example", "https://user@resource.example", "https://resource.example/records",
      "https://resource .example", "https://resource\t.example", "https://resource\u{a0}.example",
      "https://resource.example?query", "https://resource.example#fragment",
    ] {
    assert_true(install(invalid) is Err(InvalidConfiguration))
  }
  client.close_checked().unwrap()
  database.close_checked().unwrap()
}

///|
test "native credential resource consumes one durable scoped use" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_LIBRARY") is Some(http_path) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY") is Some(sqlite_path) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_CRYPTO_LIBRARY") is Some(crypto_path) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_URL") is Some(origin) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_CA") is Some(ca) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_CERT") is Some(cert) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_KEY") is Some(key) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_SECRET") is Some(secret) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_CREDENTIAL_GRANT_BODY")
    is Some(grant_body) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_CREDENTIAL_GRANT_CID")
    is Some(grant_cid) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_CREDENTIAL_KEY_ID") is Some(key_id) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_CREDENTIAL_SIGNATURE")
    is Some(signature) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_CREDENTIAL_PUBLIC_KEY")
    is Some(public_key) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_CREDENTIAL_JOURNAL")
    is Some(journal_path) else {
    println(
      "SKIP: native credential resource consumes one durable scoped use requires the signed mTLS fixture",
    )
    return
  }
  let sqlite = @sqlite.load_library(sqlite_path).unwrap()
  let database = sqlite.open_database(journal_path, 65536L).unwrap()
  let http = @http.load_library(http_path).unwrap()
  let client = http.create_client(ca, cert, key, 1024L, 2000, 5000).unwrap()
  let stages : Array[String] = []
  let service = install_native_credential_resource_service(
    database,
    client,
    [
      {
        resource_origin: origin,
        operation: "records:read",
        path: "/credential-durable-use",
        verb: @http.Get,
        max_request_bytes: 0,
        request_headers: Some(
          @io.credential_request_headers([("x-request-proof", "credential")]).unwrap(),
        ),
        response_headers: Some(
          @io.credential_response_header_names(["x-proof"]).unwrap(),
        ),
        credential: SecretFile(secret),
      },
    ],
    fn(value) {
      stages.push(value.stage)
      true
    },
  ).unwrap()
  let scope = credential_test_scope(origin)
  let envelope = @credential.admit_credential_signature_envelope(
    "actql-remote-credential-grant-signature/0.1", key_id, grant_cid, grant_body,
    signature,
  ).unwrap()
  let signature_library = @signature.load_library(crypto_path).unwrap()
  let grant = admit_signed_native_credential_grant(
    signature_library,
    envelope,
    [
      {
        issuer_authority: "credential-authority-a",
        key_id,
        public_key_pem: public_key,
        admit_new_grants: true,
      },
    ],
  ).unwrap()
  let altered_signature = (if signature.has_prefix("A") { "B" } else { "A" }) +
    signature.unsafe_substring(start=1, end=signature.length())
  let altered_envelope = @credential.admit_credential_signature_envelope(
    "actql-remote-credential-grant-signature/0.1", key_id, grant_cid, grant_body,
    altered_signature,
  ).unwrap()
  assert_true(
    admit_signed_native_credential_grant(signature_library, altered_envelope, [
      {
        issuer_authority: "credential-authority-a",
        key_id,
        public_key_pem: public_key,
        admit_new_grants: true,
      },
    ])
    is Err(Credential(@credential.InvalidCredentialSignature)),
  )
  let expires_at = 2000000000000L
  let clock_database = sqlite
    .open_database(journal_path + ".clock", 65536L)
    .unwrap()
  let clock_client = http
    .create_client(ca, cert, key, 1024L, 2000, 5000)
    .unwrap()
  let mut clock_now = expires_at - 1L
  let clock_service = install_native_credential_resource_service_with_clock(
    clock_database,
    Some(clock_client),
    [
      {
        resource_origin: origin,
        operation: "records:read",
        path: "/credential-durable-use",
        verb: @http.Get,
        max_request_bytes: 0,
        request_headers: None,
        response_headers: None,
        credential: SecretFile(secret),
      },
    ],
    _ => true,
    fn() { clock_now },
  ).unwrap()
  ignore(
    call_native_credential_resource(
      clock_service, grant, "clock-before-restart", scope,
    ).unwrap(),
  )
  ignore(clock_client.close())
  clock_database.close()
  clock_now = expires_at - 2L
  let rollback_database = sqlite
    .open_database(journal_path + ".clock", 65536L)
    .unwrap()
  let rollback_client = http
    .create_client(ca, cert, key, 1024L, 2000, 5000)
    .unwrap()
  let rollback_service = install_native_credential_resource_service_with_clock(
    rollback_database,
    Some(rollback_client),
    [
      {
        resource_origin: origin,
        operation: "records:read",
        path: "/credential-durable-use",
        verb: @http.Get,
        max_request_bytes: 0,
        request_headers: None,
        response_headers: None,
        credential: SecretFile(secret),
      },
    ],
    _ => true,
    fn() { clock_now },
  ).unwrap()
  guard call_native_credential_resource(
      rollback_service, grant, "clock-after-restart", scope,
    )
    is Err(TrustedClockRollback) else {
    fail("credential clock rollback survived a process restart")
  }
  ignore(rollback_client.close())
  rollback_database.close()
  let expiry_database = sqlite
    .open_database(journal_path + ".expiry", 65536L)
    .unwrap()
  let expiry_client = http
    .create_client(ca, cert, key, 1024L, 2000, 5000)
    .unwrap()
  clock_now = expires_at - 1L
  let expiry_service = install_native_credential_resource_service_with_clock(
    expiry_database,
    Some(expiry_client),
    [
      {
        resource_origin: origin,
        operation: "records:read",
        path: "/credential-durable-use",
        verb: @http.Get,
        max_request_bytes: 0,
        request_headers: None,
        response_headers: None,
        credential: SecretFile(secret),
      },
    ],
    authorization => {
      if authorization.stage == "claim" {
        clock_now = expires_at
      }
      true
    },
    fn() { clock_now },
  ).unwrap()
  guard call_native_credential_resource(
      expiry_service, grant, "expires-before-send", scope,
    )
    is Err(Credential(@credential.CredentialGrantInactive)) else {
    fail("credential expiry during authorization started resource I/O")
  }
  let expired_status = query_native_credential_use(
    expiry_service, grant, "expires-before-send", scope,
  ).unwrap()
  assert_eq(expired_status.outcome, "failed")
  ignore(expiry_client.close())
  expiry_database.close()
  let exact_database = sqlite
    .open_database(journal_path + ".exact-expiry", 65536L)
    .unwrap()
  let exact_client = http
    .create_client(ca, cert, key, 1024L, 2000, 5000)
    .unwrap()
  let exact_service = install_native_credential_resource_service_with_clock(
    exact_database,
    Some(exact_client),
    [
      {
        resource_origin: origin,
        operation: "records:read",
        path: "/credential-durable-use",
        verb: @http.Get,
        max_request_bytes: 0,
        request_headers: None,
        response_headers: None,
        credential: SecretFile(secret),
      },
    ],
    _ => true,
    fn() { expires_at },
  ).unwrap()
  guard call_native_credential_resource(
      exact_service, grant, "exact-expiry", scope,
    )
    is Err(Credential(@credential.CredentialGrantInactive)) else {
    fail("credential grant remained active at its expiry instant")
  }
  guard query_native_credential_use(exact_service, grant, "exact-expiry", scope)
    is Err(Journal(@sqlite.NotFound)) else {
    fail("expired credential use was durably claimed")
  }
  ignore(exact_client.close())
  exact_database.close()
  let response = call_native_credential_resource(service, grant, "use-a", scope).unwrap()
  assert_eq(response.status, 200)
  assert_eq(response.body, b"{\"authorized\":true}")
  assert_eq(
    response.headers.map(field => (field.name, field.value, field.occurrences)),
    [("x-proof", "credential", 1)],
  )
  let status = query_native_credential_use(service, grant, "use-a", scope).unwrap()
  assert_eq(status.use_cid, response.use_cid)
  assert_eq(status.outcome, "succeeded")
  assert_eq(status.status, Some(200))
  assert_eq(stages, ["claim", "send", "http-return", "query", "return"])
  // While the grant is active, retries and new uses reach the durable claim.
  guard call_native_credential_resource(service, grant, "use-a", scope)
    is Err(UseAlreadyClaimed) else {
    fail("active credential retry did not retain the original use")
  }
  guard call_native_credential_resource(service, grant, "use-b", scope)
    is Err(Journal(@sqlite.CapacityExceeded)) else {
    fail("credential use ceiling was not durable")
  }
  assert_eq(stages, [
    "claim", "send", "http-return", "query", "return", "claim", "claim",
  ])
  revoke_native_credential_grant(service, grant).unwrap()
  for use_id in ["revoked", "use-a", "use-b"] {
    guard call_native_credential_resource(service, grant, use_id, scope)
      is Err(Credential(@credential.CredentialGrantInactive)) else {
      fail("revoked credential grant reached claim or resource I/O")
    }
  }
  assert_eq(stages, [
    "claim", "send", "http-return", "query", "return", "claim", "claim",
  ])
  for use_id in ["revoked", "use-b"] {
    assert_true(
      database.read(use_scope(grant_cid), use_id) is Err(@sqlite.NotFound),
    )
    assert_true(
      database.read(outcome_scope(grant_cid), use_id) is Err(@sqlite.NotFound),
    )
  }
  let expired_grant = @credential.prepare_grant(
    "credential-authority-a",
    scope.principal,
    scope.namespace_id,
    scope.environment,
    scope.site_key,
    scope.site_generation,
    scope.runtime_bundle_cid,
    scope.connector_registration,
    scope.connector_revision,
    scope.resource_origin,
    scope.operation,
    scope.run_invocation_cid,
    scope.task_attempt,
    credential_test_cid("d"),
    10L,
    1,
  ).unwrap()
  let expired_scope : NativeCredentialScope = {
    ..scope,
    dispatch_request_cid: credential_test_cid("d"),
  }
  guard call_native_credential_resource(
      service, expired_grant, "expired", expired_scope,
    )
    is Err(Credential(@credential.CredentialGrantInactive)) else {
    fail("expired credential grant consumed a durable use")
  }
  guard query_native_credential_use(
      service, expired_grant, "expired", expired_scope,
    )
    is Err(Journal(@sqlite.NotFound)) else {
    fail("expired credential use was durably claimed")
  }
  let foreign : NativeCredentialScope = { ..scope, operation: "records:write", }
  guard call_native_credential_resource(service, grant, "foreign", foreign)
    is Err(AccessDenied) else {
    fail("foreign credential operation was accepted")
  }
  assert_true(client.close())
  database.close()
  let reopened_database = sqlite.open_database(journal_path, 65536L).unwrap()
  let reopened_client = http
    .create_client(ca, cert, key, 1024L, 2000, 5000)
    .unwrap()
  let reopened = install_native_credential_resource_service(
    reopened_database,
    reopened_client,
    [
      {
        resource_origin: origin,
        operation: "records:read",
        path: "/credential-durable-use",
        verb: @http.Get,
        max_request_bytes: 0,
        request_headers: None,
        response_headers: None,
        credential: SecretFile(secret),
      },
    ],
    fn(_) { true },
  ).unwrap()
  let recovered = query_native_credential_use(reopened, grant, "use-a", scope).unwrap()
  assert_eq(recovered.use_cid, response.use_cid)
  assert_eq(recovered.outcome, "succeeded")
  guard call_native_credential_resource(
      reopened, grant, "restart-revoked", scope,
    )
    is Err(Credential(@credential.CredentialGrantInactive)) else {
    fail("restart lost durable credential revocation")
  }
  ignore(reopened_client.close())
  reopened_database.close()
}

///|
test "Native Remote classifies unsent, interrupted and received HTTP before authorizing disclosure" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_PREPARATION_RETURN_URL")
    is Some(origin) else {
    return
  }
  let directory = @env.get_env_var("ACTQL_TEST_NATIVE_CREDENTIAL_RETURN_ROOT").unwrap() +
    "/remote"
  let root = @filesystem.open_private_root(directory).unwrap()
  let writer = root.create_writer("remote-credential-pending", 32L).unwrap()
  writer.append(b"fixture-token\n").unwrap()
  writer.seal("remote-credential").unwrap() |> ignore
  let secret = directory + "/remote-credential"
  let sqlite = @sqlite.load_library(
    @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY").unwrap(),
  ).unwrap()
  let database = sqlite
    .open_database(directory + "/remote-return.sqlite", 65536L)
    .unwrap()
  let http = @http.load_library(
    @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_LIBRARY").unwrap(),
  ).unwrap()
  let client = http
    .create_authenticated_client(
      @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_CA").unwrap(),
      @http.Bearer(secret),
      1024L,
      2000,
      5000,
    )
    .unwrap()
  let scope = { ..credential_test_scope(origin), operation: "records:update", }
  let grant = @credential.prepare_grant(
    "credential-authority-a",
    scope.principal,
    scope.namespace_id,
    scope.environment,
    scope.site_key,
    scope.site_generation,
    scope.runtime_bundle_cid,
    scope.connector_registration,
    scope.connector_revision,
    scope.resource_origin,
    scope.operation,
    scope.run_invocation_cid,
    scope.task_attempt,
    scope.dispatch_request_cid,
    2000000000000L,
    7,
  ).unwrap()
  let grant_cid = @credential.credential_grant_cid(grant)
  let use_id = Ref("admitted")
  let path = "/credential-return"
  let recorded : Array[Bytes] = []
  let service = install_native_credential_resource_service(
    database,
    client,
    [
      {
        resource_origin: origin,
        operation: scope.operation,
        path,
        credential: SecretFile(secret),
        verb: @http.Patch,
        max_request_bytes: 1024,
        request_headers: None,
        response_headers: @io.credential_response_header_names(["etag"]),
      },
    ],
    facts => {
      if facts.stage == "send" && use_id.val == "unsent" {
        return false
      }
      if facts.stage == "http-return" {
        guard facts.use_cid is Some(_) &&
          facts.request is Some(request) &&
          request.verb == @http.Patch &&
          request.path == path &&
          request.body == @utf8.encode(use_id.val) else {
          return false
        }
        recorded.push(
          database.read(outcome_scope(grant_cid), use_id.val).unwrap().body,
        )
        if use_id.val == "withheld" {
          return false
        }
        if use_id.val == "revoked" {
          database
          .insert(revocation_scope(), grant_cid, @utf8.encode(grant_cid))
          .unwrap()
          |> ignore
        }
      }
      true
    },
  ).unwrap()
  let call = () => {
    call_native_credential_resource_guarded_request_at_path(
      service,
      grant,
      use_id.val,
      scope,
      @http.Patch,
      path,
      @utf8.encode(use_id.val),
      () => true,
    )
  }
  let admitted = call().unwrap()
  assert_eq(admitted.status, 200)
  assert_eq(admitted.body, b"{\"retained\":true}")
  assert_true(
    admitted.headers
    is [{ name: "etag", value: "\"fixture\"", occurrences: 1, }],
  )
  use_id.val = "rejected"
  let rejected = call().unwrap()
  assert_eq(rejected.status, 403)
  assert_eq(rejected.body, b"{\"refused\":true}")
  use_id.val = "redirected"
  assert_true(call() is Err(ResourceRejected(302)))
  use_id.val = "unsent"
  assert_true(call() is Err(AccessDenied))
  assert_eq(
    database.read(outcome_scope(grant_cid), "unsent").unwrap().body,
    b"failed\n",
  )
  use_id.val = "stopped"
  assert_true(call() is Err(Transport(_)))
  assert_eq(
    database.read(outcome_scope(grant_cid), "stopped").unwrap().body,
    b"unknown\n",
  )
  use_id.val = "withheld"
  assert_true(call() is Err(AccessDenied))
  assert_true(call() is Err(UseAlreadyClaimed))
  assert_eq(
    database.read(outcome_scope(grant_cid), "withheld").unwrap().body,
    b"succeeded\n200",
  )
  use_id.val = "revoked"
  for _ in 0..<2 {
    assert_true(call() is Err(Credential(@credential.CredentialGrantInactive)))
  }
  assert_eq(recorded, [
    b"succeeded\n200", b"failed\n403", b"unknown\n302", b"succeeded\n200", b"succeeded\n200",
  ])
  assert_eq(
    database.read(outcome_scope(grant_cid), "revoked").unwrap().body,
    b"succeeded\n200",
  )
  assert_true(client.close())
  database.close_checked().unwrap()
}
