///|
#cfg(target="native")
async test "a metadata read refuses undeclared operations and foreign grants before claiming or sending" {
  let root = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap()
  let database = @sqlite.load_library(
      @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY").unwrap(),
    )
    .unwrap()
    .open_database(root + "/source-metadata-grant.sqlite", 65536L)
    .unwrap()
  defer database.close_checked().unwrap()
  let parent = credential_test_scope("https://resource.example")
  let metadata = { ..parent, operation: "schema:read", }
  let grant = local_resource_test_remote_grant(metadata)
  let claims = []
  let entered = []
  let service = install_native_credential_resource_service_with_clock(
    database,
    None,
    [
      {
        resource_origin: metadata.resource_origin,
        operation: metadata.operation,
        path: "/schema",
        credential: HostResolver,
        verb: @http.Get,
        max_request_bytes: 0,
        request_headers: None,
        response_headers: None,
      },
    ],
    _ => true,
    () => 1L,
    host_resolver=true,
    claim_initial_remote_use=Some((_, id, _) => {
      claims.push(id)
      Ok(())
    }),
    retain_remote_use=Some(_ => Ok(())),
  ).unwrap()
  let send = async fn(original, selected, id) noraise {
    observe_native_remote_credential_exchange(
      service,
      original,
      id,
      selected,
      {
        route: ExactPath,
        target: @io.credential_request_target("/schema").unwrap(),
      },
      b"",
      () => true,
      (request, current) => {
        entered.push((request.operation, request.grant_cid))
        guard current() else {
          return Err(@effect.DefinitelyNotSent("read is not current"))
        }
        Ok({ status: 200, headers: [], body: b"original schema", })
      },
      body => body,
    )
  }
  let unclaimed = fn(original, id) {
    let scope = use_scope(@credential.credential_grant_cid(original))
    database.lookup_claim_ordinal(scope, id) is Ok(None) &&
    database.read(scope, id) is Err(@sqlite.NotFound)
  }
  let other = { ..metadata, operation: "other:read", }
  let undeclared = local_resource_test_remote_grant(other)
  assert_true(
    send(undeclared, other, "undeclared")
    is Err(@effect.DefinitelyNotSent(CredentialExchangeOwner(AccessDenied))),
  )
  assert_true(unclaimed(undeclared, "undeclared"))
  for
    foreign in [
      parent,
      other,
      { ..metadata, dispatch_request_cid: credential_test_cid("d"), },
    ] {
    let borrowed = local_resource_test_remote_grant(foreign)
    assert_true(
      send(borrowed, metadata, "borrowed")
      is Err(
        @effect.DefinitelyNotSent(
          CredentialExchangeOwner(
            Credential(@credential.CredentialGrantInactive),
          ),
        ),
      ),
    )
    assert_true(unclaimed(borrowed, "borrowed"))
  }
  assert_eq(claims, [])
  assert_eq(entered, [])
  let first = send(grant, metadata, "first").unwrap()
  assert_eq(first.1, b"original schema")
  revoke_native_credential_grant(service, grant).unwrap()
  assert_true(
    send(grant, metadata, "revoked")
    is Err(
      @effect.DefinitelyNotSent(
        CredentialExchangeOwner(Credential(@credential.CredentialGrantInactive)),
      ),
    ),
  )
  let cid = @credential.credential_grant_cid(grant)
  assert_true(unclaimed(grant, "revoked"))
  assert_eq(claims, ["first"])
  assert_eq(entered, [("schema:read", cid)])
}

///|
#cfg(target="native")
async test "separate database and schema metadata claims survive a lost commit reply without another send" {
  let root = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap()
  let path = root + "/metadata-claim-pair.sqlite"
  let library = @sqlite.load_library(
    @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY").unwrap(),
  ).unwrap()
  let db = library.open_database(path, 65536L).unwrap()
  let parent = credential_test_scope("https://resource.example")
  let occurrences = ["database", "schema"].map(name => {
    let scope = { ..parent, operation: name + ":read", }
    let operation : NativeCredentialOperation = {
      resource_origin: scope.resource_origin,
      operation: scope.operation,
      path: "/" + name,
      credential: HostResolver,
      verb: @http.Get,
      max_request_bytes: 0,
      request_headers: None,
      response_headers: None,
    }
    // Leave room for another use so quota cannot mask a revoked grant.
    (
      scope,
      operation,
      local_resource_test_remote_grant(scope, max_uses=2),
      name,
    )
  })
  db.begin_immediate().unwrap()
  let originals = occurrences.map(item => {
    let (scope, operation, grant, id) = item
    let claimed = claim_original_owned_credential_use(
      db,
      RemoteGrant(grant),
      id,
      1L,
      false,
      RemoteScope(scope),
      2,
      caller_transaction=true,
      target=DeclaredReadTarget({
        route: ExactPath,
        target: @io.credential_request_target(operation.path).unwrap(),
      }),
    ).unwrap()
    owned_credential_use_cid(claimed)
  })
  assert_true(originals[0] != originals[1])
  signing_claim_lose_commit_reply(db, 1)
  assert_true(db.commit() is Err(_))
  db.fence_transactions()
  db.close_checked().unwrap()

  let cold = library.open_existing_database(path, 65536L).unwrap()
  defer cold.close_checked().unwrap()
  let claims = []
  let sends = []
  let service = install_native_credential_resource_service_with_clock(
    cold,
    None,
    occurrences.map(item => item.1),
    _ => true,
    () => 2L,
    host_resolver=true,
    claim_initial_remote_use=Some((_, id, _) => {
      claims.push(id)
      Ok(())
    }),
    retain_remote_use=Some(_ => Ok(())),
  ).unwrap()
  for index, item in occurrences {
    let (scope, operation, grant, id) = item
    let key = use_scope(@credential.credential_grant_cid(grant))
    let (_, _, other_grant, other_id) = occurrences[1 - index]
    assert_true(
      query_native_credential_use(service, other_grant, id, scope)
      is Err(Credential(@credential.CredentialGrantInactive)),
    )
    let before = cold.read(key, id).unwrap()
    let status = query_native_credential_use(service, grant, id, scope).unwrap()
    assert_eq(status.use_cid, originals[index])
    assert_eq(status.outcome, "claimed")
    assert_eq(cold.lookup_claim_ordinal(key, id).unwrap(), Some(1L))
    assert_eq(cold.lookup_claim_ordinal(key, other_id).unwrap(), None)
    let request = async fn(use_id) noraise {
      observe_native_remote_credential_exchange(
        service,
        grant,
        use_id,
        scope,
        {
          route: ExactPath,
          target: @io.credential_request_target(operation.path).unwrap(),
        },
        b"",
        () => true,
        (request, _) => {
          sends.push(request.operation)
          Err(@effect.DefinitelyNotSent("unexpected metadata request"))
        },
        body => body,
      )
    }
    assert_true(
      request(id)
      is Err(@effect.PossiblySent(CredentialExchangeOwner(UseAlreadyClaimed))),
    )
    revoke_native_credential_grant(service, grant).unwrap()
    assert_true(
      request("replacement")
      is Err(
        @effect.DefinitelyNotSent(
          CredentialExchangeOwner(
            Credential(@credential.CredentialGrantInactive),
          ),
        ),
      ),
    )
    let after = cold.read(key, id).unwrap()
    assert_eq(after.revision, before.revision)
    assert_eq(after.body, before.body)
    assert_eq(cold.lookup_claim_ordinal(key, "replacement").unwrap(), None)
    assert_true(cold.read(key, "replacement") is Err(@sqlite.NotFound))
  }
  assert_eq(claims, [])
  assert_eq(sends, [])
}
