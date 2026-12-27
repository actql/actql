///|
test "Local File STORE receipts keep the approved operation private and reject foreign physical evidence" {
  let a = preview_identity_test_cid("a")
  let run = preview_identity_test_cid("b")
  let authoring = "sha256:633e8876a362716def8f98ac40a7cc85b5583602690954e890c43372517b4e0a"
  let target =
    #|{"$actql_ref":"resource","authority_scope_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","boundary_cid":"sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc","identity_cid":"sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd","provider_identity_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","provider_namespace":"local","resource_kind":"file_collection","version":"actql-resource-ref/0.1"}
  let physical = @sha.hex(b"abc")
  let content = "{\"$actql_ref\":\"content\",\"content_ref_cid\":\"" +
    preview_identity_test_cid("7") +
    "\",\"metadata\":{\"content_cid\":\"sha256:" +
    physical +
    "\",\"size_bytes\":3},\"version\":\"actql-content-ref/0.1\"}"
  let proposed = "{\"content\":" + content + ",\"path\":\"original/note.txt\"}"
  let draft = preview_identity_test_wire(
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
    .replace_all(old="{\"Name\":\"After\"}", new=proposed)
    .replace_all(old="\"approval\":\"none\",", new="")
  let draft = preview_identity_test_canonical(draft)
  let (_, preview) = author_effect_preview_semantic_wire(
    draft, run, authoring, 8192, 512, 16,
  ).unwrap()
  let proposed_wire = effect_preview_ordered_row_intended_changes_wire(
    preview, 0, 0,
  ).unwrap()
  let request = prepare_effect_store_command_request(
    a, a, target, proposed_wire, 8192, 512, 16,
  ).unwrap()
  assert_eq(request.relative_path, "original/note.txt")
  assert_eq(request.content_ref_cid, preview_identity_test_cid("7"))
  assert_eq(request.content_byte_count, 3)
  assert_true(
    prepare_effect_store_command_request(
      a,
      a,
      target,
      proposed_wire.replace(old="original/note.txt", new="../note.txt"),
      8192,
      512,
      16,
    )
    is None,
  )
  for
    reserved in [
      ".actql-publication-owner.sqlite3", ".ACTQL-Publication-Owner.SQLite3-Journal",
    ] {
    assert_true(
      prepare_effect_store_command_request(
        a,
        a,
        target,
        proposed_wire.replace(
          old="original/note.txt",
          new="original/" + reserved,
        ),
        8192,
        512,
        16,
      )
      is None,
    )
  }
  let binding : EffectStoreOperationBinding = {
    installation_cid: a,
    root_cid: preview_identity_test_cid("c"),
    authorization_context_cid: a,
    account_configuration_cid: preview_identity_test_cid("d"),
    resolution_cid: preview_identity_test_cid("e"),
  }
  let dispatch = preview_identity_test_cid("f")
  let operation = prepare_effect_store_operation(
    preview,
    0,
    0,
    binding,
    dispatch,
    request.canonical_request_cid,
    8192,
    512,
    16,
  ).unwrap()
  assert_true(
    prepare_effect_store_operation(
      preview,
      0,
      0,
      binding,
      dispatch,
      preview_identity_test_cid("1"),
      8192,
      512,
      16,
    )
    is Err(ForeignRow),
  )
  assert_true(
    prepare_effect_store_operation_receipt(
      operation,
      StorePublished(device=1UL, inode=2UL, size=2L, physical_sha256=physical),
      8192,
      512,
      16,
    )
    is Err(ForeignResponse),
  )
  assert_true(
    prepare_effect_store_operation_receipt(
      operation,
      StorePublished(
        device=1UL,
        inode=2UL,
        size=3L,
        physical_sha256="0".repeat(64),
      ),
      8192,
      512,
      16,
    )
    is Err(ForeignResponse),
  )
  for
    (evidence, state) in [
      (
        StorePublished(device=1UL, inode=2UL, size=3L, physical_sha256=physical),
        "applied",
      ),
      (StoreConflict, "failed"),
    ] {
    let saved = prepare_effect_store_operation_receipt(
      operation, evidence, 8192, 512, 16,
    ).unwrap()
    let wire = effect_store_operation_receipt_wire(saved)
    let recovered = admit_saved_effect_store_operation_receipt(
      wire, 8192, 512, 16,
    ).unwrap()
    assert_true(recovered.operation == operation)
    assert_eq(effect_store_operation_receipt_wire(recovered), wire)
    let row = issue_effect_row_outcome_receipt_from_store(
      preview, 0, 0, dispatch, recovered, 8192, 512, 16,
    ).unwrap()
    assert_eq(effect_row_outcome_receipt_terminal_state(row), Some(state))
    let published = publication_contract_json(row)
    assert_false(published.contains("original/note.txt"))
    assert_false(published.contains("\"device\""))
    assert_false(published.contains("\"inode\""))
    assert_false(published.contains("\"credential_use_cid\""))
    assert_true(
      issue_effect_row_outcome_receipt_from_store(
        preview,
        0,
        0,
        preview_identity_test_cid("1"),
        recovered,
        8192,
        512,
        16,
      )
      is Err(ForeignRow),
    )
    let foreign_run = preview_identity_test_cid("6")
    let (_, foreign_preview) = author_effect_preview_semantic_wire(
      draft.replace_all(old=run, new=foreign_run),
      foreign_run,
      authoring,
      8192,
      512,
      16,
    ).unwrap()
    assert_true(
      issue_effect_row_outcome_receipt_from_store(
        foreign_preview, 0, 0, dispatch, recovered, 8192, 512, 16,
      )
      is Err(ForeignRow),
    )
  }
}
