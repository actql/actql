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
        credential: SecretFile(secret),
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
        credential: SecretFile(secret),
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
        credential: SecretFile(secret),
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
  test_declared_http_read(Get)
}

///|
async test "declared JSON POST read uses the same claim send and return" {
  test_declared_http_read(Post)
}

///|
async fn test_declared_http_read(verb : @http.NativeHttpMethod) -> Unit {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY")
    is Some(sqlite_path) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_CREDENTIAL_JOURNAL") is Some(journal) else {
    fail("actual credential Journal required")
  }
  let post = verb is @http.Post
  let body = if post { b"{\"limit\":1}" } else { b"" }
  let suffix = if post { ".read-post" } else { ".read-pages" }
  let database = @sqlite.load_library(sqlite_path)
    .unwrap()
    .open_database(journal + suffix, 65536L)
    .unwrap()
  defer database.close()
  let scope = credential_test_scope("https://resource.example")
  let grant = local_resource_test_remote_grant(scope, max_uses=6)
  let grant_cid = @credential.credential_grant_cid(grant)
  let stages = []
  let sent = []
  let entered = []
  let claims = []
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
        credential: if post {
          HostResolver
        } else {
          SecretFile("/unused")
        },
        verb,
        max_request_bytes: body.length(),
        request_headers: None,
        response_headers: None,
      },
    ],
    authorization => {
      stages.push(authorization.stage)
      allowed.val
    },
    () => now.val,
    host_resolver=post,
    claim_initial_remote_use=Some((_, id, _) => {
      claims.push(id)
      Ok(())
    }),
    retain_remote_use=Some(_ => Ok(())),
  ).unwrap()
  let exchange_body = async fn(
    id,
    path,
    request_body,
    outcome : Result[
      @http.NativeHttpResponse,
      @effect.EffectSendFailure[String],
    ],
  ) noraise {
    observe_native_remote_credential_exchange(
      service,
      grant,
      id,
      scope,
      {
        route: ExactPath,
        target: @io.credential_request_target(path).unwrap(),
      },
      request_body,
      () => true,
      (request, current) => {
        entered.push((request.path, request.use_cid))
        if request.verb != verb || request.body != body {
          return Err(@effect.DefinitelyNotSent("foreign declared request"))
        }
        if !current() {
          return Err(@effect.DefinitelyNotSent("current authority refused"))
        }
        match database.read(use_scope(grant_cid), id) {
          Ok(saved) if (@utf8.decode(saved.body) catch { _ => "" }).has_suffix(
              "\n" + path,
            ) => ()
          _ =>
            return Err(
              @effect.DefinitelyNotSent("the declared target was not retained"),
            )
        }
        if !(outcome is Err(@effect.DefinitelyNotSent(_))) {
          sent.push(request.path)
        }
        outcome
      },
      _ => true,
    )
  }
  let exchange = async fn(id, path, outcome) noraise {
    exchange_body(id, path, body, outcome)
  }
  let send = async fn(id, path, status) noraise {
    exchange(id, path, Ok({ status, body: b"page", headers: [], }))
  }
  if post {
    for invalid in [b"", b"\xff", b"{\"limit\":10000}"] {
      assert_true(
        exchange_body(
          "invalid-body",
          "/records",
          invalid,
          Ok({ status: 200, body: b"page", headers: [], }),
        )
        is Err(@effect.DefinitelyNotSent(CredentialExchangeOwner(AccessDenied))),
      )
    }
    assert_eq(
      database
      .lookup_claim_ordinal(use_scope(grant_cid), "invalid-body")
      .unwrap(),
      None,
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
  let first = send("first", "/records?cursor=a", 200).unwrap().0
  assert_eq(first.status, 200)
  assert_eq(first.body, b"page")
  allowed.val = false
  assert_true(
    send("after-account-revocation", "/records?cursor=b", 200)
    is Err(@effect.DefinitelyNotSent(CredentialExchangeOwner(AccessDenied))),
  )
  assert_eq(sent, ["/records?cursor=a"])
  assert_eq(entered, [("/records?cursor=a", first.use_cid)])
  assert_eq(claims, ["first"])
  let refused_id = "after-account-revocation"
  assert_eq(
    database.lookup_claim_ordinal(use_scope(grant_cid), refused_id).unwrap(),
    None,
  )
  assert_true(
    database.read(use_scope(grant_cid), refused_id) is Err(@sqlite.NotFound),
  )
  assert_true(
    database.read(outcome_scope(grant_cid), refused_id) is Err(@sqlite.NotFound),
  )

  allowed.val = true
  assert_eq(send("throttled", "/records?cursor=b", 429).unwrap().0.status, 429)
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
        DeclaredReadTarget({
          route: ExactPath,
          target: @io.credential_request_target("/records?cursor=c").unwrap(),
        }),
      ),
    )
    is Err(Journal(@sqlite.Collision)),
  )
  assert_eq(stages, [
    "claim", "claim", "send", "http-return", "claim", "claim", "send", "http-return",
    "claim", "send", "http-return", "claim",
  ])

  let lost_path = "/records?cursor=lost"
  assert_true(
    exchange("lost", lost_path, Err(@effect.PossiblySent("response lost")))
    is Err(@effect.PossiblySent(CredentialExchangePhysical("response lost"))),
  )
  let lost = query_native_credential_use(service, grant, "lost", scope).unwrap()
  assert_eq(entered.last(), Some((lost_path, lost.use_cid)))
  assert_eq(lost.outcome, "unknown")
  assert_eq(lost.status, None)
  let lost_use = database.read(use_scope(grant_cid), "lost").unwrap()
  let lost_outcome = database.read(outcome_scope(grant_cid), "lost").unwrap()
  assert_eq(lost_outcome.body, b"unknown\n")
  let sent_before_replay = sent.length()
  let entered_before_replay = entered.length()
  let claims_before_replay = claims.length()
  assert_true(
    send("lost", lost_path, 200)
    is Err(@effect.PossiblySent(CredentialExchangeOwner(UseAlreadyClaimed))),
  )
  assert_eq(sent.length(), sent_before_replay)
  assert_eq(entered.length(), entered_before_replay)
  assert_eq(claims.length(), claims_before_replay)
  let retained_lost_use = database.read(use_scope(grant_cid), "lost").unwrap()
  assert_eq(retained_lost_use.revision, lost_use.revision)
  assert_eq(retained_lost_use.body, lost_use.body)
  let retained_lost_outcome = database
    .read(outcome_scope(grant_cid), "lost")
    .unwrap()
  assert_eq(retained_lost_outcome.revision, lost_outcome.revision)
  assert_eq(retained_lost_outcome.body, lost_outcome.body)

  let unsent_path = "/records?cursor=unsent"
  assert_true(
    exchange(
      "unsent",
      unsent_path,
      Err(@effect.DefinitelyNotSent("physical refusal")),
    )
    is Err(
      @effect.DefinitelyNotSent(CredentialExchangePhysical("physical refusal")),
    ),
  )
  assert_eq(sent.length(), sent_before_replay)
  assert_eq(entered.length(), entered_before_replay + 1)
  let unsent = query_native_credential_use(service, grant, "unsent", scope).unwrap()
  assert_eq(entered.last(), Some((unsent_path, unsent.use_cid)))
  assert_eq(unsent.outcome, "failed")
  assert_eq(unsent.status, None)
  let unsent_use = database.read(use_scope(grant_cid), "unsent").unwrap()
  assert_eq(unsent_use.revision, 0L)
  let unsent_outcome = database
    .read(outcome_scope(grant_cid), "unsent")
    .unwrap()
  assert_eq(unsent_outcome.revision, 0L)
  assert_eq(unsent_outcome.body, b"failed\n")
  assert_eq(
    database.lookup_claim_ordinal(use_scope(grant_cid), "unsent").unwrap(),
    Some(5L),
  )
  assert_eq(claims, ["first", "throttled", "second", "lost", "unsent"])

  let stages_before_expiry = stages.length()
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
  assert_eq(sent, [
    "/records?cursor=a", "/records?cursor=b", "/records?cursor=b", lost_path,
  ])
  assert_eq(entered.length(), entered_before_replay + 1)
  assert_eq(stages.length(), stages_before_expiry)
}

///|
test "the terminal Write removes returned read grants and preserves unknown uses" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY")
    is Some(sqlite_path) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_CREDENTIAL_JOURNAL") is Some(journal) else {
    fail("actual credential Journal required")
  }
  let library = @sqlite.load_library(sqlite_path).unwrap()
  let path = journal + ".terminal-source"
  let database = library.open_database(path, 65536L).unwrap()
  let scope = credential_test_scope("https://resource.example")
  let lost_scope = {
    ..scope,
    dispatch_request_cid: "sha256:" + "4".repeat(64),
  }
  let resolved : NativeSourceReadGrant = {
    database,
    grant: local_resource_test_remote_grant(scope, max_uses=6),
    key: scope.dispatch_request_cid,
    body: b"original returned grant",
    attempts: Map([]),
    revision: None,
    returned: false,
  }
  let uncertain : NativeSourceReadGrant = {
    database,
    grant: local_resource_test_remote_grant(lost_scope, max_uses=6),
    key: lost_scope.dispatch_request_cid,
    body: b"original uncertain grant",
    attempts: Map([]),
    revision: None,
    returned: false,
  }
  let service = install_native_credential_resource_service_with_clock(
    database,
    None,
    [
      {
        resource_origin: scope.resource_origin,
        operation: scope.operation,
        path: "/records",
        credential: HostResolver,
        verb: @http.Post,
        max_request_bytes: 16,
        request_headers: None,
        response_headers: None,
      },
    ],
    _ => true,
    () => 1L,
    host_resolver=true,
  ).unwrap()
  let claim = (held : NativeSourceReadGrant, key, scope) => {
    held.retain_for_use(key).unwrap()
    claim_original_owned_credential_use(
      database,
      RemoteGrant(held.grant()),
      key,
      1L,
      false,
      RemoteScope(scope),
      6,
    ).unwrap()
    |> ignore
  }
  let first = "source-read-0"
  let lost = "source-read-1"
  let second = "source-read-2"
  let cid = @credential.credential_grant_cid(resolved.grant())
  let lost_cid = @credential.credential_grant_cid(uncertain.grant())
  claim(resolved, first, scope)
  claim(uncertain, lost, lost_scope)
  claim(resolved, second, scope)
  assert_true(
    record_credential_http_outcome(service, cid, first, @io.Post, Received(200))
    is Ok(Succeeded(200)),
  )
  assert_true(
    record_credential_http_outcome(
      service,
      cid,
      second,
      @io.Post,
      Received(429),
    )
    is Ok(Failed(429)),
  )
  assert_true(
    record_credential_http_outcome(
      service,
      lost_cid,
      lost,
      @io.Post,
      PossiblySent,
    )
    is Ok(Unknown(_)),
  )
  let access : NativeSourceReadRetirementAccess = {
    database,
    read: (table, key) => database.read(table, key),
    lookup_claim: (table, key) => database.lookup_claim_ordinal(table, key),
    remove_exact: (table, key, revision, body) => {
      database.remove_exact(table, key, revision, body)
    },
  }
  let settled = resolved.returned(@http.Post).unwrap()
  let unresolved = uncertain.returned(@http.Post).unwrap()
  assert_true(resolved.retain_for_use("source-read-3") is Err(AccessDenied))
  let original_lost_use = database.read(use_scope(lost_cid), lost).unwrap()
  let original_lost_outcome = database
    .read(outcome_scope(lost_cid), lost)
    .unwrap()
  database.begin_journal_write().unwrap()
  settled.retire_in_terminal_write(access).unwrap()
  database.rollback_journal_write().unwrap()
  assert_true(
    database.read(SOURCE_READ_GRANTS, scope.dispatch_request_cid) is Ok(_),
  )
  assert_true(database.read(use_scope(cid), second) is Ok(_))
  database.begin_journal_write().unwrap()
  settled.retire_in_terminal_write(access).unwrap()
  unresolved.retire_in_terminal_write(access).unwrap()
  database.commit_journal_write().unwrap()
  database.close()
  let reopened = library.open_database(path, 65536L).unwrap()
  defer reopened.close()
  assert_true(
    reopened.read(SOURCE_READ_GRANTS, scope.dispatch_request_cid)
    is Err(@sqlite.NotFound),
  )
  for key in [first, second] {
    assert_true(reopened.read(use_scope(cid), key) is Err(@sqlite.NotFound))
    assert_true(reopened.read(outcome_scope(cid), key) is Err(@sqlite.NotFound))
  }
  assert_eq(
    reopened.lookup_claim_ordinal(use_scope(cid), second).unwrap(),
    Some(2L),
  )
  assert_eq(
    reopened.read(use_scope(lost_cid), lost).unwrap().body,
    original_lost_use.body,
  )
  assert_eq(
    reopened.read(outcome_scope(lost_cid), lost).unwrap().body,
    original_lost_outcome.body,
  )
  assert_eq(
    reopened.read(SOURCE_READ_GRANTS, lost_scope.dispatch_request_cid).unwrap().body,
    uncertain.body,
  )
}
