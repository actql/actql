///|
fn update_original_cursor(wire : String) -> @decode.Cursor {
  let parsed = @source.parse_json(wire, {
    max_input_bytes: 4096,
    max_nodes: 256,
    max_depth: 16,
  }).unwrap()
  @decode.admit(parsed, {
    max_nodes: 256,
    max_depth: 16,
    max_string_bytes: 4096,
    max_total_string_bytes: 4096,
  }).unwrap()
}

///|
test "HubSpot installed UPDATE binds its nested Source, Site and publication to the adopted Account" {
  let profile =
    #|{"version":"actql-installed-hubspot-effect/0.1","connectorId":"crm","sourceProfilePath":"/install/source.json","writes":[{"resource":"companies","fields":["name"],"markerProperty":"marker"}]}
  let source =
    #|{"version":"actql-installed-hubspot-source/0.1","connectorId":"crm","portalId":"7","siteProfilePath":"/install/site.json","metadataPath":"/install/metadata.json","metadataResources":{"account":"identity","properties":"schema"},"accountConfigurationWire":"{}","resources":[{"resource":"companies","objectType":"companies"}],"limits":{}}
  let site =
    #|{"version":"actql-installed-hubspot-site/0.1","apiOrigin":"https://hubspot.example","credentialAuthorityId":"issuer","credentialKeyId":"key","credentialPrivateKeyPath":"/fixture/key","namespaceId":"test","environment":"test","siteKey":"site","siteGeneration":1,"journalRoot":"/fixture/journal","tokenEnvironment":"HUBSPOT_FIXTURE"}
  let publication =
    #|{"version":"actql-hubspot-read-metadata/0.1","connectorId":"crm","portalId":"7","apiOrigin":"https://hubspot.example","accountBody":"eyJwb3J0YWxJZCI6N30=","objects":[]}
  let selected = installed_update_source_reference(
    update_original_cursor(profile),
  ).unwrap()
  assert_eq(selected.source_path, "/install/source.json")
  let nested = selected
    .read_site_reference(update_original_cursor(source), b"{}")
    .unwrap()
  assert_eq(nested.site_path, "/install/site.json")
  assert_eq(nested.metadata_path, "/install/metadata.json")
  assert_eq(nested.account_resource, "identity")
  assert_eq(nested.properties_resource, "schema")
  let original = selected
    .read_site_original(
      nested,
      update_original_cursor(site),
      update_original_cursor(publication),
    )
    .unwrap()
  assert_eq(original.authority, "issuer")
  assert_eq(original.secret_path, "HUBSPOT_FIXTURE")
  assert_eq(original.origin, "https://hubspot.example")
  assert_true(
    selected.read_site_reference(update_original_cursor(source), b"{ }")
    is Err(ForeignAccount),
  )
  for
    (old, replacement) in [
      ("\"crm\"", "\"foreign\""),
      ("\"7\"", "\"07\""),
      ("\"schema\"", "\"identity\""),
      ("/install/site.json", "/install/source.json"),
      ("/install/metadata.json", "/install/site.json"),
    ] {
    assert_true(
      selected.read_site_reference(
        update_original_cursor(source.replace(old~, new=replacement)),
        b"{}",
      )
      is Err(InvalidSource),
    )
  }
  for
    (old, replacement) in [
      ("\"crm\"", "\"foreign\""),
      ("\"7\"", "\"8\""),
      ("https://hubspot.example", "https://foreign.example"),
    ] {
    assert_true(
      selected.read_site_original(
        nested,
        update_original_cursor(site),
        update_original_cursor(publication.replace(old~, new=replacement)),
      )
      is Err(InvalidPublication),
    )
  }
}

///|
test "HubSpot registration distinguishes a malformed UPDATE profile from a foreign registration" {
  let malformed = update_original_cursor("{}")
  assert_true(
    select_registered_update_source(Some("gcs"), malformed) is Ok(None),
  )
  assert_true(
    select_registered_update_source(Some("hubspot"), malformed)
    is Err(InvalidProfile),
  )
}
