///|
fn registered_update_test_cursor(wire : String) -> @decode.Cursor {
  let source = @source.parse_json_bytes(@utf8.encode(wire), {
    max_input_bytes: 8192,
    max_nodes: 1024,
    max_depth: 24,
  }).unwrap()
  @decode.admit(source, {
    max_nodes: 1024,
    max_depth: 24,
    max_string_bytes: 8192,
    max_total_string_bytes: 8192,
  }).unwrap()
}

///|
test "registered UPDATE validates the exact signed Mapping and sealed request" {
  let parse = registered_update_test_cursor
  let profile_wire =
    #|{"writes":[{"resource":"companies","markerProperty":"marker","fields":["tags","amount"]}]}
  let profile = parse(profile_wire)
  let source_wire =
    #|{"resources":[{"resource":"companies","objectType":"companies+é"}]}
  let source = parse(source_wire)
  let mapping_wire =
    #|{"version":"hubspot/0.1","target_ref":"connector://fixture/companies","writable_fields":["amount","tags"]}
  let mapping = parse(mapping_wire)
  let selected = registered_update_mapping_original(
    profile, source, mapping, "fixture", "companies",
  ).unwrap()
  assert_eq(
    registered_update_mapping_path(selected),
    "/crm/v3/objects/companies%2B%C3%A9/batch/update",
  )
  assert_true(
    registered_update_mapping_original(
      profile, source, mapping, "other", "companies",
    )
    is None,
  )
  let changed_wire =
    #|{"version":"hubspot/0.1","target_ref":"connector://fixture/companies","writable_fields":["amount","status"]}
  let changed = parse(changed_wire)
  assert_true(
    registered_update_mapping_original(
      profile, source, changed, "fixture", "companies",
    )
    is None,
  )
  let request_wire =
    #|{"logical":{"version":"actql-installed-hubspot-update-request/0.1","connectorId":"fixture","origin":"https://hubspot.invalid","portalId":"7","resource":"companies","mappingRef":"mapping","mappingCid":"mapping-cid","markerProperty":"marker","valueWire":"value","selectorWire":"target"},"logicalCid":"logical","requestTag":"key","requestCid":"request","body":"checked body"}
  let request = parse(request_wire)
  let expected : @installed_effect.InstalledLinkedEffectApprovedRow = {
    connector_id: "fixture",
    site_scope: "7",
    origin: "https://hubspot.invalid",
    resource: "companies",
    mapping_ref: "mapping",
    mapping_cid: "mapping-cid",
    value_wire: "value",
    selector_wire: "target",
    dispatch_key_cid: "key",
  }
  let bound = bind_registered_update_request(selected, request, expected).unwrap()
  assert_eq(bound.logical_cid, "logical")
  assert_eq(bound.request_cid, "request")
  assert_eq(bound.body, "checked body")
  assert_true(
    bind_registered_update_request(selected, request, {
      ..expected,
      selector_wire: "other target",
    })
    is None,
  )
  assert_true(
    bind_registered_update_request(selected, request, {
      ..expected,
      value_wire: "other value",
    })
    is None,
  )
  assert_true(
    bind_registered_update_request(selected, request, {
      ..expected,
      dispatch_key_cid: "foreign key",
    })
    is None,
  )
}

///|
test "registered UPDATE opens one retained member envelope in its source order" {
  let wire =
    #|{"version":"actql-installed-hubspot-update-recovery/0.1","binding":{"siteBindingCid":"binding"},"member":{"effectId":"update","kind":"update"},"requests":["first source row","second source row"]}
  let recovery = registered_update_test_cursor(wire)
  let rows = registered_update_recovery_rows(recovery, "binding", "update", 2).unwrap()
  assert_eq(
    @decode.text(@decode.element_at(rows, 1).unwrap()),
    Ok("second source row"),
  )
  assert_eq(
    @decode.text(@decode.element_at(rows, 0).unwrap()),
    Ok("first source row"),
  )
  assert_true(
    registered_update_recovery_rows(recovery, "foreign binding", "update", 2)
    is None,
  )
  assert_true(
    registered_update_recovery_rows(recovery, "binding", "other effect", 2)
    is None,
  )
  assert_true(
    registered_update_recovery_rows(recovery, "binding", "update", 1) is None,
  )
}
