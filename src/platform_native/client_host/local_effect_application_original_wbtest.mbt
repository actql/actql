///|
test "Native saved file request measures the same original canonical subtrees before text construction" {
  let before = @canonical.from_json(
    { "id": "e\u0301", "Name": "日😀" },
    64,
    8,
    4096,
    data_keys=true,
  )
  let target = @canonical.from_json("row", 64, 8, 4096, data_keys=true)
  let value = @canonical.from_json(
    { "NextStep": "a\n\"\\b", "metadata": [1, 2] },
    64,
    8,
    4096,
    data_keys=true,
  )
  let measure = @encode.measuring_writer(4096, 64, 8)
  emit_native_local_effect_file_request(
    measure,
    "binding",
    "mapping",
    target,
    Some(value),
    before,
    "version",
  )
  let (bytes, nodes, depth) = @encode.finish_measurement_usage(measure)
  let wire = native_local_effect_file_request_wire(
    "binding",
    "mapping",
    target,
    Some(value),
    before,
    "version",
    4096,
    64,
    8,
  ).unwrap()
  assert_eq(
    wire, "{\"before\":{\"Name\":\"日😀\",\"id\":\"e\u0301\"},\"binding\":\"binding\",\"mapping\":\"mapping\",\"target\":\"row\",\"value\":{\"NextStep\":\"a\\n\\\"\\\\b\",\"metadata\":[1,2]},\"version\":\"version\"}",
  )
  assert_eq(bytes, @utf8.encode(wire).length())
  assert_eq(nodes, 13)
  assert_eq(depth, 3)
  assert_true(bytes < 4096)
  assert_true(
    native_local_effect_file_request_wire(
      "binding",
      "mapping",
      target,
      Some(value),
      before,
      "version",
      bytes - 1,
      64,
      8,
    )
    is Err(_),
  )
  let removal = native_local_effect_file_request_wire(
    "binding",
    "mapping",
    target,
    None,
    before,
    "version",
    4096,
    64,
    8,
  ).unwrap()
  let expected =
    #|{"before":{"Name":"日😀","id":"é"},"binding":"binding","mapping":"mapping","target":"row","version":"version"}
  assert_eq(removal, expected)
  let measuring_removal = @encode.measuring_writer(4096, 64, 8)
  emit_native_local_effect_file_request(
    measuring_removal,
    "binding",
    "mapping",
    target,
    None,
    before,
    "version",
  )
  let (delete_bytes, _, _) = @encode.finish_measurement_usage(measuring_removal)
  assert_eq(delete_bytes, @utf8.encode(expected).length())
  assert_true(
    native_local_effect_file_request_wire(
      "binding",
      "mapping",
      target,
      None,
      before,
      "version",
      delete_bytes - 1,
      64,
      8,
    )
    is Err(_),
  )
}

///|
test "Native saved file create request uses the assigned key without a before image or version" {
  let value = @canonical.from_json(
    { "Name": "日😀" },
    8,
    3,
    256,
    data_keys=true,
  )
  let key = "33cbd34e407306183290fe3d37d1093e2abe0f21521250a9cc587293255f5743"
  let expected = "{\"binding\":\"binding\",\"mapping\":\"mapping\",\"target\":\"" +
    key +
    "\",\"value\":{\"Name\":\"日😀\"}}"
  let bytes = @utf8.encode(expected).length()
  let result = native_local_effect_file_insert_request_wire(
    "binding",
    "mapping",
    key,
    value,
    bytes,
    8,
    3,
    ordered_target=None,
  )
  assert_eq(result.unwrap(), expected)
  assert_true(
    native_local_effect_file_insert_request_wire(
      "binding",
      "mapping",
      key,
      value,
      bytes - 1,
      8,
      3,
      ordered_target=None,
    )
    is Err(_),
  )
}

///|
test "Native ordered file insert request keeps a bounded typed array without a before image" {
  let key = @canonical.from_json(
    ["west", "9223372036854775807"],
    16,
    4,
    256,
    data_keys=true,
  )
  let value = @canonical.from_json(
    { "Name": "日" },
    16,
    4,
    256,
    data_keys=true,
  )
  let expected =
    #|{"binding":"binding","mapping":"mapping","target":["west","9223372036854775807"],"value":{"Name":"日"}}
  let bytes = @utf8.encode(expected).length()
  let request = (limit, target) => {
    native_local_effect_file_insert_request_wire(
      "binding",
      "mapping",
      "",
      value,
      limit,
      16,
      4,
      ordered_target=Some(target),
    )
  }
  assert_eq(request(bytes, key).unwrap(), expected)
  assert_true(request(bytes - 1, key) is Err(_))
  assert_true(request(bytes, value) is Err(_))
}

///|
// Authored two-row input from scripts/fixtures/effect-file-operation-vectors.mjs.
// Pure immutable-key projection only; no Host, Account, signer or IO is admitted.
fn native_application_projection_template() -> String {
  "{\"authoring_context\":{\"annotations\":[],\"authoring_context_cid\":\"sha256:633e8876a362716def8f98ac40a7cc85b5583602690954e890c43372517b4e0a\",\"program_definition_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"version\":\"actql-authoring-context/0.1\"},\"barrier_provenance_cids\":[],\"check_environment_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"compiled_plan_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"effect_preview_cid\":\"sha256:852e6a4986a8522861a48db32e78de8cb704dcac25c89f3ad29c8fd6a56e6558\",\"effects\":[{\"approval\":\"required\",\"authority_scope_cid\":\"sha256:7777777777777777777777777777777777777777777777777777777777777777\",\"capability_evidence_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"changes\":[{\"after\":{\"state\":\"present\",\"value\":{\"id\":\"B\",\"value\":2}},\"before\":{\"state\":\"present\",\"value\":{\"id\":\"B\",\"value\":1}},\"intended_changes\":{\"state\":\"present\",\"value\":{\"value\":2}},\"row_idempotency_key\":\"sha256:5555555555555555555555555555555555555555555555555555555555555555\",\"row_preview_cid\":\"sha256:0426447180fcebf4aa8c57983b23050b177e74be6eabf33d1bdf07408cab5a50\",\"target_guard\":{\"state\":\"version\",\"version_cid\":\"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"},\"target_row_identity\":\"B\"},{\"after\":{\"state\":\"present\",\"value\":{\"id\":\"A\",\"value\":2}},\"before\":{\"state\":\"present\",\"value\":{\"id\":\"A\",\"value\":1}},\"intended_changes\":{\"state\":\"present\",\"value\":{\"value\":2}},\"row_idempotency_key\":\"sha256:4444444444444444444444444444444444444444444444444444444444444444\",\"row_preview_cid\":\"sha256:2bb1bd032e4791127080a468bbca5dc144371bcdfe39efe0bfc44132a8d7f7ac\",\"target_guard\":{\"state\":\"version\",\"version_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\"},\"target_row_identity\":\"A\"}],\"count\":2,\"effect_id\":\"WriteOne\",\"effect_identity_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"effect_kind\":\"update\",\"effect_member_preview_cid\":\"sha256:cd630afef85de308b8afd88f9fe2bedb737f4115ac1481437882a7e00b067cf9\",\"executed\":false,\"mapping\":\"mapping:fixture\",\"max_items\":2,\"on_item_failure\":\"halt\",\"preview_strength\":\"full_diff\",\"required_permissions\":[\"write\"],\"resolved_mapping_contract_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"row_order\":[\"sha256:2bb1bd032e4791127080a468bbca5dc144371bcdfe39efe0bfc44132a8d7f7ac\",\"sha256:0426447180fcebf4aa8c57983b23050b177e74be6eabf33d1bdf07408cab5a50\"],\"source_binding_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"target\":\"Object\",\"write_footprint\":{\"kind\":\"exact_targets\",\"provider_boundary_cid\":\"sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc\",\"provider_namespace\":\"fixture\",\"provider_object_identity_cids\":[\"sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd\"],\"resource_identity_scheme_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"resource_kind\":\"file\"}}],\"encryption_required\":true,\"executed\":false,\"invocation_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"model_derived\":false,\"model_invocation_evidence_cids\":[],\"model_response_artifact_cids\":[],\"model_task_contract_cids\":[],\"program_definition_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"program_semantics_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"retention_class\":\"authority-evidence\",\"run_identity_cid\":\"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\"sensitivity\":\"private\",\"version\":\"actql-effect-preview/0.1\"}"
}

///|
fn native_application_projection_fixture() -> (
  @scope.LogicalRequestScope,
  @publication.EffectPreviewIdentity,
  Array[Array[@effect.EffectDispatchKey]],
) {
  let (request, _, _, _) = journal_test_run(
    "key-projection", "key-projection-run",
  )
  let scope = @host.client_request_logical_scope(request)
  let wire = native_application_projection_template()
  let initial = @publication.admit_effect_preview_identity(
    wire, "sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
    "sha256:633e8876a362716def8f98ac40a7cc85b5583602690954e890c43372517b4e0a", 20000,
    512, 32,
  ).unwrap()
  let raw_keys = ["\"B\"", "\"A\""].map(correlation => {
    @effect.prepare_effect_dispatch_key(
      scope,
      @publication.effect_preview_semantic_identity(initial),
      correlation,
      256,
      32,
      8,
    ).unwrap()
  })
  let completed = @publication.complete_effect_preview_dispatch_keys(
    wire,
    [raw_keys.map(key => key.cid)],
    "sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
    "sha256:633e8876a362716def8f98ac40a7cc85b5583602690954e890c43372517b4e0a",
    20000,
    512,
    32,
  ).unwrap()
  let preview = @effect.admit_effect_preview_apply_identity(
    completed,
    "sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
    "sha256:633e8876a362716def8f98ac40a7cc85b5583602690954e890c43372517b4e0a",
    scope,
    [raw_keys],
    20000,
    512,
    32,
  ).unwrap()
  let retained = @effect.recover_effect_preview_apply_keys(
    preview, scope, 1, 2, 1000, 256, 32, 8,
  ).unwrap()
  (scope, preview, retained)
}

///|
test "Native retained application keys follow execution order without reissuing originals" {
  let (_, preview, retained) = native_application_projection_fixture()
  assert_eq(
    @publication.effect_preview_row_correlation_wire(preview, 0, 0),
    Some("\"B\""),
  )
  assert_eq(
    @publication.effect_preview_ordered_row_correlation_wire(preview, 0, 0),
    Some("\"A\""),
  )
  let first = retained_effect_ordered_row_key(preview, retained, 0, 0).unwrap()
  let second = retained_effect_ordered_row_key(preview, retained, 0, 1).unwrap()
  assert_true(physical_equal(first, retained[0][1]))
  assert_true(physical_equal(second, retained[0][0]))
  assert_true(
    physical_equal(
      retained_effect_ordered_row_key(preview, retained, 0, 0).unwrap(),
      first,
    ),
  )
  assert_true(retained_effect_ordered_row_key(preview, retained, 0, -1) is None)
  assert_true(retained_effect_ordered_row_key(preview, retained, 0, 2) is None)
  assert_true(retained_effect_ordered_row_key(preview, retained, 1, 0) is None)
  assert_true(retained_effect_ordered_row_key(preview, [], 0, 0) is None)
}

///|
test "registered recovery admits only the retained Preview invocation and member" {
  let (_, preview, _) = native_application_projection_fixture()
  let selected : NativeRegisteredEffectRecoveryMember = {
    member_index: 0,
    member_cid: @publication.effect_preview_member_identity(preview, 0).unwrap(),
    invocation_cid: preview.invocation_cid,
    effect_id: "WriteOne",
    kind: "update",
    binding_cid: "sha256:" + "a".repeat(64),
    capability_cid: "sha256:" + "a".repeat(64),
    target: "Object",
    mapping: "mapping:fixture",
    mapping_cid: "sha256:" + "a".repeat(64),
  }
  assert_true(selected.matches_preview_member(preview, 0))
  assert_false(
    { ..selected, member_index: 1, }.matches_preview_member(preview, 0),
  )
  assert_false(
    { ..selected, invocation_cid: "sha256:" + "b".repeat(64), }.matches_preview_member(
      preview, 0,
    ),
  )
  assert_false(
    { ..selected, mapping_cid: "sha256:" + "c".repeat(64), }.matches_preview_member(
      preview, 0,
    ),
  )
}

///|
test "Native application row basis retains original key and ordered membership" {
  let (scope, preview, keys) = native_application_projection_fixture()
  let request = "sha256:" + "c".repeat(64)
  let retention = "sha256:" + "d".repeat(64)
  let unit = "sha256:" + "e".repeat(64)
  let invocation = "sha256:" + "f".repeat(64)
  let first_key = retained_effect_ordered_row_key(preview, keys, 0, 0).unwrap()
  let (locator, key, basis) = retained_effect_application_row_basis(
    preview, scope, first_key, "ProgramOriginal", "UnitOriginal", unit, invocation,
    0, 0, request, retention, 64,
  ).unwrap()
  assert_true(physical_equal(key, first_key))
  assert_eq(locator.program_id, "ProgramOriginal")
  assert_eq(locator.node_id, "UnitOriginal")
  assert_eq(locator.effect_id, "WriteOne")
  assert_eq(locator.item_correlation_wire, "\"A\"")
  assert_eq(basis.logical_item_locator_cid, locator.cid)
  assert_eq(basis.dispatch_key_cid, first_key.cid)
  assert_eq(basis.unit_definition_cid, unit)
  assert_eq(
    basis.original_membership_cid,
    @publication.effect_preview_member_identity(preview, 0).unwrap(),
  )
  assert_eq(
    basis.intent_fingerprint_cid,
    @publication.effect_preview_ordered_row_identity(preview, 0, 0).unwrap(),
  )
  assert_eq(basis.canonical_request_cid, request)
  assert_eq(basis.retention_contract_cid, retention)
  assert_eq(basis.capability, "unavailable")
  assert_eq(
    basis.reservation_evidence_cid,
    @publication.effect_preview_member_capability_evidence_cid(preview, 0).unwrap(),
  )
  // Independent literal preimage, calculated outside the product encoder.
  assert_eq(
    basis.recovery_contract_cid,
    "sha256:8d268a8219c27f2d3c6eec3e91c1df28a0db9eb10bb134017f026123cce379c0",
  )
  let second_key = retained_effect_ordered_row_key(preview, keys, 0, 1).unwrap()
  assert_true(
    retained_effect_application_row_basis(
      preview, scope, second_key, "ProgramOriginal", "UnitOriginal", unit, invocation,
      0, 0, request, retention, 64,
    )
    is Err(_),
  )
  assert_true(
    retained_effect_application_row_basis(
      preview, scope, first_key, "ProgramOriginal", "UnitOriginal", unit, invocation,
      0, 2, request, retention, 64,
    )
    is Err(_),
  )
  let (second_locator, same_second_key, second_basis) = retained_effect_application_row_basis(
    preview, scope, second_key, "ProgramOriginal", "UnitOriginal", unit, invocation,
    0, 1, request, retention, 64,
  ).unwrap()
  assert_true(physical_equal(same_second_key, second_key))
  assert_eq(second_locator.item_correlation_wire, "\"B\"")
  assert_true(second_locator.cid != locator.cid)
  assert_true(
    second_basis.intent_fingerprint_cid != basis.intent_fingerprint_cid,
  )
  assert_eq(second_basis.recovery_contract_cid, basis.recovery_contract_cid)
  assert_true(
    retained_effect_application_row_basis(
      preview, scope, first_key, "ProgramOriginal", "UnitOriginal", unit, invocation,
      0, 0, "invalid-request-cid", retention, 64,
    )
    is Err(_),
  )
}

///|
test "Native file CREATE preview binds duplicate values to distinct original insert requests" {
  let after =
    #|{"state":"present","value":{"group":"inserted","value":null}}
  let rows = @publication.derive_effect_create_row_inventory(
    [after, after],
    2,
    4096,
    64,
    8,
  ).unwrap()
  let original = (
    "sha256:" + "b".repeat(64),
    "sha256:" + "a".repeat(64),
    "sha256:" + "c".repeat(64),
    "sha256:" + "d".repeat(64),
  )
  let pending = "sha256:" + "0".repeat(64)
  let limits : @checkpoint.WireLimits = {
    max_wire_bytes: 4096,
    max_nodes: 64,
    max_depth: 8,
  }
  // Independent SHA-256 vectors for the four-field physical requests.
  let requests = [
    "sha256:23a00a374859db7ccb0c94132175f032c8028b8036c329a8a8e62b1f51009056", "sha256:49fb10fef1da246e539ca472e1217ea4e8905c623779be4421a728171be86dc7",
  ]
  for index, (_, correlation) in rows {
    let (change, request) = native_local_effect_file_create_preview_row(
      @json.parse(after),
      @json.parse(correlation),
      original,
      pending,
      limits,
    ).unwrap()
    assert_eq(request, requests[index])
    guard change is Object(fields) else { fail("Expected a CREATE row") }
    assert_eq(fields["before"], { "state": "absent" })
    assert_eq(fields["target_guard"], { "state": "not_applicable" })
    assert_eq(fields["after"], @json.parse(after))
    assert_eq(fields["intended_changes"], fields["after"])
    let expected : Json = {
      "content_cid": "sha256:b4be31ec2536048c8e50bc1e32a84ec7c891a944e6c18c4253b166abd6eb000b",
      "occurrence": Json::number(index.to_double()),
    }
    assert_eq(fields["target_row_identity"], expected)
  }
}

///|
test "registered Effect Set keeps equal row identities scoped to the original member" {
  let (scope, _, _) = native_application_projection_fixture()
  let template = @json.parse(native_application_projection_template())
  guard template is Object(root) &&
    root.get("effects") is Some(Array([Object(first)])) &&
    first.get("write_footprint") is Some(Object(footprint)) else {
    fail("Expected the original Effect Preview fixture")
  }
  let second = first.copy()
  second["effect_id"] = "WriteTwo"
  second["target"] = "OtherObject"
  second["mapping"] = "mapping:other"
  second["resolved_mapping_contract_cid"] = Json::string(
    "sha256:" + "d".repeat(64),
  )
  second["effect_identity_cid"] = Json::string("sha256:" + "e".repeat(64))
  let other = footprint.copy()
  other["resource_kind"] = "OtherObject"
  other["provider_object_identity_cids"] = Json::array([
    Json::string("sha256:" + "2".repeat(64)),
    Json::string("sha256:" + "3".repeat(64)),
  ])
  second["write_footprint"] = Json::object(other)
  root["effects"] = Json::array([Json::object(first), Json::object(second)])
  let draft = @publication.canonical_effect_preview_draft_wire(
    template.stringify(),
    20000,
    512,
    32,
  ).unwrap()
  let authored = @publication.prepare_authored_effect_preview(
    draft,
    "sha256:" + "b".repeat(64),
    "sha256:633e8876a362716def8f98ac40a7cc85b5583602690954e890c43372517b4e0a",
    20000,
    512,
    32,
  ).unwrap()
  let semantic = @publication.authored_effect_preview_identity(authored)
  assert_true(
    @local.prepare_installed_effect_preview_dispatch_keys(
      semantic,
      scope,
      bounds=(2, 3),
    )
    is Err(CapacityExceeded),
  )
  let dispatch = @local.prepare_installed_effect_preview_dispatch_keys(
    semantic,
    scope,
    bounds=(2, 4),
  ).unwrap()
  let (_, preview) = @publication.admit_prepared_effect_preview_dispatch(
    @local.prepare_installed_effect_preview_dispatch_completion(
      authored, dispatch,
    ).unwrap(),
  ).unwrap()
  let keys = @local.confirm_installed_effect_preview_dispatch_keys(
    preview, dispatch,
  ).unwrap()
  let original : @mock_review.EffectConnectorRecovery = {
    kind: "update",
    observation_cid: "sha256:" + "1".repeat(64),
    wire: "{}",
  }
  let recoveries = [
    original,
    { ..original, observation_cid: "sha256:" + "2".repeat(64), },
  ]
  assert_true(
    registered_effect_set_row_count(preview, recoveries, keys) is Ok(4),
  )
  assert_true(
    registered_effect_set_row_count(preview, [original], keys)
    is Err(ChangedIntent),
  )
  assert_true(
    registered_effect_set_row_count(preview, recoveries, [keys[0]])
    is Err(ChangedIntent),
  )
  assert_true(
    registered_effect_set_row_count(preview, recoveries, [keys[0], [keys[1][0]]])
    is Err(ChangedIntent),
  )
  let selected : NativeRegisteredEffectRecoveryMember = {
    member_index: 1,
    member_cid: @publication.effect_preview_member_identity(preview, 1).unwrap(),
    invocation_cid: preview.invocation_cid,
    effect_id: "WriteTwo",
    kind: "update",
    binding_cid: "sha256:" + "a".repeat(64),
    capability_cid: "sha256:" + "a".repeat(64),
    target: "OtherObject",
    mapping: "mapping:other",
    mapping_cid: "sha256:" + "d".repeat(64),
  }
  assert_true(selected.matches_preview_member(preview, 1))
  assert_false(
    {
      ..selected,
      member_cid: @publication.effect_preview_member_identity(preview, 0).unwrap(),
    }.matches_preview_member(preview, 1),
  )
  assert_false(selected.matches_preview_member(preview, 0))
  assert_false(
    { ..selected, member_index: 0, }.matches_preview_member(preview, 0),
  )
  assert_false(
    { ..selected, mapping: "mapping:fixture", }.matches_preview_member(
      preview, 1,
    ),
  )
  for ordinal in 0..<2 {
    let a = retained_effect_ordered_row_key(preview, keys, 0, ordinal).unwrap()
    let b = retained_effect_ordered_row_key(preview, keys, 1, ordinal).unwrap()
    assert_eq(
      @effect.effect_dispatch_key_cid(a),
      @effect.effect_dispatch_key_cid(b),
    )
    assert_true(physical_equal(b, keys[1][1 - ordinal]))
    assert_false(physical_equal(a, b))
  }
}
