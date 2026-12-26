///|
async test "registered profile publication uses the authorized repository and saves one original" {
  let account =
    #|{"version":"actql-execution-account-config/0.1","account_id":"publish-account","entries":[{"entry_id":"repository-read","outcome":"allow","principal":{"any_of":["operator"]},"connection":{"any_of":["github:example.test/octo/hello"]},"resource":{"any_of":["issues"]},"operation":{"any_of":["read"]},"exclusions":[]}]}
  let profile : Json = {
    "version": "actql-installed-github-effect/0.1",
    "connectorId": "comments",
    "accountConfigurationWire": Json(account),
    "publicationPath": "/fixture/publication.json",
    "siteProfilePath": "/fixture/site.json",
    "writes": [
      {
        "resource": "issue_comments",
        "sources": [
          { "target": "body", "field": "message", "null_behavior": "reject" },
          {
            "target": "subject_id",
            "field": "node_id",
            "null_behavior": "reject",
          },
        ],
      },
    ],
  }
  let site =
    #|{"version":"actql-installed-github-site/0.1","apiOrigin":"https://example.test","owner":"octo","repo":"hello","credentialAuthorityId":"fixture-issuer","credentialKeyId":"fixture-key","credentialPrivateKeyPath":"/fixture/key","environment":"test","journalRoot":"/fixture/journal","namespaceId":"fixture","siteGeneration":1,"siteKey":"fixture-site","tokenEnvironment":"ACTQL_TEST_UNUSED_PROVIDER_TOKEN"}
  let original = read_native_local_connector_publication_profile(
    @utf8.encode(profile.stringify()),
    true,
  ).unwrap()
  let sends = Ref(0)
  let saves : Array[String] = []
  let closed = Ref(0)
  let physical : NativeLocalConnectorPublicationPorts[String] = {
    send: (site, request) => {
      assert_eq(site.origin, "https://example.test")
      assert_eq(request.verb.name(), "POST")
      assert_eq(request.path, "/graphql")
      sends.val += 1
      Ok({
        accepted: true,
        status: 200,
        headers: [],
        body: b"{\"data\":{\"repository\":{\"__typename\":\"Repository\",\"id\":\"R_fixture\",\"databaseId\":42,\"nameWithOwner\":\"octo/hello\"}}}",
      })
    },
    current: wire => {
      assert_eq(wire, account)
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
  let denied = original
    .prepare(@utf8.encode(site), "other-user")
    .unwrap()
    .publish(physical)
  assert_eq(denied, Err("ExecutionAuthorizationDenied"))
  assert_eq(sends.val, 0)
  assert_true(saves.is_empty())
  let published = original
    .prepare(@utf8.encode(site), "operator")
    .unwrap()
    .publish(physical)
    .unwrap()
  assert_eq(sends.val, 1)
  assert_eq(saves.length(), 1)
  assert_true(saves[0].contains("\"node_id\":\"R_fixture\""))
  assert_false(saves[0].contains("mappingRef"))
  assert_true(
    published.stringify().contains("connector://comments/issue_comments"),
  )
  assert_eq(closed.val, 2)
  let retained_causes = []
  let interrupted = original
    .prepare(@utf8.encode(site), "operator")
    .unwrap()
    .publish({
      ..physical,
      send: (_, _) => Err("transport lost"),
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
