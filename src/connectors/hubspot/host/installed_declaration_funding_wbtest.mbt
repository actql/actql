///|
fn fixed_hubspot_declaration_budget(
  retention : Int64,
  execution : Int64,
) -> ((Int64, Int64) -> Bool, Ref[Int64], Ref[Int64]) {
  let live = Ref(0L)
  let peak = Ref(0L)
  let fund = (retained, work) => {
    guard retained <= retention - live.val && work <= execution - live.val else {
      return false
    }
    peak.val = Int64::max(peak.val, live.val + work)
    live.val += retained
    true
  }
  (fund, live, peak)
}

///|
test "ordinary HubSpot Source admits its measured declaration at exact capacity" {
  let account = @base64.encode(b"{\"portalId\":7}".exact_view())
  let metadata = hubspot_fixture_metadata(account)
  let submit = (retention, execution) => {
    let (fund, live, peak) = fixed_hubspot_declaration_budget(
      retention, execution,
    )
    let source = hubspot_fixture_adoption(metadata, fund)
    (admit_hubspot_source_definition(source), live.val, peak.val)
  }
  let (original, retention, execution) = submit(100000000L, 100000000L)
  let catalog = original.unwrap().declaration
  let (admitted, held, peak) = submit(retention, execution)
  let exact = admitted.unwrap().declaration
  assert_eq(exact.views.length(), 2)
  assert_eq(exact.catalog_cid, catalog.catalog_cid)
  assert_eq(exact.view_bodies, catalog.view_bodies)
  assert_eq(held, retention)
  assert_eq(peak, execution)
  assert_true(execution > retention)
  assert_true(submit(retention - 1L, execution).0 is Err(Limits))
  assert_true(submit(retention, execution - 1L).0 is Err(Limits))
}

///|
test "ordinary HubSpot Effect admits its measured declaration at exact capacity" {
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
    let (fund, live, peak) = fixed_hubspot_declaration_budget(
      retention, execution,
    )
    let result = installed_hubspot_update_declaration(
      intent,
      profile,
      metadata,
      "https://hubspot.invalid",
      resource => resource == "contact_records",
      fund,
    )
    (result, live.val, peak.val)
  }
  let (original, retention, execution) = submit(100000000L, 100000000L)
  let (catalog, original_mappings) = original.unwrap().unwrap()
  let (admitted, held, peak) = submit(retention, execution)
  let (exact, mappings) = admitted.unwrap().unwrap()
  assert_eq(exact.views.length(), 2)
  assert_eq(exact.catalog_cid, catalog.catalog_cid)
  assert_eq(exact.view_bodies, catalog.view_bodies)
  assert_eq(mappings, original_mappings)
  assert_eq(mappings.length(), 1)
  assert_eq(held, retention)
  assert_eq(peak, execution)
  assert_true(execution > retention)
  assert_true(submit(retention - 1L, execution).0 is Err(ConfigurationCapacity))
  assert_true(submit(retention, execution - 1L).0 is Err(ConfigurationCapacity))
}
