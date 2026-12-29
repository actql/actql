///|
async test "registered profile publication uses the authorized metadata target and saves one original" {
  let account =
    #|{"version":"actql-execution-account-config/0.1","account_id":"publish-account","entries":[{"entry_id":"metadata-read","outcome":"allow","principal":{"any_of":["operator"]},"connection":{"any_of":["fixture:example.test"]},"resource":{"any_of":["records"]},"operation":{"any_of":["read"]},"exclusions":[]}]}
  let profile_wire = b"{}"
  let profile : NativeLocalConnectorPublicationProfile = {
    registration: "fixture",
    connector_id: "records",
    site_path: "/fixture/site.json",
    publication_path: "/fixture/publication.json",
    account_wire: account,
    effect: false,
    original: decode_connector_publication_input(profile_wire, 2048).unwrap(),
    original_wire: profile_wire,
  }
  let site_wire = @utf8.encode(
    (
      #|{"version":"fixture-site/0.1","apiOrigin":"https://example.test","credentialAuthorityId":"fixture-issuer","credentialKeyId":"fixture-key","credentialPrivateKeyPath":"/fixture/key","environment":"test","journalRoot":"/fixture/journal","namespaceId":"fixture","siteGeneration":1,"siteKey":"fixture-site","tokenEnvironment":"FIXTURE_TOKEN"}
    ),
  )
  let site = @local.admit_installed_http_source_site(
    decode_connector_publication_input(site_wire, 2048).unwrap(),
    "fixture-site/0.1",
  ).unwrap()
  let views =
    #|{"views":[{"resource":"records","resource_kind":"fixture_records","fields":[{"name":"id","type":"string","nullable":false}]}]}
  let declaration = @rows.restore_row_declaration(
    profile.connector_id,
    profile.registration,
    "fixture/0.1",
    views,
    None,
  ).unwrap()
  let retained = b"{\"id\":\"original\"}"
  let original : NativeLocalPreparedConnectorPublication = {
    site,
    plan: Static(
      {
        connection: "fixture:example.test",
        resource: "records",
        revision: "fixture/0.1",
        views,
        request: {
          operation: "fixture:metadata:read",
          verb: Post,
          path: "/metadata",
          headers: [],
          response_headers: [],
          body: b"{}",
          max_request_bytes: 1024,
          max_response_bytes: 1024,
        },
        observe: (catalog, response) => {
          guard catalog == declaration.catalog_cid &&
            response.accepted &&
            response.status == 200 &&
            response.body == retained else {
            return Err("UnexpectedObservation")
          }
          Ok({ original: retained, document: { "id": "original" }, })
        },
      },
      declaration,
      None,
    ),
    profile,
    principal: "operator",
    account: @authorization.admit_account_configuration_json(account).unwrap(),
    site_wire,
  }
  let sends = Ref(0)
  let current_checks = Ref(0)
  let saves : Array[String] = []
  let closed = Ref(0)
  let physical : NativeLocalConnectorPublicationPorts[String] = {
    occurrence: () => {
      Ok({
        run_invocation_cid: "run",
        dispatch_request_cid: "dispatch",
        occurrence: "publish",
      })
    },
    send: (request, _, ordinal, revision, _) => {
      assert_eq(ordinal, 0)
      assert_eq(revision, "fixture/0.1")
      assert_eq(request.verb.name(), "POST")
      assert_eq(request.path, "/metadata")
      sends.val += 1
      Ok({
        response: { accepted: true, status: 200, headers: [], body: retained, },
        use_cid: "use",
      })
    },
    current: wire => {
      assert_eq(wire, account)
      current_checks.val += 1
      assert_true(original.originals_current(profile_wire, site_wire))
      Ok(())
    },
    save: (path, bytes) => {
      assert_eq(path, "/fixture/publication.json")
      let text = @utf8.decode(bytes) catch { _ => abort("invalid publication") }
      saves.push(text)
      Ok(())
    },
    close: () => {
      closed.val += 1
      Ok(())
    },
    retain: cause => Ok(cause),
    refusal: code => code,
  }
  let denied = (
    { ..original, principal: "other-user", } :
    NativeLocalPreparedConnectorPublication).publish(physical)
  assert_eq(denied, Err("ExecutionAuthorizationDenied"))
  guard original.plan is Static(metadata, _, _) else {
    fail("expected the fixture's original plan")
  }
  let foreign = {
    ..original,
    plan: Static(
      { ..metadata, connection: "fixture:another.example", },
      declaration,
      None,
    ),
  }
  assert_eq(foreign.publish(physical), Err("ExecutionAuthorizationDenied"))
  let group : NativeLocalPreparedConnectorPublication = {
    ..original,
    plan: Observed(
      {
        connection: metadata.connection,
        revision: metadata.revision,
        command: None,
        reads: [
          { resource: "records", request: metadata.request, },
          { resource: "different-records", request: metadata.request, },
        ],
        max_retained_response_bytes: 2048L,
        observe: (_, _) => Err("UnexpectedObservation"),
      },
      None,
    ),
  }
  assert_eq(group.publish(physical), Err("ExecutionAuthorizationDenied"))
  assert_eq(sends.val, 0)
  assert_eq(current_checks.val, 0)
  assert_true(saves.is_empty())
  let published = original.publish(physical).unwrap()
  assert_eq(sends.val, 1)
  assert_eq(current_checks.val, 2)
  assert_eq(saves.length(), 1)
  assert_eq(saves, ["{\"id\":\"original\"}"])
  assert_eq(published.stringify(), "{\"id\":\"original\"}")
  assert_eq(closed.val, 4)
  for
    (observed_profile, observed_site) in [
      (b"{ }", site_wire),
      (profile_wire, b"{ }"),
    ] {
    let returned = Ref(false)
    let causes : Array[String] = []
    let changed = "InstalledConnectorPublicationChanged"
    let changed_ports : NativeLocalConnectorPublicationPorts[String] = {
      ..physical,
      current: wire => {
        assert_eq(wire, account)
        let (profile, site) = if returned.val {
          (observed_profile, observed_site)
        } else {
          (profile_wire, site_wire)
        }
        if original.originals_current(profile, site) {
          Ok(())
        } else {
          Err(changed)
        }
      },
      send: async fn(request, occurrence, ordinal, revision, command) {
        let response = (physical.send)(
          request, occurrence, ordinal, revision, command,
        )
        returned.val = true
        response
      },
      close: () => Err("original exchange still pending"),
      retain: cause => {
        causes.push(cause)
        Ok(cause)
      },
    }
    let before = sends.val
    assert_eq(original.publish(changed_ports), Err(changed))
    assert_true(returned.val)
    assert_eq(sends.val, before + 1)
    assert_eq(saves.length(), 1)
    assert_eq(causes, [changed])
  }
  let retained_causes = []
  let interrupted = original.publish({
    ..physical,
    send: (_, _, _, _, _) => Err("transport lost"),
    close: () => Err("original exchange still pending"),
    retain: cause => {
      retained_causes.push(cause)
      Ok(cause)
    },
  })
  assert_eq(interrupted, Err("transport lost"))
  assert_eq(retained_causes, ["transport lost"])
  assert_eq(saves.length(), 1)
}

///|
#cfg(target="js")
test "first publication credential Journal initializes once and restores its use inventory" {
  let (path, remove) = prepare_test_pinned_journal_path(
    "publication-credential",
  )
  defer remove()
  let database = @local_journal.open_host_journal(path, true, 65536L).unwrap()
  assert_true(database.read_local_journal_catalog() is Err(_))
  admit_connector_publication_journal(database).unwrap()
  let stored = database
    .insert("credential-use-fixture", "original", b"used")
    .unwrap()
  database.close_checked().unwrap()
  let restored = @local_journal.open_host_journal(path, false, 65536L).unwrap()
  admit_connector_publication_journal(restored).unwrap()
  let observed = restored.read("credential-use-fixture", "original").unwrap()
  assert_eq(observed.revision, stored)
  assert_eq(observed.body, b"used")
  restored.close_checked().unwrap()
}
