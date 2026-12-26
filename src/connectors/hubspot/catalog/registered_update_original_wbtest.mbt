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
test "registered UPDATE validates the exact signed Mapping" {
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
    registered_update_path(selected.resource_type),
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
  assert_eq(
    delivery.request.path,
    registered_update_path(selected.resource_type),
  )
  let body = @utf8.decode(delivery.request.body)
  assert_eq(delivery.original.body, body)
  assert_true(body.contains("\"id\":\"9007199254740993\""))
  assert_true(body.contains("\"marker\":\"" + approved.dispatch_key_cid + "\""))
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
