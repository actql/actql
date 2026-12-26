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
  let binding : @installed_effect.InstalledEffectMutationBinding = {
    connector_id: "fixture",
    origin: "https://hubspot.invalid",
    selection: {
      resource: "companies",
      mapping_ref: "mapping",
      mapping_cid: "mapping-cid",
    },
  }
  let expected : @installed_effect.InstalledEffectApprovedRow = {
    value_wire: "value",
    selector_wire: "target",
    dispatch_key_cid: "key",
    target_recovery_wire: None,
    saved_request_wire: None,
  }
  let bound = bind_registered_update_request(
    selected, request, binding, "7", expected,
  ).unwrap()
  assert_eq(bound.logical_cid, "logical")
  assert_eq(bound.request_cid, "request")
  assert_eq(bound.body, "checked body")
  assert_true(
    bind_registered_update_request(selected, request, binding, "7", {
      ..expected,
      selector_wire: "other target",
    })
    is None,
  )
  assert_true(
    bind_registered_update_request(selected, request, binding, "7", {
      ..expected,
      value_wire: "other value",
    })
    is None,
  )
  assert_true(
    bind_registered_update_request(selected, request, binding, "7", {
      ..expected,
      dispatch_key_cid: "foreign key",
    })
    is None,
  )
}

///|
test "registered UPDATE reconstructs the marked physical request and its reply" {
  let metadata : String =
    #|{"results":[{"name":"name","type":"string","fieldType":"text","calculated":false,"modificationMetadata":{"readOnlyValue":false}},{"name":"marker","type":"string","fieldType":"text","calculated":false,"modificationMetadata":{"readOnlyValue":false}}]}
  let original = catalog(metadata)
  let mapping = prepare_execution_mapping(
    original,
    "fixture",
    mapping_manifest(),
    "companies",
    Update,
    ["name"],
    [],
    mapping_limits(),
  ).unwrap()
  let binding : @installed_effect.InstalledEffectMutationBinding = {
    connector_id: "fixture",
    origin: "https://hubspot.invalid",
    selection: {
      resource: "companies",
      mapping_ref: mapping.mapping_ref,
      mapping_cid: mapping.mapping_cid,
    },
  }
  let approved : @installed_effect.InstalledEffectApprovedRow = {
    value_wire: "{\"name\":\"new value\"}",
    selector_wire: "\"9007199254740993\"",
    dispatch_key_cid: "sha256:" + "b".repeat(64),
    target_recovery_wire: None,
    saved_request_wire: None,
  }
  let selected : @installed_effect.InstalledLinkedEffectMapping = {
    resource_type: original.object_type,
    marker_field: "marker",
  }
  let deliver = row => {
    prepare_registered_update_delivery(
      selected,
      mapping,
      binding,
      "7",
      row,
      write_limits(),
      request_limits(),
      { max_input_bytes: 10000, max_nodes: 1000, max_depth: 20, },
    )
  }
  let delivery = deliver(approved).unwrap()
  assert_eq(delivery.request.verb.name(), "POST")
  assert_eq(delivery.request.path, registered_update_mapping_path(selected))
  let wire = registered_update_test_cursor(delivery.recovery_wire)
  let saved = bind_registered_update_request(
    selected, wire, binding, "7", approved,
  ).unwrap()
  assert_eq(saved.request_cid, delivery.original.request_cid)
  assert_eq(saved.logical_cid, delivery.original.logical_cid)
  assert_eq(saved.body, @utf8.decode(delivery.request.body))
  assert_true(saved.body.contains("\"id\":\"9007199254740993\""))
  assert_true(
    saved.body.contains("\"marker\":\"" + approved.dispatch_key_cid + "\""),
  )
  let response : @http.Response = {
    accepted: true,
    status: 200,
    headers: [],
    body: b"{\"status\":\"COMPLETE\",\"results\":[{\"id\":\"9007199254740993\",\"archived\":false,\"properties\":{}}]}",
  }
  assert_eq(
    (delivery.project)("fixture-row", response),
    Some({
      "state": "applied",
      "action": "updated",
      "result": { "id": "9007199254740993" },
    }),
  )
  assert_eq(
    (delivery.project)("fixture-row", { ..response, status: 503, }),
    None,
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
