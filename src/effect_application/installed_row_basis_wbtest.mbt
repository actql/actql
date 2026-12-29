///|
test "installed row basis preserves exact ordered key and recovery preimages" {
  let (preview, binding, _, _, _) = file_ordered_receipt_fixture()
  let scope = binding.scope
  let keys = recover_effect_preview_apply_keys(
    preview, scope, 1, 2, 1000, 256, 32, 8,
  ).unwrap()
  let request = "sha256:" + "c".repeat(64)
  let retention = "sha256:" + "d".repeat(64)
  let unit = "sha256:" + "e".repeat(64)
  let invocation = "sha256:" + "f".repeat(64)
  // The independent fixture keeps raw order B,A and execution order A,B.
  assert_eq(binding.key.cid, keys[0][1].cid)
  let row_cids = [
    "sha256:2bb1bd032e4791127080a468bbca5dc144371bcdfe39efe0bfc44132a8d7f7ac", "sha256:0426447180fcebf4aa8c57983b23050b177e74be6eabf33d1bdf07408cab5a50",
  ]
  for ordinal in 0..<row_cids.length() {
    let original = keys[0][1 - ordinal]
    let (locator, returned, basis) = retained_effect_application_row_basis(
      preview, scope, original, "ProgramOriginal", "UnitOriginal", unit, invocation,
      0, ordinal, request, retention, 64,
    ).unwrap()
    assert_true(physical_equal(returned, original))
    assert_eq(
      locator.item_correlation_wire,
      if ordinal == 0 {
        "\"A\""
      } else {
        "\"B\""
      },
    )
    assert_eq(basis.logical_item_locator_cid, locator.cid)
    assert_eq(basis.dispatch_key_cid, original.cid)
    assert_eq(basis.intent_fingerprint_cid, row_cids[ordinal])
    assert_eq(basis.canonical_request_cid, request)
    assert_eq(basis.retention_contract_cid, retention)
    assert_eq(basis.capability, "unavailable")
    assert_eq(basis.reservation_evidence_cid, "sha256:" + "a".repeat(64))
    // Same independently authored preimage as the existing Native control.
    assert_eq(
      basis.recovery_contract_cid,
      "sha256:8d268a8219c27f2d3c6eec3e91c1df28a0db9eb10bb134017f026123cce379c0",
    )
  }
  for
    (row, key, canonical, issue) in [
      (0, keys[0][0], request, Admission(ForeignKey(0))),
      (2, keys[0][1], request, Preview),
      (0, keys[0][1], "invalid-request", Ledger(InvalidIdentity)),
    ] {
    assert_true(
      retained_effect_application_row_basis(
        preview, scope, key, "ProgramOriginal", "UnitOriginal", unit, invocation,
        0, row, canonical, retention, 64,
      )
      is Err(actual) &&
      actual == issue,
    )
  }
}

///|
test "installed Command row basis follows the retained key even when targets repeat" {
  let scope = prepare_logical_request_scope(
    preview_footprint_test_cid("a"),
    "command-request",
    32,
  ).unwrap()
  let authority = preview_footprint_test_cid("a")
  let authoring = "sha256:633e8876a362716def8f98ac40a7cc85b5583602690954e890c43372517b4e0a"
  let request = preview_footprint_test_cid("c")
  let retention = preview_footprint_test_cid("d")
  let unit = preview_footprint_test_cid("e")
  let invocation = preview_footprint_test_cid("f")
  for multi in [false, true] {
    let (wire, semantic) = command_dispatch_fixture(multi)
    let count = @publication.effect_preview_row_count(semantic, 0).unwrap()
    let keys = Array::makei(count, index => {
      prepare_effect_preview_row_dispatch_key(
        semantic, scope, 0, index, 4096, 64, 8,
      ).unwrap()
    })
    let completed = @publication.complete_effect_preview_dispatch_keys(
      wire,
      [keys.map(effect_dispatch_key_cid)],
      authority,
      authoring,
      16384,
      1024,
      16,
    ).unwrap()
    let preview = admit_effect_preview_apply_identity(
      completed,
      authority,
      authoring,
      scope,
      [keys],
      16384,
      1024,
      16,
    ).unwrap()
    let recovered = prepare_effect_recovery_bindings_from_keys(
      preview,
      scope,
      "program",
      "unit",
      [keys],
      2,
      3,
    ).unwrap()
    for ordinal in 0..<count {
      let row = @publication.effect_preview_ordered_row_identity(
        preview, 0, ordinal,
      ).unwrap()
      let source = @publication.effect_preview_row_index(preview, 0, row).unwrap()
      let key = keys[source]
      let (locator, retained, basis) = retained_effect_application_row_basis(
        preview, scope, key, "program", "unit", unit, invocation, 0, ordinal, request,
        retention, 64,
      ).unwrap()
      assert_true(physical_equal(retained, key))
      assert_eq(locator.cid, recovered[0][ordinal].locator.cid)
      assert_eq(basis.intent_fingerprint_cid, row)
      let target = @publication.effect_preview_ordered_row_correlation_wire(
        preview, 0, ordinal,
      ).unwrap()
      if multi {
        assert_true(locator.item_correlation_wire != target)
        let target_locator = prepare_logical_item_locator(
          scope, "program", "unit", "write", target, 64, 4096, 64, 8,
        ).unwrap()
        assert_true(
          admit_effect_single_row(
            preview, 0, ordinal, "command", scope, row, target_locator, key,
          )
          is Err(ForeignLocator(0)),
        )
        assert_true(
          retained_effect_application_row_basis(
            preview,
            scope,
            keys[1 - source],
            "program",
            "unit",
            unit,
            invocation,
            0,
            ordinal,
            request,
            retention,
            64,
          )
          is Err(Admission(ForeignKey(0))),
        )
      } else {
        assert_eq(locator.item_correlation_wire, target)
      }
    }
  }
}
