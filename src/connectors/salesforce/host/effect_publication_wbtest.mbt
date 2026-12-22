///|
// Recorded from the loopback publisher's real 0.1 generation. The source's
// catalog observation and mapping IDs deliberately retain their original bytes.
let test_effect_publication =
  #|{"environment_cid":"sha256:59ae7459c6010194fc38eee67ff7398c2a741f16df1b21ce31c7e39a94d1697d","mappings":[{"mapping_cid":"sha256:5aefb2d770618270e03e9999caa2ae311ca3b459c5f2d5428e788aaa7139a86c","mapping_ref":"mapping:salesforce/Test_Record__c/update-1500837314c9535e.v1","write":{"resource":"Test_Record__c","kind":"update","fields":["Name"]}}],"source":{"binding":{"connection_revision":"connection-revision-a","connector_registration":"salesforce","connector_revision":"salesforce/0.1","dispatch_request_cid":"sha256:38bf12d1f1b40a886e2645b1b4122ec9025800e6536d7a1a3496f4ad43c2ecb6","environment":"test","org_id":"00D000000000001EAA","principal":"principal-a","resource_origin":"https://127.0.0.1:62618","run_invocation_cid":"sha256:dd19dd4e995ecded2c963a68a08efcc1b2eea1e5eb0872d2013abc2887fab998","site_generation":1,"site_key":"salesforce-site","sync_occurrence":"declare-1797493497097-0","namespace_id":"namespace-a"},"catalog_cid":"sha256:109c7784a472f9e9bdb77f347b4244fa7b8b0429a88a8151ee912a17ced433d8","complete":false,"connector_id":"salesforce","evidence":{"version":"actql-salesforce-named-evidence/0.1","names":["Test_Record__c"],"outcomes":[1],"describeBodyBase64":["eyJuYW1lIjoiVGVzdF9SZWNvcmRfX2MiLCJxdWVyeWFibGUiOnRydWUsImNyZWF0ZWFibGUiOnRydWUsInVwZGF0ZWFibGUiOnRydWUsImZpZWxkcyI6W3sibmFtZSI6IklkIiwidHlwZSI6ImlkIiwibmlsbGFibGUiOmZhbHNlLCJzb3J0YWJsZSI6ZmFsc2V9LHsibmFtZSI6Ik5hbWUiLCJ0eXBlIjoic3RyaW5nIiwibmlsbGFibGUiOmZhbHNlLCJkZWZhdWx0ZWRPbkNyZWF0ZSI6ZmFsc2UsImNyZWF0ZWFibGUiOnRydWUsInVwZGF0ZWFibGUiOnRydWV9LHsibmFtZSI6IkV4dGVybmFsX0tleV9fYyIsInR5cGUiOiJzdHJpbmciLCJleHRlcm5hbElkIjp0cnVlLCJ1bmlxdWUiOnRydWUsImNhc2VTZW5zaXRpdmUiOnRydWUsIm5pbGxhYmxlIjpmYWxzZSwiZGVmYXVsdGVkT25DcmVhdGUiOmZhbHNlLCJjcmVhdGVhYmxlIjp0cnVlLCJ1cGRhdGVhYmxlIjp0cnVlfV19"],"describeUseCids":["sha256:51da7692d6cc3eff1ab403ecaf9f1458d6b695a6b0641e1aa4765a00fe53b9d5"],"describeResponseSha256":["9f3f1fbd930b5b17b9175bf557192d159a6d69f92c8094752f2d46f7cda3e5b6"],"describeLimits":{"maxBytes":4000000,"maxNodes":400000,"maxDepth":32,"maxFields":1000,"maxNameUnits":200000},"maxObservationBytes":8000000,"observationJson":"{\"binding\":{\"connection_revision\":\"connection-revision-a\",\"connector_registration\":\"salesforce\",\"connector_revision\":\"salesforce/0.1\",\"dispatch_request_cid\":\"sha256:38bf12d1f1b40a886e2645b1b4122ec9025800e6536d7a1a3496f4ad43c2ecb6\",\"environment\":\"test\",\"org_id\":\"00D000000000001EAA\",\"principal\":\"principal-a\",\"resource_origin\":\"https://127.0.0.1:62618\",\"run_invocation_cid\":\"sha256:dd19dd4e995ecded2c963a68a08efcc1b2eea1e5eb0872d2013abc2887fab998\",\"site_generation\":1,\"site_key\":\"salesforce-site\",\"sync_occurrence\":\"declare-1797493497097-0\",\"namespace_id\":\"namespace-a\"},\"listed_resources\":[{\"name\":\"Test_Record__c\",\"outcome\":\"described\",\"response_sha256\":\"9f3f1fbd930b5b17b9175bf557192d159a6d69f92c8094752f2d46f7cda3e5b6\",\"use_cid\":\"sha256:51da7692d6cc3eff1ab403ecaf9f1458d6b695a6b0641e1aa4765a00fe53b9d5\"}],\"listing_response_sha256\":null,\"listing_use_cid\":null,\"truncated\":true,\"version\":\"actql-salesforce-catalog-observation/0.1\"}"},"observation_cid":"sha256:c4a397a9a9a0d72f5ba448a806fc3b47bb16dccdea62018a29b146472a06ad05","resource_states":[{"name":"Test_Record__c","state":"described"}],"resources":["Test_Record__c"],"version":"actql-salesforce-publication/0.1"},"version":"actql-salesforce-effect-publication/0.1"}

///|
let test_effect_publication_profile =
  #|{"version":"actql-installed-salesforce-effect/0.1","siteProfilePath":"/fixture/site.json","accountConfigurationWire":"{}","connectorId":"salesforce","publicationPath":"/fixture/effect-publication.json","writes":[{"resource":"Test_Record__c","kind":"update","fields":["Name"]}]}

///|
fn test_effect_publication_cursor(wire : String) -> @decode.Cursor {
  let limits : @source.ParseLimits = {
    max_input_bytes: 65536,
    max_nodes: 8192,
    max_depth: 64,
  }
  let source = @source.parse_json_bytes_preserving(@utf8.encode(wire), limits).unwrap()
  @decode.admit(source, {
    max_nodes: limits.max_nodes,
    max_depth: limits.max_depth,
    max_string_bytes: limits.max_input_bytes,
    max_total_string_bytes: limits.max_input_bytes,
  }).unwrap()
}

///|
fn test_restore_effect_publication(
  wire : String,
  site_generation : Int32,
  environment : String,
  fund~ : (@execution.ExecutionCapacity) -> Bool = _ => true,
) -> SalesforceEffectPublication raise SalesforceEffectPublicationIssue {
  let site = installed_salesforce_site(
    "namespace-a", "principal-a", "test", "connection-revision-a", "00D000000000001EAA",
    "salesforce-site", site_generation, "https://127.0.0.1:62618",
  ).unwrap()
  let limits : @catalog.DeclarationLimits = {
    max_bytes: 400000,
    max_nodes: 40000,
    max_depth: 64,
  }
  restore_salesforce_effect_publication(
    site,
    test_effect_publication_cursor(test_effect_publication_profile),
    test_effect_publication_cursor(wire),
    environment,
    limits,
    limits,
    fund,
  )
}

///|
test "published Salesforce Effect restores the installed mapping without provider I/O" {
  let environment = "sha256:59ae7459c6010194fc38eee67ff7398c2a741f16df1b21ce31c7e39a94d1697d"
  let restored = test_restore_effect_publication(
    test_effect_publication, 1, environment,
  )
  assert_eq(restored.environment_cid(), environment)
  guard restored.mapping(
      "mapping:salesforce/Test_Record__c/update-1500837314c9535e.v1", "sha256:5aefb2d770618270e03e9999caa2ae311ca3b459c5f2d5428e788aaa7139a86c",
    )
    is Some(selected) else {
    fail("the original checked Mapping must be present")
  }
  assert_eq(selected.resource, "Test_Record__c")
  assert_eq(selected.fields, ["Name"])
}

///|
test "published Salesforce Effect rejects a changed Site, environment or Mapping" {
  let environment = "sha256:59ae7459c6010194fc38eee67ff7398c2a741f16df1b21ce31c7e39a94d1697d"
  let wrong = "sha256:" + "f".repeat(64)
  let altered = test_effect_publication.replace(
    old="sha256:5aefb2d770618270e03e9999caa2ae311ca3b459c5f2d5428e788aaa7139a86c",
    new=wrong,
  )
  for
    (body, generation, expected) in [
      (test_effect_publication, 2, environment),
      (test_effect_publication, 1, wrong),
      (altered, 1, environment),
    ] {
    let outcome = Ok(
      test_restore_effect_publication(body, generation, expected),
    ) catch {
      issue => Err(issue)
    }
    assert_true(outcome is Err(ForeignSalesforceEffectPublication))
  }
}

///|
test "published Salesforce Effect stops when its original construction is unfunded" {
  let environment = "sha256:59ae7459c6010194fc38eee67ff7398c2a741f16df1b21ce31c7e39a94d1697d"
  let requests = Ref(0)
  let rejected = Ok(
    test_restore_effect_publication(test_effect_publication, 1, environment, fund=capacity => {
      requests.val = requests.val + 1
      @execution.execution_capacity_execution_bytes(capacity) <= 0L
    }),
  ) catch {
    issue => Err(issue)
  }
  assert_true(rejected is Err(SalesforceEffectPublicationCapacity))
  assert_eq(requests.val, 1)
}

///|
test "Operator HTTP Effect references keep the exact adopted Account" {
  let profile =
    #|{"version":"actql-installed-salesforce-effect/0.1","connectorId":"salesforce","siteProfilePath":"/test/installed/source/site.json","publicationPath":"/test/installed/source/published.json","accountConfigurationWire":"{\"account\":\"original\"}","writes":[]}
  let cursor = test_effect_publication_cursor(profile)
  assert_eq(
    salesforce_effect_profile_references(cursor, b"{\"account\":\"original\"}"),
    Some(
      (
        "/test/installed/source/site.json", "/test/installed/source/published.json",
      ),
    ),
  )
  assert_eq(
    salesforce_effect_profile_references(cursor, b"{\"account\":\"other\"}"),
    None,
  )
  assert_eq(
    salesforce_effect_profile_references(cursor, b"{\"account\": \"original\"}"),
    None,
  )
  assert_false(salesforce_catalog_effect_profile(cursor))
  let multiple = profile.replace(
    old="\"writes\":[]",
    new="\"writes\":[{\"resource\":\"First__c\",\"kind\":\"update\",\"fields\":[\"Name\"]},{\"resource\":\"Second__c\",\"kind\":\"update\",\"fields\":[\"Name\"]}]",
  )
  assert_true(
    salesforce_catalog_effect_profile(test_effect_publication_cursor(multiple)),
  )
  let unsupported = multiple.replace(
    old="Second__c\",\"kind\":\"update",
    new="Second__c\",\"kind\":\"delete",
  )
  assert_false(
    salesforce_catalog_effect_profile(
      test_effect_publication_cursor(unsupported),
    ),
  )
}
