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
test "saved File requests use the original execution order for measurement and delivery" {
  let codec = @native_engine.registered_file_effect_codec(
    "declared_file", "declared_file/0.1",
  ).unwrap()
  assert_true(
    @native_engine.registered_file_effect_codec(
      "unselected", "declared_file/0.1",
    )
    is None,
  )
  assert_true(
    @native_engine.registered_file_effect_codec("declared_file", "foreign")
    is None,
  )
  let (_, preview, _) = native_application_projection_fixture()
  let root = @canonical.from_json(
    @json.parse(native_application_projection_template()),
    512,
    32,
    20000,
    data_keys=true,
  )
  let (_, _, _, definition) = journal_test_run(
    "key-projection", "key-projection-run",
  )
  let binding = "sha256:" + "a".repeat(64)
  let mapping = binding
  // Independent canonical request digests for A, B in execution order.
  let expected = [
    (
      "A", "a", "sha256:c9f5d62f36b8b9c3a3d67339d624fd763e9fe573b1e80283054a97772406acda",
    ),
    (
      "B", "b", "sha256:f71960b19247aea9f7f3a572c780557cc9327bcb1080f233db6fe9b5783bf77d",
    ),
  ]
  for ordinal, (target, guard_byte, request_cid) in expected {
    let row = native_effect_ordered_row_original(preview, root, 0, ordinal).unwrap()
    let projection = (codec.project)(
      preview,
      0,
      ordinal,
      row,
      definition,
      binding,
      mapping,
      Update,
      false,
    ).unwrap()
    let (bytes, nodes, depth) = (projection.measure)({
      max_wire_bytes: 316,
      max_nodes: 32,
      max_depth: 8,
    }).unwrap()
    assert_eq(bytes, 316)
    let limits : @checkpoint.WireLimits = {
      max_wire_bytes: bytes,
      max_nodes: nodes,
      max_depth: depth,
    }
    let request = (projection.materialize)(limits).unwrap()
    assert_eq(@utf8.encode(request.request_wire).length(), bytes)
    assert_eq(request.request_cid, request_cid)
    assert_eq(request.identity, target)
    assert_eq(request.changes_wire, "{\"value\":2}")
    assert_eq(request.version, "sha256:" + guard_byte.repeat(64))
    let fewer_bytes = { ..limits, max_wire_bytes: bytes - 1, }
    assert_true((projection.measure)(fewer_bytes) is None)
    assert_true((projection.materialize)(fewer_bytes) is None)
    assert_true(
      (projection.measure)({ ..limits, max_nodes: nodes - 1, }) is None,
    )
    assert_true(
      (projection.materialize)({ ..limits, max_depth: depth - 1, }) is None,
    )
    assert_true(
      (codec.project)(
        preview,
        0,
        ordinal,
        row,
        definition,
        binding,
        mapping,
        Update,
        true,
      )
      is None,
    )
  }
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
  let (locator, key, basis) = @effect.retained_effect_application_row_basis(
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
    @effect.retained_effect_application_row_basis(
      preview, scope, second_key, "ProgramOriginal", "UnitOriginal", unit, invocation,
      0, 0, request, retention, 64,
    )
    is Err(_),
  )
  assert_true(
    @effect.retained_effect_application_row_basis(
      preview, scope, first_key, "ProgramOriginal", "UnitOriginal", unit, invocation,
      0, 2, request, retention, 64,
    )
    is Err(_),
  )
  let (second_locator, same_second_key, second_basis) = @effect.retained_effect_application_row_basis(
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
    @effect.retained_effect_application_row_basis(
      preview, scope, first_key, "ProgramOriginal", "UnitOriginal", unit, invocation,
      0, 0, "invalid-request-cid", retention, 64,
    )
    is Err(_),
  )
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
  let original : @host.EffectConnectorRecovery = {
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
  let descriptor = (
    1,
    "WriteTwo",
    "update",
    "OtherObject",
    "mapping:other",
    "sha256:" + "d".repeat(64),
    Some("rows"),
    "stop",
    None,
  )
  assert_true(selected.matches_publication_descriptor(descriptor))
  for
    changed in [
      { ..selected, member_index: 0, },
      { ..selected, effect_id: "WriteOne", },
      { ..selected, kind: "create", },
      { ..selected, target: "Object", },
      { ..selected, mapping: "mapping:fixture", },
      { ..selected, mapping_cid: "sha256:" + "a".repeat(64), },
    ] {
    assert_false(changed.matches_publication_descriptor(descriptor))
  }
  assert_false(
    selected.matches_publication_descriptor(
      (
        1,
        "WriteTwo",
        "update",
        "OtherObject",
        "mapping:other",
        "sha256:" + "d".repeat(64),
        None,
        "stop",
        None,
      ),
    ),
  )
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

///|
test "saved File preflight checks the second execution row before dispatch and distinguishes missing evidence" {
  let (_, preview, _) = native_application_projection_fixture()
  let a : @effect.EffectTargetVersionObservation = {
    row_preview_cid: @publication.effect_preview_ordered_row_identity(
      preview, 0, 0,
    ).unwrap(),
    version_cid: "sha256:" + "a".repeat(64),
  }
  let b : @effect.EffectTargetVersionObservation = {
    row_preview_cid: @publication.effect_preview_ordered_row_identity(
      preview, 0, 1,
    ).unwrap(),
    version_cid: "sha256:" + "b".repeat(64),
  }
  check_saved_file_guard_versions(preview, [a, b], 2).unwrap()
  let changed = { ..b, version_cid: "sha256:" + "c".repeat(64), }
  guard check_saved_file_guard_versions(preview, [a, changed], 2)
    is Err(guard_issue) else {
    fail("The second execution row was stale")
  }
  // Raw order is B, A. The current version belongs to the row CID, not its slot.
  assert_true(guard_issue is Guard(Current(StalePreview(0, 0))))
  assert_true(
    @strategy.captured_effect_apply_preflight_target_version_changed(
      guard_issue,
    ),
  )
  for
    other in [
      check_saved_file_guard_versions(preview, [a], 2),
      check_saved_file_guard_versions(preview, [a, a], 2),
      check_saved_file_guard_versions(preview, [a, b], 1),
      check_saved_file_guard_versions(
        preview,
        [a, { ..b, version_cid: "", }],
        2,
      ),
    ] {
    guard other is Err(issue) else {
      fail("Missing or invalid version admitted")
    }
    assert_false(
      @strategy.captured_effect_apply_preflight_target_version_changed(issue),
    )
  }
}

///|
test "saved UPSERT preflight binds absence and version to the signed execution row" {
  let template = @json.parse(native_application_projection_template())
  guard template is Object(root) &&
    root.get("effects") is Some(Array([Object(item)])) &&
    item.get("changes") is Some(Array([Object(west), Object(east)])) else {
    fail("Expected two original File rows")
  }
  item["effect_kind"] = "upsert"
  east["target_row_identity"] = ["east", "2"]
  west["target_row_identity"] = ["west", "1"]
  east["before"] = { "state": "absent" }
  east["target_guard"] = { "state": "not_applicable" }
  let draft = @publication.canonical_effect_preview_draft_wire(
    template.stringify(),
    20000,
    512,
    32,
  ).unwrap()
  let (_, preview) = @publication.author_effect_preview_semantic_wire(
    draft,
    "sha256:" + "b".repeat(64),
    "sha256:633e8876a362716def8f98ac40a7cc85b5583602690954e890c43372517b4e0a",
    20000,
    512,
    32,
  ).unwrap()
  let present = @publication.effect_preview_ordered_row_identity(preview, 0, 1).unwrap()
  let absent = @publication.effect_preview_ordered_row_identity(preview, 0, 0).unwrap()
  let version = "sha256:" + "b".repeat(64)
  let current = saved_file_guard_observation(
      preview,
      0,
      present,
      version,
      Some(version),
    )
    .unwrap()
    .unwrap()
  assert_true(
    saved_file_guard_observation(preview, 0, absent, "", None) is Ok(None),
  )
  check_saved_file_guard_versions(preview, [current], 2).unwrap()
  // The order of the signed changes is the reverse of execution order.
  assert_true(
    saved_file_guard_observation(preview, 0, absent, "", Some(version))
    is Err(StalePreview(0, 1)),
  )
  assert_true(
    saved_file_guard_observation(preview, 0, present, version, None)
    is Err(StalePreview(0, 0)),
  )
  assert_true(
    saved_file_guard_observation(preview, 0, present, "", None)
    is Err(ForeignObservation),
  )
  assert_true(
    saved_file_guard_observation(preview, 0, absent, version, None)
    is Err(ForeignObservation),
  )
}

///|
test "Effect resume journal adds only the original Read callback to route controls" {
  assert_eq(effect_journal_route_control_cost, 2480L)
  assert_eq(
    effect_journal_route_control_cost + effect_resume_route_callback_cost,
    2520L,
  )
}

///|
test "saved Command projects only present inputs from the admitted row layout" {
  let original_inputs : Json = { "path": "approved.jsonl" }
  let not_applicable : Json = { "state": "not_applicable" }
  let command = native_local_effect_preview_change(
    Json::string("target"),
    not_applicable,
    not_applicable,
    Some({ "state": "present", "value": original_inputs }),
    "pending",
    command=true,
  )
  let row = @canonical.from_json(command, 64, 8, 1024, data_keys=true)
  guard native_effect_command_inputs(row) is Some(inputs) else {
    fail("saved Command input must be available")
  }
  assert_true(
    @canonical.object_field(inputs, "path")
    is Some(@canonical.String("approved.jsonl")),
  )
  assert_true(native_effect_row_after_value(row) is None)

  let no_inputs = @canonical.from_json(
    {
      "after": { "state": "present", "value": original_inputs },
      "intended_changes": not_applicable,
    },
    64,
    8,
    1024,
    data_keys=true,
  )
  assert_true(native_effect_command_inputs(no_inputs) is None)
}
