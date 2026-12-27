///|
fn preview_apply_test_canonical(wire : String) -> String {
  let parsed = @source.parse_json(wire, {
    max_input_bytes: 8192,
    max_nodes: 256,
    max_depth: 12,
  }).unwrap()
  let value = @json.from_source(parsed, 256, 12, 8192) catch {
    _ => abort("Expected Preview value")
  }
  @json.stringify_value(value, 8192, 256, 12) catch {
    _ => abort("Expected canonical Preview")
  }
}

///|
fn preview_apply_test_wire(
  scope : LogicalRequestScope,
  policy : String,
) -> (String, EffectDispatchKey) {
  let a = preview_footprint_test_cid("a")
  let authoring = "sha256:633e8876a362716def8f98ac40a7cc85b5583602690954e890c43372517b4e0a"
  let row = preview_footprint_test_cid("3")
  let placeholder = preview_footprint_test_cid("4")
  let effect = preview_footprint_test_member(
    "write",
    preview_footprint_test_cid("1"),
    "false",
    policy,
  )
  let base = preview_footprint_test_wire(effect).replace_all(
    old="\"authoring_context_cid\":\"" + a + "\"",
    new="\"authoring_context_cid\":\"" + authoring + "\"",
  )
  let change = "{\"target_row_identity\":\"row-1\"," +
    "\"target_guard\":{\"state\":\"version\",\"version_cid\":\"" +
    a +
    "\"},\"intended_changes\":{\"state\":\"present\",\"value\":{}}," +
    "\"before\":{\"state\":\"present\",\"value\":{}}," +
    "\"after\":{\"state\":\"present\",\"value\":{}}," +
    "\"row_preview_cid\":\"" +
    row +
    "\",\"row_idempotency_key\":\"" +
    placeholder +
    "\"}"
  let with_change = preview_apply_test_canonical(
    base
    .replace_all(old="\"changes\":[]", new="\"changes\":[" + change + "]")
    .replace_all(old="\"row_order\":[]", new="\"row_order\":[\"" + row + "\"]"),
  )
  let computed_row = @publication.derive_effect_preview_row_identities(
      with_change, 8192, 256, 12,
    ).unwrap()[0][0]
  let with_row = with_change.replace_all(old=row, new=computed_row)
  let (_, members) = @publication.derive_effect_preview_identities(
    with_row, 8192, 256, 12,
  ).unwrap()
  let with_member = with_row.replace_all(
    old="\"effect_member_preview_cid\":\"" + a + "\"",
    new="\"effect_member_preview_cid\":\"" + members[0] + "\"",
  )
  let (preview_cid, _) = @publication.derive_effect_preview_identities(
    with_member, 8192, 256, 12,
  ).unwrap()
  let key = prepare_effect_dispatch_key(
    scope, preview_cid, "\"row-1\"", 128, 8, 3,
  ).unwrap()
  let wire = with_member
    .replace_all(
      old="\"effect_preview_cid\":\"" + a + "\"",
      new="\"effect_preview_cid\":\"" + preview_cid + "\"",
    )
    .replace_all(
      old="\"row_idempotency_key\":\"" + placeholder + "\"",
      new="\"row_idempotency_key\":\"" + key.cid + "\"",
    )
  (wire, key)
}

///|
test "Effect apply admits semantic Preview and exact derived row keys" {
  let a = preview_footprint_test_cid("a")
  let authoring = "sha256:633e8876a362716def8f98ac40a7cc85b5583602690954e890c43372517b4e0a"
  let scope = prepare_logical_request_scope(a, "request-1", 32).unwrap()
  let (wire, key) = preview_apply_test_wire(scope, "halt")
  assert_true(
    admit_effect_preview_apply_identity(
      wire,
      a,
      authoring,
      scope,
      [[key]],
      8192,
      256,
      12,
    )
    is Ok(_),
  )
  let admitted = @publication.admit_effect_preview_identity(
    wire, a, authoring, 8192, 256, 12,
  ).unwrap()
  assert_true(
    check_admitted_effect_preview_apply_keys(admitted, scope, [[key]]) is Ok(_),
  )
  assert_true(
    check_admitted_effect_preview_apply_keys(admitted, scope, [])
    is Err(KeyInventoryMismatch),
  )
  let wrong_key = wire.replace_all(
    old="\"row_idempotency_key\":\"" + key.cid + "\"",
    new="\"row_idempotency_key\":\"" + preview_footprint_test_cid("5") + "\"",
  )
  assert_true(
    admit_effect_preview_apply_identity(
      wrong_key,
      a,
      authoring,
      scope,
      [[key]],
      8192,
      256,
      12,
    )
    is Err(RowKeyMismatch(0, 0)),
  )
  let foreign_run = wire.replace_all(
    old="\"run_identity_cid\":\"" + a + "\"",
    new="\"run_identity_cid\":\"" + preview_footprint_test_cid("6") + "\"",
  )
  assert_true(
    admit_effect_preview_apply_identity(
      foreign_run,
      a,
      authoring,
      scope,
      [[key]],
      8192,
      256,
      12,
    )
    is Err(Preview(@publication.RunBindingMismatch)),
  )
  let other_scope = prepare_logical_request_scope(a, "request-2", 32).unwrap()
  assert_true(
    check_admitted_effect_preview_apply_keys(admitted, other_scope, [[key]])
    is Err(ForeignKeyScope(0, 0)),
  )
  assert_true(
    admit_effect_preview_apply_identity(
      wire,
      a,
      authoring,
      other_scope,
      [[key]],
      8192,
      256,
      12,
    )
    is Err(ForeignKeyScope(0, 0)),
  )
}

///|
test "Effect recovery derives exact keys from the admitted Preview" {
  let authority = preview_footprint_test_cid("a")
  let authoring = "sha256:633e8876a362716def8f98ac40a7cc85b5583602690954e890c43372517b4e0a"
  let scope = prepare_logical_request_scope(authority, "request-1", 32).unwrap()
  let (wire, original) = preview_apply_test_wire(scope, "halt")
  let preview = @publication.admit_effect_preview_identity(
    wire, authority, authoring, 8192, 256, 12,
  ).unwrap()
  let recovered = recover_effect_preview_apply_keys(
    preview, scope, 1, 1, 2, 128, 8, 3,
  ).unwrap()
  assert_eq(recovered.length(), 1)
  assert_eq(recovered[0].length(), 1)
  assert_eq(recovered[0][0].cid, original.cid)
  assert_true(
    recover_effect_preview_apply_keys(preview, scope, 1, 1, 1, 128, 8, 3)
    is Err(CapacityExceeded),
  )
  let foreign = prepare_logical_request_scope(authority, "another-request", 32).unwrap()
  assert_true(
    recover_effect_preview_apply_keys(preview, foreign, 1, 1, 2, 128, 8, 3)
    is Err(Mismatch(RowKeyMismatch(0, 0))),
  )
}

///|
test "Effect recovery row ceiling does not allocate or refuse beyond its admitted small inventory" {
  let authority = preview_footprint_test_cid("a")
  let authoring = "sha256:633e8876a362716def8f98ac40a7cc85b5583602690954e890c43372517b4e0a"
  let scope = prepare_logical_request_scope(authority, "request-1", 32).unwrap()
  let (one, _) = preview_apply_test_wire(scope, "halt")
  let value = @json.from_source(
    @source.parse_json(one, {
      max_input_bytes: 8192,
      max_nodes: 256,
      max_depth: 12,
    }).unwrap(),
    256,
    12,
    8192,
  ) catch {
    _ => abort("Expected admitted Preview")
  }
  guard @json.object_field(value, "effects") is Some(@json.Array(members)) &&
    @json.array_at(members, 0) is Some(effect) &&
    @json.object_field(effect, "changes") is Some(@json.Array(changes)) &&
    @json.array_at(changes, 0) is Some(first) &&
    @json.object_field(first, "row_preview_cid")
    is Some(@json.String(first_cid)) else {
    fail("Expected actual one-row member")
  }
  let second_cid = preview_footprint_test_cid("9")
  let second = @json.object_with_string_field(
    @json.object_without_field(first, "target_row_identity").unwrap(),
    "target_row_identity",
    "row-2",
  ).unwrap()
  let second = @json.object_with_string_field(
    @json.object_without_field(second, "row_preview_cid").unwrap(),
    "row_preview_cid",
    second_cid,
  ).unwrap()
  let first_wire = @json.stringify_value(first, 8192, 256, 12) catch {
    _ => abort("Expected row")
  }
  let second_wire = @json.stringify_value(second, 8192, 256, 12) catch {
    _ => abort("Expected row")
  }
  let template = one
    .replace_all(
      old="\"changes\":[" + first_wire + "]",
      new="\"changes\":[" + first_wire + "," + second_wire + "]",
    )
    .replace_all(
      old="\"row_order\":[\"" + first_cid + "\"]",
      new="\"row_order\":[\"" + first_cid + "\",\"" + second_cid + "\"]",
    )
    .replace_all(old="\"count\":1", new="\"count\":2")
    .replace_all(old="\"max_items\":1", new="\"max_items\":2")
  // Re-author the complete semantic chain through its real public constructor;
  // no changed row/member CID or dispatch key is treated as admitted DATA.
  let (semantic, identity) = @publication.author_effect_preview_semantic_wire(
    template, authority, authoring, 8192, 256, 12,
  ).unwrap()
  let expected : Array[EffectDispatchKey] = []
  for row in 0..<2 {
    expected.push(
      prepare_effect_preview_row_dispatch_key(
        identity, scope, 0, row, 128, 8, 3,
      ).unwrap(),
    )
  }
  let completed = @publication.complete_effect_preview_dispatch_keys(
    semantic,
    [expected.map(value => value.cid)],
    authority,
    authoring,
    8192,
    256,
    12,
  ).unwrap()
  let preview = @publication.admit_effect_preview_identity(
    completed, authority, authoring, 8192, 256, 12,
  ).unwrap()
  for ceiling in [100000, 1000000] {
    let recovered = recover_effect_preview_apply_keys(
      preview, scope, 1, ceiling, 3, 128, 8, 3,
    ).unwrap()
    assert_eq(recovered.length(), 1)
    assert_eq(recovered[0].length(), 2)
    assert_eq(
      recovered[0].map(value => value.cid),
      expected.map(value => value.cid),
    )
    assert_eq(recovered[0].map(value => value.row_or_item_key_wire), [
      "\"row-1\"", "\"row-2\"",
    ])
  }
  assert_true(
    recover_effect_preview_apply_keys(preview, scope, 1, 1, 3, 128, 8, 3)
    is Err(CapacityExceeded),
  )
  assert_true(
    recover_effect_preview_apply_keys(preview, scope, 1, 1000000, 2, 128, 8, 3)
    is Err(CapacityExceeded),
  )
  assert_true(
    recover_effect_preview_apply_keys(preview, scope, 1, 0, 3, 128, 8, 3)
    is Err(InvalidLimits),
  )
  let foreign = prepare_logical_request_scope(authority, "another-request", 32).unwrap()
  assert_true(
    recover_effect_preview_apply_keys(
      preview, foreign, 1, 1000000, 3, 128, 8, 3,
    )
    is Err(Mismatch(RowKeyMismatch(0, 0))),
  )
}

///|
test "Effect apply checks every current target guard before mutation" {
  let approved = preview_footprint_test_cid("a")
  let authoring = "sha256:633e8876a362716def8f98ac40a7cc85b5583602690954e890c43372517b4e0a"
  let scope = prepare_logical_request_scope(approved, "request-1", 32).unwrap()
  let (wire, key) = preview_apply_test_wire(scope, "halt")
  let preview = admit_effect_preview_apply_identity(
    wire,
    approved,
    authoring,
    scope,
    [[key]],
    8192,
    256,
    12,
  ).unwrap()
  let row = @publication.effect_preview_row_identity(preview, 0, 0).unwrap()
  assert_eq(
    @publication.effect_preview_row_guard_version_cid(preview, 0, 0),
    Some(approved),
  )
  let matching = EffectTargetVersionObservation::{
    row_preview_cid: row,
    version_cid: approved,
  }
  assert_true(
    check_effect_preview_target_guards(preview, [matching], 1, 2) is Ok(_),
  )
  assert_true(
    check_effect_preview_target_guards(preview, [], 1, 1)
    is Err(MissingObservation(0, 0)),
  )
  assert_true(
    check_effect_preview_target_guards(
      preview,
      [{ row_preview_cid: row, version_cid: preview_footprint_test_cid("b"), }],
      1,
      2,
    )
    is Err(StalePreview(0, 0)),
  )
  assert_true(
    check_effect_preview_target_guards(preview, [matching, matching], 2, 3)
    is Err(DuplicateObservation(1)),
  )
  assert_true(
    check_effect_preview_target_guards(
      preview,
      [
        matching,
        {
          row_preview_cid: preview_footprint_test_cid("c"),
          version_cid: approved,
        },
      ],
      2,
      3,
    )
    is Err(ForeignObservation),
  )
  assert_true(
    check_effect_preview_target_guards(preview, [matching], 0, 2)
    is Err(CapacityExceeded),
  )
  assert_true(
    check_effect_preview_target_guards(preview, [matching], 1, 1)
    is Err(CapacityExceeded),
  )
}

///|
test "Effect preflight binds unordered target observations to both original members" {
  let scope_cid = preview_footprint_test_cid("a")
  let authoring = "sha256:633e8876a362716def8f98ac40a7cc85b5583602690954e890c43372517b4e0a"
  let scope = prepare_logical_request_scope(scope_cid, "request-1", 32).unwrap()
  let rows = ["row-a", "row-b"]
  let versions = ["8", "9"].map(preview_footprint_test_cid)
  let row_placeholders = ["3", "5"].map(preview_footprint_test_cid)
  let key_placeholders = ["4", "6"].map(preview_footprint_test_cid)
  let member_placeholders = ["c", "d"].map(preview_footprint_test_cid)
  let members = ["first", "second"].mapi((i, name) => {
    let change : Json = {
      "target_row_identity": rows[i],
      "target_guard": { "state": "version", "version_cid": versions[i] },
      "intended_changes": { "state": "present", "value": {} },
      "before": { "state": "present", "value": {} },
      "after": { "state": "present", "value": {} },
      "row_preview_cid": row_placeholders[i],
      "row_idempotency_key": key_placeholders[i],
    }
    preview_footprint_test_member(
      name,
      preview_footprint_test_cid(if i == 0 { "1" } else { "2" }),
      "false",
      "halt",
    )
    .replace(
      old="\"effect_identity_cid\":\"" + scope_cid + "\"",
      new="\"effect_identity_cid\":\"" +
        preview_footprint_test_cid(if i == 0 { "a" } else { "b" }) +
        "\"",
    )
    .replace(
      old="\"effect_member_preview_cid\":\"" + scope_cid + "\"",
      new="\"effect_member_preview_cid\":\"" + member_placeholders[i] + "\"",
    )
    .replace(
      old="\"changes\":[]",
      new="\"changes\":[" + change.stringify() + "]",
    )
    .replace(
      old="\"row_order\":[]",
      new="\"row_order\":[\"" + row_placeholders[i] + "\"]",
    )
  })
  let mut wire = preview_footprint_test_wire(members.join(",")).replace(
    old="\"authoring_context_cid\":\"" + scope_cid + "\"",
    new="\"authoring_context_cid\":\"" + authoring + "\"",
  )
  let row_cids = @publication.derive_effect_preview_row_identities(
    wire, 8192, 256, 12,
  ).unwrap()
  for i in 0..<rows.length() {
    wire = wire.replace_all(old=row_placeholders[i], new=row_cids[i][0])
  }
  let (_, member_cids) = @publication.derive_effect_preview_identities(
    wire, 8192, 256, 12,
  ).unwrap()
  for i in 0..<rows.length() {
    wire = wire.replace(old=member_placeholders[i], new=member_cids[i])
  }
  let (preview_cid, _) = @publication.derive_effect_preview_identities(
    wire, 8192, 256, 12,
  ).unwrap()
  wire = wire.replace(
    old="\"effect_preview_cid\":\"" + scope_cid + "\"",
    new="\"effect_preview_cid\":\"" + preview_cid + "\"",
  )
  let keys = rows.mapi((i, row) => {
    let key = prepare_effect_dispatch_key(
      scope,
      preview_cid,
      "\"" + row + "\"",
      128,
      8,
      3,
    ).unwrap()
    wire = wire.replace(old=key_placeholders[i], new=key.cid)
    [key]
  })
  let preview = admit_effect_preview_apply_identity(
    wire, scope_cid, authoring, scope, keys, 8192, 256, 12,
  ).unwrap()
  let first : EffectTargetVersionObservation = {
    row_preview_cid: row_cids[0][0],
    version_cid: versions[0],
  }
  let second : EffectTargetVersionObservation = {
    row_preview_cid: row_cids[1][0],
    version_cid: versions[1],
  }
  assert_true(
    check_effect_preview_target_guards(preview, [second, first], 2, 4) is Ok(_),
  )
  assert_true(
    check_effect_preview_target_guards(preview, [first], 2, 3)
    is Err(MissingObservation(1, 0)),
  )
  assert_true(
    check_effect_preview_target_guards(
      preview,
      [{ ..second, version_cid: preview_footprint_test_cid("7"), }, first],
      2,
      4,
    )
    is Err(StalePreview(1, 0)),
  )
}

///|
test "Collections send rows match the admitted Preview and request scope" {
  let authority = preview_footprint_test_cid("a")
  let authoring = "sha256:633e8876a362716def8f98ac40a7cc85b5583602690954e890c43372517b4e0a"
  let scope = prepare_logical_request_scope(authority, "request-1", 32).unwrap()
  let (wire, key) = preview_apply_test_wire(scope, "continue")
  let row = @publication.derive_effect_preview_row_identities(
      wire, 8192, 256, 12,
    ).unwrap()[0][0]
  let preview = admit_effect_preview_apply_identity(
    wire,
    authority,
    authoring,
    scope,
    [[key]],
    8192,
    256,
    12,
  ).unwrap()
  let locator = prepare_logical_item_locator(
    scope, "program-1", "node-1", "write", "\"row-1\"", 64, 128, 8, 3,
  ).unwrap()
  assert_true(
    admit_effect_collection_batch(
      preview,
      0,
      0,
      "update",
      scope,
      [row],
      [locator],
      [key],
      200,
      100,
    )
    is Ok(_),
  )
  assert_true(
    admit_effect_collection_batch(
      preview,
      0,
      0,
      "create",
      scope,
      [row],
      [locator],
      [key],
      200,
      100,
    )
    is Err(ForeignKind),
  )
  assert_true(
    admit_effect_collection_batch(
      preview,
      0,
      0,
      "update",
      scope,
      [preview_footprint_test_cid("5")],
      [locator],
      [key],
      200,
      100,
    )
    is Err(ForeignRow(0)),
  )
  let wrong_key = prepare_effect_dispatch_key(
    scope,
    @publication.effect_preview_semantic_identity(preview),
    "\"row-2\"",
    128,
    8,
    3,
  ).unwrap()
  assert_true(
    admit_effect_collection_batch(
      preview,
      0,
      0,
      "update",
      scope,
      [row],
      [locator],
      [wrong_key],
      200,
      100,
    )
    is Err(ForeignKey(0)),
  )
  let foreign = prepare_logical_item_locator(
    scope, "program-1", "node-1", "other", "\"row-1\"", 64, 128, 8, 3,
  ).unwrap()
  assert_true(
    admit_effect_collection_batch(
      preview,
      0,
      0,
      "update",
      scope,
      [row],
      [foreign],
      [key],
      200,
      100,
    )
    is Err(ForeignLocator(0)),
  )
  let foreign_row = prepare_logical_item_locator(
    scope, "program-1", "node-1", "write", "\"row-2\"", 64, 128, 8, 3,
  ).unwrap()
  assert_true(
    admit_effect_collection_batch(
      preview,
      0,
      0,
      "update",
      scope,
      [row],
      [foreign_row],
      [key],
      200,
      100,
    )
    is Err(ForeignLocator(0)),
  )
  assert_true(
    admit_effect_collection_batch(
      preview,
      0,
      1,
      "update",
      scope,
      [row],
      [locator],
      [key],
      200,
      100,
    )
    is Err(InvalidSlice),
  )
  assert_true(
    admit_effect_collection_batch(
      preview,
      0,
      0,
      "update",
      scope,
      [row],
      [locator],
      [key],
      200,
      1,
    )
    is Err(CapacityExceeded),
  )
  let (halt_wire, halt_key) = preview_apply_test_wire(scope, "halt")
  let halt_preview = admit_effect_preview_apply_identity(
    halt_wire,
    authority,
    authoring,
    scope,
    [[halt_key]],
    8192,
    256,
    12,
  ).unwrap()
  assert_true(
    admit_effect_collection_batch(
      halt_preview,
      0,
      0,
      "update",
      scope,
      [row],
      [locator],
      [halt_key],
      200,
      100,
    )
    is Err(ForeignPolicy),
  )
  assert_true(
    admit_effect_single_row(
      halt_preview, 0, 0, "update", scope, row, locator, halt_key,
    )
    is Ok(_),
  )
}

///|
test "Collections slices follow Preview row order rather than change order" {
  let authority = preview_footprint_test_cid("a")
  let authoring = "sha256:633e8876a362716def8f98ac40a7cc85b5583602690954e890c43372517b4e0a"
  let row_one_placeholder = preview_footprint_test_cid("3")
  let row_two_placeholder = preview_footprint_test_cid("5")
  let placeholder_one = preview_footprint_test_cid("4")
  let placeholder_two = preview_footprint_test_cid("6")
  let scope = prepare_logical_request_scope(authority, "request-1", 32).unwrap()
  let change = (row : String, key : String, identity : String) => {
    "{\"target_row_identity\":\"" +
    identity +
    "\",\"target_guard\":{\"state\":\"version\",\"version_cid\":\"" +
    authority +
    "\"},\"intended_changes\":{\"state\":\"present\",\"value\":{}}," +
    "\"before\":{\"state\":\"present\",\"value\":{}}," +
    "\"after\":{\"state\":\"present\",\"value\":{}},\"row_preview_cid\":\"" +
    row +
    "\",\"row_idempotency_key\":\"" +
    key +
    "\"}"
  }
  let base = preview_footprint_test_wire(
    preview_footprint_test_member(
      "write",
      preview_footprint_test_cid("1"),
      "false",
      "continue",
    ),
  )
  let with_rows = preview_apply_test_canonical(
    base
    .replace_all(
      old="\"authoring_context_cid\":\"" + authority + "\"",
      new="\"authoring_context_cid\":\"" + authoring + "\"",
    )
    .replace_all(old="\"count\":1", new="\"count\":2")
    .replace_all(old="\"max_items\":1", new="\"max_items\":2")
    .replace_all(
      old="\"changes\":[]",
      new="\"changes\":[" +
        change(row_one_placeholder, placeholder_one, "row-1") +
        "," +
        change(row_two_placeholder, placeholder_two, "row-2") +
        "]",
    )
    .replace_all(
      old="\"row_order\":[]",
      new="\"row_order\":[\"" +
        row_two_placeholder +
        "\",\"" +
        row_one_placeholder +
        "\"]",
    ),
  )
  let computed_rows = @publication.derive_effect_preview_row_identities(
      with_rows, 8192, 256, 12,
    ).unwrap()[0]
  let row_one = computed_rows[0]
  let row_two = computed_rows[1]
  let with_row_cids = with_rows
    .replace_all(old=row_one_placeholder, new=row_one)
    .replace_all(old=row_two_placeholder, new=row_two)
  let (_, member_cids) = @publication.derive_effect_preview_identities(
    with_row_cids, 8192, 256, 12,
  ).unwrap()
  let with_member = with_row_cids.replace_all(
    old="\"effect_member_preview_cid\":\"" + authority + "\"",
    new="\"effect_member_preview_cid\":\"" + member_cids[0] + "\"",
  )
  let (preview_cid, _) = @publication.derive_effect_preview_identities(
    with_member, 8192, 256, 12,
  ).unwrap()
  let first_key = prepare_effect_dispatch_key(
    scope, preview_cid, "\"row-1\"", 128, 8, 3,
  ).unwrap()
  let second_key = prepare_effect_dispatch_key(
    scope, preview_cid, "\"row-2\"", 128, 8, 3,
  ).unwrap()
  let wire = with_member
    .replace_all(
      old="\"effect_preview_cid\":\"" + authority + "\"",
      new="\"effect_preview_cid\":\"" + preview_cid + "\"",
    )
    .replace_all(old=placeholder_one, new=effect_dispatch_key_cid(first_key))
    .replace_all(old=placeholder_two, new=effect_dispatch_key_cid(second_key))
  let preview = admit_effect_preview_apply_identity(
    wire,
    authority,
    authoring,
    scope,
    [[first_key, second_key]],
    8192,
    256,
    12,
  ).unwrap()
  assert_true(
    check_effect_preview_target_guards(
      preview,
      [
        { row_preview_cid: row_one, version_cid: authority, },
        { row_preview_cid: row_two, version_cid: authority, },
      ],
      2,
      4,
    )
    is Ok(_),
  )
  assert_true(
    check_effect_preview_target_guards(
      preview,
      [{ row_preview_cid: row_two, version_cid: authority, }],
      2,
      3,
    )
    is Err(MissingObservation(0, 0)),
  )
  assert_true(
    check_effect_preview_target_guards(
      preview,
      [
        { row_preview_cid: row_one, version_cid: authority, },
        {
          row_preview_cid: row_two,
          version_cid: preview_footprint_test_cid("b"),
        },
      ],
      2,
      4,
    )
    is Err(StalePreview(0, 1)),
  )
  let second_locator = prepare_logical_item_locator(
    scope, "program-1", "node-1", "write", "\"row-2\"", 64, 128, 8, 3,
  ).unwrap()
  let first_locator = prepare_logical_item_locator(
    scope, "program-1", "node-1", "write", "\"row-1\"", 64, 128, 8, 3,
  ).unwrap()
  assert_true(
    admit_effect_collection_batch(
      preview,
      0,
      0,
      "update",
      scope,
      [row_two, row_one],
      [second_locator, first_locator],
      [second_key, first_key],
      200,
      100,
    )
    is Ok(_),
  )
  assert_true(
    admit_effect_collection_batch(
      preview,
      0,
      0,
      "update",
      scope,
      [row_two, row_one],
      [second_locator, first_locator],
      [first_key, second_key],
      200,
      100,
    )
    is Err(ForeignKey(0)),
  )
  assert_true(
    admit_effect_collection_batch(
      preview,
      0,
      1,
      "update",
      scope,
      [row_one],
      [first_locator],
      [first_key],
      200,
      2,
    )
    is Ok(_),
  )
  assert_true(
    admit_effect_collection_batch(
      preview,
      0,
      0,
      "update",
      scope,
      [row_two, row_one],
      [second_locator, first_locator],
      [second_key, first_key],
      200,
      2,
    )
    is Err(CapacityExceeded),
  )
}

///|
test "Preview dispatch order refers to each original change exactly once" {
  assert_eq(effect_preview_source_indexes(["a", "b"], ["b", "a"]), Some([1, 0]))
  assert_eq(effect_preview_source_indexes([], []), Some([]))
  assert_true(effect_preview_source_indexes(["a", "b"], ["b"]) is None)
  assert_true(effect_preview_source_indexes(["a", "a"], ["a", "a"]) is None)
  assert_true(effect_preview_source_indexes(["a", "b"], ["b", "b"]) is None)
  assert_true(effect_preview_source_indexes(["a", "b"], ["b", "c"]) is None)
}
