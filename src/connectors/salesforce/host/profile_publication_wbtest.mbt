///|
test "Salesforce Profiles save Describe evidence that the adopted Source and Effect restore" {
  let site_wire =
    #|{"version":"actql-installed-salesforce-site/0.1","apiOrigin":"https://127.0.0.1:62618","apiVersion":"v61.0","orgId":"00D000000000001EAA","connectionRevision":"connection-revision-a","credentialAuthorityId":"issuer-a","credentialKeyId":"key-a","credentialPrivateKeyPath":"/fixture/key.pem","environment":"test","journalRoot":"/fixture/credential-journal","namespaceId":"namespace-a","siteGeneration":1,"siteKey":"salesforce-site"}
  let site_wire = test_effect_publication_cursor(site_wire)
  let site = @local.admit_installed_http_source_site_with_fields(
    site_wire,
    "actql-installed-salesforce-site/0.1",
    ["apiVersion", "orgId", "connectionRevision"],
  ).unwrap()
  let input : @local.InstalledHttpProfilePublicationInput = {
    connector_id: "salesforce",
    principal: "principal-a",
    profile: test_effect_publication_cursor(test_effect_publication_profile),
    effect: true,
    site,
    site_fields: @decode.open_object(site_wire).unwrap(),
  }
  let plan = publish_installed_salesforce_profile(input).unwrap()
  assert_eq(plan.connection, "salesforce:00D000000000001EAA")
  assert_eq(plan.reads.length(), 1)
  assert_eq(plan.reads[0].resource, "Test_Record__c")
  assert_eq(plan.reads[0].request.operation, "salesforce:catalog:describe")
  assert_eq(
    plan.reads[0].request.path,
    "/services/data/v61.0/sobjects/Test_Record__c/describe",
  )
  let source = @decode.lookup_original_field(
    test_effect_publication_cursor(test_effect_publication),
    "source",
  ).unwrap()
  let evidence = @decode.lookup_original_field(source, "evidence").unwrap()
  let body = @decode.lookup_original_field(evidence, "describeBodyBase64")
    .bind(values => @decode.element_at(values, 0))
    .bind(value => @decode.text(value).to_option())
    .unwrap()
  let use_cid = "sha256:51da7692d6cc3eff1ab403ecaf9f1458d6b695a6b0641e1aa4765a00fe53b9d5"
  let occurrence : @local.InstalledHttpProfilePublicationOccurrence = {
    run_invocation_cid: "sha256:dd19dd4e995ecded2c963a68a08efcc1b2eea1e5eb0872d2013abc2887fab998",
    dispatch_request_cid: "sha256:38bf12d1f1b40a886e2645b1b4122ec9025800e6536d7a1a3496f4ad43c2ecb6",
    occurrence: "declare-1797493497097-0",
  }
  let receipts : FixedArray[@http.Receipt] = [
    {
      response: {
        accepted: true,
        status: 200,
        headers: [],
        body: @base64.decode(body[:]),
      },
      use_cid,
    },
  ]
  let generation = (plan.observe)(occurrence, receipts).unwrap()
  let environment = "sha256:59ae7459c6010194fc38eee67ff7398c2a741f16df1b21ce31c7e39a94d1697d"
  let published = (generation.seal)(Some(environment)).unwrap()
  let wire = @utf8.decode(published.original)
  let restored = test_restore_effect_publication(wire, 1, environment)
  assert_eq(
    restored.observation.cid,
    "sha256:c4a397a9a9a0d72f5ba448a806fc3b47bb16dccdea62018a29b146472a06ad05",
  )
  assert_eq(
    generation.declaration.catalog_cid,
    "sha256:109c7784a472f9e9bdb77f347b4244fa7b8b0429a88a8151ee912a17ced433d8",
  )
  assert_true(
    restored.mapping(
      "mapping:salesforce/Test_Record__c/update-1500837314c9535e.v1", "sha256:9a2ea5057913588856086ad4a9aba7ec2fa1894d05fcfc8c2ac07e35fe229543",
    )
    is Some(_),
  )
  let source_profile =
    #|{"connectorId":"salesforce","publicationPath":"/fixture/source.json","resources":["Test_Record__c"],"metadataResources":{}}
  let plan = publish_installed_salesforce_profile({
    ..input,
    profile: test_effect_publication_cursor(source_profile),
    effect: false,
  }).unwrap()
  let source = ((plan.observe)(occurrence, receipts).unwrap().seal)(None).unwrap()
  let original = test_effect_publication_cursor(@utf8.decode(source.original))
  let published = source.document
  let (source, _, _) = restore_selected_salesforce_source_publication(
    test_publication_site(1),
    original,
    "salesforce",
    ["Test_Record__c"],
    test_publication_declaration_limits,
    _ => true,
  )
  assert_eq(source.declaration.catalog_cid, generation.declaration.catalog_cid)
  let (schemas, capabilities) = @rows.row_declaration_evidence_members(
    generation.declaration,
  )
  guard published is Object(document) &&
    document.get("declared") is Some(Object(declared)) else {
    fail("missing published Source declaration")
  }
  assert_eq(
    declared.get("evidence_schemas"),
    Some(Json::array(schemas.map(Json::string))),
  )
  assert_eq(
    declared.get("evidence_capabilities"),
    Some(Json::array(capabilities.map(Json::string))),
  )
}
