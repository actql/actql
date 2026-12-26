///|
fn preview_identity_test_cid(digit : String) -> String {
  "sha256:" + digit.repeat(64)
}

///|
test "Preview identity and readmission retain exact nested JSON data" {
  let a = preview_identity_test_cid("a")
  let run = preview_identity_test_cid("b")
  let authoring = "sha256:633e8876a362716def8f98ac40a7cc85b5583602690954e890c43372517b4e0a"
  let payload =
    #|{"j":{"$json":{"$json":null,"é":2,"line":"a\r\nb","é":1}}}
  // Modify only the two data slots of the existing independently pinned
  // structural fixture. The replacement is already in canonical key order.
  let template = preview_identity_test_wire(
    run,
    authoring,
    preview_identity_test_cid("4"),
    "001000000000001",
    a,
    a,
  ).replace_all(old="{\"Name\":\"After\"}", new=payload)
  assert_eq(
    canonical_effect_preview_draft_wire(template, 8192, 256, 12).unwrap(),
    template,
  )
  let (wire, identity) = author_effect_preview_semantic_wire(
    template, run, authoring, 8192, 256, 12,
  ).unwrap()
  assert_eq(effect_preview_authoring_context_cid(identity), authoring)
  // Independently authored actql-effect-preview-row/0.1 preimage, using
  // payload above for after.value and intended_changes.value, was hashed
  // with Python SHA-256. The complete before value remains {"Name":"Before"}.
  assert_eq(
    effect_preview_row_identity(identity, 0, 0),
    Some(
      "sha256:db3f111bc4fe1bcc48f9c65313c5f5bf3fe7797346aad1402d27cda61fe6e13e",
    ),
  )
  assert_eq(
    effect_preview_row_intended_value_wire(identity, 0, 0),
    Some(payload),
  )
  let parsed = parse_effect_preview_shape(wire, 8192, 256, 12).unwrap()
  assert_eq(@json.stringify_value(parsed, 8192, 256, 12), wire)
  let readmitted = admit_effect_preview_identity(
    wire, run, authoring, 8192, 256, 12,
  ).unwrap()
  assert_eq(effect_preview_authoring_context_cid(readmitted), authoring)
  assert_eq(
    effect_preview_row_intended_value_wire(readmitted, 0, 0),
    Some(payload),
  )
  // Exact payload admission is not permission to change the closed protocol.
  let invalid = template.replace_all(
    old="\"effect_kind\":",
    new="\"effect_kind\\r\":",
  )
  assert_true(
    canonical_effect_preview_draft_wire(invalid, 8192, 256, 12) is Err(_),
  )
  assert_true(parse_effect_preview_shape(invalid, 8192, 256, 12) is Err(_))
}

///|
fn preview_identity_test_canonical(wire : String) -> String {
  let parsed = @source.parse_json(wire, {
    max_input_bytes: 8192,
    max_nodes: 256,
    max_depth: 12,
  }).unwrap()
  let value = @json.from_source(parsed, 256, 12, 8192) catch {
    _ => abort("Expected canonical Preview fixture")
  }
  @json.stringify_value(value, 8192, 256, 12) catch {
    _ => abort("Expected canonical Preview fixture")
  }
}

///|
test "Command Preview retains its closed ResourceRef target through readmission" {
  let a = preview_identity_test_cid("a")
  let run = preview_identity_test_cid("b")
  let authoring = "sha256:633e8876a362716def8f98ac40a7cc85b5583602690954e890c43372517b4e0a"
  let target =
    #|{"$actql_ref":"resource","authority_scope_cid":"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","boundary_cid":"sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc","identity_cid":"sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd","provider_identity_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","provider_namespace":"fixture","resource_kind":"file","version":"actql-resource-ref/0.1"}
  let raw = preview_identity_test_wire(
      run,
      authoring,
      preview_identity_test_cid("4"),
      "target-sentinel",
      a,
      a,
    )
    .replace_all(
      old="\"effect_kind\":\"update\"",
      new="\"effect_kind\":\"command\"",
    )
    .replace_all(
      old="\"mapping\":\"mapping:fixture\"",
      new="\"contract\":\"command:fixture\"",
    )
    .replace_all(
      old="resolved_mapping_contract_cid",
      new="resolved_command_contract_cid",
    )
    .replace_all(old="\"target-sentinel\"", new=target)
    .replace_all(
      old="{\"state\":\"version\",\"version_cid\":\"" + a + "\"}",
      new="{\"state\":\"not_applicable\"}",
    )
    .replace_all(
      old="{\"state\":\"present\",\"value\":{\"Name\":\"Before\"}}",
      new="{\"state\":\"not_applicable\"}",
    )
    .replace_all(
      old="\"after\":{\"state\":\"present\",\"value\":{\"Name\":\"After\"}}",
      new="\"after\":{\"state\":\"not_applicable\"}",
    )
  let raw = raw.replace_all(old="\"approval\":\"none\",", new="")
  let draft = preview_identity_test_canonical(raw)
  let (wire, identity) = author_effect_preview_semantic_wire(
    draft, run, authoring, 8192, 512, 16,
  ).unwrap()
  assert_eq(effect_preview_row_correlation_wire(identity, 0, 0), Some(target))
  assert_true(effect_preview_row_states_not_applicable(identity, 0, 0))
  assert_eq(
    effect_preview_row_intended_value_wire(identity, 0, 0),
    Some("{\"Name\":\"After\"}"),
  )
  let readmitted = admit_effect_preview_identity(
    wire, run, authoring, 8192, 512, 16,
  ).unwrap()
  assert_eq(effect_preview_row_correlation_wire(readmitted, 0, 0), Some(target))
  // Two commands may address the same collection with distinct arguments.
  // Their complete intended values, rather than the shared target alone,
  // must identify both rows through semantic authoring and readmission.
  let parsed = parse_effect_preview_shape(draft, 16384, 1024, 16).unwrap()
  let effects = @json.object_field(parsed, "effects").unwrap()
  let effect = @json.array_values(
      match effects {
        @json.Array(value) => value
        _ => abort("Expected fixture effects")
      },
    )[0]
  let changes = @json.object_field(effect, "changes").unwrap()
  let change = @json.array_values(
      match changes {
        @json.Array(value) => value
        _ => abort("Expected fixture changes")
      },
    )[0]
  let first = @json.stringify_value(change, 16384, 1024, 16) catch {
    _ => abort("Expected fixture row")
  }
  let second = first.replace_all(old="After", new="Other")
  let pair = draft
    .replace_all(
      old="\"changes\":[" + first + "]",
      new="\"changes\":[" + first + "," + second + "]",
    )
    .replace_all(old="\"count\":1", new="\"count\":2")
    .replace_all(old="\"max_items\":1", new="\"max_items\":2")
  let rows = derive_effect_preview_row_identities(pair, 16384, 1024, 16).unwrap()
  assert_eq(rows[0].length(), 2)
  assert_true(rows[0][0] != rows[0][1])
  let (pair_wire, pair_identity) = author_effect_preview_semantic_wire(
    pair, run, authoring, 16384, 1024, 16,
  ).unwrap()
  assert_eq(effect_preview_row_count(pair_identity, 0), Some(2))
  let pair_read = admit_effect_preview_identity(
    pair_wire, run, authoring, 16384, 1024, 16,
  ).unwrap()
  assert_eq(effect_preview_row_count(pair_read, 0), Some(2))
  // Neither enum spelling is Command DATA; absence is not Account allow.
  for approval in ["none", "required"] {
    let invalid = draft.replace_all(
      old="\"effect_kind\":\"command\"",
      new="\"approval\":\"" + approval + "\",\"effect_kind\":\"command\"",
    )
    assert_true(
      canonical_effect_preview_draft_wire(invalid, 8192, 512, 16) is Err(_),
    )
  }
  // A shape-valid ref is not issuance. The captured verifier and current
  // installation still validate its exact target and current authority.
  for
    invalid in [
      draft.replace_all(
        old="\"resource_kind\":\"file\"",
        new="\"extra\":1,\"resource_kind\":\"file\"",
      ),
      draft.replace_all(
        old="\"authority_scope_cid\":\"" +
          preview_identity_test_cid("b") +
          "\",",
        new="",
      ),
      draft.replace_all(
        old="actql-resource-ref/0.1",
        new="actql-resource-ref/invalid",
      ),
    ] {
    assert_true(
      canonical_effect_preview_draft_wire(invalid, 8192, 512, 16) is Err(_),
    )
  }
}

///|
fn preview_identity_test_wire(
  run_cid : String,
  authoring_cid : String,
  row_key : String,
  target : String,
  member_cid : String,
  preview_cid : String,
  empty~ : Bool = false,
) -> String {
  let a = preview_identity_test_cid("a")
  let row = preview_identity_test_cid("3")
  let target_cid = preview_identity_test_cid("1")
  let raw = "{\"version\":\"actql-effect-preview/0.1\"," +
    "\"sensitivity\":\"private\",\"retention_class\":\"authority-evidence\"," +
    "\"encryption_required\":true,\"program_semantics_cid\":\"" +
    a +
    "\",\"program_definition_cid\":\"" +
    a +
    "\",\"invocation_cid\":\"" +
    a +
    "\",\"run_identity_cid\":\"" +
    run_cid +
    "\",\"compiled_plan_cid\":\"" +
    a +
    "\",\"check_environment_cid\":\"" +
    a +
    "\",\"authoring_context\":{\"version\":\"actql-authoring-context/0.1\"," +
    "\"program_definition_cid\":\"" +
    a +
    "\",\"annotations\":[],\"authoring_context_cid\":\"" +
    authoring_cid +
    "\"},\"barrier_provenance_cids\":[],\"model_derived\":false," +
    "\"model_task_contract_cids\":[],\"model_invocation_evidence_cids\":[]," +
    "\"model_response_artifact_cids\":[],\"effects\":[{" +
    "\"effect_id\":\"WriteOne\",\"effect_kind\":\"update\",\"target\":\"Object\"," +
    "\"mapping\":\"mapping:fixture\",\"resolved_mapping_contract_cid\":\"" +
    a +
    "\",\"effect_identity_cid\":\"" +
    a +
    "\",\"preview_strength\":\"full_diff\",\"source_binding_cid\":\"" +
    a +
    "\",\"capability_evidence_cid\":\"" +
    a +
    "\",\"authority_scope_cid\":\"" +
    a +
    "\",\"write_footprint\":{\"kind\":\"exact_targets\"," +
    "\"resource_identity_scheme_cid\":\"" +
    a +
    "\",\"provider_namespace\":\"provider\",\"provider_boundary_cid\":\"" +
    a +
    "\",\"resource_kind\":\"Object\",\"provider_object_identity_cids\":[\"" +
    target_cid +
    "\"]},\"count\":" +
    (if empty { "0" } else { "1" }) +
    ",\"max_items\":1,\"required_permissions\":[\"write\"]," +
    "\"approval\":\"none\",\"on_item_failure\":\"halt\"," +
    (if empty {
      "\"changes\":[],\"row_order\":[]"
    } else {
      "\"changes\":[{\"target_row_identity\":\"" +
      target +
      "\",\"target_guard\":{\"state\":\"version\",\"version_cid\":\"" +
      a +
      "\"},\"intended_changes\":{\"state\":\"present\",\"value\":{\"Name\":\"After\"}}," +
      "\"before\":{\"state\":\"present\",\"value\":{\"Name\":\"Before\"}}," +
      "\"after\":{\"state\":\"present\",\"value\":{\"Name\":\"After\"}}," +
      "\"row_preview_cid\":\"" +
      row +
      "\",\"row_idempotency_key\":\"" +
      row_key +
      "\"}],\"row_order\":[\"" +
      row +
      "\"]"
    }) +
    ",\"effect_member_preview_cid\":\"" +
    member_cid +
    "\",\"executed\":false}],\"executed\":false,\"effect_preview_cid\":\"" +
    preview_cid +
    "\"}"
  let parsed = @source.parse_json(raw, {
    max_input_bytes: 8192,
    max_nodes: 256,
    max_depth: 12,
  }).unwrap()
  let value = @json.from_source(parsed, 256, 12, 8192) catch {
    _ => abort("Expected canonical Preview fixture")
  }
  let canonical = @json.stringify_value(value, 8192, 256, 12) catch {
    _ => abort("Expected canonical Preview fixture")
  }
  if empty {
    canonical
  } else {
    let rows = derive_effect_preview_row_identities(canonical, 8192, 256, 12).unwrap()
    canonical.replace_all(old=row, new=rows[0][0])
  }
}

///|
test "file CREATE storage keys preserve Run and equal-content occurrences" {
  let installation = preview_identity_test_cid("a")
  let run = preview_identity_test_cid("b")
  let other_run = preview_identity_test_cid("c")
  let authoring = "sha256:633e8876a362716def8f98ac40a7cc85b5583602690954e890c43372517b4e0a"
  let content = "sha256:9f9eea815fedc32b706f3a87007cb26f3b61d5f16117949904ae53a88c508f9f"
  let zero = "{\"content_cid\":\"\{content}\",\"occurrence\":0}"
  let one = "{\"content_cid\":\"\{content}\",\"occurrence\":1}"
  let update = preview_identity_test_wire(
    run,
    authoring,
    preview_identity_test_cid("4"),
    "create-row-sentinel",
    installation,
    installation,
  )
  let parsed = parse_effect_preview_shape(update, 8192, 256, 12).unwrap()
  guard @json.object_field(parsed, "effects") is Some(@json.Array(members)) &&
    @json.array_at(members, 0) is Some(first_member) &&
    @json.object_field(first_member, "changes") is Some(@json.Array(changes)) else {
    fail("missing original fixture member")
  }
  let first = @json.stringify_value(
    @json.array_at(changes, 0).unwrap(),
    8192,
    256,
    12,
  )
  let first_create = first
    .replace(old="\"create-row-sentinel\"", new=zero)
    .replace(
      old="{\"state\":\"present\",\"value\":{\"Name\":\"Before\"}}",
      new="{\"state\":\"absent\"}",
    )
    .replace(
      old="{\"state\":\"version\",\"version_cid\":\"\{installation}\"}",
      new="{\"state\":\"not_applicable\"}",
    )
  let second_create = first_create.replace(old=zero, new=one)
  let draft = update
    .replace(
      old="\"changes\":[" + first + "]",
      new="\"changes\":[" + first_create + "," + second_create + "]",
    )
    .replace(old="\"effect_kind\":\"update\"", new="\"effect_kind\":\"create\"")
    .replace(old="\"count\":1", new="\"count\":2")
    .replace(old="\"max_items\":1", new="\"max_items\":2")

  let (wire, original) = author_effect_preview_semantic_wire(
    draft, run, authoring, 8192, 512, 12,
  ).unwrap()
  let zero_key = effect_file_create_storage_key_from_preview(
    original, 0, 0, run, installation,
  ).unwrap()
  let one_key = effect_file_create_storage_key_from_preview(
    original, 0, 1, run, installation,
  ).unwrap()
  // Standalone SHA-256 over sorted JSON of the fixed original domains.
  assert_eq(
    zero_key, "33cbd34e407306183290fe3d37d1093e2abe0f21521250a9cc587293255f5743",
  )
  assert_eq(
    one_key, "508a3b9732c172e0de65b4892dffe51b4f03488beedbbdcbb3ae1193f91fb4c7",
  )
  assert_eq(
    effect_file_create_storage_key(run, installation, installation, content, 0).unwrap(),
    zero_key,
  )
  assert_true(
    effect_file_create_storage_key(run, installation, installation, content, -1)
    is Err(ForeignRow),
  )
  assert_eq(
    effect_preview_ordered_row_correlation_wire(original, 0, 0),
    Some(zero),
  )
  assert_eq(
    effect_preview_ordered_row_correlation_wire(original, 0, 1),
    Some(one),
  )

  let (completed, _) = complete_effect_preview_dispatch_keys_with_identity(
    wire,
    [[preview_identity_test_cid("4"), preview_identity_test_cid("5")]],
    run,
    authoring,
    8192,
    512,
    12,
  ).unwrap()
  let readmitted = admit_effect_preview_identity(
    completed, run, authoring, 8192, 512, 12,
  ).unwrap()
  assert_eq(
    effect_file_create_storage_key_from_preview(
      readmitted, 0, 0, run, installation,
    ).unwrap(),
    zero_key,
  )
  assert_eq(
    effect_file_create_storage_key_from_preview(
      readmitted, 0, 1, run, installation,
    ).unwrap(),
    one_key,
  )
  let dispatch = preview_identity_test_cid("4")
  let target = effect_file_target_cid(
    installation,
    "/mock",
    "data.json",
    "Account",
    "\"" + zero_key + "\"",
    8192,
    512,
    12,
  ).unwrap()
  let operation = prepare_effect_file_operation(
    readmitted,
    0,
    0,
    installation,
    target,
    dispatch,
    dispatch,
    installation,
    FileResolution(installation),
    "",
  ).unwrap()
  assert_eq(operation.kind, "create")
  assert_eq(operation.target_version_cid, None)
  assert_true(
    prepare_effect_file_operation(
      readmitted,
      0,
      0,
      installation,
      target,
      dispatch,
      dispatch,
      installation,
      FileResolution(installation),
      installation,
    )
    is Err(InvalidDispatch),
  )
  let replacement = @utf8.encode(
    "{\"items\":[{\"Name\":\"After\",\"id\":\"" + zero_key + "\"}]}",
  )
  let evidence = admit_effect_file_replacement_evidence(
    replacement,
    "1",
    "44",
    replacement.length().to_int64(),
    8192,
  ).unwrap()
  let outcome = "{\"result\":{\"id\":\"" +
    zero_key +
    "\"},\"state\":\"applied\"}"
  let receipt = prepare_effect_file_operation_receipt(
    operation, evidence, outcome, 8192, 512, 12,
  ).unwrap()
  assert_true(
    @json.object_field(receipt.contract.value, "target_version_cid") is None,
  )
  let saved = admit_saved_effect_file_operation_receipt(
    effect_file_operation_receipt_wire(receipt),
    replacement,
    8192,
    8192,
    512,
    12,
  ).unwrap()
  assert_eq(saved.operation.kind, "create")
  assert_true(
    issue_effect_row_outcome_receipt_from_file(
      readmitted, 0, 0, dispatch, saved, 8192, 512, 12,
    )
    is Ok(_),
  )
  assert_true(
    issue_effect_row_outcome_receipt_from_file(
      readmitted, 0, 1, dispatch, saved, 8192, 512, 12,
    )
    is Err(ForeignRow),
  )
  let receipt_body = @json.object_without_field(
    receipt.contract.value,
    "receipt_cid",
  ).unwrap()
  let data = @json.stringify_value(receipt_body, 8192, 512, 12)
  for
    invalid in [
      data.replace(
        old="\"operation_kind\":\"create\"",
        new="\"operation_kind\":\"update\"",
      ),
      data.replace(
        old="\"operation_kind\":\"create\"",
        new="\"operation_kind\":\"delete\"",
      ),
      "{\"target_version_cid\":null," + data[1:].to_owned(),
      "{\"target_version_cid\":\"" + installation + "\"," + data[1:].to_owned(),
    ] {
    assert_true(
      seal_publication_contract(
        "effect_local_operation_receipt", invalid, 8192, 512, 12,
      )
      is Err(_),
    )
  }
  let (_, independent) = author_effect_preview_semantic_wire(
    draft.replace(
      old="\"run_identity_cid\":\"\{run}\"",
      new="\"run_identity_cid\":\"\{other_run}\"",
    ),
    other_run,
    authoring,
    8192,
    512,
    12,
  ).unwrap()
  assert_eq(
    effect_preview_ordered_row_identity(independent, 0, 0),
    effect_preview_ordered_row_identity(original, 0, 0),
  )
  assert_true(
    effect_file_create_storage_key_from_preview(
      independent, 0, 0, other_run, installation,
    ).unwrap() !=
    zero_key,
  )

  assert_true(
    effect_file_create_storage_key_from_preview(
      original, 0, 0, other_run, installation,
    )
    is Err(ForeignRow),
  )
  assert_true(
    effect_file_create_storage_key_from_preview(original, 0, 0, run, other_run)
    is Err(ForeignRow),
  )
  assert_true(
    effect_file_create_storage_key_from_preview(
      original, 0, 2, run, installation,
    )
    is Err(ForeignRow),
  )
  let (_, update) = author_effect_preview_semantic_wire(
    update, run, authoring, 8192, 512, 12,
  ).unwrap()
  assert_true(
    effect_file_create_storage_key_from_preview(update, 0, 0, run, installation)
    is Err(ForeignRow),
  )
}

///|
test "Preview authoring seals row, member, set and late dispatch bindings" {
  let a = preview_identity_test_cid("a")
  let run = preview_identity_test_cid("b")
  let authoring = "sha256:633e8876a362716def8f98ac40a7cc85b5583602690954e890c43372517b4e0a"
  let template = preview_identity_test_wire(
    run,
    authoring,
    preview_identity_test_cid("4"),
    "001000000000001",
    a,
    a,
  )
  let (semantic_wire, semantic) = author_effect_preview_semantic_wire(
    template, run, authoring, 8192, 256, 12,
  ).unwrap()
  assert_eq(
    effect_preview_semantic_identity(semantic),
    "sha256:2fe7f8e93988fcf4d7804e86b69a72d00e1c7bfd946c8fa29d6e91c706593409",
  )
  assert_eq(
    effect_preview_row_key(semantic, 0, 0),
    effect_preview_row_identity(semantic, 0, 0),
  )
  let (final_wire, final_identity) = complete_effect_preview_dispatch_keys_with_identity(
    semantic_wire,
    [[preview_identity_test_cid("4")]],
    run,
    authoring,
    8192,
    256,
    12,
  ).unwrap()
  let authored = prepare_authored_effect_preview(
    template, run, authoring, 8192, 256, 12,
  ).unwrap()
  let prepared = prepare_effect_preview_dispatch_completion(authored, [
    [preview_identity_test_cid("4")],
  ]).unwrap()
  let (typed_wire, typed_identity) = admit_prepared_effect_preview_dispatch(
    prepared,
  ).unwrap()
  assert_eq(typed_wire, final_wire)
  let parsed = parse_effect_preview_shape(final_wire, 8192, 256, 12).unwrap()
  let (_, bytes, nodes, depth) = @json.stringify_value_with_usage(
    parsed, 8192, 256, 12,
  )
  assert_eq(
    prepared_effect_preview_dispatch_usage(prepared),
    (bytes, nodes, depth),
  )
  assert_eq(bytes, @utf8.encode(final_wire).length())
  assert_eq(
    effect_preview_semantic_identity(authored_effect_preview_identity(authored)),
    effect_preview_semantic_identity(typed_identity),
  )
  assert_true(
    prepare_effect_preview_dispatch_completion(authored, [])
    is Err(InvalidMember),
  )
  let readmitted = admit_effect_preview_identity(
    final_wire, run, authoring, 8192, 256, 12,
  ).unwrap()
  assert_eq(
    effect_preview_semantic_identity(readmitted),
    effect_preview_semantic_identity(final_identity),
  )
  assert_eq(
    effect_preview_row_key(readmitted, 0, 0),
    effect_preview_row_key(final_identity, 0, 0),
  )
  assert_eq(
    effect_preview_member_effect_identity_cid(final_identity, 0),
    Some(preview_identity_test_cid("a")),
  )
  assert_eq(
    effect_preview_semantic_identity(final_identity),
    effect_preview_semantic_identity(semantic),
  )
  assert_eq(
    effect_preview_row_key(final_identity, 0, 0),
    Some(preview_identity_test_cid("4")),
  )
  assert_true(
    complete_effect_preview_dispatch_keys(
      semantic_wire,
      [[]],
      run,
      authoring,
      8192,
      256,
      12,
    )
    is Err(InvalidMember),
  )
  assert_true(
    author_effect_preview_semantic_wire(
      template,
      preview_identity_test_cid("c"),
      authoring,
      8192,
      256,
      12,
    )
    is Err(RunBindingMismatch),
  )
}

///|
test "Authored Preview dispatch preserves a nontrivial original row order" {
  let run = preview_identity_test_cid("b")
  let authoring = "sha256:633e8876a362716def8f98ac40a7cc85b5583602690954e890c43372517b4e0a"
  let original_key = preview_identity_test_cid("4")
  let template = preview_identity_test_wire(
    run,
    authoring,
    original_key,
    "001000000000002",
    preview_identity_test_cid("a"),
    preview_identity_test_cid("a"),
  )
  guard @json.object_field(
      parse_effect_preview_shape(template, 8192, 256, 12).unwrap(),
      "effects",
    )
    is Some(@json.Array(members)) &&
    @json.object_field(@json.array_at(members, 0).unwrap(), "changes")
    is Some(@json.Array(rows)) else {
    abort("Expected an update with one original row")
  }
  let first = @json.stringify_value(
    @json.array_at(rows, 0).unwrap(),
    8192,
    256,
    12,
  )
  let second = first.replace_all(old="001000000000002", new="001000000000001")
  let template = template
    .replace_all(old=first, new=first + "," + second)
    .replace_all(old="\"count\":1", new="\"count\":2")
    .replace_all(old="\"max_items\":1", new="\"max_items\":2")
    .replace_all(old="\"kind\":\"exact_targets\"", new="\"kind\":\"opaque\"")
    .replace_all(old="[\"" + preview_identity_test_cid("1") + "\"]", new="[]")
  // The Native author starts from empty row_order with fixed CID placeholders.
  let parsed = parse_effect_preview_shape(template, 8192, 256, 12).unwrap()
  guard @json.object_field(parsed, "effects")
    is Some(@json.Array(augmented_members)) &&
    @json.object_field(
      @json.array_at(augmented_members, 0).unwrap(),
      "row_order",
    )
    is Some(old_order) else {
    abort("Expected the original authored order placeholder")
  }
  let order = @json.stringify_value(old_order, 8192, 256, 12)
  let template = template.replace_all(
    old="\"row_order\":" + order,
    new="\"row_order\":[]",
  )
  let (_, bytes, nodes, depth) = @json.stringify_value_with_usage(
    parse_effect_preview_shape(template, 8192, 256, 12).unwrap(),
    8192,
    256,
    12,
  )
  let geometry = effect_preview_semantic_authoring_construction_inventory(
    bytes, nodes, depth, 2, 8192, 256,
  )
  assert_true(geometry is Some(_))
  let authored = prepare_authored_effect_preview(
    template, run, authoring, 8192, 256, 12,
  ).unwrap()
  let (_, written_bytes, written_nodes, written_depth) = @json.stringify_value_with_usage(
    parse_effect_preview_shape(authored.wire, 8192, 256, 12).unwrap(),
    8192,
    256,
    12,
  )
  assert_eq(
    (written_bytes, written_nodes, written_depth),
    (bytes + 147, nodes + 2, depth),
  )
  let semantic = authored_effect_preview_identity(authored)
  let second_key = preview_identity_test_cid("5")
  let keys = [[original_key, second_key]]
  let prepared = prepare_effect_preview_dispatch_completion(authored, keys).unwrap()
  let (wire, completed) = admit_prepared_effect_preview_dispatch(prepared).unwrap()
  assert_eq(
    wire,
    complete_effect_preview_dispatch_keys(
      authored.wire,
      keys,
      run,
      authoring,
      8192,
      256,
      12,
    ).unwrap(),
  )
  // Source rows are [002, 001], but dispatch order is [001, 002].
  assert_eq(
    effect_preview_ordered_row_identity(completed, 0, 0),
    effect_preview_row_identity(semantic, 0, 1),
  )
  assert_eq(
    effect_preview_ordered_row_identity(completed, 0, 1),
    effect_preview_row_identity(semantic, 0, 0),
  )
  assert_eq(effect_preview_row_key(completed, 0, 0), Some(original_key))
  assert_eq(effect_preview_row_key(completed, 0, 1), Some(second_key))
  let first_cid = effect_preview_ordered_row_identity(completed, 0, 0).unwrap()
  let next_cid = effect_preview_ordered_row_identity(completed, 0, 1).unwrap()
  let order =
    $|"row_order":["\{first_cid}","\{next_cid}"]
  let repeated =
    $|"row_order":["\{first_cid}","\{first_cid}"]
  let repeated_order = wire.replace_all(old=order, new=repeated)
  assert_true(
    admit_effect_preview_identity(repeated_order, run, authoring, 8192, 256, 12)
    is Err(PreviewShape(InvalidField("effect_preview"))),
  )
  let repeated_value = parse_contract_wire(
    repeated_order,
    8192,
    256,
    12,
    data_keys=true,
  ).unwrap()
  assert_true(
    admit_effect_preview_identity_original(
      repeated_value, run, authoring, 8192, 256, 12,
    )
    is Err(RowInventoryMismatch(0)),
  )
  let response = Bytes::from_array([0x7B, 0x7D])
  let dispatch = preview_identity_test_cid("d")
  let credential_use = preview_identity_test_cid("e")
  let receipt = issue_effect_row_outcome_receipt(
    completed,
    0,
    0,
    dispatch,
    credential_use,
    response,
    201,
    (
      #|{"result":{"id":"001000000000001"},"state":"applied"}
    ),
    8192,
    8192,
    256,
    12,
  ).unwrap()
  assert_eq(
    effect_row_outcome_receipt_row_identity(receipt),
    effect_preview_row_identity(semantic, 0, 1),
  )
  let wire = publication_contract_json(receipt)
  let current = admit_effect_row_outcome_receipt(
    completed, 0, 0, dispatch, credential_use, response, 201, wire, 8192, 8192, 256,
    12,
  ).unwrap()
  assert_eq(publication_contract_json(current), wire)
  assert_true(
    admit_effect_row_outcome_receipt(
      completed, 0, 1, dispatch, credential_use, response, 201, wire, 8192, 8192,
      256, 12,
    )
    is Err(ForeignResponse),
  )
  let duplicate = prepare_effect_preview_dispatch_completion(authored, [
    [original_key, original_key],
  ]).unwrap()
  assert_true(
    admit_prepared_effect_preview_dispatch(duplicate)
    is Err(RowInventoryMismatch(0)),
  )
}

///|
test "Effect Preview indexes row inventory and dispatch order with linear work" {
  let run = preview_identity_test_cid("b")
  let authoring = "sha256:633e8876a362716def8f98ac40a7cc85b5583602690954e890c43372517b4e0a"
  let target = "001000000000002"
  let placeholder = preview_identity_test_cid("a")
  let template = preview_identity_test_wire(
    run,
    authoring,
    preview_identity_test_cid("4"),
    target,
    placeholder,
    placeholder,
  )
  let original = parse_effect_preview_shape(template, 8192, 256, 12).unwrap()
  guard @json.object_field(original, "effects") is Some(@json.Array(members)) &&
    @json.object_field(@json.array_at(members, 0).unwrap(), "changes")
    is Some(@json.Array(changes)) else {
    abort("Expected an update with one original row")
  }
  let original_row = @json.array_at(changes, 0).unwrap()
  guard @json.object_field(original_row, "row_preview_cid")
    is Some(@json.String(row_cid)) else {
    abort("Expected the original row CID")
  }
  let row = @json.stringify_value(original_row, 8192, 256, 12)
  let target_id = (ordinal : Int32) => {
    let suffix = ordinal.to_string()
    "001" + "0".repeat(12 - suffix.length()) + suffix
  }
  let max_bytes = 1048576
  let max_nodes = 100000
  let max_depth = 16
  for (count, old_comparisons) in [(10, 245), (100, 24950), (1000, 2499500)] {
    let rows = Array::makei(count, index => {
      row.replace_all(old=target, new=target_id(count - index))
    })
    let supplied_order =
      $|"row_order":["\{row_cid}"]
    let draft = template
      .replace_all(old=row, new=rows.join(","))
      .replace_all(old="\"count\":1", new="\"count\":" + count.to_string())
      .replace_all(
        old="\"max_items\":1",
        new="\"max_items\":" + count.to_string(),
      )
      .replace_all(old="\"kind\":\"exact_targets\"", new="\"kind\":\"opaque\"")
      .replace_all(old="[\"" + preview_identity_test_cid("1") + "\"]", new="[]")
      .replace_all(old=supplied_order, new="\"row_order\":[]")
    let authored = prepare_authored_effect_preview(
      draft, run, authoring, max_bytes, max_nodes, max_depth,
    ).unwrap()
    let preview = parse_effect_preview_shape(
      authored.wire,
      max_bytes,
      max_nodes,
      max_depth,
    ).unwrap()
    let mut insertions = 0
    let mut row_checks = 0
    let mut lookups = 0
    let mut old_duplicate_comparisons = 0
    let mut old_lookup_comparisons = 0
    let admitted = admit_effect_preview_identity_original(
      preview,
      run,
      authoring,
      max_bytes,
      max_nodes,
      max_depth,
      insert_unique=(seen, key) => {
        // The old arrays searched every previously accepted item.
        old_duplicate_comparisons += seen.length()
        insertions += 1
        seen.insert_and_check(key)
      },
      take_row=(seen, key) => {
        // The old order check searched every row already placed in the order.
        old_duplicate_comparisons += row_checks
        row_checks += 1
        seen.remove_and_check(key)
      },
      lookup_row=(indices, key) => {
        lookups += 1
        let position = indices.get(key)
        if position is Some(index) {
          old_lookup_comparisons += index + 1
        }
        position
      },
    ).unwrap()
    // Both old row searches started at index zero in the same source array.
    assert_eq(
      old_duplicate_comparisons + 2 * old_lookup_comparisons,
      old_comparisons,
    )
    assert_eq((insertions, row_checks, lookups), (2 * count, count, count))
    for index in 0..<count {
      assert_eq(
        effect_preview_ordered_row_correlation_wire(admitted, 0, index),
        Some("\"" + target_id(index + 1) + "\""),
      )
    }
  }
}

///|
test "Effect Preview 0.1 semantic and member CID exclude only derived bindings" {
  let a = preview_identity_test_cid("a")
  let authoring = "sha256:633e8876a362716def8f98ac40a7cc85b5583602690954e890c43372517b4e0a"
  let placeholder = preview_identity_test_wire(
    preview_identity_test_cid("b"),
    authoring,
    preview_identity_test_cid("4"),
    "001000000000001",
    a,
    a,
  )
  let (placeholder_set_cid, member_cids) = derive_effect_preview_identities(
    placeholder, 8192, 256, 12,
  ).unwrap()
  let row = derive_effect_preview_row_identities(placeholder, 8192, 256, 12).unwrap()[0][0]
  assert_eq(
    row, "sha256:4531682e916a81a555998f41de7fef4c505a841b83d794d09d95db899d6e55c8",
  )
  assert_eq(member_cids.length(), 1)
  let expected_member = member_cids[0]
  assert_eq(
    expected_member, "sha256:099721c928770511d95faed4eaeef3fef768c4b573c714fc0af16c0b5439b5b6",
  )
  let member_fixed = preview_identity_test_wire(
    preview_identity_test_cid("b"),
    authoring,
    preview_identity_test_cid("4"),
    "001000000000001",
    expected_member,
    a,
  )
  let (preview_cid, _) = derive_effect_preview_identities(
    member_fixed, 8192, 256, 12,
  ).unwrap()
  assert_eq(
    preview_cid, "sha256:2fe7f8e93988fcf4d7804e86b69a72d00e1c7bfd946c8fa29d6e91c706593409",
  )
  assert_eq(placeholder_set_cid, preview_cid)
  let valid = preview_identity_test_wire(
    preview_identity_test_cid("b"),
    authoring,
    preview_identity_test_cid("4"),
    "001000000000001",
    expected_member,
    preview_cid,
  )
  let admitted = admit_effect_preview_identity(
    valid,
    preview_identity_test_cid("b"),
    authoring,
    8192,
    256,
    12,
  ).unwrap()
  assert_eq(effect_preview_semantic_identity(admitted), preview_cid)
  assert_eq(
    effect_preview_private_holding_cid(admitted, preview_identity_test_cid("c")),
    Some(
      "sha256:3a6b74ed61b92f77c62ac07d1a09e4f35b5952631374560d0da6c7235f21625b",
    ),
  )
  assert_eq(effect_preview_private_holding_cid(admitted, "foreign"), None)
  assert_true(
    effect_preview_private_holding_cid(admitted, preview_identity_test_cid("d")) !=
    effect_preview_private_holding_cid(admitted, preview_identity_test_cid("c")),
  )
  let another_run_wire = valid.replace_all(
    old=preview_identity_test_cid("b"),
    new=preview_identity_test_cid("d"),
  )
  let another_run = admit_effect_preview_identity(
    another_run_wire,
    preview_identity_test_cid("d"),
    authoring,
    8192,
    256,
    12,
  ).unwrap()
  assert_eq(effect_preview_semantic_identity(another_run), preview_cid)
  assert_true(
    project_effect_preview_changes(
      admitted,
      another_run_wire,
      (8192, 256, 12),
      8192,
      256,
      12,
      "original-unit",
      expected_member,
    )
    is Err(Preview(RunBindingMismatch)),
  )
  fn write_display(
    byte_limit : Int32,
    node_limit : Int32,
    depth_limit : Int32,
  ) -> Result[String, EffectReviewProjectionIssue] {
    project_effect_preview_changes(
      admitted,
      valid,
      (8192, 256, 12),
      byte_limit,
      node_limit,
      depth_limit,
      "original-unit",
      expected_member,
    )
  }
  let displayed_wire = write_display(8192, 256, 12).unwrap()
  let displayed = parse_contract_wire(
    displayed_wire,
    8192,
    256,
    12,
    data_keys=true,
  ).unwrap()
  assert_eq(@json.object_field_count(displayed), Some(4))
  assert_eq(
    contract_string_from_value(displayed, "effect_preview_cid"),
    Some(preview_cid),
  )
  assert_true(@json.object_field(displayed, "approval_claims") is None)
  fn displayed_field(name : String) -> String raise @encode.EncodeFailure {
    @json.stringify_value(
      @json.object_field(displayed, name).unwrap(),
      8192,
      256,
      12,
    )
  }

  let rows =
    #|[{"after":{"state":"present","value":{"Name":"After"}},"before":{"state":"present","value":{"Name":"Before"}},"effect_id":"WriteOne","intended_changes":{"state":"present","value":{"Name":"After"}},"preview_strength":"full_diff","row_preview_cid":"sha256:4531682e916a81a555998f41de7fef4c505a841b83d794d09d95db899d6e55c8","target_guard":{"state":"version","version_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"},"target_row_identity":"001000000000001"}]
  let scope = @json.object_field(displayed, "effect_set").unwrap()
  assert_eq(contract_string_from_value(scope, "unit_id"), Some("original-unit"))
  assert_eq(contract_string_from_value(scope, "kind"), Some("unordered"))
  assert_eq(
    contract_string_from_value(scope, "active_member_preview_cid"),
    Some(expected_member),
  )
  guard @json.object_field(scope, "members") is Some(@json.Array(items)) else {
    fail("missing original Effect members")
  }
  let members = @json.array_values(items)
  assert_eq(members.length(), 1)
  assert_eq(
    contract_string_from_value(members[0], "effect_id"),
    Some("WriteOne"),
  )
  assert_eq(
    contract_string_from_value(members[0], "member_preview_cid"),
    Some(expected_member),
  )
  assert_eq(contract_string_from_value(members[0], "target"), Some("Object"))
  assert_eq(
    @json.object_field(members[0], "input").bind(input => {
      contract_string_from_value(input, "kind")
    }),
    Some("none"),
  )
  assert_eq(displayed_field("displayed_permissions"), "[\"write\"]")
  assert_eq(displayed_field("displayed_rows"), rows)
  // This fixture is ASCII, so its character length is its exact wire extent.
  let node_cut = 37
  let depth_cut = 5
  assert_eq(
    write_display(displayed_wire.length(), node_cut, depth_cut),
    Ok(displayed_wire),
  )
  assert_true(
    project_effect_preview_changes(
      admitted,
      valid,
      (8192, 256, 12),
      8192,
      256,
      12,
      "original-unit",
      preview_identity_test_cid("f"),
    )
    is Err(ForeignPreview),
  )
  assert_true(
    write_display(displayed_wire.length() - 1, node_cut, depth_cut)
    is Err(DisplayLimit),
  )
  assert_true(
    write_display(displayed_wire.length(), node_cut - 1, depth_cut)
    is Err(DisplayLimit),
  )
  assert_true(
    write_display(displayed_wire.length(), node_cut, depth_cut - 1)
    is Err(DisplayLimit),
  )
  assert_true(
    effect_preview_private_holding_cid(
      another_run,
      preview_identity_test_cid("c"),
    ) !=
    effect_preview_private_holding_cid(admitted, preview_identity_test_cid("c")),
  )
  assert_eq(effect_preview_member_identity(admitted, 0), Some(expected_member))
  assert_eq(effect_preview_member_identity(admitted, 1), None)
  assert_eq(effect_preview_member_capability_evidence_cid(admitted, 0), Some(a))
  assert_eq(effect_preview_member_authority_scope_cid(admitted, 0), Some(a))
  assert_eq(effect_preview_member_source_binding_cid(admitted, 0), Some(a))
  assert_eq(effect_preview_member_resolved_contract_cid(admitted, 0), Some(a))
  assert_eq(effect_preview_member_capability_evidence_cid(admitted, 1), None)
  assert_eq(effect_preview_member_authority_scope_cid(admitted, 1), None)
  assert_eq(effect_preview_member_source_binding_cid(admitted, 1), None)
  assert_eq(effect_preview_member_resolved_contract_cid(admitted, 1), None)
  let footprint = effect_preview_member_footprint(admitted, 0).unwrap()
  assert_eq(effect_preview_footprint_kind(footprint), "exact_targets")
  assert_eq(effect_preview_footprint_provider_namespace(footprint), "provider")
  assert_eq(effect_preview_footprint_provider_boundary_cid(footprint), a)
  assert_eq(effect_preview_footprint_resource_identity_scheme_cid(footprint), a)
  assert_eq(effect_preview_footprint_resource_kind(footprint), "Object")
  assert_eq(effect_preview_footprint_target_count(footprint), 1)
  assert_eq(
    effect_preview_footprint_target_cid(footprint, 0),
    Some(preview_identity_test_cid("1")),
  )
  assert_eq(effect_preview_footprint_target_cid(footprint, 1), None)
  assert_true(effect_preview_member_footprint(admitted, 1) is None)
  assert_eq(effect_preview_row_identity(admitted, 0, 0), Some(row))
  assert_eq(effect_preview_row_guard_version_cid(admitted, 0, 0), Some(a))
  assert_eq(effect_preview_row_guard_version_cid(admitted, 0, 1), None)
  assert_eq(effect_preview_row_index(admitted, 0, row), Some(0))
  assert_eq(
    effect_preview_row_intended_value_wire(admitted, 0, 0),
    Some("{\"Name\":\"After\"}"),
  )
  assert_eq(
    effect_preview_row_intended_changes_wire(admitted, 0, 0),
    Some("{\"state\":\"present\",\"value\":{\"Name\":\"After\"}}"),
  )
  assert_eq(
    effect_preview_ordered_row_intended_changes_wire(admitted, 0, 0),
    Some("{\"state\":\"present\",\"value\":{\"Name\":\"After\"}}"),
  )
  assert_eq(effect_preview_row_intended_changes_wire(admitted, 0, 1), None)
  assert_eq(effect_preview_ordered_row_identity(admitted, 0, 0), Some(row))
  assert_eq(effect_preview_row_identity(admitted, 0, 1), None)
  let wrong_count = valid.replace_all(old="\"count\":1", new="\"count\":2")
  assert_true(
    admit_effect_preview_identity(
      wrong_count,
      preview_identity_test_cid("b"),
      authoring,
      8192,
      256,
      12,
    )
    is Err(RowInventoryMismatch(0)),
  )
  let second_row = preview_identity_test_cid("5")
  let second_key = preview_identity_test_cid("6")
  let over_limit = valid
    .replace_all(old="\"count\":1", new="\"count\":2")
    .replace_all(
      old="}],\"row_order\":[\"" + row + "\"]",
      new="},{\"target_row_identity\":\"001000000000002\"," +
        "\"target_guard\":{\"state\":\"version\",\"version_cid\":\"" +
        a +
        "\"},\"intended_changes\":{\"state\":\"present\",\"value\":{\"Name\":\"After\"}}," +
        "\"before\":{\"state\":\"present\",\"value\":{\"Name\":\"Before\"}}," +
        "\"after\":{\"state\":\"present\",\"value\":{\"Name\":\"After\"}}," +
        "\"row_preview_cid\":\"" +
        second_row +
        "\"," +
        "\"row_idempotency_key\":\"" +
        second_key +
        "\"}]," +
        "\"row_order\":[\"" +
        row +
        "\",\"" +
        second_row +
        "\"]",
    )
  assert_true(
    derive_effect_preview_identities(over_limit, 8192, 256, 12)
    is Err(RowInventoryMismatch(0)),
  )
  assert_true(
    admit_effect_preview_identity(
      over_limit,
      preview_identity_test_cid("b"),
      authoring,
      8192,
      256,
      12,
    )
    is Err(RowInventoryMismatch(0)),
  )
  let foreign_order = valid.replace_all(
    old="\"row_order\":[\"" + row + "\"]",
    new="\"row_order\":[\"" + preview_identity_test_cid("6") + "\"]",
  )
  assert_true(
    admit_effect_preview_identity(
      foreign_order,
      preview_identity_test_cid("b"),
      authoring,
      8192,
      256,
      12,
    )
    is Err(RowInventoryMismatch(0)),
  )
  let forged_authoring = valid.replace_all(
    old="\"authoring_context_cid\":\"" +
      authoring +
      "\",\"program_definition_cid\":\"" +
      a +
      "\"",
    new="\"authoring_context_cid\":\"" +
      authoring +
      "\",\"program_definition_cid\":\"" +
      preview_identity_test_cid("d") +
      "\"",
  )
  let (forged_cid, _) = derive_effect_preview_identities(
    forged_authoring, 8192, 256, 12,
  ).unwrap()
  assert_eq(forged_cid, preview_cid)
  assert_true(
    admit_effect_preview_identity(
      forged_authoring,
      preview_identity_test_cid("b"),
      authoring,
      8192,
      256,
      12,
    )
    is Err(AuthoringIdentityMismatch),
  )
  let changed_bindings = preview_identity_test_wire(
    preview_identity_test_cid("d"),
    preview_identity_test_cid("e"),
    preview_identity_test_cid("5"),
    "001000000000001",
    expected_member,
    preview_cid,
  )
  let (same_cid, same_members) = derive_effect_preview_identities(
    changed_bindings, 8192, 256, 12,
  ).unwrap()
  assert_eq(same_cid, preview_cid)
  assert_eq(same_members[0], expected_member)
  assert_true(
    admit_effect_preview_identity(
      changed_bindings,
      preview_identity_test_cid("b"),
      authoring,
      8192,
      256,
      12,
    )
    is Err(RunBindingMismatch),
  )
  assert_true(
    admit_effect_preview_identity(
      changed_bindings,
      preview_identity_test_cid("d"),
      authoring,
      8192,
      256,
      12,
    )
    is Err(AuthoringBindingMismatch),
  )
  let changed_target = preview_identity_test_wire(
    preview_identity_test_cid("b"),
    authoring,
    preview_identity_test_cid("4"),
    "001000000000002",
    expected_member,
    preview_cid,
  )
  let (different_cid, different_members) = derive_effect_preview_identities(
    changed_target, 8192, 256, 12,
  ).unwrap()
  assert_true(different_cid != preview_cid)
  assert_true(different_members[0] != expected_member)
  assert_true(
    admit_effect_preview_identity(
      changed_target,
      preview_identity_test_cid("b"),
      authoring,
      8192,
      256,
      12,
    )
    is Err(MemberIdentityMismatch(0)),
  )
  let changed_payload = valid.replace_all(
    old="\"Name\":\"After\"",
    new="\"Name\":\"Different\"",
  )
  assert_true(
    derive_effect_preview_identities(changed_payload, 8192, 256, 12)
    is Err(RowIdentityMismatch(0, 0)),
  )
  let changed_intended = valid.replace_all(
    old="\"intended_changes\":{\"state\":\"present\",\"value\":{\"Name\":\"After\"}}",
    new="\"intended_changes\":{\"state\":\"present\",\"value\":{\"Name\":\"Different\"}}",
  )
  assert_true(
    derive_effect_preview_identities(changed_intended, 8192, 256, 12)
    is Err(RowIdentityMismatch(0, 0)),
  )
  let changed_guard = valid.replace_all(
    old="\"version_cid\":\"" + a + "\"",
    new="\"version_cid\":\"" + preview_identity_test_cid("d") + "\"",
  )
  assert_true(
    admit_effect_preview_identity(
      changed_guard,
      preview_identity_test_cid("b"),
      authoring,
      8192,
      256,
      12,
    )
    is Err(RowIdentityMismatch(0, 0)),
  )
  let missing_guard = valid.replace_all(
    old="\"target_guard\":{\"state\":\"version\",\"version_cid\":\"" +
      a +
      "\"},",
    new="",
  )
  assert_true(
    admit_effect_preview_identity(
      missing_guard,
      preview_identity_test_cid("b"),
      authoring,
      8192,
      256,
      12,
    )
    is Err(PreviewShape(_)),
  )
  let missing_intended = valid.replace_all(
    old="\"intended_changes\":{\"state\":\"present\",\"value\":{\"Name\":\"After\"}},",
    new="",
  )
  assert_true(
    admit_effect_preview_identity(
      missing_intended,
      preview_identity_test_cid("b"),
      authoring,
      8192,
      256,
      12,
    )
    is Err(PreviewShape(_)),
  )
  let borrowed_row_cid = valid.replace_all(
    old="\"target_row_identity\":\"001000000000001\"",
    new="\"target_row_identity\":\"001000000000002\"",
  )
  assert_true(
    admit_effect_preview_identity(
      borrowed_row_cid,
      preview_identity_test_cid("b"),
      authoring,
      8192,
      256,
      12,
    )
    is Err(RowIdentityMismatch(0, 0)),
  )
  let foreign_program = valid.replace_all(
    old="\"program_definition_cid\":\"" + a + "\"",
    new="\"program_definition_cid\":\"" + preview_identity_test_cid("d") + "\"",
  )
  assert_true(
    admit_effect_preview_identity(
      foreign_program,
      preview_identity_test_cid("b"),
      authoring,
      8192,
      256,
      12,
    )
    is Err(RowIdentityMismatch(0, 0)),
  )
  let foreign_invocation = valid.replace_all(
    old="\"invocation_cid\":\"" + a + "\"",
    new="\"invocation_cid\":\"" + preview_identity_test_cid("d") + "\"",
  )
  assert_true(
    derive_effect_preview_identities(foreign_invocation, 8192, 256, 12)
    is Err(RowIdentityMismatch(0, 0)),
  )
  let changed_operation = valid.replace_all(
    old="\"effect_kind\":\"update\"",
    new="\"effect_kind\":\"upsert\"",
  )
  assert_true(
    derive_effect_preview_identities(changed_operation, 8192, 256, 12)
    is Err(RowIdentityMismatch(0, 0)),
  )
}

///|
test "Effect row Outcome Receipt binds Preview, dispatch and saved bytes" {
  let authoring = "sha256:633e8876a362716def8f98ac40a7cc85b5583602690954e890c43372517b4e0a"
  let preview = admit_effect_preview_identity(
    preview_identity_test_wire(
      preview_identity_test_cid("b"),
      authoring,
      preview_identity_test_cid("4"),
      "001000000000001",
      "sha256:099721c928770511d95faed4eaeef3fef768c4b573c714fc0af16c0b5439b5b6",
      "sha256:2fe7f8e93988fcf4d7804e86b69a72d00e1c7bfd946c8fa29d6e91c706593409",
    ),
    preview_identity_test_cid("b"),
    authoring,
    8192,
    256,
    12,
  ).unwrap()
  let response = Bytes::from_array([0x7B, 0x7D])
  let dispatch_entries = [preview_identity_test_cid("5")]
  let saved_response = admit_effect_saved_response_evidence(
    dispatch_entries,
    preview_identity_test_cid("6"),
    response,
    201,
    8192,
  ).unwrap()
  dispatch_entries[0] = preview_identity_test_cid("7")
  assert_true(
    issue_effect_row_outcome_receipt_from_response(
      preview,
      0,
      0,
      preview_identity_test_cid("5"),
      saved_response,
      "{\"result\":{\"id\":\"001\"},\"state\":\"applied\"}",
      8192,
      256,
      12,
    )
    is Ok(_),
  )
  assert_true(
    issue_effect_row_outcome_receipt_from_response(
      preview,
      0,
      0,
      preview_identity_test_cid("7"),
      saved_response,
      "{\"result\":{\"id\":\"001\"},\"state\":\"applied\"}",
      8192,
      256,
      12,
    )
    is Err(InvalidDispatch),
  )
  let first = issue_effect_row_outcome_receipt(
    preview,
    0,
    0,
    preview_identity_test_cid("5"),
    preview_identity_test_cid("6"),
    response,
    201,
    "{\"result\":{\"id\":\"001\"},\"state\":\"applied\"}",
    8192,
    8192,
    256,
    12,
  ).unwrap()
  assert_eq(first.name, "effect_row_outcome_receipt")
  assert_eq(
    first.identity,
    "sha256:0b54f40a3e03a7840f08737b5efd2380f006aea8c4161a6ffeea0af461fe076f",
  )
  assert_eq(
    contract_string(first, "row_preview_cid"),
    effect_preview_row_identity(preview, 0, 0),
  )
  assert_eq(
    contract_string(first, "response_physical_sha256"),
    Some(@sha.hex(response)),
  )
  assert_true(
    admit_effect_row_outcome_receipt(
      preview,
      0,
      0,
      preview_identity_test_cid("5"),
      preview_identity_test_cid("6"),
      response,
      201,
      publication_contract_json(first),
      8192,
      8192,
      256,
      12,
    )
    is Ok(_),
  )
  assert_true(
    admit_effect_row_outcome_receipt(
      preview,
      0,
      0,
      preview_identity_test_cid("7"),
      preview_identity_test_cid("6"),
      response,
      201,
      publication_contract_json(first),
      8192,
      8192,
      256,
      12,
    )
    is Err(ForeignResponse),
  )
  assert_true(
    issue_effect_row_outcome_receipt(
      preview,
      0,
      1,
      preview_identity_test_cid("5"),
      preview_identity_test_cid("6"),
      response,
      201,
      "{\"result\":{},\"state\":\"applied\"}",
      8192,
      8192,
      256,
      12,
    )
    is Err(InvalidRow),
  )
  let changed = issue_effect_row_outcome_receipt(
    preview,
    0,
    0,
    preview_identity_test_cid("5"),
    preview_identity_test_cid("6"),
    Bytes::from_array([0x5B, 0x5D]),
    201,
    "{\"result\":{\"id\":\"001\"},\"state\":\"applied\"}",
    8192,
    8192,
    256,
    12,
  ).unwrap()
  assert_true(first.identity != changed.identity)
}

///|
test "Effect Preview source and captured Artifact cannot be split" {
  let cid = preview_identity_test_cid("a")
  let authoring = "sha256:633e8876a362716def8f98ac40a7cc85b5583602690954e890c43372517b4e0a"
  let raw = preview_identity_test_wire(
    cid,
    authoring,
    cid,
    "target",
    cid,
    cid,
    empty=true,
  )
  let without_artifact = preview_identity_test_canonical(
    raw.replace(
      old="\"preview_strength\":",
      new="\"source_result\":\"answer\",\"preview_strength\":",
    ),
  )
  assert_true(
    admit_effect_preview_identity(
      without_artifact, cid, authoring, 8192, 256, 12,
    )
    is Err(PreviewShape(InvalidField("effect_preview"))),
  )
  let without_source = preview_identity_test_canonical(
    raw.replace(
      old="\"preview_strength\":",
      new="\"result_artifact_cid\":\"" + cid + "\",\"preview_strength\":",
    ),
  )
  assert_true(
    admit_effect_preview_identity(without_source, cid, authoring, 8192, 256, 12)
    is Err(PreviewShape(InvalidField("effect_preview"))),
  )
}

///|
test "Effect Preview keeps private Table and ordinary Result sources distinct" {
  let cid = preview_identity_test_cid("a")
  let authoring = "sha256:633e8876a362716def8f98ac40a7cc85b5583602690954e890c43372517b4e0a"
  let base = preview_identity_test_wire(
    cid,
    authoring,
    cid,
    "target",
    cid,
    cid,
    empty=true,
  )
  let table = preview_identity_test_canonical(
    base
    .replace(old="\"effect_kind\":\"update\"", new="\"effect_kind\":\"store\"")
    .replace(
      old="\"preview_strength\":",
      new="\"source_table_input\":\"answer\",\"result_artifact_cid\":\"" +
        cid +
        "\",\"preview_strength\":",
    ),
  )
  let (wire, preview) = author_effect_preview_semantic_wire(
    table, cid, authoring, 8192, 256, 12,
  ).unwrap()
  // Independently authored Preview/member preimages in the Node contract
  // test pin the Table namespace, not just inequality with a Result source.
  assert_eq(
    effect_preview_member_identity(preview, 0),
    Some(
      "sha256:4a197b227fd3034f2f1114f6af987a63029c4098c690c9962a62c7a6e172ee28",
    ),
  )
  assert_eq(
    effect_preview_semantic_identity(preview),
    "sha256:41b64ea9c9fb869d5e628db520ea145ced63681487791e9516e1613178153aa8",
  )
  assert_eq(
    effect_preview_member_relation_source(preview, 0),
    Some(TableInput("answer")),
  )
  assert_eq(
    effect_preview_member_source_table_input(preview, 0),
    Some("answer"),
  )
  assert_eq(effect_preview_member_source_result(preview, 0), None)
  assert_eq(effect_preview_member_result_artifact_cid(preview, 0), Some(cid))
  assert_eq(effect_preview_member_relation_source(preview, 1), None)
  let readmitted = admit_effect_preview_identity(
    wire, cid, authoring, 8192, 256, 12,
  ).unwrap()
  assert_eq(
    effect_preview_member_relation_source(readmitted, 0),
    Some(TableInput("answer")),
  )
  // Pending private input must not disappear from the recovery inventory just
  // because the Result-only dependency closure cannot yet admit its Definition.
  assert_false(captured_effect_source_recovery_inventory_valid(preview, [], []))
  let (_, result) = author_effect_preview_semantic_wire(
    preview_identity_test_canonical(
      table.replace(old="source_table_input", new="source_result"),
    ),
    cid,
    authoring,
    8192,
    256,
    12,
  ).unwrap()
  assert_eq(
    effect_preview_member_relation_source(result, 0),
    Some(Result("answer")),
  )
  assert_eq(effect_preview_member_source_table_input(result, 0), None)
  assert_true(
    effect_preview_semantic_identity(result) !=
    effect_preview_semantic_identity(preview),
  )
  for
    invalid in [
      table.replace(
        old="\"source_table_input\":",
        new="\"source_result\":\"answer\",\"source_table_input\":",
      ),
      table.replace(
        old="\"effect_kind\":\"store\"",
        new="\"effect_kind\":\"create\"",
      ),
      table.replace(old="\"result_artifact_cid\":\"" + cid + "\",", new=""),
      table.replace(
        old="\"source_table_input\":\"answer\"",
        new="\"source_table_input\":null",
      ),
      table.replace(
        old="\"source_table_input\":\"answer\"",
        new="\"source_table_input\":\"\"",
      ),
      table.replace(old="\"source_table_input\":", new="\"unknown_source\":"),
    ] {
    assert_true(
      parse_effect_preview_shape(
        preview_identity_test_canonical(invalid),
        8192,
        256,
        12,
      )
      is Err(InvalidField("effect_preview")),
    )
  }
}

///|
test "Effect Outcome Receipt retains exact JSON keys through seal and readmission" {
  let authoring = "sha256:633e8876a362716def8f98ac40a7cc85b5583602690954e890c43372517b4e0a"
  let preview = admit_effect_preview_identity(
    preview_identity_test_wire(
      preview_identity_test_cid("b"),
      authoring,
      preview_identity_test_cid("4"),
      "001000000000001",
      "sha256:099721c928770511d95faed4eaeef3fef768c4b573c714fc0af16c0b5439b5b6",
      "sha256:2fe7f8e93988fcf4d7804e86b69a72d00e1c7bfd946c8fa29d6e91c706593409",
    ),
    preview_identity_test_cid("b"),
    authoring,
    8192,
    256,
    12,
  ).unwrap()
  let response = Bytes::from_array([0x7B, 0x7D])

  let applied =
    #|{"result":{"\n":1,"\r":2,"\r\n":3,"é":"decomposed","nested":[{"$json":{"é":1,"é":2}}],"é":"composed"},"state":"applied"}
  let failed_message =
    #|{"error":{"code":"SalesforceWriteRejected","message":"é\r\nrejected"},"state":"failed"}
  let failed =
    #|{"error":{"code":"Rejected","details":{"é\r\n":"é\r\nvalue"},"message":"é\r\nrejected"},"state":"failed"}
  let failed_distinct_keys =
    #|{"error":{"code":"Rejected","details":{"\n":"LF","\r":"CR","\r\n":"CRLF","é":"decomposed","nested":[{"$json":{"é":"é\r\n","é":"é\n"}}],"é":"composed"},"message":"é\r\nrejected"},"state":"failed"}
  let salesforce_rejected =
    #|{"error":{"code":"SalesforceWriteRejected","details":{"errors":[{"error_code":"INVALID_FIELD","fields":["Name"]}],"http_status":400},"message":"Salesforce rejected the write before saving it"},"state":"failed"}
  for
    case in [
      (201, applied),
      (400, failed_message),
      (400, failed),
      (400, failed_distinct_keys),
      (400, salesforce_rejected),
    ] {
    let (status, outcome) = case
    let receipt = issue_effect_row_outcome_receipt(
      preview,
      0,
      0,
      preview_identity_test_cid("5"),
      preview_identity_test_cid("6"),
      response,
      status,
      outcome,
      8192,
      8192,
      256,
      12,
    ).unwrap()
    let stored = @json.object_field(receipt.value, "typed_outcome").unwrap()
    assert_eq(@json.stringify_value(stored, 8192, 256, 12), outcome)
    let restored = admit_effect_row_outcome_receipt(
      preview,
      0,
      0,
      preview_identity_test_cid("5"),
      preview_identity_test_cid("6"),
      response,
      status,
      publication_contract_json(receipt),
      8192,
      8192,
      256,
      12,
    ).unwrap()
    assert_eq(restored.wire, receipt.wire)
    assert_eq(restored.identity, receipt.identity)
    let restored_outcome = @json.object_field(restored.value, "typed_outcome").unwrap()
    assert_eq(@json.stringify_value(restored_outcome, 8192, 256, 12), outcome)
    if outcome == failed {
      // A previous lossy seal kept the original typed_outcome_cid while
      // rewriting its data key. Do not reconstruct or accept that mismatch.
      let legacy_body = @json.stringify_value(
        @json.object_without_field(receipt.value, "receipt_cid").unwrap(),
        8192,
        256,
        12,
      ).replace_all(old="é\\r\\n\":", new="é\\n\":")
      let legacy = seal_publication_contract(
        "effect_row_outcome_receipt", legacy_body, 8192, 256, 12,
      ).unwrap()
      assert_true(
        admit_effect_row_outcome_receipt(
          preview,
          0,
          0,
          preview_identity_test_cid("5"),
          preview_identity_test_cid("6"),
          response,
          status,
          publication_contract_json(legacy),
          8192,
          8192,
          256,
          12,
        )
        is Err(ForeignResponse),
      )
    }
  }
}

///|
test "Command contract minimum absence stays distinct from Mapping none" {
  let a = preview_identity_test_cid("a")
  let run = preview_identity_test_cid("b")
  let authoring = "sha256:633e8876a362716def8f98ac40a7cc85b5583602690954e890c43372517b4e0a"
  let mapping = preview_identity_test_wire(
    run,
    authoring,
    preview_identity_test_cid("4"),
    "target",
    a,
    a,
  )
  let (_, original_mapping) = author_effect_preview_semantic_wire(
    mapping, run, authoring, 8192, 512, 16,
  ).unwrap()
  assert_eq(effect_preview_member_approval(original_mapping, 0), Some("none"))
  let command = mapping
    .replace_all(
      old="\"effect_kind\":\"update\"",
      new="\"effect_kind\":\"command\"",
    )
    .replace_all(
      old="\"mapping\":\"mapping:fixture\"",
      new="\"contract\":\"command:fixture\"",
    )
    .replace_all(
      old="resolved_mapping_contract_cid",
      new="resolved_command_contract_cid",
    )
    .replace_all(old="\"approval\":\"none\",", new="")
  let command = preview_identity_test_canonical(command)
  let (_, original_command) = author_effect_preview_semantic_wire(
    command, run, authoring, 8192, 512, 16,
  ).unwrap()
  assert_true(effect_preview_member_approval(original_command, 0) is None)
  assert_true(
    effect_preview_member_resolved_contract(original_command, 0)
    is Some(Command(_, _)),
  )
}

///|
test "Retained Preview admission keeps the same complete original body" {
  let a = preview_identity_test_cid("a")
  let run = preview_identity_test_cid("b")
  let authoring = "sha256:633e8876a362716def8f98ac40a7cc85b5583602690954e890c43372517b4e0a"
  let (wire, _) = author_effect_preview_semantic_wire(
    preview_identity_test_wire(
      run,
      authoring,
      preview_identity_test_cid("4"),
      "001000000000001",
      a,
      a,
    ),
    run,
    authoring,
    8192,
    256,
    12,
  ).unwrap()
  let (identity, original) = admit_effect_preview_identity_with_original(
    wire, run, authoring, 8192, 256, 12,
  ).unwrap()
  assert_eq(@json.stringify_value(original, 8192, 256, 12), wire)
  guard @json.object_field(original, "effects") is Some(@json.Array(effects)) &&
    @json.array_at(effects, 0) is Some(effect_value) &&
    @json.object_field(effect_value, "changes") is Some(@json.Array(changes)) &&
    @json.array_at(changes, 0) is Some(row) &&
    @json.object_field(row, "before") is Some(before) &&
    @json.object_field(before, "value") is Some(full_before) else {
    fail("Expected original complete before")
  }
  assert_eq(
    @json.stringify_value(full_before, 8192, 256, 12),
    "{\"Name\":\"Before\"}",
  )
  assert_eq(effect_preview_run_identity(identity), run)
  assert_true(
    admit_effect_preview_identity_with_original(
      wire, a, authoring, 8192, 256, 12,
    )
    is Err(_),
  )
}

///|
test "file target identity commits the complete ordered tuple in its original type" {
  let target = selector => {
    effect_file_target_cid(
      preview_identity_test_cid("a"),
      "/mock",
      "data.json",
      "Account",
      selector,
      8192,
      512,
      12,
    )
  }
  let original = target("[\"west\",\"9223372036854775807\"]").unwrap()
  assert_eq(
    original, "sha256:2d4ab32091bc652106438325657c87b35201540c87c5867f4b53ec76bc9ec210",
  )
  assert_true(target("[\"9223372036854775807\",\"west\"]").unwrap() != original)
  assert_true(
    target("\"[\\\"west\\\",\\\"9223372036854775807\\\"]\"").unwrap() !=
    original,
  )
  assert_true(target("[ \"west\",\"9223372036854775807\"]") is Err(ForeignRow))
}

///|
test "file UPSERT review and receipts bind the approved row transition" {
  let installation = preview_identity_test_cid("a")
  let run = preview_identity_test_cid("b")
  let authoring = "sha256:633e8876a362716def8f98ac40a7cc85b5583602690954e890c43372517b4e0a"
  let dispatch = preview_identity_test_cid("4")
  let selector = "[\"west\",\"9223372036854775807\"]"
  let scalar = preview_identity_test_wire(
    run, authoring, dispatch, "target-sentinel", installation, installation,
  ).replace(old="\"effect_kind\":\"update\"", new="\"effect_kind\":\"upsert\"")
  let present = scalar.replace(old="\"target-sentinel\"", new=selector)
  let singleton = present.replace(old=selector, new="[\"west\"]")
  assert_true(parse_effect_preview_shape(singleton, 8192, 512, 12) is Err(_))
  let absent = present
    .replace(
      old="{\"state\":\"present\",\"value\":{\"Name\":\"Before\"}}",
      new="{\"state\":\"absent\"}",
    )
    .replace(
      old="{\"state\":\"version\",\"version_cid\":\"\{installation}\"}",
      new="{\"state\":\"not_applicable\"}",
    )
  let read = draft => {
    match
      author_effect_preview_semantic_wire(draft, run, authoring, 8192, 512, 12) {
      Ok(value) => value
      Err(issue) =>
        fail("invalid original UPSERT Preview: " + @debug.to_string(issue))
    }
  }
  let target = effect_file_target_cid(
    installation, "/mock", "data.json", "Account", selector, 8192, 512, 12,
  ).unwrap()
  let prepare = (preview, version) => {
    prepare_effect_file_operation(
      preview,
      0,
      0,
      installation,
      target,
      dispatch,
      dispatch,
      installation,
      FileResolution(installation),
      version,
    )
  }
  let (present_wire, present) = read(present)
  let (absent_wire, absent) = read(absent)
  for
    (wire, preview, before, guard_wire) in [
      (
        present_wire,
        present,
        "{\"state\":\"present\",\"value\":{\"Name\":\"Before\"}}",
        "{\"state\":\"version\",\"version_cid\":\"\{installation}\"}",
      ),
      (
        absent_wire, absent, "{\"state\":\"absent\"}", "{\"state\":\"not_applicable\"}",
      ),
    ] {
    let review = project_effect_review_projection(
      preview,
      wire,
      installation,
      ["effect_scope_approved"],
      preview_identity_test_cid("c"),
      8192,
      512,
      12,
    ).unwrap()
    guard @json.object_field(review.value, "displayed_rows")
      is Some(@json.Array(rows)) else {
      fail("missing original UPSERT review rows")
    }
    let rows = @json.array_values(rows)
    assert_eq(rows.length(), 1)
    let after = "{\"state\":\"present\",\"value\":{\"Name\":\"After\"}}"
    for
      (name, expected) in [
        ("before", before),
        ("target_guard", guard_wire),
        ("after", after),
        ("intended_changes", after),
        ("target_row_identity", selector),
        ("preview_strength", "\"full_diff\""),
      ] {
      let field = @json.object_field(rows[0], name).unwrap()
      assert_eq(@json.stringify_value(field, 8192, 512, 12), expected)
    }
  }
  let update = prepare(present, installation).unwrap()
  let create = prepare(absent, "").unwrap()
  assert_eq(update.kind, "update")
  assert_eq(update.target_version_cid, Some(installation))
  assert_eq(create.kind, "create")
  assert_eq(create.target_version_cid, None)
  assert_true(prepare(present, "") is Err(ForeignRow))
  assert_true(prepare(absent, installation) is Err(ForeignRow))
  let (_, scalar) = read(scalar)
  assert_true(prepare(scalar, installation) is Err(ForeignRow))

  let replacement = @utf8.encode("{\"items\":[{\"Name\":\"After\"}]}")
  let evidence = admit_effect_file_replacement_evidence(
    replacement,
    "1",
    "44",
    replacement.length().to_int64(),
    8192,
  ).unwrap()
  let result = "\"result\":{\"id\":" + selector + "},\"state\":\"applied\"}"
  for
    (preview, operation, foreign) in [
      (present, update, absent),
      (absent, create, present),
    ] {
    let (action, foreign_action) = if operation.kind == "create" {
      ("created", "updated")
    } else {
      ("updated", "created")
    }
    let outcome = "{" + result
    assert_true(
      prepare_effect_file_operation_receipt(
        operation,
        evidence,
        "{\"action\":\"" + foreign_action + "\"," + result,
        8192,
        512,
        12,
      )
      is Err(ForeignResponse),
    )
    let receipt = prepare_effect_file_operation_receipt(
      operation, evidence, outcome, 8192, 512, 12,
    ).unwrap()
    let saved = admit_saved_effect_file_operation_receipt(
      effect_file_operation_receipt_wire(receipt),
      replacement,
      8192,
      8192,
      512,
      12,
    ).unwrap()
    assert_eq(saved.operation.kind, operation.kind)
    assert_eq(saved.operation.target_version_cid, operation.target_version_cid)
    assert_eq(saved.typed_outcome_wire, outcome)
    let row = issue_effect_row_outcome_receipt_from_file(
      preview, 0, 0, dispatch, saved, 8192, 512, 12,
    ).unwrap()
    for original in [None, Some(preview)] {
      assert_true(
        saved_effect_file_outcome_matches(
          saved,
          publication_contract_identity(row),
          original,
          8192,
          512,
          12,
        ),
      )
    }
    assert_false(
      saved_effect_file_outcome_matches(
        saved,
        publication_contract_identity(row),
        Some(foreign),
        8192,
        512,
        12,
      ),
    )
    let typed = @json.object_field(row.value, "typed_outcome").unwrap()
    assert_eq(
      @json.stringify_value(typed, 8192, 512, 12),
      "{\"action\":\"" + action + "\"," + result,
    )
    for wrong in [outcome, "{\"action\":\"" + foreign_action + "\"," + result] {
      let wrong = parse_effect_outcome_shape(wrong, 8192, 512, 12).unwrap()
      let forged = seal_effect_local_row_outcome(
        operation.effect_preview_cid,
        operation.member_preview_cid,
        operation.row_preview_cid,
        dispatch,
        saved.contract,
        wrong,
        8192,
        512,
        12,
      ).unwrap()
      assert_false(
        saved_effect_file_outcome_matches(
          saved,
          publication_contract_identity(forged),
          Some(preview),
          8192,
          512,
          12,
        ),
      )
      assert_true(
        admit_effect_row_outcome_receipt_from_file(
          preview,
          0,
          0,
          dispatch,
          saved,
          publication_contract_json(forged),
          8192,
          512,
          12,
        )
        is Err(ForeignResponse),
      )
    }
    assert_true(
      issue_effect_row_outcome_receipt_from_file(
        foreign, 0, 0, dispatch, saved, 8192, 512, 12,
      )
      is Err(ForeignRow),
    )
  }
}
