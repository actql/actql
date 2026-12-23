///|
test "Remote initial claim refusal consumes no ordinal and creates no nominal use" {
  let (database, client, origin, secret) = remote_retention_physical_fixture(
    ".initial-refused",
  )
  let scope = credential_test_scope(origin)
  let grant = local_resource_test_remote_grant(scope)
  let mut claims = 0
  let mut retained = 0
  let mut send_authorizations = 0
  let service = install_native_credential_resource_service_with_clock(
    database,
    Some(client),
    [
      {
        resource_origin: origin,
        operation: scope.operation,
        path: "/credential",
        secret_path: secret,
        verb: @http.Get,
        max_request_bytes: 0,
        request_headers: None,
        response_headers: None,
      },
    ],
    authorization => {
      if authorization.stage == "send" {
        send_authorizations += 1
      }
      true
    },
    () => 1L,
    claim_initial_remote_use=Some((original_grant, original_id, original_scope) => {
      claims += 1
      if !physical_equal(original_grant, grant) {
        return Err(InvalidConfiguration)
      }
      if original_id != "original-use" ||
        original_scope.dispatch_request_cid != scope.dispatch_request_cid {
        return Err(InvalidConfiguration)
      }
      Err(Journal(@sqlite.CapacityExceeded))
    }),
    retain_remote_use=Some(_ => {
      retained += 1
      Ok(())
    }),
  ).unwrap()
  assert_true(
    call_native_credential_resource(service, grant, "original-use", scope)
    is Err(Journal(@sqlite.CapacityExceeded)),
  )
  assert_true(
    query_native_credential_use(service, grant, "original-use", scope)
    is Err(Journal(@sqlite.NotFound)),
  )
  // Inspect the existing ordinal Owner after refusal, not only a callback count.
  assert_true(
    database
    .claim_ordinal_action(
      use_scope(@credential.credential_grant_cid(grant)),
      "original-use",
      2L,
    )
    .unwrap()
    is @sqlite.Fresh(1L),
  )
  assert_eq(claims, 1)
  assert_eq(retained, 0)
  assert_eq(send_authorizations, 0)
  assert_true(client.close())
  database.close()
}

///|
test "Remote original use replay skips initial claim and preserves unresolved custody" {
  let (database, client, origin, secret) = remote_retention_physical_fixture(
    ".initial-replay",
  )
  let scope = credential_test_scope(origin)
  let grant = local_resource_test_remote_grant(scope)
  let mut claims = 0
  let mut retained = 0
  let mut send_authorizations = 0
  let service = install_native_credential_resource_service_with_clock(
    database,
    Some(client),
    [
      {
        resource_origin: origin,
        operation: scope.operation,
        path: "/credential",
        secret_path: secret,
        verb: @http.Get,
        max_request_bytes: 0,
        request_headers: None,
        response_headers: None,
      },
    ],
    authorization => {
      if authorization.stage == "send" {
        send_authorizations += 1
      }
      true
    },
    () => 1L,
    claim_initial_remote_use=Some((_, _, _) => {
      claims += 1
      if claims != 1 {
        return Err(AccessDenied)
      }
      Ok(())
    }),
    retain_remote_use=Some(_ => {
      retained += 1
      Err(Journal(@sqlite.CapacityExceeded))
    }),
  ).unwrap()
  assert_true(
    call_native_credential_resource(service, grant, "original-use", scope)
    is Err(Journal(@sqlite.CapacityExceeded)),
  )
  let original = query_native_credential_use(
    service, grant, "original-use", scope,
  ).unwrap()
  let original_record = database
    .read(use_scope(@credential.credential_grant_cid(grant)), "original-use")
    .unwrap()
  assert_eq(original.outcome, "claimed")
  assert_true(
    call_native_credential_resource(service, grant, "original-use", scope)
    is Err(UseAlreadyClaimed),
  )
  let replay = query_native_credential_use(
    service, grant, "original-use", scope,
  ).unwrap()
  assert_eq(replay.use_cid, original.use_cid)
  assert_eq(replay.outcome, original.outcome)
  assert_eq(replay.status, original.status)
  let after = database
    .read(use_scope(@credential.credential_grant_cid(grant)), "original-use")
    .unwrap()
  assert_eq(after.revision, original_record.revision)
  assert_eq(after.body, original_record.body)
  assert_eq(claims, 1)
  assert_eq(retained, 1)
  assert_eq(send_authorizations, 0)
  assert_true(client.close())
  database.close()
}

///|
test "Remote initial claim cannot bypass current permission before use selection" {
  let (database, client, origin, secret) = remote_retention_physical_fixture(
    ".initial-current",
  )
  let scope = credential_test_scope(origin)
  let grant = local_resource_test_remote_grant(scope)
  let mut current = true
  let mut retained = 0
  let service = install_native_credential_resource_service_with_clock(
    database,
    Some(client),
    [
      {
        resource_origin: origin,
        operation: scope.operation,
        path: "/credential",
        secret_path: secret,
        verb: @http.Get,
        max_request_bytes: 0,
        request_headers: None,
        response_headers: None,
      },
    ],
    _ => true,
    () => 1L,
    claim_initial_remote_use=Some((_, _, _) => {
      current = false
      Ok(())
    }),
    retain_remote_use=Some(_ => {
      retained += 1
      Ok(())
    }),
  ).unwrap()
  assert_true(
    call_native_credential_resource_guarded_request_at_path(
      service,
      grant,
      "original-use",
      scope,
      @http.Get,
      "/credential",
      b"",
      () => current,
    )
    is Err(AccessDenied),
  )
  assert_true(
    query_native_credential_use(service, grant, "original-use", scope)
    is Err(Journal(@sqlite.NotFound)),
  )
  assert_true(
    database
    .claim_ordinal_action(
      use_scope(@credential.credential_grant_cid(grant)),
      "original-use",
      2L,
    )
    .unwrap()
    is @sqlite.Fresh(1L),
  )
  assert_eq(retained, 0)
  assert_true(client.close())
  database.close()
}

///|
async test "declared HTTP read spends one ordinal on each exact authorised page" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY")
    is Some(sqlite_path) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_CREDENTIAL_JOURNAL") is Some(journal) else {
    fail("actual credential Journal required")
  }
  let database = @sqlite.load_library(sqlite_path)
    .unwrap()
    .open_database(journal + ".read-pages", 65536L)
    .unwrap()
  defer database.close()
  let scope = credential_test_scope("https://resource.example")
  let grant = local_resource_test_remote_grant(scope)
  let grant_cid = @credential.credential_grant_cid(grant)
  let stages = []
  let sent = []
  let allowed = Ref(true)
  let now = Ref(1L)
  let service = install_native_credential_resource_service_with_clock(
    database,
    None,
    [
      {
        resource_origin: scope.resource_origin,
        operation: scope.operation,
        path: "/records",
        secret_path: "/unused",
        verb: @http.Get,
        max_request_bytes: 0,
        request_headers: None,
        response_headers: None,
      },
    ],
    authorization => {
      stages.push(authorization.stage)
      allowed.val
    },
    () => now.val,
    claim_initial_remote_use=Some((_, _, _) => Ok(())),
    retain_remote_use=Some(_ => Ok(())),
  ).unwrap()
  let send = async fn(id, path, status) noraise {
    observe_native_remote_credential_exchange(
      service,
      grant,
      id,
      scope,
      @io.credential_request_target(path).unwrap(),
      b"",
      () => true,
      (request, current) => {
        if !current() {
          return Err(@effect.DefinitelyNotSent(()))
        }
        match database.read(use_scope(grant_cid), id) {
          Ok(saved) if (@utf8.decode(saved.body) catch { _ => "" }).has_suffix(
              "\n" + path,
            ) => ()
          _ => return Err(@effect.DefinitelyNotSent(()))
        }
        sent.push(request.path)
        Ok({ status, body: b"page", headers: [], })
      },
      _ => true,
    )
  }
  assert_true(send("foreign", "/records-other?cursor=1", 200) is Err(_))
  assert_eq(stages, [])
  allowed.val = false
  assert_true(send("denied", "/records?cursor=1", 200) is Err(_))
  assert_true(
    database.read(use_scope(grant_cid), "denied") is Err(@sqlite.NotFound),
  )
  allowed.val = true
  assert_eq(send("first", "/records?cursor=a", 429).unwrap().0.status, 429)
  assert_eq(send("second", "/records?cursor=b", 200).unwrap().0.status, 200)
  assert_true(
    send("second", "/records?cursor=c", 200)
    is Err(@effect.PossiblySent(CredentialExchangeOwner(UseAlreadyClaimed))),
  )
  let original = database.read(use_scope(grant_cid), "second").unwrap()
  assert_true(
    read_owned_credential_use(
      service,
      RemoteGrant(grant),
      "second",
      target=Some(FixedPath("/records")),
    )
    is Err(Journal(@sqlite.Collision)),
  )
  assert_true(
    read_owned_credential_use(
      service,
      RemoteGrant(grant),
      "second",
      target=Some(
        DeclaredReadTarget(
          @io.credential_request_target("/records?cursor=c").unwrap(),
        ),
      ),
    )
    is Err(Journal(@sqlite.Collision)),
  )
  now.val = native_credential_scope_expiry(grant, scope).unwrap()
  assert_true(
    send("second", "/records?cursor=b", 200)
    is Err(
      @effect.DefinitelyNotSent(
        CredentialExchangeOwner(Credential(@credential.CredentialGrantInactive)),
      ),
    ),
  )
  assert_true(
    send("after-expiry", "/records?cursor=c", 200)
    is Err(
      @effect.DefinitelyNotSent(
        CredentialExchangeOwner(Credential(@credential.CredentialGrantInactive)),
      ),
    ),
  )
  assert_eq(
    database.lookup_claim_ordinal(use_scope(grant_cid), "after-expiry").unwrap(),
    None,
  )
  let retained = database.read(use_scope(grant_cid), "second").unwrap()
  assert_eq(retained.revision, original.revision)
  assert_eq(retained.body, original.body)
  assert_eq(sent, ["/records?cursor=a", "/records?cursor=b"])
  assert_eq(stages, [
    "claim", "claim", "send", "http-return", "claim", "send", "http-return", "claim",
  ])
}
