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
