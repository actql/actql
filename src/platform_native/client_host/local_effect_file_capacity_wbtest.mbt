///|
test "Native serial capture retains every row and one original constructor workspace" {
  let empty = @execution.execution_capacity(0L, 0L).unwrap()
  let fixed = @execution.execution_capacity(100L, 120L).unwrap()
  let row = @execution.execution_capacity(10L, 50L).unwrap()
  let physical = @execution.execution_capacity(11L, 17L).unwrap()
  let original = [fixed, row, empty, physical, empty, empty]
  let serial = native_file_effect_serial_capture_recipe(original).unwrap()
  // Two retained rows still cost120. The selected Native serial decoder uses
  // one40-byte workspace, including the original20-byte fixed scratch.
  assert_eq(
    @execution.execution_capacity_retained_bytes(serial[0]) +
    2L * @execution.execution_capacity_retained_bytes(serial[1]),
    120L,
  )
  assert_eq(
    @execution.execution_capacity_execution_bytes(serial[0]) +
    2L * @execution.execution_capacity_execution_bytes(serial[1]),
    160L,
  )
  assert_true(physical_equal(serial[3], physical))
  // No mutation of the separate original cold-recovery recipe or IO roles.
  assert_true(physical_equal(original[0], fixed))
  assert_true(physical_equal(original[1], row))
  assert_true(native_file_effect_serial_capture_recipe([]) is None)
}

///|
test "direct Source evidence funds the checked census before narrowing copy counts" {
  // A single input holds two per-Source bodies and both final bodies.
  // The protocol bodies and original representation cost 1,182,168 B for
  // one capture. The compact ordinal array adds H3/R13/W2 and three slots
  // per receipt. The receipt Map and its three projections add H16/R57/W27
  // of backing plus H5/R25/W13 per receipt.
  let slot_backing = 168L
  let slot_entry = 24L
  let receipt_backing = 928L
  let receipt_entry = 384L
  let first = 1182168L +
    slot_backing +
    slot_entry +
    receipt_backing +
    receipt_entry
  assert_eq(file_effect_source_evidence_bytes(1), Some(first))
  // Each additional input retains two protocol bodies and its own controls.
  let increment = 524640L + slot_entry + receipt_entry
  assert_eq(file_effect_source_evidence_bytes(2), Some(first + increment))
  assert_eq(
    file_effect_source_evidence_bytes(1025),
    Some(first + 1024L * increment),
  )
  for count in [-1, 0, 1073741823, 2147483647] {
    assert_true(file_effect_source_evidence_bytes(count) is None)
  }
}

///|
test "warm File Preview grows the same reservation from the completed writer usage" {
  let empty = @execution.execution_capacity(0L, 0L).unwrap()
  let imported = @execution.execution_capacity(131072L, 131072L).unwrap()
  let fixed = @execution.execution_capacity(402744160L, 536961888L).unwrap()
  let held = [imported, empty, empty, empty, empty, empty]
  let original = [fixed, empty, empty, empty, empty, empty]
  let frame = native_local_measured_effect_preview_workspace(original).unwrap()
  assert_eq(@execution.execution_capacity_retained_bytes(frame), 0L)
  assert_eq(@execution.execution_capacity_execution_bytes(frame), 134217728L)
  let (scope, _, _) = native_application_projection_fixture()
  let draft = @publication.canonical_effect_preview_draft_wire(
    native_application_projection_template(),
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
  let keys = @local.prepare_installed_effect_preview_dispatch_keys(
    @publication.authored_effect_preview_identity(authored),
    scope,
  ).unwrap()
  let prepared = @local.prepare_installed_effect_preview_dispatch_completion(
    authored, keys,
  ).unwrap()
  let (bytes, nodes, depth) = @publication.prepared_effect_preview_dispatch_usage(
    prepared,
  )
  let actual = @local.installed_physical_write_preview_capacity(
    bytes, nodes, depth,
  ).unwrap()
  let recipe = native_local_measured_effect_preview_recipe(
    held, original, actual,
  ).unwrap()
  let retained = @execution.execution_capacity_retained_bytes(recipe[0])
  let execution = @execution.execution_capacity_execution_bytes(recipe[0])
  assert_eq(
    retained,
    131072L + @execution.execution_capacity_retained_bytes(actual),
  )
  assert_eq(execution, retained + 134217728L)
  assert_true(physical_equal(held[0], imported))
  assert_true(physical_equal(original[0], fixed))
  // The observed File -> Model -> Delete prefix includes the imported
  // bodies. No second token, physical permission or extra budget is granted.
  let other = 219046834L - 131072L
  let limits : @resources.LedgerLimits = {
    planning_work: 1,
    attempts: 1,
    holdings: 1,
    transfer_bytes: 1L,
    retained_bytes: 536870912L,
    execution_bytes: 536870912L,
  }
  for limit in [limits.execution_bytes, other + execution - 1L] {
    let ledger = @resources.create_ledger({ ..limits, execution_bytes: limit, }).unwrap()
    let token = @resources.reserve_capacity(ledger, 131072L, other + 131072L).unwrap()
    @resources.grow_capacity_reservation(
      ledger,
      token,
      131072L,
      other + 131072L + @execution.execution_capacity_execution_bytes(frame),
    ).unwrap()
    let before = @resources.ledger_usage(ledger)
    let growth = @resources.grow_capacity_reservation(
      ledger,
      token,
      retained,
      other + execution,
    )
    if limit == limits.execution_bytes {
      assert_true(growth is Ok(_))
      assert_true(
        @resources.capacity_reservation_matches(
          ledger,
          token,
          retained,
          other + execution,
        ),
      )
    } else {
      assert_true(growth is Err(ExecutionLimit))
      assert_eq(@resources.ledger_usage(ledger), before)
    }
    assert_eq(@resources.ledger_usage(ledger).live_reservations, 1)
    assert_eq(@resources.ledger_usage(ledger).attempts, 0)
    @resources.settle_capacity(ledger, token).unwrap()
    assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  }
  let (wire, _) = @publication.admit_prepared_effect_preview_dispatch(prepared).unwrap()
  assert_eq(@utf8.encode(wire).length(), bytes)
}
