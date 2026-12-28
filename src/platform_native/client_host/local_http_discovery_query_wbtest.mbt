///|
fn discovery_query_test_codec(
  observed : Array[(String, String)],
) -> @local.InstalledDiscoveryQueryCodec {
  {
    rejection_code: "ResourcePeekHttpRejected",
    describe: { operation: "describe", path: "/object/describe", body: b"", },
    prepare: original => {
      observed.push(("plan", original.use_cid))
      Ok({
        recheck: current => {
          observed.push(("recheck", current.use_cid))
          Ok({
            query: { operation: "query", path: "/query?q=Id", body: b"", },
            display: reply => {
              observed.push(("query", reply.use_cid))
              Ok({
                observation_cid: current.use_cid,
                rows_json: "[{\"Id\":\"1\"}]",
                limited: true,
              })
            },
          })
        },
      })
    },
  }
}

///|
fn discovery_query_test_receipt(
  ordinal : Int32,
  status : Int32,
) -> @connector_io.Receipt {
  {
    use_cid: ordinal.to_string(),
    response: {
      accepted: status == 200,
      status,
      body: b"actual bytes",
      headers: [],
    },
  }
}

///|
#cfg(target="native")
priv enum DiscoveryGrantReturnFault {
  Acknowledged
  ImmediateCommitReplyLost
  CloseCommitReplyLost
}

///|
#cfg(target="native")
async fn test_discovery_grant_close(fault : DiscoveryGrantReturnFault) -> Unit {
  let name = match fault {
    Acknowledged => "discovery-return-acknowledged"
    ImmediateCommitReplyLost => "discovery-return-immediate-reply-lost"
    CloseCommitReplyLost => "discovery-return-close-reply-lost"
  }
  let capture = journal_capture_fixture(name)
  assert_eq(capture.open().issue_family(), 0)
  defer capture.close() |> ignore
  let foreign_database = epoch_test_database(name + "-foreign")
  defer foreign_database.close_checked().unwrap()
  let host = capture.original_host().unwrap()
  let database = host.database
  let crypto = @crypto.load_library(
    @env.get_env_var("ACTQL_TEST_NATIVE_CRYPTO_LIBRARY").unwrap(),
    diagnostic_ceiling=Some(4096),
  ).unwrap()
  let (private_key, public_key_pem) = crypto
    .generate_ed25519_key_pair()
    .unwrap()
  let issuer : @credential_resource.NativeSourceReadCredentialIssuer = {
    database,
    library: crypto,
    authority: {
      issuer_authority: "discovery-test",
      key_id: "original-key",
      public_key_pem,
      admit_new_grants: true,
    },
    sign: bytes => crypto.sign_ed25519(private_key, bytes),
  }
  let dispatch = "sha256:" + "d".repeat(64)
  let sibling_dispatch = "sha256:" + "e".repeat(64)
  let scope : @credential_resource.NativeCredentialScope = {
    principal: "operator",
    namespace_id: "discovery-test",
    environment: "test",
    site_key: "original",
    site_generation: 1,
    runtime_bundle_cid: "sha256:" + "b".repeat(64),
    connector_registration: "source",
    connector_revision: "source/1",
    resource_origin: "https://example.invalid",
    operation: "records:read",
    run_invocation_cid: "sha256:" + "c".repeat(64),
    task_attempt: 1,
    dispatch_request_cid: dispatch,
  }
  let grant = issuer.prepare(scope, 1).unwrap()
  let sibling_scope = { ..scope, dispatch_request_cid: sibling_dispatch, }
  let sibling = issuer.prepare(sibling_scope, 1).unwrap()
  let service = @credential_resource.install_native_remote_credential_exchange_service(
    database,
    [
      {
        resource_origin: scope.resource_origin,
        operation: scope.operation,
        path: "/records",
        credential: HostResolver,
        verb: @http.Get,
        max_request_bytes: 0,
        request_headers: None,
        response_headers: None,
      },
    ],
    _ => true,
    (original, key, _) => {
      if physical_equal(original, grant.grant()) {
        grant.retain_for_use(key, verb=Some(@http.Get))
      } else if physical_equal(original, sibling.grant()) {
        sibling.retain_for_use(key, verb=Some(@http.Get))
      } else {
        Err(AccessDenied)
      }
    },
    _ => Ok(()),
  ).unwrap()
  let sent = Ref(0)
  let use_key = "source-read-0"
  for (selected, read_scope) in [(grant, scope), (sibling, sibling_scope)] {
    let observed = @credential_resource.observe_native_remote_credential_exchange(
      service,
      selected.grant(),
      use_key,
      read_scope,
      {
        route: ExactPath,
        target: @connector_io.credential_request_target("/records").unwrap(),
      },
      b"",
      () => true,
      (_, current) => {
        guard current() else { return Err(@effect.DefinitelyNotSent(())) }
        sent.val += 1
        Ok({ status: 200, headers: [], body: b"original response", })
      },
      _ => (),
    ).unwrap()
    assert_eq(observed.0.http_receipt().response.status, 200)
  }
  let returned = grant.returned(@http.Get).unwrap()
  let grant_table = "credential-source-read-grants-v1"
  let cid = @credential.credential_grant_cid(grant.grant())
  let use_table = "native-credential-use:" + cid
  let outcome_table = "native-credential-outcome:" + cid
  let sibling_cid = @credential.credential_grant_cid(sibling.grant())
  let sibling_use = "native-credential-use:" + sibling_cid
  let sibling_outcome = "native-credential-outcome:" + sibling_cid
  let original = database.read(grant_table, dispatch).unwrap()
  let sibling_original = database.read(grant_table, sibling_dispatch).unwrap()
  let sibling_use_original = database.read(sibling_use, use_key).unwrap()
  let sibling_outcome_original = database
    .read(sibling_outcome, use_key)
    .unwrap()
  let path = host.session.state_path + "/" + host.session.journal_filename()
  assert_eq(
    foreign_database.insert(grant_table, dispatch, original.body).unwrap(),
    0L,
  )
  assert_false(
    capture.retain_discovery_credential_for_close(foreign_database, returned),
  )
  assert_true(host.returned_discovery_credentials.is_empty())
  let physical_returns = Ref(0)
  let cleanup = NativeLocalHttpSourceCleanup::new()
  cleanup.retain(() => {
    physical_returns.val += 1
    if fault is ImmediateCommitReplyLost {
      client_test_fail_commit_reply(database, 1)
      let retirement = host.retire_discovery_credential_in_read(
        returned,
        standalone_journal_access(database),
      )
      guard retirement is Err(JournalStepFailed(step, None)) &&
        journal_test_original_commit_failure(step, true) &&
        host.journal.fenced &&
        database.transaction_fenced() else {
        return false
      }
    }
    capture.retain_discovery_credential_for_close(database, returned)
  })
  assert_true(cleanup.close())
  assert_false(capture.closing)
  if !(fault is ImmediateCommitReplyLost) {
    assert_eq(database.read(grant_table, dispatch).unwrap().body, original.body)
    assert_true(database.read(use_table, use_key) is Ok(_))
    assert_true(database.read(outcome_table, use_key) is Ok(_))
  }
  capture.finish_pending_original_scope().unwrap()
  assert_true(
    capture.with_original_read(_ => ()) is Err(OriginalResourceScopePending),
  )
  if fault is CloseCommitReplyLost {
    client_test_fail_commit_reply(database, 1)
  }
  let db_closes = local_owned_roots_checked_close_count(database)
  let first = capture.close()
  match fault {
    Acknowledged => assert_eq(first.issue_family(), 0)
    ImmediateCommitReplyLost =>
      assert_true(first.issue() is Some(JournalAdoption(Journal(Fenced))))
    CloseCommitReplyLost =>
      assert_true(
        first.issue()
        is Some(JournalAdoption(Journal(JournalStepFailed(step, None)))) &&
        journal_test_original_commit_failure(step, true),
      )
  }
  if !(fault is Acknowledged) {
    assert_true(host.journal.fenced && database.transaction_fenced())
  }
  assert_true(host.database_closed)
  assert_true(capture.descriptor_cleanup_acknowledged())
  assert_true(
    database.read(grant_table, dispatch) is Err(@sqlite.DatabaseClosed),
  )
  assert_true(host.session.root.private_ownership() is Err(_))
  assert_true(host.session.source_root.private_ownership() is Err(_))
  assert_true(host.session.parent.private_ownership() is Err(_))
  assert_true(host.returned_discovery_credentials.is_empty())
  assert_true(cleanup.close())
  assert_eq(capture.close().issue_family(), 0)
  assert_eq(local_owned_roots_checked_close_count(database), db_closes + 1)
  assert_false(
    capture.retain_discovery_credential_for_close(database, returned),
  )
  assert_eq(physical_returns.val, 1)
  assert_eq(
    foreign_database.read(grant_table, dispatch).unwrap().body,
    original.body,
  )
  let cold = local_journal_test_library().open_database(path, 8388608L).unwrap()
  defer cold.close_checked().unwrap()
  assert_true(cold.read(grant_table, dispatch) is Err(@sqlite.NotFound))
  assert_true(cold.read(use_table, use_key) is Err(@sqlite.NotFound))
  assert_true(cold.read(outcome_table, use_key) is Err(@sqlite.NotFound))
  assert_eq(cold.lookup_claim_ordinal(use_table, use_key).unwrap(), Some(1L))
  let sibling_retained = cold.read(grant_table, sibling_dispatch).unwrap()
  assert_eq(sibling_retained.body, sibling_original.body)
  assert_eq(sibling_retained.revision, sibling_original.revision)
  assert_eq(
    cold.read(sibling_use, use_key).unwrap().body,
    sibling_use_original.body,
  )
  assert_eq(
    cold.read(sibling_outcome, use_key).unwrap().body,
    sibling_outcome_original.body,
  )
  assert_eq(cold.lookup_claim_ordinal(sibling_use, use_key).unwrap(), Some(1L))
  assert_eq(sent.val, 2)
}

///|
#cfg(target="native")
async test "Discovery closes only the returned grant on its original Journal" {
  test_discovery_grant_close(Acknowledged)
}

///|
#cfg(target="native")
async test "Discovery closes descriptors after a lost immediate grant retirement commit reply" {
  test_discovery_grant_close(ImmediateCommitReplyLost)
}

///|
#cfg(target="native")
async test "Discovery closes descriptors after a lost grant retirement commit reply during close" {
  test_discovery_grant_close(CloseCommitReplyLost)
}

///|
async test "Discovery Peek consumes exactly two observed descriptions and one observed query" {
  let sends = []
  let observations = []
  let codec = discovery_query_test_codec(observations)
  let returned = drive_native_local_discovery_query(codec, fn(
    request,
    ordinal,
  ) -> Result[@connector_io.Receipt, Unit] {
    sends.push(request.path)
    Ok(discovery_query_test_receipt(ordinal, 200))
  }).unwrap()
  assert_eq(sends, ["/object/describe", "/object/describe", "/query?q=Id"])
  assert_eq(observations, [("plan", "0"), ("recheck", "1"), ("query", "2")])
  assert_eq(returned.observation_cid, "1")
  assert_eq(returned.rows_json, "[{\"Id\":\"1\"}]")
}

///|
async test "a rejected observed recheck prevents any query send" {
  let sends = []
  let observations = []
  let refused = drive_native_local_discovery_query(
    discovery_query_test_codec(observations),
    fn(request, ordinal) -> Result[@connector_io.Receipt, Unit] {
      sends.push(request.path)
      Ok(
        discovery_query_test_receipt(
          ordinal,
          if ordinal == 1 {
            403
          } else {
            200
          },
        ),
      )
    },
  )
  assert_true(refused is Err(Rejected))
  assert_eq(sends, ["/object/describe", "/object/describe"])
  assert_eq(observations, [("plan", "0")])
}

///|
async test "Peek selects one adopted Site before allocating a request and preserves its public refusal" {
  let requests : Array[@local.InstalledDiscoveryQuerySubject] = []
  let selected : NativeLocalHttpDiscoverySite = {
    connection: "crm",
    principal: "reader",
    catalog: test_http_discovery_catalog(),
    read: fn(_, subject, authorize, _, _) {
      requests.push(subject)
      if authorize() {
        Err(
          DiscoveryCodec(
            InvalidValue(code="ResourcePeekInvalidValue", wire="original wire"),
          ),
        )
      } else {
        Err(DiscoveryDenied)
      }
    },
  }
  let input : @local.InstalledDiscoveryQueryRequest = {
    resource: "Contact",
    fields: ["Id", "Name"],
    max_rows: 2,
    max_bytes: 8192,
    max_nodes: 128,
  }
  let entropy = []
  let random = size => {
    entropy.push(size)
    Some(b"0123456789abcdef0123456789abcdef")
  }
  let live = () => true
  let on_stop = _ => () => ()
  let deny = (_, _) => false
  let ambiguous = native_local_peek_http_resource(
    [selected, selected][:],
    "reader",
    "crm",
    input,
    random,
    deny,
    live,
    on_stop,
  ).unwrap_err()
  assert_eq(ambiguous.code, "ResourceConnectionNotFound")
  let foreign = native_local_peek_http_resource(
    [selected][:],
    "foreign",
    "crm",
    input,
    random,
    deny,
    live,
    on_stop,
  ).unwrap_err()
  assert_eq(foreign.code, "ResourceDiscoveryDenied")
  assert_true(entropy.is_empty())
  assert_true(requests.is_empty())
  let authorized = native_local_peek_http_resource(
    [selected][:],
    "reader",
    "crm",
    input,
    random,
    (connection, resource) => connection == "crm" && resource == "Contact",
    live,
    on_stop,
  ).unwrap_err()
  assert_eq(authorized.code, "ResourcePeekInvalidValue")
  assert_eq(authorized.violation, Some("original wire"))
  assert_eq(entropy, [32])
  assert_eq(requests.length(), 1)
  assert_eq(
    requests[0].invocation_cid,
    "sha256:fb6ed05ba99a8683e437eee19526b7989b4ac7a79ee707d6bc9eb911ff9e52a0",
  )
  assert_eq(
    requests[0].dispatch_cid,
    "sha256:f18a59b01cc5e63897190d557f80ff96611e16c882fe5ec91208dfee959e8ccd",
  )
}

///|
fn test_http_discovery_catalog() -> NativeLocalDiscoveryCatalogSite {
  let entries = [
    ("Account", "described"),
    ("Contact", "not_found"),
    ("Lead", "described"),
  ]
  {
    catalog: {
      observation_cid: "observation",
      snapshot_complete: false,
      snapshot_truncated: true,
      size: entries.length(),
      entry: index => entries[index],
      valid_inspection: (resource, bytes) => !resource.is_empty() && bytes > 0,
      inspect: (resource, _) => {
        if resource == "Contact" {
          Some(CatalogRequired("not_found"))
        } else {
          Some(CatalogRequired("not_observed"))
        }
      },
    },
    disclose: (resource, current_account) => {
      current_account().map(allowed => allowed && resource != "Lead")
    },
  }
}

///|
test "static Discovery uses both Accounts without opening a physical read" {
  let disclosed = []
  let site : NativeLocalHttpDiscoverySite = {
    connection: "crm",
    principal: "reader",
    catalog: test_http_discovery_catalog(),
    read: fn(_, _, _, _, _) { abort("unexpected physical read") },
  }
  let sites = [site]
  let live = () => true
  let authorize = (connection, resource) => {
    disclosed.push((connection, resource))
    Ok(connection == "crm" && resource != "Account")
  }
  assert_eq(
    native_local_list_http_resources(
      sites[:],
      "foreign",
      "crm",
      "",
      1,
      authorize,
      live,
    ).unwrap_err(),
    "ResourceDiscoveryDenied",
  )
  assert_true(disclosed.is_empty())
  let listing = native_local_list_http_resources(
    sites[:],
    "reader",
    "crm",
    "",
    1,
    authorize,
    live,
  ).unwrap()
  assert_eq(listing.observation_cid, "observation")
  assert_eq(listing.resources, [("Contact", "not_found")])
  assert_true(listing.snapshot_truncated)
  assert_false(listing.snapshot_complete)
  assert_false(listing.result_truncated)
  assert_eq(disclosed, [("crm", "Account"), ("crm", "Contact"), ("crm", "Lead")])
  disclosed.clear()
  let filtered = native_local_list_http_resources(
    sites[:],
    "reader",
    "crm",
    "TACT",
    1,
    authorize,
    live,
  ).unwrap()
  assert_eq(filtered.resources, [("Contact", "not_found")])
  assert_eq(disclosed, [("crm", "Contact")])
  let bounded = native_local_list_http_resources(
    sites[:],
    "reader",
    "crm",
    "",
    1,
    (_, _) => Ok(true),
    live,
  ).unwrap()
  assert_eq(bounded.resources, [("Account", "described")])
  assert_true(bounded.result_truncated)
  for (name, expected) in [("Contact", "not_found"), ("Other", "not_observed")] {
    let observed = native_local_inspect_http_resource(
      sites[:],
      "reader",
      "crm",
      name,
      4096,
      authorize,
      live,
    ).unwrap()
    assert_true(
      observed.inspection is CatalogRequired(reason) && reason == expected,
    )
  }
  for denied in ["Account", "Lead"] {
    assert_eq(
      native_local_inspect_http_resource(
        sites[:],
        "reader",
        "crm",
        denied,
        4096,
        authorize,
        live,
      ).unwrap_err(),
      "ResourceDiscoveryDenied",
    )
  }
}
