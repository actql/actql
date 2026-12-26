///|
test "a halted member does not suppress independent Effect Set work" {
  let members : Array[EffectMemberProgress] = [
    {
      effect_id: "first",
      policy: HaltMember,
      rows: [ItemApplied, ItemFailed, ItemUnattempted],
    },
    {
      effect_id: "second",
      policy: HaltMember,
      rows: [ItemAccepted, ItemUnattempted],
    },
  ]
  let frontier = effect_set_frontier(members, 2, 5, 16).unwrap()
  assert_eq(frontier.outcome, SetRunning)
  assert_eq(frontier.ready.length(), 1)
  assert_eq(frontier.ready[0].0, 1)
  assert_eq(frontier.ready[0].1, 1)
  members[1].rows[1] = ItemApplied
  let settled = effect_set_frontier(members, 2, 5, 16).unwrap()
  assert_eq(settled.ready.length(), 0)
  assert_eq(settled.outcome, SetFailed)
}

///|
test "continue advances beyond unknown without resending it" {
  let members : Array[EffectMemberProgress] = [
    {
      effect_id: "first",
      policy: ContinueMember,
      rows: [ItemApplied, ItemUnknown, ItemUnattempted],
    },
    { effect_id: "second", policy: HaltMember, rows: [ItemUnattempted], },
  ]
  let frontier = effect_set_frontier(members, 2, 4, 16).unwrap()
  assert_eq(frontier.ready.length(), 2)
  assert_eq(frontier.ready[0].0, 0)
  assert_eq(frontier.ready[0].1, 2)
  assert_eq(frontier.ready[1].0, 1)
  assert_eq(frontier.ready[1].1, 0)
  members[0].rows[2] = ItemAccepted
  members[1].rows[0] = ItemApplied
  let settled = effect_set_frontier(members, 2, 4, 16).unwrap()
  assert_eq(settled.outcome, SetNeedsReconciliation)
  assert_eq(settled.ready.length(), 0)
}

///|
test "in-flight row blocks only its own member" {
  let members : Array[EffectMemberProgress] = [
    {
      effect_id: "first",
      policy: ContinueMember,
      rows: [ItemSending, ItemUnattempted],
    },
    { effect_id: "second", policy: ContinueMember, rows: [ItemUnattempted], },
  ]
  let frontier = effect_set_frontier(members, 2, 3, 16).unwrap()
  assert_eq(frontier.ready.length(), 1)
  assert_eq(frontier.ready[0].0, 1)
  assert_eq(frontier.outcome, SetRunning)
}

///|
test "a cold sequential Effect member advances from retained outcomes" {
  let retained = [ItemApplied, ItemSending, ItemUnattempted]
  let continuing : EffectMemberProgress = {
    effect_id: "write",
    policy: ContinueMember,
    rows: retained,
  }
  let awaiting_receipt = effect_set_frontier([continuing], 1, 3, 5).unwrap()
  assert_eq(awaiting_receipt.ready, [])
  assert_eq(awaiting_receipt.outcome, SetRunning)
  retained[1] = ItemFailed
  let resumed = effect_set_frontier([continuing], 1, 3, 5).unwrap()
  assert_eq(resumed.ready, [(0, 2)])
  let halting = { ..continuing, policy: HaltMember, }
  let halted = effect_set_frontier([halting], 1, 3, 5).unwrap()
  assert_eq(halted.ready, [])
  assert_eq(halted.outcome, SetFailed)
  retained[2] = ItemApplied
  let settled = effect_set_frontier([continuing], 1, 3, 5).unwrap()
  assert_eq(settled.ready, [])
  assert_eq(settled.outcome, SetFailed)
  retained[1] = ItemUnknown
  let unknown = effect_set_frontier([continuing], 1, 3, 5).unwrap()
  assert_eq(unknown.ready, [])
  assert_eq(unknown.outcome, SetNeedsReconciliation)
}

///|
test "a halted member cannot advance past an in-flight row" {
  for later in [ItemSending, ItemApplied, ItemAccepted, ItemFailed, ItemUnknown] {
    let members : Array[EffectMemberProgress] = [
      { effect_id: "first", policy: HaltMember, rows: [ItemSending, later], },
    ]
    assert_true(effect_set_frontier(members, 1, 2, 8) is Err(InvalidHistory))
  }
  let valid : Array[EffectMemberProgress] = [
    {
      effect_id: "first",
      policy: ContinueMember,
      rows: [ItemUnknown, ItemSending, ItemUnattempted],
    },
  ]
  let frontier = effect_set_frontier(valid, 1, 3, 8).unwrap()
  assert_eq(frontier.ready.length(), 0)
  assert_eq(frontier.outcome, SetRunning)
}

///|
test "continue member observes all rows of one in-flight collection" {
  for later in [ItemSending, ItemApplied, ItemAccepted, ItemFailed, ItemUnknown] {
    let members : Array[EffectMemberProgress] = [
      {
        effect_id: "first",
        policy: ContinueMember,
        rows: [ItemSending, later, ItemUnattempted],
      },
      { effect_id: "second", policy: HaltMember, rows: [ItemUnattempted], },
    ]
    let frontier = effect_set_frontier(members, 2, 4, 16).unwrap()
    assert_eq(frontier.outcome, SetRunning)
    assert_eq(frontier.ready, [(1, 0)])
  }
}

///|
test "Effect Set frontier does not turn authored member order into dispatch order" {
  let members : Array[EffectMemberProgress] = [
    { effect_id: "zeta", policy: HaltMember, rows: [ItemUnattempted], },
    { effect_id: "alpha", policy: HaltMember, rows: [ItemUnattempted], },
  ]
  let frontier = effect_set_frontier(members, 2, 2, 12).unwrap()
  assert_eq(frontier.ready.length(), 2)
  assert_eq(frontier.ready[0].0, 1)
  assert_eq(frontier.ready[1].0, 0)
}

///|
test "Effect Set progress refuses invalid histories and uncharged scans" {
  let duplicate : Array[EffectMemberProgress] = [
    { effect_id: "same", policy: HaltMember, rows: [], },
    { effect_id: "same", policy: HaltMember, rows: [], },
  ]
  assert_true(effect_set_frontier(duplicate, 2, 0, 4) is Err(InvalidMember))
  let skipped : Array[EffectMemberProgress] = [
    {
      effect_id: "first",
      policy: HaltMember,
      rows: [ItemUnattempted, ItemApplied],
    },
  ]
  assert_true(effect_set_frontier(skipped, 1, 2, 4) is Err(InvalidHistory))
  assert_true(effect_set_frontier(skipped, 1, 1, 4) is Err(CapacityExceeded))
  assert_true(effect_set_frontier(skipped, 1, 2, 1) is Err(CapacityExceeded))
  let complete : Array[EffectMemberProgress] = [
    { effect_id: "first", policy: HaltMember, rows: [ItemApplied], },
    { effect_id: "second", policy: HaltMember, rows: [ItemAccepted], },
  ]
  assert_eq(
    effect_set_frontier(complete, 2, 2, 5).unwrap().outcome,
    SetSucceeded,
  )
}

///|
test "durable ledger heads own Effect Set progress after restart" {
  let scope = prepare_logical_request_scope(
    ledger_test_cid("a"),
    "request-1",
    32,
  ).unwrap()
  let preview = ledger_test_cid("b")
  let make_basis = (effect_id : String, row : String) => {
    let key = prepare_effect_dispatch_key(
      scope,
      preview,
      "\"" + row + "\"",
      32,
      8,
      3,
    ).unwrap()
    let locator = prepare_logical_item_locator(
      scope,
      "program-1",
      "node-1",
      effect_id,
      "{\"row\":\"" + row + "\"}",
      64,
      128,
      8,
      3,
    ).unwrap()
    let basis = prepare_effect_ledger_basis(
      scope,
      locator,
      key,
      ledger_test_cid("c"),
      ledger_test_cid("d"),
      ledger_test_cid("e"),
      ledger_test_cid("f"),
      ledger_test_cid("0"),
      "unavailable",
      ledger_test_cid("1"),
      ledger_test_cid("2"),
    ).unwrap()
    (locator, basis)
  }
  let (first_locator, first) = make_basis("first", "row-1")
  let (second_locator, second) = make_basis("first", "row-2")
  let (third_locator, third) = make_basis("second", "row-3")
  let prepared = issue_prepared_effect_ledger_entry(first, 4096, 64, 3).unwrap()
  let sending = issue_next_effect_ledger_entry(
    prepared,
    "dispatching",
    None,
    4096,
    64,
    3,
  ).unwrap()
  let pending = effect_set_frontier_from_ledger_entries(
    ["first", "second"],
    [0, 1],
    [[first_locator, second_locator], [third_locator]],
    [[first, second], [third]],
    [[Some(sending), None], [None]],
    [[true, false], [false]],
    2,
    3,
    24,
  ).unwrap()
  assert_eq(pending.outcome, SetRunning)
  assert_eq(pending.ready, [(1, 0)])
  let possible = effect_set_frontier_from_ledger_entries(
    ["first", "second"],
    [1, 1],
    [[first_locator, second_locator], [third_locator]],
    [[first, second], [third]],
    [[Some(sending), None], [None]],
    [[false, false], [false]],
    2,
    3,
    24,
  ).unwrap()
  assert_eq(possible.ready, [(0, 1), (1, 0)])
  let possible_halt = effect_set_frontier_from_ledger_entries(
    ["first", "second"],
    [0, 1],
    [[first_locator, second_locator], [third_locator]],
    [[first, second], [third]],
    [[Some(sending), None], [None]],
    [[false, false], [false]],
    2,
    3,
    24,
  ).unwrap()
  assert_eq(possible_halt.ready, [(1, 0)])
  let second_prepared = issue_prepared_effect_ledger_entry(second, 4096, 64, 3).unwrap()
  let second_sending = issue_next_effect_ledger_entry(
    second_prepared,
    "dispatching",
    None,
    4096,
    64,
    3,
  ).unwrap()
  let collection_pending = effect_set_frontier_from_ledger_entries(
    ["first", "second"],
    [1, 1],
    [[first_locator, second_locator], [third_locator]],
    [[first, second], [third]],
    [[Some(sending), Some(second_sending)], [None]],
    [[true, true], [false]],
    2,
    3,
    24,
  ).unwrap()
  assert_eq(collection_pending.outcome, SetRunning)
  assert_eq(collection_pending.ready, [(1, 0)])
  let foreign_second = {
    ..second,
    canonical_request_cid: ledger_test_cid("9"),
  }
  let foreign_prepared = issue_prepared_effect_ledger_entry(
    foreign_second, 4096, 64, 3,
  ).unwrap()
  let foreign_sending = issue_next_effect_ledger_entry(
    foreign_prepared,
    "dispatching",
    None,
    4096,
    64,
    3,
  ).unwrap()
  assert_true(
    effect_set_frontier_from_ledger_entries(
      ["first", "second"],
      [1, 1],
      [[first_locator, second_locator], [third_locator]],
      [[first, foreign_second], [third]],
      [[Some(sending), Some(foreign_sending)], [None]],
      [[true, true], [false]],
      2,
      3,
      24,
    )
    is Err(InvalidHistory),
  )
  let foreign_applied = issue_next_effect_ledger_entry(
    foreign_sending,
    "applied",
    Some(ledger_test_cid("8")),
    4096,
    64,
    3,
  ).unwrap()
  assert_true(
    effect_set_frontier_from_ledger_entries(
      ["first", "second"],
      [1, 1],
      [[first_locator, second_locator], [third_locator]],
      [[first, foreign_second], [third]],
      [[Some(sending), Some(foreign_applied)], [None]],
      [[true, false], [false]],
      2,
      3,
      24,
    )
    is Err(InvalidHistory),
  )
  let unknown = issue_next_effect_ledger_entry(
    sending,
    "unknown",
    None,
    4096,
    64,
    3,
  ).unwrap()
  let failed = issue_next_effect_ledger_entry(
    sending,
    "failed",
    Some(ledger_test_cid("8")),
    4096,
    64,
    3,
  ).unwrap()
  let binding : EffectRecoveryBinding = {
    scope,
    locator: first_locator,
    key: prepare_effect_dispatch_key(scope, preview, "\"row-1\"", 32, 8, 3).unwrap(),
  }
  let cold = recover_effect_claims_from_heads([[binding]], [[Some(failed)]], 1).unwrap()
  assert_eq(cold[0][0].basis.dispatch_key_cid, failed.dispatch_key_cid)
  assert_eq(cold[0][0].canonical_request_cid, failed.canonical_request_cid)
  let cold_continue = effect_set_frontier_from_ledger_entries(
    ["first"],
    [1],
    [[first_locator, second_locator]],
    [[cold[0][0].basis, second]],
    [[Some(failed), None]],
    [[false, false]],
    1,
    2,
    8,
  ).unwrap()
  assert_eq(cold_continue.ready, [(0, 1)])
  let cold_unconfirmed = effect_set_frontier_from_ledger_entries(
    ["first"],
    [1],
    [[first_locator, second_locator]],
    [[cold[0][0].basis, second]],
    [[Some(failed), Some(second_sending)]],
    [[false, false]],
    1,
    2,
    8,
  ).unwrap()
  assert_eq(cold_unconfirmed.ready, [])
  assert_eq(cold_unconfirmed.outcome, SetNeedsReconciliation)
  let sequential = effect_set_frontier_from_ledger_entries(
    ["first", "second"],
    [1, 1],
    [[first_locator, second_locator], [third_locator]],
    [[first, foreign_second], [third]],
    [[Some(unknown), Some(foreign_applied)], [None]],
    [[false, false], [false]],
    2,
    3,
    24,
  ).unwrap()
  assert_eq(sequential.ready, [(1, 0)])
  assert_eq(sequential.outcome, SetRunning)
  let prior_applied = issue_next_effect_ledger_entry(
    sending,
    "applied",
    Some(ledger_test_cid("8")),
    4096,
    64,
    3,
  ).unwrap()
  let later_active = effect_set_frontier_from_ledger_entries(
    ["first", "second"],
    [1, 1],
    [[first_locator, second_locator], [third_locator]],
    [[first, foreign_second], [third]],
    [[Some(prior_applied), Some(foreign_sending)], [None]],
    [[false, true], [false]],
    2,
    3,
    24,
  ).unwrap()
  assert_eq(later_active.ready, [(1, 0)])
  assert_eq(later_active.outcome, SetRunning)
  let still_active = effect_set_frontier_from_ledger_entries(
    ["first", "second"],
    [1, 1],
    [[first_locator, second_locator], [third_locator]],
    [[first, second], [third]],
    [[Some(unknown), None], [None]],
    [[true, false], [false]],
    2,
    3,
    24,
  ).unwrap()
  assert_eq(still_active.ready, [(1, 0)])
  assert_eq(still_active.outcome, SetRunning)
  let halted = effect_set_frontier_from_ledger_entries(
    ["first", "second"],
    [0, 1],
    [[first_locator, second_locator], [third_locator]],
    [[first, second], [third]],
    [[Some(unknown), None], [None]],
    [[false, false], [false]],
    2,
    3,
    24,
  ).unwrap()
  assert_eq(halted.ready, [(1, 0)])
  let continued = effect_set_frontier_from_ledger_entries(
    ["first", "second"],
    [1, 1],
    [[first_locator, second_locator], [third_locator]],
    [[first, second], [third]],
    [[Some(unknown), None], [None]],
    [[false, false], [false]],
    2,
    3,
    24,
  ).unwrap()
  assert_eq(continued.ready, [(0, 1), (1, 0)])
  assert_true(
    effect_set_frontier_from_ledger_entries(
      ["first", "second"],
      [1, 1],
      [[first_locator, second_locator], [third_locator]],
      [[first, second], [third]],
      [[Some(unknown), None], [Some(sending)]],
      [[false, false], [true]],
      2,
      3,
      24,
    )
    is Err(ForeignLedgerEntry(1, 0)),
  )
  assert_true(
    effect_set_frontier_from_ledger_entries(
      ["foreign", "second"],
      [1, 1],
      [[first_locator, second_locator], [third_locator]],
      [[first, second], [third]],
      [[Some(unknown), None], [None]],
      [[false, false], [false]],
      2,
      3,
      24,
    )
    is Err(ForeignLedgerEntry(0, 0)),
  )
}

///|
test "admitted Preview fixes durable frontier member and row identity" {
  let a = ledger_test_cid("a")
  let authoring = "sha256:633e8876a362716def8f98ac40a7cc85b5583602690954e890c43372517b4e0a"
  let scope = prepare_logical_request_scope(a, "request-1", 32).unwrap()
  let (wire, key) = preview_apply_test_wire(scope, "halt")
  let preview = admit_effect_preview_apply_identity(
    wire,
    a,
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
  let basis = prepare_effect_ledger_basis(
    scope,
    locator,
    key,
    ledger_test_cid("c"),
    ledger_test_cid("d"),
    ledger_test_cid("e"),
    ledger_test_cid("f"),
    ledger_test_cid("0"),
    "unavailable",
    ledger_test_cid("1"),
    ledger_test_cid("2"),
  ).unwrap()
  let frontier = effect_set_frontier_from_preview_ledger_entries(
    preview,
    [[scope]],
    [[locator]],
    [[key]],
    [[basis]],
    [[None]],
    [[false]],
    1,
    1,
    12,
  ).unwrap()
  assert_eq(frontier.ready, [(0, 0)])
  let foreign = prepare_logical_item_locator(
    scope, "program-1", "node-1", "foreign", "\"row-1\"", 64, 128, 8, 3,
  ).unwrap()
  assert_true(
    effect_set_frontier_from_preview_ledger_entries(
      preview,
      [[scope]],
      [[foreign]],
      [[key]],
      [[basis]],
      [[None]],
      [[false]],
      1,
      1,
      12,
    )
    is Err(ForeignPreviewRow(0, 0)),
  )
  assert_true(
    effect_set_frontier_from_preview_ledger_entries(
      preview,
      [[scope]],
      [[locator]],
      [[key]],
      [[basis]],
      [[None]],
      [[false]],
      1,
      1,
      2,
    )
    is Err(CapacityExceeded),
  )
}

///|
test "serial progress advances only a confirmed ordinal in the original member" {
  let rows : Array[EffectItemProgress] = [ItemUnattempted, ItemUnattempted]
  let members : Array[EffectMemberProgress] = [
    { effect_id: "zeta", policy: HaltMember, rows, },
    { effect_id: "alpha", policy: ContinueMember, rows: rows.copy(), },
  ]
  // Two headers, one duplicate check, four rows, two ready positions.
  assert_true(
    prepare_effect_set_progress(members, 2, 4, 10) is Err(CapacityExceeded),
  )
  let progress = prepare_effect_set_progress(members, 2, 4, 11).unwrap()
  let initial = progress.frontier()
  assert_eq(initial.ready, [(1, 0), (0, 0)])
  assert_eq(progress.effect_ids(), ["zeta", "alpha"])
  assert_eq(progress.outcome(), SetRunning)
  // Neither the caller's buffers nor a previously returned projection own
  // the cursor. A copy of the same row index is not a sibling's outcome.
  rows[0] = ItemApplied
  initial.ready.clear()
  assert_true(progress.ready_at(0, 0))
  assert_false(progress.ready_at(1, 1))
  assert_true(progress.settle(1, 1, ItemAccepted) is Err(InvalidHistory))
  assert_true(progress.settle(-1, 0, ItemApplied) is Err(InvalidMember))
  assert_true(progress.settle(1, 0, ItemSending) is Err(InvalidHistory))
  assert_true(progress.settle(1, 0, ItemUnattempted) is Err(InvalidHistory))
  progress.settle(1, 0, ItemFailed).unwrap()
  assert_true(progress.ready_at(1, 1))
  assert_true(progress.ready_at(0, 0))
  assert_true(progress.settle(1, 0, ItemApplied) is Err(InvalidHistory))
  progress.settle(1, 1, ItemAccepted).unwrap()
  assert_eq(progress.outcome(), SetRunning)
  progress.settle(0, 0, ItemFailed).unwrap()
  assert_false(progress.ready_at(0, 1))
  assert_true(progress.settle(0, 1, ItemApplied) is Err(InvalidHistory))
  assert_eq(progress.outcome(), SetFailed)
  assert_eq(progress.frontier().ready, [])
}

///|
test "replay consumes only saved responses in order before admitting an unsent suffix" {
  let members : Array[EffectMemberProgress] = [
    {
      effect_id: "b",
      policy: ContinueMember,
      rows: [ItemSending, ItemFailed, ItemSending, ItemUnattempted],
    },
    {
      effect_id: "c",
      policy: HaltMember,
      rows: [ItemApplied, ItemUnattempted],
    },
    {
      effect_id: "a",
      policy: HaltMember,
      rows: [ItemSending, ItemUnattempted],
    },
  ]
  let progress = prepare_effect_set_progress(members, 3, 8, 23).unwrap()
  assert_eq(progress.frontier().ready, [(1, 1)])
  assert_false(progress.ready_at(1, 1))
  assert_true(progress.settle(1, 1, ItemApplied) is Err(InvalidHistory))
  assert_true(progress.settle(0, 2, ItemAccepted) is Err(InvalidHistory))
  progress.settle(0, 0, ItemUnknown).unwrap()
  assert_false(progress.ready_at(0, 3))
  assert_true(progress.settle(0, 0, ItemApplied) is Err(InvalidHistory))
  progress.settle(0, 2, ItemAccepted).unwrap()
  assert_eq(progress.frontier().ready, [(0, 3), (1, 1)])
  assert_false(progress.ready_at(0, 3))
  progress.settle(2, 0, ItemApplied).unwrap()
  assert_true(progress.ready_at(0, 3))
  assert_true(progress.ready_at(1, 1))
  assert_eq(progress.frontier().ready, [(2, 1), (0, 3), (1, 1)])
  progress.settle(0, 3, ItemApplied).unwrap()
  progress.settle(1, 1, ItemAccepted).unwrap()
  assert_eq(progress.outcome(), SetRunning)
  progress.settle(2, 1, ItemApplied).unwrap()
  assert_eq(progress.outcome(), SetNeedsReconciliation)
  assert_eq(progress.frontier().ready, [])
}

///|
test "a refused ready projection cannot commit a saved response to the cursor" {
  let members : Array[EffectMemberProgress] = [
    {
      effect_id: "cold",
      policy: HaltMember,
      rows: [ItemSending, ItemUnattempted],
    },
    { effect_id: "other", policy: HaltMember, rows: [ItemUnattempted], },
  ]
  // Six units for the history leave three for the original one-ready
  // projection. Resolving the saved response would require four.
  let tight = prepare_effect_set_progress(members, 2, 3, 9).unwrap()
  assert_true(tight.settle(0, 0, ItemApplied) is Err(CapacityExceeded))
  assert_eq(tight.frontier().ready, [(1, 0)])
  assert_true(tight.settle(1, 0, ItemAccepted) is Err(InvalidHistory))
  let full = prepare_effect_set_progress(members, 2, 3, 10).unwrap()
  full.settle(0, 0, ItemApplied).unwrap()
  assert_eq(full.frontier().ready, [(0, 1), (1, 0)])
  full.settle(0, 1, ItemAccepted).unwrap()
  full.settle(1, 0, ItemApplied).unwrap()
  assert_eq(full.outcome(), SetSucceeded)
}

///|
test "one ordered projection serves the entire 200-row serial delivery" {
  let members : Array[EffectMemberProgress] = [
    {
      effect_id: "z",
      policy: HaltMember,
      rows: Array::make(100, ItemUnattempted),
    },
    {
      effect_id: "a",
      policy: HaltMember,
      rows: Array::make(100, ItemUnattempted),
    },
  ]
  let progress = prepare_effect_set_progress(members, 2, 200, 207).unwrap()
  let delivered = []
  for (index, start) in progress.frontier().ready {
    for ordinal in start..<100 {
      assert_true(progress.ready_at(index, ordinal))
      progress.settle(index, ordinal, ItemApplied).unwrap()
      delivered.push((index, ordinal))
    }
  }
  assert_eq(delivered.length(), 200)
  assert_eq(delivered[0], (1, 0))
  assert_eq(delivered[99], (1, 99))
  assert_eq(delivered[100], (0, 0))
  assert_eq(delivered[199], (0, 99))
  assert_eq(progress.outcome(), SetSucceeded)
}
