///|
// Recorded from the loopback publisher's real 0.1 generation. The source's
// catalog observation and mapping IDs deliberately retain their original bytes.
let test_effect_publication =
  #|{"environment_cid":"sha256:59ae7459c6010194fc38eee67ff7398c2a741f16df1b21ce31c7e39a94d1697d","mappings":[{"mapping_cid":"sha256:9a2ea5057913588856086ad4a9aba7ec2fa1894d05fcfc8c2ac07e35fe229543","mapping_ref":"mapping:salesforce/Test_Record__c/update-1500837314c9535e.v1","write":{"resource":"Test_Record__c","kind":"update","fields":["Name"]}}],"source":{"binding":{"connection_revision":"connection-revision-a","connector_registration":"salesforce","connector_revision":"salesforce/0.1","dispatch_request_cid":"sha256:38bf12d1f1b40a886e2645b1b4122ec9025800e6536d7a1a3496f4ad43c2ecb6","environment":"test","org_id":"00D000000000001EAA","principal":"principal-a","resource_origin":"https://127.0.0.1:62618","run_invocation_cid":"sha256:dd19dd4e995ecded2c963a68a08efcc1b2eea1e5eb0872d2013abc2887fab998","site_generation":1,"site_key":"salesforce-site","sync_occurrence":"declare-1797493497097-0","namespace_id":"namespace-a"},"catalog_cid":"sha256:109c7784a472f9e9bdb77f347b4244fa7b8b0429a88a8151ee912a17ced433d8","complete":false,"connector_id":"salesforce","evidence":{"version":"actql-salesforce-named-evidence/0.1","names":["Test_Record__c"],"outcomes":[1],"describeBodyBase64":["eyJuYW1lIjoiVGVzdF9SZWNvcmRfX2MiLCJxdWVyeWFibGUiOnRydWUsImNyZWF0ZWFibGUiOnRydWUsInVwZGF0ZWFibGUiOnRydWUsImZpZWxkcyI6W3sibmFtZSI6IklkIiwidHlwZSI6ImlkIiwibmlsbGFibGUiOmZhbHNlLCJzb3J0YWJsZSI6ZmFsc2V9LHsibmFtZSI6Ik5hbWUiLCJ0eXBlIjoic3RyaW5nIiwibmlsbGFibGUiOmZhbHNlLCJkZWZhdWx0ZWRPbkNyZWF0ZSI6ZmFsc2UsImNyZWF0ZWFibGUiOnRydWUsInVwZGF0ZWFibGUiOnRydWV9LHsibmFtZSI6IkV4dGVybmFsX0tleV9fYyIsInR5cGUiOiJzdHJpbmciLCJleHRlcm5hbElkIjp0cnVlLCJ1bmlxdWUiOnRydWUsImNhc2VTZW5zaXRpdmUiOnRydWUsIm5pbGxhYmxlIjpmYWxzZSwiZGVmYXVsdGVkT25DcmVhdGUiOmZhbHNlLCJjcmVhdGVhYmxlIjp0cnVlLCJ1cGRhdGVhYmxlIjp0cnVlfV19"],"describeUseCids":["sha256:51da7692d6cc3eff1ab403ecaf9f1458d6b695a6b0641e1aa4765a00fe53b9d5"],"describeResponseSha256":["9f3f1fbd930b5b17b9175bf557192d159a6d69f92c8094752f2d46f7cda3e5b6"],"describeLimits":{"maxBytes":4000000,"maxNodes":400000,"maxDepth":32,"maxFields":1000,"maxNameUnits":200000},"maxObservationBytes":8000000,"observationJson":"{\"binding\":{\"connection_revision\":\"connection-revision-a\",\"connector_registration\":\"salesforce\",\"connector_revision\":\"salesforce/0.1\",\"dispatch_request_cid\":\"sha256:38bf12d1f1b40a886e2645b1b4122ec9025800e6536d7a1a3496f4ad43c2ecb6\",\"environment\":\"test\",\"org_id\":\"00D000000000001EAA\",\"principal\":\"principal-a\",\"resource_origin\":\"https://127.0.0.1:62618\",\"run_invocation_cid\":\"sha256:dd19dd4e995ecded2c963a68a08efcc1b2eea1e5eb0872d2013abc2887fab998\",\"site_generation\":1,\"site_key\":\"salesforce-site\",\"sync_occurrence\":\"declare-1797493497097-0\",\"namespace_id\":\"namespace-a\"},\"listed_resources\":[{\"name\":\"Test_Record__c\",\"outcome\":\"described\",\"response_sha256\":\"9f3f1fbd930b5b17b9175bf557192d159a6d69f92c8094752f2d46f7cda3e5b6\",\"use_cid\":\"sha256:51da7692d6cc3eff1ab403ecaf9f1458d6b695a6b0641e1aa4765a00fe53b9d5\"}],\"listing_response_sha256\":null,\"listing_use_cid\":null,\"truncated\":true,\"version\":\"actql-salesforce-catalog-observation/0.1\"}"},"observation_cid":"sha256:c4a397a9a9a0d72f5ba448a806fc3b47bb16dccdea62018a29b146472a06ad05","resource_states":[{"name":"Test_Record__c","state":"described"}],"resources":["Test_Record__c"],"version":"actql-salesforce-publication/0.1"},"version":"actql-salesforce-effect-publication/0.1"}

///|
let test_effect_publication_profile =
  #|{"version":"actql-installed-salesforce-effect/0.1","siteProfilePath":"/fixture/site.json","accountConfigurationWire":"{}","connectorId":"salesforce","publicationPath":"/fixture/effect-publication.json","writes":[{"resource":"Test_Record__c","kind":"update","fields":["Name"]}]}

///|
fn test_effect_publication_cursor(
  wire : String,
  max_input_bytes~ : Int32 = 65536,
) -> @decode.Cursor {
  let limits : @source.ParseLimits = {
    max_input_bytes,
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
fn test_publication_site(site_generation : Int32) -> InstalledSalesforceSite {
  installed_salesforce_site(
    "namespace-a", "principal-a", "test", "connection-revision-a", "00D000000000001EAA",
    "salesforce-site", site_generation, "https://127.0.0.1:62618",
  ).unwrap()
}

///|
let test_publication_declaration_limits : @catalog.DeclarationLimits = {
  max_bytes: 400000,
  max_nodes: 40000,
  max_depth: 64,
}

///|
fn test_restore_effect_publication(
  wire : String,
  site_generation : Int32,
  environment : String,
  fund~ : (@execution.ExecutionCapacity) -> Bool = _ => true,
) -> SalesforceEffectPublication raise SalesforceEffectPublicationIssue {
  restore_salesforce_effect_publication(
    test_publication_site(site_generation),
    "salesforce",
    test_effect_publication_writes(test_effect_publication_profile),
    test_effect_publication_cursor(wire),
    Some(environment),
    test_publication_declaration_limits,
    test_publication_declaration_limits,
    fund,
  )
}

///|
fn test_published_effect_site() -> @installed_effect.InstalledHttpEffectPublishedSite {
  let fields = test_effect_publication_cursor(
    (
      #|{"orgId":"00D000000000001EAA","connectionRevision":"connection-revision-a","apiVersion":"v61.0"}
    ),
  )
  let original = @local.admit_installed_http_source_site(
    test_effect_publication_cursor(
      (
        #|{"version":"fixture-site/0.1","apiOrigin":"https://127.0.0.1:62618","namespaceId":"namespace-a","environment":"test","siteKey":"salesforce-site","siteGeneration":1,"credentialAuthorityId":"fixture","credentialKeyId":"fixture","credentialPrivateKeyPath":"/fixture/key","journalRoot":"/fixture/state"}
      ),
    ),
    "fixture-site/0.1",
  ).unwrap()
  {
    principal: "principal-a",
    original,
    fields: Map(
      ["orgId", "connectionRevision", "apiVersion"].map(name => {
        (name, @decode.lookup_original_field(fields, name).unwrap())
      }),
    ),
  }
}

///|
test "published Salesforce Effect restores the installed mapping without provider I/O" {
  let environment = "sha256:59ae7459c6010194fc38eee67ff7398c2a741f16df1b21ce31c7e39a94d1697d"
  let restored = test_restore_effect_publication(
    test_effect_publication, 1, environment,
  )
  assert_eq(restored.environment_cid(), environment)
  guard restored.mapping(
      "mapping:salesforce/Test_Record__c/update-1500837314c9535e.v1", "sha256:9a2ea5057913588856086ad4a9aba7ec2fa1894d05fcfc8c2ac07e35fe229543",
    )
    is Some(selected) else {
    fail("the original checked Mapping must be present")
  }
  assert_eq(selected.resource, "Test_Record__c")
  assert_eq(selected.fields, ["Name"])
  let input : @installed_effect.InstalledHttpEffectPublishedOriginalInput = {
    project_scope: None,
    connector_id: "salesforce",
    writes: test_effect_publication_writes(test_effect_publication_profile),
    site: test_published_effect_site(),
    publication: test_effect_publication_cursor(test_effect_publication),
    publication_bytes: @utf8.encode(test_effect_publication),
    publication_environment: (_, _) => Ok(environment),
    fund: (_, _) => true,
  }
  let selected_effect = installed_salesforce_effect_declaration(input, _ => true).unwrap()
  guard selected_effect.visible is Some((declaration, [mapping])) else {
    fail("the selected publication must supply its original Check declaration")
  }
  assert_eq(
    declaration.catalog_cid,
    restored.declaration.declaration.catalog_cid,
  )
  assert_eq(mapping, selected.body)
  let hidden = installed_salesforce_effect_declaration(input, _ => false).unwrap()
  assert_true(hidden.visible is None)
  assert_eq(hidden.connector_id, input.connector_id)
  assert_eq(hidden.catalog_cid, restored.declaration.declaration.catalog_cid)
  assert_eq(selected_effect.catalog_cid, hidden.catalog_cid)
  assert_true(
    installed_salesforce_effect_declaration(
      { ..input, publication_environment: (_, _) => Ok("foreign"), },
      _ => false,
    )
    is Err(InvalidConfiguration),
  )
}

///|
test "published Salesforce Effect rejects a changed Site, environment or Mapping" {
  let environment = "sha256:59ae7459c6010194fc38eee67ff7398c2a741f16df1b21ce31c7e39a94d1697d"
  let wrong = "sha256:" + "f".repeat(64)
  let altered = test_effect_publication.replace(
    old="sha256:9a2ea5057913588856086ad4a9aba7ec2fa1894d05fcfc8c2ac07e35fe229543",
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
test "published Salesforce Source lends the original funded Catalog" {
  let prefix = "\"source\":"
  let start = test_effect_publication.find(prefix).unwrap() + prefix.length()
  let end = test_effect_publication
    .rev_find(",\"version\":\"actql-salesforce-effect-publication/0.1\"")
    .unwrap()
  let source_wire = test_effect_publication[start:end].to_owned()
  let restore = (wire, site_generation, resources, fund) => {
    Ok(
      restore_selected_salesforce_source_publication(
        test_publication_site(site_generation),
        test_effect_publication_cursor(wire),
        "salesforce",
        resources,
        test_publication_declaration_limits,
        fund,
      ),
    ) catch {
      issue => Err(issue)
    }
  }
  let resources = ["Test_Record__c"]
  let funded = Ref(0)
  let (original, catalog, _) = restore(source_wire, 1, resources, quote => {
    funded.val = funded.val + 1
    @execution.execution_capacity_retained_bytes(quote) > 0L &&
    @execution.execution_capacity_execution_bytes(quote) > 0L
  }).unwrap()
  let declaration = installed_salesforce_row_declaration(original).unwrap()
  assert_eq(funded.val, 2)
  assert_eq(
    declaration.catalog_cid,
    "sha256:109c7784a472f9e9bdb77f347b4244fa7b8b0429a88a8151ee912a17ced433d8",
  )
  assert_eq(declaration.views[0].resource, "Test_Record__c")
  assert_true(declaration.views[0].fields.contains("Id"))
  assert_eq(
    catalog.observation_cid,
    "sha256:c4a397a9a9a0d72f5ba448a806fc3b47bb16dccdea62018a29b146472a06ad05",
  )
  assert_true(catalog.snapshot_truncated)
  assert_false(catalog.snapshot_complete)
  assert_eq(catalog.size, 1)
  assert_eq((catalog.entry)(0), ("Test_Record__c", "described"))
  assert_true((catalog.inspect)("Test_Record__c", 10000) is Some(Ready(_)))
  assert_true(
    (catalog.inspect)("Contact", 10000) is Some(CatalogRequired("not_observed")),
  )
  for stop_at in [1, 2] {
    let seen = Ref(0)
    assert_true(
      restore(source_wire, 1, resources, _ => {
        seen.val = seen.val + 1
        seen.val < stop_at
      })
      is Err(SalesforceEffectPublicationCapacity),
    )
    assert_eq(seen.val, stop_at)
  }
  assert_true(
    restore(source_wire, 2, resources, _ => false)
    is Err(ForeignSalesforceEffectPublication),
  )
  assert_true(
    restore(source_wire, 1, ["Other__c"], _ => false)
    is Err(ForeignSalesforceEffectPublication),
  )
  let alternate_layouts = [
    source_wire + "\n",
    "{\"version\":\"actql-salesforce-publication/0.1\"," +
    source_wire[1:source_wire.rev_find(",\"version\":").unwrap()].to_owned() +
    "}",
  ]
  for wire in alternate_layouts {
    let (equivalent, equivalent_catalog, _) = restore(wire, 1, resources, _ => {
      true
    }).unwrap()
    assert_eq(
      installed_salesforce_row_declaration(equivalent).unwrap().catalog_cid,
      declaration.catalog_cid,
    )
    assert_eq(equivalent_catalog.observation_cid, catalog.observation_cid)
  }
  let invalid_fields = [
    "{\"unexpected\":true," + source_wire[1:].to_owned(),
    source_wire[:source_wire.rev_find(",\"version\":").unwrap()].to_owned() +
    "}",
    source_wire.replace(
      old="\"resource_states\":[{\"name\":\"Test_Record__c\",\"state\":\"described\"}]",
      new="\"resource_states\":{}",
    ),
  ]
  for wire in invalid_fields {
    let funded = Ref(false)
    assert_true(
      restore(wire, 1, resources, _ => {
        funded.val = true
        true
      })
      is Err(
        InvalidSalesforceEffectPublication
        | ForeignSalesforceEffectPublication,
      ),
    )
    assert_false(funded.val)
  }
  let encoded_body = "\"describeBodyBase64\":[\""
  let start = source_wire.find(encoded_body).unwrap() + encoded_body.length()
  let end = start + source_wire[start:].to_owned().find("\"").unwrap()
  for invalid in ["Zh==", "Zm9=", "Zg", "Zg==\\n", "===="] {
    let altered = source_wire[:start].to_owned() +
      invalid +
      source_wire[end:].to_owned()
    assert_true(restore(altered, 1, resources, _ => true) is Err(_))
  }
  let changed_digest = source_wire.replace(
    old="9f3f1fbd930b5b17b9175bf557192d159a6d69f92c8094752f2d46f7cda3e5b6",
    new="f".repeat(64),
  )
  assert_true(
    restore(changed_digest, 1, resources, _ => true)
    is Err(SalesforceEffectEvidence(Recovery(ResponseMismatch))),
  )
  let changed_use = source_wire.replace(
    old="sha256:51da7692d6cc3eff1ab403ecaf9f1458d6b695a6b0641e1aa4765a00fe53b9d5",
    new="sha256:" + "e".repeat(64),
  )
  assert_true(
    restore(changed_use, 1, resources, _ => true)
    is Err(SalesforceEffectEvidence(Recovery(ForeignObservation))),
  )
  let changed_catalog = source_wire.replace(
    old=declaration.catalog_cid,
    new="sha256:" + "d".repeat(64),
  )
  assert_true(
    restore(changed_catalog, 1, resources, _ => true)
    is Err(SalesforceEffectEvidence(ForeignDeclaration)),
  )
}

///|
fn test_effect_publication_writes(profile : String) -> @decode.Cursor {
  @decode.lookup_original_field(
    test_effect_publication_cursor(profile),
    "writes",
  ).unwrap()
}

///|
test "Salesforce Effect validates only its published write shapes" {
  let profile =
    #|{"writes":[]}
  assert_false(
    salesforce_catalog_effect_writes(test_effect_publication_writes(profile)),
  )
  let multiple = profile.replace(
    old="\"writes\":[]",
    new="\"writes\":[{\"resource\":\"First__c\",\"kind\":\"update\",\"fields\":[\"Name\"]},{\"resource\":\"Second__c\",\"kind\":\"update\",\"fields\":[\"Name\"]}]",
  )
  assert_true(
    salesforce_catalog_effect_writes(test_effect_publication_writes(multiple)),
  )
  let unsupported = multiple.replace(
    old="Second__c\",\"kind\":\"update",
    new="Second__c\",\"kind\":\"delete",
  )
  assert_false(
    salesforce_catalog_effect_writes(
      test_effect_publication_writes(unsupported),
    ),
  )
}

///|
test "Salesforce registers the adopted publication without resolving the Site command" {
  let prefix = "\"source\":"
  let start = test_effect_publication.find(prefix).unwrap() + prefix.length()
  let end = test_effect_publication
    .rev_find(",\"version\":\"actql-salesforce-effect-publication/0.1\"")
    .unwrap()
  let wire = test_effect_publication[start:end].to_owned()
  let path = "/fixture/source-publication.json"
  let original = test_effect_publication_cursor(
    (
      #|{"version":"actql-installed-salesforce-site/0.1","apiOrigin":"https://127.0.0.1:62618","credentialAuthorityId":"issuer-a","credentialKeyId":"key-a","credentialPrivateKeyPath":"/fixture/key.pem","environment":"test","journalRoot":"/fixture/credential-journal","namespaceId":"namespace-a","siteGeneration":1,"siteKey":"salesforce-site"}
    ),
  )
  let site = @local.admit_installed_http_source_site(
    original, "actql-installed-salesforce-site/0.1",
  ).unwrap()
  let fields = test_effect_publication_cursor(
    (
      #|{"apiVersion":"v62.0","cliAlias":"fixture","cliUsername":"user@example.invalid","connectionRevision":"connection-revision-a","orgId":"00D000000000001EAA"}
    ),
  )
  let profile = @local.installed_http_source_profile(
    test_effect_publication_cursor(
      (
        #|{"version":"actql-installed-salesforce-source/0.1","siteProfilePath":"/fixture/site.json","accountConfigurationWire":"{}","connectorId":"salesforce","publicationPath":"/fixture/source-publication.json","resources":["Test_Record__c"],"limits":{"maxResponseBytes":65536,"maxNodes":8192,"maxDepth":32,"maxTotalResponseBytes":196608,"maxRows":100,"maxPages":2,"maxRequests":3,"perPage":100,"maxValueNodes":8192,"maxValueTextBytes":65536,"maxDeclarationBytes":400000,"maxDeclarationNodes":40000,"maxCursorBytes":2048,"maxIdentityBytes":128,"maxTargetBytes":16384,"maxRowsWireBytes":65536,"maxRowsWireNodes":8192,"maxRowsWireDepth":32}}
      ),
    ),
  )
  assert_eq(salesforce_source_selected_files(profile).unwrap(), [path])
  let adoption : @local.InstalledHttpSourceAdoption = {
    profile,
    origin: site.origin,
    site_fields: Map([
      (
        "apiVersion",
        @decode.lookup_original_field(fields, "apiVersion").unwrap(),
      ),
      ("cliAlias", @decode.lookup_original_field(fields, "cliAlias").unwrap()),
      (
        "cliUsername",
        @decode.lookup_original_field(fields, "cliUsername").unwrap(),
      ),
      (
        "connectionRevision",
        @decode.lookup_original_field(fields, "connectionRevision").unwrap(),
      ),
      ("orgId", @decode.lookup_original_field(fields, "orgId").unwrap()),
    ]),
    files: Map([(path, { wire, cursor: test_effect_publication_cursor(wire), })]),
    project_store_command: None,
    fund: (retained, execution) => retained > 0L && execution > 0L,
  }
  let admitted = admit_installed_salesforce_http_source(adoption, {
    principal: "principal-a",
    site,
    managed_root: None,
  }).unwrap()
  assert_eq(admitted.definition.connector_id, "salesforce")
  assert_eq(
    admitted.definition.declaration.catalog_cid,
    "sha256:109c7784a472f9e9bdb77f347b4244fa7b8b0429a88a8151ee912a17ced433d8",
  )
  assert_eq(admitted.definition.operations.length(), 2)
  assert_true(
    admitted.definition.operations[0].metadata is SelectedMetadataResource,
  )
  assert_true(admitted.command is Some(_))
  assert_true(
    admit_installed_salesforce_http_source(adoption, {
      principal: "different-principal",
      site,
      managed_root: None,
    })
    is Err(Profile),
  )
  assert_true(
    admit_installed_salesforce_http_source({ ..adoption, files: Map([]), }, {
      principal: "principal-a",
      site,
      managed_root: None,
    })
    is Err(Profile),
  )
}

///|
test "published Salesforce UPDATE lends the checked request and rechecks the exact Catalog" {
  let environment = "sha256:59ae7459c6010194fc38eee67ff7398c2a741f16df1b21ce31c7e39a94d1697d"
  let mapping_ref = "mapping:salesforce/Test_Record__c/update-1500837314c9535e.v1"
  let mapping_cid = "sha256:9a2ea5057913588856086ad4a9aba7ec2fa1894d05fcfc8c2ac07e35fe229543"
  let original = test_restore_effect_publication(
    test_effect_publication, 1, environment,
  )
  let prepare = (cid, kind, value, fund) => {
    original.prepare_record_request(
      mapping_ref, cid, "Test_Record__c", kind, "v61.0", value, "\"a00000000000001AAA\"",
      fund,
    )
  }
  let prepared = prepare(mapping_cid, "update", "{\"Name\":\"After\"}", _ => {
    true
  }).unwrap()
  assert_eq(prepared.request.verb.name(), "PATCH")
  assert_eq(prepared.request.operation, "salesforce:record:update")
  assert_eq(
    prepared.request.path,
    "/services/data/v61.0/sobjects/Test_Record__c/a00000000000001AAA",
  )
  assert_eq(prepared.request.body, b"{\"Name\":\"After\"}")
  assert_true(
    prepare(mapping_cid, "create", "{\"Name\":\"After\"}", _ => true)
    is Err(InvalidConfiguration),
  )
  assert_true(
    prepare("sha256:" + "a".repeat(64), "update", "{\"Name\":\"After\"}", _ => {
      true
    })
    is Err(InvalidConfiguration),
  )
  assert_true(
    prepare(mapping_cid, "update", "{\"Id\":\"a00000000000001AAA\"}", _ => true)
    is Err(InvalidConfiguration),
  )
  assert_true(
    prepare(mapping_cid, "update", "{\"Name\":\"After\"}", _ => false)
    is Err(ConfigurationCapacity),
  )
  let source = @decode.lookup_original_field(
    test_effect_publication_cursor(test_effect_publication),
    "source",
  ).unwrap()
  let evidence = @decode.lookup_original_field(source, "evidence").unwrap()
  let encoded = @decode.lookup_original_field(evidence, "describeBodyBase64")
    .bind(values => @decode.element_at(values, 0))
    .bind(value => @decode.text(value).to_option())
    .unwrap()
  let bytes = @base64.decode(encoded[:])
  let describe : @http.Response = {
    accepted: true,
    status: 200,
    headers: [],
    body: bytes,
  }
  let use_cid = "sha256:" + "b".repeat(64)
  let changed = @utf8.decode(bytes).replace(
    old="\"updateable\":true",
    new="\"updateable\":false",
  )
  let (target, observe) = prepared.target.unwrap()
  assert_eq(target.verb.name(), "GET")
  assert_eq(target.path, prepared.request.path)
  let read : @http.Response = {
    accepted: true,
    status: 200,
    headers: [],
    body: b"{\"Id\":\"a00000000000001AAA\",\"Name\":\"Before\"}",
  }
  guard observe(read) is Some(Existing(identity, before, guard_cid)) else {
    fail("the exact Salesforce target must carry its checked Before")
  }
  assert_eq(identity, "\"a00000000000001AAA\"")
  assert_eq(before, "{\"Name\":\"Before\"}")
  assert_true(guard_cid.has_prefix("sha256:"))
  assert_true(observe({ ..read, status: 404, }) is None)
  assert_true(
    observe({
      ..read,
      body: b"{\"Id\":\"a00000000000002AAA\",\"Name\":\"Before\"}",
    })
    is None,
  )
  guard published_salesforce_member_footprint([prepared])
    is Some(Object(footprint)) else {
    fail("the checked request must carry its original target footprint")
  }
  assert_eq(footprint.get("kind"), Some(Json("exact_targets")))
  assert_eq(footprint.get("resource_kind"), Some(Json("Test_Record__c")))
  let updated : @http.Response = {
    accepted: true,
    status: 204,
    headers: [],
    body: b"",
  }
  assert_eq(
    (prepared.project)(use_cid, updated),
    Some(
      "{\"result\":{\"created\":false,\"record_id\":\"a00000000000001AAA\"},\"state\":\"applied\"}",
    ),
  )
  assert_eq(
    (prepared.project)(use_cid, { ..updated, accepted: false, status: 503, }),
    None,
  )
  let selection : @installed_effect.InstalledEffectMappingSelection = {
    resource: "Test_Record__c",
    mapping_ref,
    mapping_cid,
  }
  let codec = original
    .write_mutation_codec(
      test_published_effect_site(),
      "salesforce",
      "update",
      selection,
      4096,
    )
    .unwrap()
  let candidate = codec
    .prepare_candidate("{\"Name\":\"After\"}", "\"a00000000000001AAA\"", (_, _) => {
      true
    })
    .unwrap()
  assert_eq(candidate.logical_cid, prepared.request_cid)
  assert_true(
    codec.prepare_candidate("{\"Name\":123}", "\"a00000000000001AAA\"", (_, _) => {
      true
    })
    is Err(
      RefusedWriteValue(field="Name", kind="format", expected_type="string"),
    ),
  )
  assert_true(
    codec.prepare_candidate("{\"Foreign\":123}", "\"a00000000000001AAA\"", (
      _,
      _,
    ) => true)
    is Err(InvalidConfiguration),
  )
  assert_true(
    codec.prepare_candidate("{\"Name\":\"After\"}", "\"After\"", (_, _) => true)
    is Err(InvalidConfiguration),
  )
  assert_true(
    codec.prepare_candidate("{\"Name\":\"After\"}", "\"a00000000000001AAA\"", (
      _,
      _,
    ) => false)
    is Err(ConfigurationCapacity),
  )
  let describe_read = codec.describe[0]
  let staged = describe_read.input.unwrap()
  let quote = describe_read.input_capacity(describe.body).unwrap().unwrap()
  assert_true(quote.execution_bytes < staged.maximum.execution_bytes)
  assert_true(
    describe_read.capacity.execution_bytes < staged.maximum.execution_bytes,
  )
  // The lexical inventory cannot authorize malformed JSON, even when
  // the scanner can measure it. Invalid UTF-8 has no lexical inventory.
  assert_true(
    (describe_read.project)({ response: { ..describe, body: b"{", }, use_cid, })
    is None,
  )
  let invalid = describe_read.input_capacity(b"\xff").unwrap().unwrap()
  assert_eq(invalid.execution_bytes, staged.maximum.execution_bytes)
  assert_true(
    {
      ..describe_read,
      request: {
        ..describe_read.request,
        max_response_bytes: describe.body.length() - 1,
      },
    }.input_capacity(describe.body)
    is Err(ConfigurationCapacity),
  )
  let denied = {
    ..staged,
    maximum: @execution.execution_capacity(0L, 0L).unwrap(),
  }
  assert_true(
    { ..describe_read, input: Some(denied), }.input_capacity(describe.body)
    is Err(ConfigurationCapacity),
  )
  assert_true(candidate.checks[0].input_capacity(read.body) is Ok(None))
  assert_eq(
    describe_read.request.path,
    "/services/data/v61.0/sobjects/Test_Record__c/describe",
  )
  assert_true(
    (describe_read.project)({ response: describe, use_cid, }) is Some(Verified),
  )
  assert_true(
    (describe_read.project)({ response: describe, use_cid: "", }) is None,
  )
  assert_true(
    (describe_read.project)({
      response: { ..describe, body: @utf8.encode(changed), },
      use_cid,
    })
    is Some(WriteDenied),
  )
  let denied_field = @utf8.decode(bytes).replace(
    old="\"updateable\":true}",
    new="\"updateable\":false}",
  )
  assert_true(
    (describe_read.project)({
      response: { ..describe, body: @utf8.encode(denied_field), },
      use_cid,
    })
    is Some(WriteDenied),
  )
  assert_true(
    (describe_read.project)({
      response: {
        ..describe,
        status: 503,
        accepted: false,
        body: @utf8.encode(changed),
      },
      use_cid,
    })
    is None,
  )
  assert_eq(candidate.checks[0].request.path, prepared.request.path)
  guard (candidate.checks[0].project)({ response: read, use_cid, })
    is Some(Before(projected_before, projected_guard, None)) else {
    fail("the installed codec must retain the provider's original Before")
  }
  assert_eq(projected_before, before)
  assert_eq(projected_guard, guard_cid)
  let row : @installed_effect.InstalledEffectApprovedRow = {
    value_wire: "{\"Name\":\"After\"}",
    selector_wire: "\"a00000000000001AAA\"",
    dispatch_key_cid: use_cid,
    target_recovery_wire: None,
    saved_request_wire: None,
  }
  let delivery = codec
    .prepare_delivery(codec.binding, row, (_, _) => true)
    .unwrap()
  assert_true(
    codec.prepare_delivery(
      { ..codec.binding, origin: "https://foreign.example", },
      row,
      (_, _) => false,
    )
    is Err(InvalidConfiguration),
  )
  let changed_mapping = {
    ..codec.binding.selection,
    mapping_ref: "mapping:foreign",
  }
  assert_true(
    codec.prepare_delivery(
      { ..codec.binding, selection: changed_mapping, },
      row,
      (_, _) => false,
    )
    is Err(InvalidConfiguration),
  )
  assert_true(
    codec.prepare_delivery(
      codec.binding,
      { ..row, saved_request_wire: Some("foreign-request"), },
      (_, _) => true,
    )
    is Err(InvalidConfiguration),
  )
  let update = codec.recipe.writes[0]
  let create = { ..update, operation: "salesforce:record:create", verb: Post, }
  let alternative = {
    ..codec,
    recipe: { ..codec.recipe, writes: [create, update], },
  }
  assert_eq(
    alternative.prepare_delivery(codec.binding, row, (_, _) => true).unwrap().original.request_cid,
    prepared.request_cid,
  )
  let wrong_method = { ..update, verb: Put, }
  let foreign = {
    ..codec,
    recipe: { ..codec.recipe, writes: [create, wrong_method], },
  }
  assert_true(
    foreign.prepare_delivery(codec.binding, row, (_, _) => true)
    is Err(InvalidConfiguration),
  )
  assert_eq(delivery.request.body, b"{\"Name\":\"After\"}")
  assert_eq(delivery.original.request_cid, candidate.logical_cid)
  assert_eq(delivery.recovery_wire, use_cid + "/" + prepared.request_cid)
  assert_eq(
    (delivery.project)(use_cid, updated),
    Some({
      "result": { "created": false, "record_id": "a00000000000001AAA" },
      "state": "applied",
    }),
  )
}

///|
test "Salesforce keeps the issued Environment and the selected Run Mapping separate" {
  let issued = "sha256:59ae7459c6010194fc38eee67ff7398c2a741f16df1b21ce31c7e39a94d1697d"
  let original = test_restore_effect_publication(
    test_effect_publication, 1, issued,
  )
  let mapping = original.mappings[0]
  let selection : @installed_effect.InstalledEffectMappingSelection = {
    resource: mapping.resource,
    mapping_ref: mapping.mapping_ref,
    mapping_cid: mapping.mapping_cid,
  }
  let environment = visible => {
    let prefix = "{\"command_contracts\":[],\"connector_capabilities\":[],\"connector_catalogs\":[" +
      original.declaration.declaration.catalog +
      "],\"contract_registry\":[],"
    let suffix = "\"host_policy_profile\":{},\"mapping_contracts\":[" +
      (if visible { mapping.body } else { "" }) +
      "],\"model_task_contracts\":[],\"schema_snapshots\":[],\"source_views\":[],\"version\":\"actql-check-environment/0.1\"}"
    let cid = "sha256:" + @sha.hex(@utf8.encode(prefix + suffix))
    @environment.read(
      @utf8.encode(prefix + "\"evidence_bundle_cid\":\"" + cid + "\"," + suffix),
      cid,
      { max_bytes: 100000, max_nodes: 10000, max_depth: 64, max_members: 100, },
    ).unwrap()
  }
  let visible = environment(true)
  let hidden = environment(false)
  assert_true(@environment.cid(visible) != issued)
  let check_calls = Ref(0)
  let input : @installed_effect.InstalledHttpEffectPublishedOriginalInput = {
    project_scope: None,
    connector_id: "salesforce",
    writes: test_effect_publication_writes(test_effect_publication_profile),
    site: test_published_effect_site(),
    publication: test_effect_publication_cursor(test_effect_publication),
    publication_bytes: @utf8.encode(test_effect_publication),
    publication_environment: (declaration, mappings) => {
      check_calls.val += 1
      if declaration.catalog == original.declaration.declaration.catalog &&
        mappings == [mapping.body] {
        Ok(issued)
      } else {
        Err(InvalidConfiguration)
      }
    },
    fund: (_, _) => true,
  }
  let delivery : @installed_effect.InstalledEffectMutationDeliveryLimits = {
    binding_units: 200,
    max_saved_response_bytes: 131072,
  }
  guard installed_salesforce_effect_mutation(
      input, visible, "update", selection, delivery,
    )
    is Ok(codec) else {
    fail("the issued Mapping must remain usable in the composed Environment")
  }
  assert_true(codec.binding.selection == selection)
  assert_eq(check_calls.val, 1)
  assert_true(
    installed_salesforce_effect_mutation(
      input, hidden, "update", selection, delivery,
    )
    is Err(InvalidConfiguration),
  )
  let changed = {
    ..input,
    publication_environment: (_, _) => Ok(@environment.cid(visible)),
  }
  assert_true(
    installed_salesforce_effect_mutation(
      changed, visible, "update", selection, delivery,
    )
    is Err(InvalidConfiguration),
  )
}
