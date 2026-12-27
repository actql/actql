///|
fn fixed_hubspot_declaration_budget(
  retention : Int64,
  execution : Int64,
) -> ((Int64, Int64) -> Bool, Ref[Int64]) {
  let live = Ref(0L)
  let fund = (retained, work) => {
    guard retained <= retention - live.val && work <= execution - live.val else {
      return false
    }
    live.val += retained
    true
  }
  (fund, live)
}

///|
test "ordinary HubSpot Source keeps its original declaration reservation" {
  let account = @base64.encode(b"{\"portalId\":7}".exact_view())
  let metadata = hubspot_fixture_metadata(account)
  let submit = (retention, execution) => {
    let (fund, live) = fixed_hubspot_declaration_budget(retention, execution)
    let source = hubspot_fixture_adoption(metadata, fund)
    (admit_hubspot_source_definition(source), live.val)
  }
  let original = 10094490L
  let (admitted, held) = submit(original, original)
  assert_eq(admitted.unwrap().declaration.views.length(), 2)
  assert_eq(held, original)
  assert_true(submit(original - 1L, original).0 is Err(Limits))
  assert_true(submit(original, original - 1L).0 is Err(Limits))
}

///|
test "ordinary HubSpot Effect keeps its original declaration reservation" {
  let account = @base64.encode(b"{\"portalId\":7}".exact_view())
  let writable =
    #|{"results":[{"name":"name","type":"string","fieldType":"text","calculated":false,"modificationMetadata":{"readOnlyValue":false}},{"name":"marker","type":"string","fieldType":"text","calculated":false,"modificationMetadata":{"readOnlyValue":false}}]}
  let metadata = hubspot_fixture_cursor(
    hubspot_fixture_metadata(account).replace(
      old=@base64.encode(contact_properties.exact_view()),
      new=@base64.encode(@utf8.encode(writable).exact_view()),
    ),
  )
  let effect =
    #|{"version":"actql-installed-hubspot-effect/0.1","connectorId":"workspace","sourceProfilePath":"/adopted/hubspot-source.json","writes":[{"resource":"contact_records","fields":["name"],"markerProperty":"marker"}]}
  let intent = hubspot_fixture_cursor(effect)
  let profile = hubspot_fixture_cursor(profile_wire)
  let submit = (retention, execution) => {
    let (fund, live) = fixed_hubspot_declaration_budget(retention, execution)
    let result = installed_hubspot_update_declaration(
      intent,
      profile,
      metadata,
      "https://hubspot.invalid",
      resource => resource == "contact_records",
      fund,
    )
    (result, live.val)
  }
  let retention = 10626996L
  let peak = 11960438L
  let (admitted, held) = submit(retention, peak)
  let (declaration, mappings) = admitted.unwrap().unwrap()
  assert_eq(declaration.views.length(), 2)
  assert_eq(mappings.length(), 1)
  assert_eq(held, retention)
  assert_true(submit(retention - 1L, peak).0 is Err(ConfigurationCapacity))
  assert_true(submit(retention, peak - 1L).0 is Err(ConfigurationCapacity))
}
