///|
test "completed byte workspace returns unused retention without refunding original work" {
  let ledger = create_ledger({
    ..test_limits(),
    retained_bytes: 1000L,
    execution_bytes: 1000L,
  }).unwrap()
  configure_quantities(ledger, { tokens: 3L, cost_units: 4L, duration_ms: 5L, }).unwrap()
  let token = reserve_attempt(
    ledger,
    9L,
    300L,
    200L,
    quantities=Some({ tokens: 3L, cost_units: 4L, duration_ms: 5L, }),
  ).unwrap()
  consume_reserved_attempt(ledger, token).unwrap()
  charge_transfer(ledger, token, 2L).unwrap()
  mark_transfer_uncertain(ledger, token, 2L).unwrap()
  let holding = retain_allocation(ledger, token, 80L).unwrap()
  mark_cleanup_pending(ledger, token).unwrap()
  let before = ledger_usage(ledger)
  let quantities = quantity_usage(ledger)
  reduce_execution_reservation_capacity(ledger, token, 120L, 60L).unwrap()
  let after = ledger_usage(ledger)
  assert_eq(after, {
    ..before,
    reserved_retention_bytes: 120L,
    reserved_execution_bytes: 60L,
  })
  assert_eq(quantity_usage(ledger), quantities)
  assert_eq(token.transfer, 5L)
  assert_true(reservation_pending(token))
  assert_true(reservation_open(token))
  reduce_execution_reservation_capacity(ledger, token, 120L, 60L).unwrap()
  assert_eq(ledger_usage(ledger), after)
  for (r, e) in [(-1L, 60L), (121L, 60L), (120L, 61L)] {
    assert_eq(
      reduce_execution_reservation_capacity(ledger, token, r, e),
      Err(InvalidCharge),
    )
    assert_eq(ledger_usage(ledger), after)
  }
  let foreign = create_ledger(test_limits()).unwrap()
  assert_eq(
    reduce_execution_reservation_capacity(foreign, token, 0L, 0L),
    Err(ForeignOwner),
  )
  settle_reservation(ledger, token).unwrap()
  release_allocation(ledger, holding).unwrap()
  assert_eq(ledger_usage(ledger).attempts, 1)
  assert_eq(ledger_usage(ledger).transferred_bytes, 2L)
  assert_eq(ledger_usage(ledger).uncertain_transfer_bytes, 2L)
  assert_eq(
    reduce_execution_reservation_capacity(ledger, token, 0L, 0L),
    Err(ClosedReservation),
  )
}

///|
test "native response byte growth keeps the original attempt transfer and quantity history" {
  let ledger = create_ledger(test_limits()).unwrap()
  configure_quantities(ledger, { tokens: 3L, cost_units: 4L, duration_ms: 5L, }).unwrap()
  let token = reserve_attempt(
    ledger,
    9L,
    4L,
    5L,
    quantities=Some({ tokens: 3L, cost_units: 4L, duration_ms: 5L, }),
  ).unwrap()
  consume_reserved_attempt(ledger, token).unwrap()
  charge_transfer(ledger, token, 2L).unwrap()
  let before = ledger_usage(ledger)
  let quantities = quantity_usage(ledger)
  grow_execution_reservation_capacity(ledger, token, 7L, 13L).unwrap()
  let grown = ledger_usage(ledger)
  assert_eq(grown, {
    ..before,
    reserved_retention_bytes: 7L,
    reserved_execution_bytes: 13L,
    peak_retention_bytes: 7L,
  })
  assert_eq(token.transfer, 7L)
  assert_eq(quantity_usage(ledger), quantities)
  grow_execution_reservation_capacity(ledger, token, 7L, 13L).unwrap()
  assert_eq(ledger_usage(ledger), grown)
  for (r, e) in [(3L, 13L), (7L, 12L), (-1L, 13L)] {
    assert_true(
      grow_execution_reservation_capacity(ledger, token, r, e)
      is Err(InvalidCharge),
    )
    assert_eq(ledger_usage(ledger), grown)
  }
  assert_true(
    grow_execution_reservation_capacity(ledger, token, 11L, 13L)
    is Err(RetentionLimit),
  )
  assert_true(
    grow_execution_reservation_capacity(ledger, token, 7L, 21L)
    is Err(ExecutionLimit),
  )
  assert_eq(ledger_usage(ledger), grown)
  mark_cleanup_pending(ledger, token).unwrap()
  assert_true(
    grow_execution_reservation_capacity(ledger, token, 8L, 14L)
    is Err(InvalidCharge),
  )
  settle_reservation(ledger, token).unwrap()
  assert_eq(ledger_usage(ledger).attempts, 1)
  assert_eq(ledger_usage(ledger).transferred_bytes, 2L)
}

///|
test "native response growth cannot mutate a reservation closed by original current" {
  let ledger = create_ledger(test_limits()).unwrap()
  let token = reserve_attempt(ledger, 0L, 4L, 5L).unwrap()
  let armed = Ref(true)
  ledger.imported_child = Some({
    nonce: 1L,
    admit: _ => 0,
    current: _ => {
      if armed.val {
        armed.val = false
        settle_reservation(ledger, token).unwrap()
      }
      0
    },
    limit: (_, _) => 0L,
    capacity: (_, _) => 0L,
    report: (_, _) => 0,
    stop: _ => 0,
    fixed_capacities: false,
    working: None,
    current_window: None,
    acquire_window: None,
    acquiring_window: false,
    ledger: Some(ledger),
    stopping: false,
    unavailable: false,
  })
  assert_true(
    grow_execution_reservation_capacity(ledger, token, 7L, 13L)
    is Err(ClosedReservation),
  )
  assert_eq(ledger_usage(ledger).reserved_retention_bytes, 0L)
  assert_eq(ledger_usage(ledger).reserved_execution_bytes, 0L)
}

///|
test "execution remainder reduction preserves transfer quantities pending cleanup and spent history" {
  let ledger = create_ledger(test_limits()).unwrap()
  configure_quantities(ledger, {
    tokens: 11L,
    cost_units: 13L,
    duration_ms: 17L,
  }).unwrap()
  let reservation = reserve_attempt(
    ledger,
    9L,
    4L,
    15L,
    quantities=Some({ tokens: 3L, cost_units: 4L, duration_ms: 5L, }),
  ).unwrap()
  consume_reserved_attempt(ledger, reservation).unwrap()
  charge_transfer(ledger, reservation, 2L).unwrap()
  mark_transfer_uncertain(ledger, reservation, 2L).unwrap()
  let holding = retain_allocation(ledger, reservation, 2L).unwrap()
  mark_cleanup_pending(ledger, reservation).unwrap()
  let before = ledger_usage(ledger)
  let quantities = quantity_usage(ledger)
  reduce_execution_reservation(ledger, reservation, 7L).unwrap()
  assert_eq(ledger_usage(ledger), { ..before, reserved_execution_bytes: 7L, })
  assert_eq(quantity_usage(ledger), quantities)
  assert_eq(reservation.transfer, 5L)
  assert_true(reservation_pending(reservation))
  assert_true(reservation_open(reservation))
  assert_eq(
    reservation_capacity_amounts(ledger, reservation).unwrap(),
    (2L, 7L),
  )
  let after = ledger_usage(ledger)
  reduce_execution_reservation(ledger, reservation, 7L).unwrap()
  assert_eq(ledger_usage(ledger), after)
  assert_true(
    reduce_execution_reservation(ledger, reservation, 8L) is Err(InvalidCharge),
  )
  assert_eq(ledger_usage(ledger), after)
  reduce_execution_reservation(ledger, reservation, 0L).unwrap()
  assert_eq(ledger_usage(ledger), { ..after, reserved_execution_bytes: 0L, })
  assert_true(reservation_pending(reservation))
  assert_true(reservation_open(reservation))
  assert_eq(quantity_usage(ledger), quantities)
  settle_reservation(ledger, reservation).unwrap()
  release_allocation(ledger, holding).unwrap()
  assert_eq(ledger_usage(ledger).attempts, before.attempts)
  assert_eq(ledger_usage(ledger).transferred_bytes, 2L)
  assert_eq(ledger_usage(ledger).uncertain_transfer_bytes, 2L)
}

///|
test "execution remainder reduction rejects foreign closed invalid and unavailable originals without credit" {
  let ledger = create_ledger(test_limits()).unwrap()
  let foreign = create_ledger(test_limits()).unwrap()
  let reservation = reserve_attempt(ledger, 9L, 4L, 15L).unwrap()
  let before = ledger_usage(ledger)
  assert_true(
    reduce_execution_reservation(foreign, reservation, 7L) is Err(ForeignOwner),
  )
  for amount in [-1L, 16L] {
    assert_true(
      reduce_execution_reservation(ledger, reservation, amount)
      is Err(InvalidCharge),
    )
    assert_eq(ledger_usage(ledger), before)
  }
  ledger.imported_child = Some({
    nonce: 1L,
    admit: _ => 0,
    current: _ => -41,
    limit: (_, _) => 0L,
    capacity: (_, _) => 0L,
    report: (_, _) => 0,
    stop: _ => 0,
    fixed_capacities: false,
    working: None,
    current_window: None,
    acquire_window: None,
    acquiring_window: false,
    ledger: Some(ledger),
    stopping: false,
    unavailable: false,
  })
  assert_true(
    reduce_execution_reservation(ledger, reservation, 7L)
    is Err(ChildFundingUnavailable),
  )
  assert_eq(ledger_usage(ledger), before)
  ledger.imported_child = None
  settle_reservation(ledger, reservation).unwrap()
  let closed = ledger_usage(ledger)
  assert_true(
    reduce_execution_reservation(ledger, reservation, 0L)
    is Err(ClosedReservation),
  )
  assert_eq(ledger_usage(ledger), closed)
}

///|
test "execution remainder reduction rechecks closure after the same original current callback" {
  let ledger = create_ledger(test_limits()).unwrap()
  let reservation = reserve_attempt(ledger, 9L, 4L, 15L).unwrap()
  let armed = Ref(true)
  let calls = Ref(0)
  let closed : Ref[LedgerUsage?] = Ref(None)
  ledger.imported_child = Some({
    nonce: 1L,
    admit: _ => 0,
    current: _ => {
      calls.val += 1
      if armed.val {
        armed.val = false
        settle_reservation(ledger, reservation).unwrap()
        closed.val = Some(ledger_usage(ledger))
      }
      0
    },
    limit: (_, _) => 0L,
    capacity: (_, _) => 0L,
    report: (_, _) => 0,
    stop: _ => 0,
    fixed_capacities: false,
    working: None,
    current_window: None,
    acquire_window: None,
    acquiring_window: false,
    ledger: Some(ledger),
    stopping: false,
    unavailable: false,
  })
  assert_true(
    reduce_execution_reservation(ledger, reservation, 7L)
    is Err(ClosedReservation),
  )
  assert_eq(ledger_usage(ledger), closed.val.unwrap())
  assert_eq(calls.val, 2)
}

///|
test "execution remainder reduction cannot return a running imported fixed Host allocation" {
  let ledger = create_ledger(test_limits()).unwrap()
  let capacity = imported_child_seed_capacity(ledger, -1, 15L)
  let calls = Ref(0)
  ledger.imported_child = Some({
    nonce: 1L,
    admit: _ => 0,
    current: _ => {
      calls.val += 1
      0
    },
    limit: (_, _) => 0L,
    capacity: (_, _) => 0L,
    report: (_, _) => 0,
    stop: _ => 0,
    fixed_capacities: true,
    working: None,
    current_window: None,
    acquire_window: None,
    acquiring_window: false,
    ledger: Some(ledger),
    stopping: false,
    unavailable: false,
  })
  let before = ledger_usage(ledger)
  assert_true(
    reduce_execution_reservation(ledger, capacity.reservation, 0L)
    is Err(ChildFundingUnavailable),
  )
  assert_eq(ledger_usage(ledger), before)
  assert_eq(calls.val, 1)
}

///|
test "an import reserves a group if backed and falls back to exact under contention" {
  let ledger = create_ledger({ ..test_limits(), execution_bytes: 1000L, }).unwrap()
  let first = reserve_attempt(ledger, 0L, 0L, 20L).unwrap()
  let other = reserve_attempt(ledger, 0L, 0L, 50L).unwrap()
  assert_eq(
    grow_execution_reservation_capacity_with_spare(ledger, first, 0L, 30L, 400L),
    Ok(400L),
  )
  assert_eq(ledger_usage(ledger).reserved_execution_bytes, 480L)
  // Another task spends the uncovered half while the first stays funded.
  grow_execution_reservation_capacity(ledger, other, 0L, 530L).unwrap()
  assert_eq(ledger_usage(ledger).reserved_execution_bytes, 960L)
  assert_eq(
    grow_execution_reservation_capacity_with_spare(
      ledger, first, 0L, 469L, 200L,
    ),
    Ok(0L),
  )
  assert_eq(ledger_usage(ledger).reserved_execution_bytes, 999L)
  assert_eq(
    grow_execution_reservation_capacity_with_spare(
      ledger, first, 0L, 471L, 200L,
    ),
    Err(ExecutionLimit),
  )
  assert_eq(ledger_usage(ledger).reserved_execution_bytes, 999L)
  assert_eq(
    grow_execution_reservation_capacity_with_spare(
      ledger, first, 0L, 470L, 200L,
    ),
    Ok(0L),
  )
  assert_eq(ledger_usage(ledger).reserved_execution_bytes, 1000L)
  settle_reservation(ledger, first).unwrap()
  settle_reservation(ledger, other).unwrap()
  assert_eq(ledger_usage(ledger).reserved_execution_bytes, 0L)
}

///|
test "returning an import group's unused bytes leaves paid rows and other tasks" {
  let ledger = create_ledger({ ..test_limits(), execution_bytes: 1000L, }).unwrap()
  let first = reserve_attempt(ledger, 4L, 0L, 20L).unwrap()
  let other = reserve_attempt(ledger, 0L, 0L, 60L).unwrap()
  assert_eq(
    grow_execution_reservation_capacity_with_spare(ledger, first, 0L, 21L, 255L),
    Ok(255L),
  )
  charge_transfer(ledger, first, 4L).unwrap()
  return_unused_execution_reservation_spare(ledger, first, 230L).unwrap()
  assert_eq(reservation_capacity_amounts(ledger, first), Ok((0L, 46L)))
  assert_eq(reservation_capacity_amounts(ledger, other), Ok((0L, 60L)))
  assert_eq(ledger_usage(ledger).reserved_execution_bytes, 106L)
  assert_eq(ledger_usage(ledger).transferred_bytes, 4L)
  assert_eq(
    return_unused_execution_reservation_spare(ledger, first, 47L),
    Err(InvalidCharge),
  )
  settle_reservation(ledger, first).unwrap()
  settle_reservation(ledger, other).unwrap()
  assert_eq(ledger_usage(ledger).reserved_execution_bytes, 0L)
}

///|
test "optional row funding cannot request another original backing window" {
  let ledger = create_ledger({ ..test_limits(), execution_bytes: 1000L, }).unwrap()
  let token = reserve_attempt(ledger, 0L, 0L, 20L).unwrap()
  let requested = Ref(0)
  ledger.imported_child = Some({
    nonce: 1L,
    admit: _ => 0,
    current: _ => 0,
    limit: (_, _) => 0L,
    capacity: (_, _) => 0L,
    report: (_, _) => 0,
    stop: _ => 0,
    fixed_capacities: false,
    working: None,
    current_window: Some(Ref(70L)),
    acquire_window: Some((_, _) => {
      requested.val += 1
      Err(ChildFundingUnavailable)
    }),
    acquiring_window: false,
    ledger: Some(ledger),
    stopping: false,
    unavailable: false,
  })
  // The logical cap has ample optional space; the original physical window
  // only funds the exact row and must see no speculative request.
  assert_eq(
    grow_execution_reservation_capacity_with_spare(ledger, token, 0L, 30L, 80L),
    Ok(0L),
  )
  assert_eq(requested.val, 0)
  assert_eq(ledger_usage(ledger).reserved_execution_bytes, 30L)
  settle_reservation(ledger, token).unwrap()
}
