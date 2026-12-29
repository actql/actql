///|
test "Salesforce Profiles save Describe evidence that the adopted Source and Effect restore" {
  let site_text =
    #|{"version":"actql-installed-salesforce-site/0.1","apiOrigin":"https://127.0.0.1:62618","apiVersion":"v61.0","orgId":"00D000000000001EAA","connectionRevision":"connection-revision-a","credentialAuthorityId":"issuer-a","credentialKeyId":"key-a","credentialPrivateKeyPath":"/fixture/key.pem","environment":"test","journalRoot":"/fixture/credential-journal","namespaceId":"namespace-a","siteGeneration":1,"siteKey":"salesforce-site"}
  let effect_input = fn(
    text : String,
  ) -> @local.InstalledHttpProfilePublicationInput {
    let site_wire = test_effect_publication_cursor(text)
    let site = @local.admit_installed_http_source_site_with_fields(
      site_wire,
      "actql-installed-salesforce-site/0.1",
      ["apiVersion", "orgId", "connectionRevision"],
    ).unwrap()
    {
      connector_id: "salesforce",
      principal: "principal-a",
      profile: test_effect_publication_cursor(test_effect_publication_profile),
      effect: true,
      site,
      site_fields: @decode.open_object(site_wire).unwrap(),
    }
  }
  let input = effect_input(site_text)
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
  let read_plan = fn(selected : @local.InstalledHttpProfilePublicationInput) {
    publish_installed_salesforce_profile({
      ..selected,
      profile: test_effect_publication_cursor(source_profile),
      effect: false,
    }).unwrap()
  }
  let plan = read_plan(input)
  let source = ((plan.observe)(occurrence, receipts).unwrap().seal)(None).unwrap()
  let source_bytes = source.original
  let original = test_effect_publication_cursor(@utf8.decode(source_bytes))
  let published = source.document
  let (source, initial, _) = restore_selected_salesforce_source_publication(
    test_publication_site(1),
    original,
    "salesforce",
    ["Test_Record__c"],
    test_publication_declaration_limits,
    _ => true,
  )
  assert_eq(initial.observation_cid, restored.observation.cid)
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

  let classified_site = effect_input(
    site_text.replace(
      old="\"siteGeneration\":1",
      new="\"siteGeneration\":1,\"resourceClassifications\":{\"Test_Record__c\":\"internal\"}",
    ),
  )
  let classified = ((read_plan(classified_site).observe)(occurrence, receipts).unwrap().seal)(
    None,
  ).unwrap()
  let wire = @utf8.decode(classified.original)
  let path = "/fixture/source.json"
  let raw = @local.installed_http_source_profile(
    test_effect_publication_cursor(source_profile),
  )
  let site_fields = Map(
    ["apiVersion", "orgId", "connectionRevision"].map(name => {
      (name, @decode.lookup(classified_site.site_fields, name).unwrap())
    }),
  )
  let admit = (
    selected : @local.InstalledHttpSourceSite,
    principal,
    publication,
  ) => {
    let adoption : @local.InstalledHttpSourceAdoption = {
      profile: raw,
      origin: selected.origin,
      site_fields,
      files: Map([
        (
          path,
          {
            wire: publication,
            cursor: test_effect_publication_cursor(publication),
          },
        ),
      ]),
      project_store_command: None,
      fund: (_, _) => true,
    }
    selected.admit_classified_source(adoption, loaded => {
      admit_installed_salesforce_http_source(loaded, {
        principal,
        site: selected,
        managed_root: None,
      })
    })
  }
  let adopted = admit(classified_site.site, input.principal, wire).unwrap()
  let classified_view = adopted.definition.declaration.views[0]
  let original_view = generation.declaration.views[0]
  assert_eq(classified_view.source_ref, original_view.source_ref)
  assert_eq(
    classified_view.carrier_schema_cid,
    original_view.carrier_schema_cid,
  )
  assert_eq(original_view.classification, "unknown")
  assert_eq(classified_view.classification, "internal")
  assert_true(classified_view.data_policy_cid != original_view.data_policy_cid)
  assert_true(classified_view.view_cid != original_view.view_cid)
  let classified_effect = publish_installed_salesforce_profile(classified_site).unwrap()
  let effect_generation = (classified_effect.observe)(occurrence, receipts).unwrap()
  assert_eq(
    effect_generation.declaration.catalog_cid,
    adopted.definition.declaration.catalog_cid,
  )
  let effect_bytes = (effect_generation.seal)(Some(environment)).unwrap().original
  let publication_input : @installed_effect.InstalledHttpEffectPublishedOriginalInput = {
    connector_id: "salesforce",
    writes: test_effect_publication_writes(test_effect_publication_profile),
    site: { ..test_published_effect_site(), original: classified_site.site, },
    publication: test_effect_publication_cursor(@utf8.decode(effect_bytes)),
    publication_bytes: effect_bytes,
    publication_environment: (declaration, mappings) => {
      if declaration.catalog_cid == adopted.definition.declaration.catalog_cid &&
        mappings.length() == 1 {
        Ok(environment)
      } else {
        Err(InvalidConfiguration)
      }
    },
    project_scope: None,
    fund: (_, _) => true,
  }
  let (restored_effect, _) = verified_salesforce_effect_publication(
    publication_input,
  ).unwrap()
  assert_eq(restored_effect.observation.cid, restored.observation.cid)
  assert_true(
    verified_salesforce_effect_publication({
      ..publication_input,
      site: test_published_effect_site(),
    })
    is Err(InvalidConfiguration),
  )
  assert_eq(
    adopted.discovery.unwrap().catalog.observation_cid,
    initial.observation_cid,
  )
  let (classified_schemas, _) = @rows.row_declaration_evidence_members(
    adopted.definition.declaration,
  )
  guard classified.document is Object(classified_document) &&
    classified_document.get("declared") is Some(Object(classified_declaration)) else {
    fail("missing classified Salesforce declaration")
  }
  assert_eq(
    classified_declaration.get("evidence_schemas"),
    Some(Json::array(classified_schemas.map(Json::string))),
  )
  assert_true(admit(input.site, input.principal, wire) is Err(Profile))
  assert_true(
    admit(classified_site.site, "other-principal", wire) is Err(Profile),
  )
  assert_true(
    admit(classified_site.site, input.principal, @utf8.decode(source_bytes))
    is Err(Profile),
  )

  // Keep the Describe receipt and declarations fixed. Both publications
  // must identify the same observation, including its Site and occurrence.
  let moved = effect_input(
    site_text.replace(old="\"siteGeneration\":1", new="\"siteGeneration\":2"),
  )
  let next = { ..occurrence, occurrence: "declare-1797493497097-1", }
  for (selected, revision, event) in [(moved, 2, occurrence), (input, 1, next)] {
    let effect = publish_installed_salesforce_profile(selected).unwrap()
    let observed = (effect.observe)(event, receipts).unwrap()
    let bytes = (observed.seal)(Some(environment)).unwrap().original
    let effect_wire = @utf8.decode(bytes)
    let changed = test_restore_effect_publication(
      effect_wire, revision, environment,
    )
    assert_true(changed.observation.cid != restored.observation.cid)
    assert_eq(
      observed.declaration.catalog_cid,
      generation.declaration.catalog_cid,
    )
    let read = read_plan(selected)
    let issued = ((read.observe)(event, receipts).unwrap().seal)(None).unwrap()
    let (_, current, _) = restore_selected_salesforce_source_publication(
      test_publication_site(revision),
      test_effect_publication_cursor(@utf8.decode(issued.original)),
      "salesforce",
      ["Test_Record__c"],
      test_publication_declaration_limits,
      _ => true,
    )
    assert_eq(current.observation_cid, changed.observation.cid)
    let mixed = effect_wire.replace(
      old=current.observation_cid,
      new=initial.observation_cid,
    )
    let rejected = Ok(
      test_restore_effect_publication(mixed, revision, environment),
    ) catch {
      issue => Err(issue)
    }
    assert_true(rejected is Err(ForeignSalesforceEffectPublication))
  }

  let names = Array::makei(201, index => {
    if index == 200 {
      "Test_Record__c"
    } else {
      "Denied" + index.to_string()
    }
  })
  let wide_profile : Json = {
    "connectorId": "salesforce",
    "publicationPath": "/fixture/wide-source.json",
    "resources": Json::array(names.map(Json::string)),
    "metadataResources": {},
  }
  let wide = publish_installed_salesforce_profile({
    ..input,
    profile: test_effect_publication_cursor(wide_profile.stringify()),
    effect: false,
  }).unwrap()
  assert_eq(wide.reads.length(), names.length())
  assert_eq(wide.reads[200].request.path, plan.reads[0].request.path)
  let wide_receipts = FixedArray::makei(names.length(), index => {
    if index == 200 {
      receipts[0]
    } else {
      {
        response: { accepted: false, status: 403, headers: [], body: b"{}", },
        use_cid: "sha256:" + "0".repeat(61) + (100 + index).to_string(),
      }
    }
  })
  let wide_original = ((wide.observe)(occurrence, wide_receipts).unwrap().seal)(
    None,
  ).unwrap()
  let (_, catalog, _) = restore_selected_salesforce_source_publication(
    test_publication_site(1),
    test_effect_publication_cursor(
      @utf8.decode(wide_original.original),
      max_input_bytes=1000000,
    ),
    "salesforce",
    names,
    test_publication_declaration_limits,
    _ => true,
  )
  assert_eq(catalog.size, names.length())
  assert_true((catalog.inspect)("Test_Record__c", 10000) is Some(Ready(_)))
  assert_true(
    (catalog.inspect)("Denied0", 10000)
    is Some(CatalogRequired("describe_unavailable")),
  )
}
