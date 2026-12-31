///|
fn physical_acquisition_test_owner(
  release_confirmed : () -> Bool,
) -> DuckDBAcquisitionPhysical[Unit, Unit, Unit] {
  let ledger = @resources.create_ledger({
    planning_work: 10,
    attempts: 10,
    holdings: 10,
    transfer_bytes: 10L,
    retained_bytes: 10L,
    execution_bytes: 10L,
  }).unwrap()
  let reservation = @resources.reserve_attempt(ledger, 0L, 5L, 8L).unwrap()
  @resources.consume_reserved_attempt(ledger, reservation).unwrap()
  {
    ledger,
    reservation,
    retained_bytes: 5L,
    cleanup_execution_bytes: 3L,
    release_confirmed,
    detail: (),
    settled: false,
    closed: false,
    holding: None,
    capture: None,
    source: None,
    observation: None,
    dag: None,
  }
}

///|
test "DuckDB cancelled acquisition keeps the original reservation until settlement and release ACK" {
  let acknowledged = Ref(true)
  let checks = Ref(0)
  let physical = physical_acquisition_test_owner(() => {
    checks.val += 1
    acknowledged.val
  })
  let foreign_ledger = @resources.create_ledger(
    @resources.ledger_limits(physical.ledger),
  ).unwrap()
  let foreign = { ..physical, ledger: foreign_ledger, }
  let before = @resources.ledger_usage(physical.ledger)
  let foreign_settlement = try {
    foreign.settle(true)
    Ok(())
  } catch {
    issue => Err(issue)
  }
  assert_true(foreign_settlement is Err(Physical(ForeignOwner)))
  assert_eq(@resources.ledger_usage(physical.ledger), before)
  assert_eq(@resources.ledger_usage(foreign_ledger).live_reservations, 0)
  physical.settle(false)
  physical.close()
  physical.refresh()
  assert_true(@resources.reservation_pending(physical.reservation))
  assert_eq(
    @resources.ledger_usage(physical.ledger).reserved_execution_bytes,
    8L,
  )
  assert_eq(checks.val, 0)
  acknowledged.val = false
  physical.settle(true)
  assert_true(@resources.reservation_pending(physical.reservation))
  let waiting = @resources.ledger_usage(physical.ledger)
  assert_eq(waiting.live_reservations, 1)
  assert_eq(waiting.reserved_retention_bytes, 5L)
  assert_eq(waiting.reserved_execution_bytes, 0L)
  acknowledged.val = true
  physical.refresh()
  let released = @resources.ledger_usage(physical.ledger)
  assert_eq(released.live_reservations, 0)
  assert_eq(released.reserved_retention_bytes, 0L)
  assert_eq(released.attempts, 1)
  physical.close()
  physical.refresh()
  assert_eq(@resources.ledger_usage(physical.ledger), released)
}

///|
test "DuckDB settled acquisition returns its holding only after the issuer closes and the original ACK arrives" {
  let acknowledged = Ref(false)
  let physical = physical_acquisition_test_owner(() => acknowledged.val)
  physical.settle(true)
  assert_eq(
    @resources.ledger_usage(physical.ledger).reserved_execution_bytes,
    3L,
  )
  let holding = @resources.retain_allocation(
    physical.ledger,
    physical.reservation,
    physical.retained_bytes,
  ).unwrap()
  physical.holding = Some(holding)
  @resources.settle_reservation(physical.ledger, physical.reservation).unwrap()
  acknowledged.val = true
  physical.refresh()
  assert_eq(@resources.ledger_usage(physical.ledger).held_bytes, 5L)
  acknowledged.val = false
  physical.close()
  physical.refresh()
  assert_eq(@resources.ledger_usage(physical.ledger).held_bytes, 5L)
  acknowledged.val = true
  physical.refresh()
  let released = @resources.ledger_usage(physical.ledger)
  assert_eq(released.held_bytes, 0L)
  assert_eq(released.holdings, 0)
  physical.settle(true)
  physical.refresh()
  assert_eq(@resources.ledger_usage(physical.ledger), released)
}
