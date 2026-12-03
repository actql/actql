///|
// Private port stand-ins only; production has no public callback factory.
// No physical child, actual VM, channel, FD or parent reservation is created.
fn imported_child_fixture(
  admit_code~ : Int32 = 0,
  host_bytes~ : Int64 = 4L,
  execution_bytes~ : Int64 = 32L,
  report_code~ : Int32 = 0,
  observe_current~ : () -> Unit = () => (),
) -> (
  ImportedChildLedger,
  Ref[Int32],
  Ref[Int32],
  Ref[Int32],
  Array[LedgerUsage],
) {
  let current = Ref(0)
  let admits = Ref(0)
  let reports = Ref(0)
  let observations : Array[LedgerUsage] = []
  let value = prepare_imported_child_port(
    7L,
    nonce => {
      if nonce != 7L {
        return -1
      }
      admits.val += 1
      admit_code
    },
    nonce => {
      if nonce != 7L {
        return -1
      }
      observe_current()
      current.val
    },
    (nonce, ordinal) => {
      if nonce != 7L {
        return -1L
      }
      match ordinal {
        0 => 10L
        1 => 3L
        2 => 4L
        3 => 20L
        4 => 16L
        5 => execution_bytes
        _ => -1L
      }
    },
    (nonce, ordinal) => {
      if nonce != 7L {
        return -1L
      }
      if ordinal == 0 {
        8L
      } else {
        host_bytes
      }
    },
    (nonce, usage) => {
      if nonce != 7L {
        return -1
      }
      reports.val += 1
      observations.push(usage)
      report_code
    },
    nonce => {
      if nonce != 7L {
        return -1
      }
      0
    },
  ).unwrap()
  (value, current, admits, reports, observations)
}

///|
test "imported child ledger seeds existing VM Host capacity without another attempt" {
  let (value, _, admits, reports, observations) = imported_child_fixture()
  start_imported_child_ledger(value).unwrap()
  let (ledger, wasm, host) = take_imported_child_ledger(value).unwrap()
  assert_eq(admits.val, 1)
  assert_eq(shared_capacity_usage(wasm).capacity, 8L)
  assert_eq(shared_capacity_usage(wasm).allocated, 0L)
  assert_false(shared_capacity_usage(wasm).closing)
  assert_eq(shared_capacity_usage(host).capacity, 4L)
  assert_eq(ledger_usage(ledger).attempts, 0)
  assert_eq(ledger_usage(ledger).reserved_execution_bytes, 12L)
  assert_eq(ledger.next_capacity_serial, Some(-3))
  let read = reserve_capacity(ledger, 2L, 3L).unwrap()
  assert_eq(read.reservation.serial, -3)
  assert_eq(ledger_usage(ledger).attempts, 0)
  report_imported_child_ledger(value).unwrap()
  assert_eq(reports.val, 1)
  assert_eq(observations[0], ledger_usage(ledger))
  assert_eq(observations[0].reserved_execution_bytes, 15L)
}

///|
test "imported VM capacity projection requires the same taken original and current lifetime" {
  let (value, current, _, _, _) = imported_child_fixture()
  start_imported_child_ledger(value).unwrap()
  let ledger = value.ledger.unwrap()
  let vm = value.wasm_capacity.unwrap()
  assert_true(
    require_imported_child_vm_capacity(value, ledger, vm) is Err(Unavailable),
  )
  let (taken, capacity, host) = take_imported_child_ledger(value).unwrap()
  let before = ledger_usage(taken)
  require_imported_child_vm_capacity(value, taken, capacity).unwrap()
  let copied = { ..value, }
  let copied_ledger = { ..taken, }
  let copied_capacity = { ..capacity, }
  assert_true(
    require_imported_child_vm_capacity(copied, taken, capacity)
    is Err(ForeignOriginal),
  )
  assert_true(
    require_imported_child_vm_capacity(value, copied_ledger, capacity)
    is Err(ForeignOriginal),
  )
  assert_true(
    require_imported_child_vm_capacity(value, taken, copied_capacity)
    is Err(ForeignOriginal),
  )
  assert_true(
    require_imported_child_vm_capacity(value, taken, host)
    is Err(ForeignOriginal),
  )
  assert_eq(ledger_usage(taken), before)
  let wire = allocate_shared_capacity(capacity, 2L).unwrap()
  current.val = 1
  assert_true(
    require_imported_child_vm_capacity(value, taken, capacity)
    is Err(Resource(ClosedReservation)),
  )
  retire_shared_capacity(wire).unwrap()
  release_shared_capacity(wire).unwrap()
  assert_eq(ledger_usage(taken), before)
  let (unknown, unknown_current, _, _, _) = imported_child_fixture()
  start_imported_child_ledger(unknown).unwrap()
  let (root, wasm, _) = take_imported_child_ledger(unknown).unwrap()
  unknown_current.val = -41
  assert_true(
    require_imported_child_vm_capacity(unknown, root, wasm)
    is Err(Resource(ChildFundingUnavailable)),
  )
  unknown_current.val = 0
  assert_true(
    require_imported_child_vm_capacity(unknown, root, wasm)
    is Err(Resource(ChildFundingUnavailable)),
  )
}

///|
test "imported child ledger original admission and take reject copies and reissue" {
  let (value, _, admits, _, _) = imported_child_fixture()
  let copied = { ..value, }
  assert_true(start_imported_child_ledger(copied) is Err(ForeignOriginal))
  start_imported_child_ledger(value).unwrap()
  assert_true(start_imported_child_ledger(value) is Err(AlreadyConsumed))
  let (ledger, _, _) = take_imported_child_ledger(value).unwrap()
  assert_true(take_imported_child_ledger(value) is Err(AlreadyConsumed))
  let copied_ledger = { ..ledger, }
  assert_true(charge_planning(copied_ledger, 1) is Err(ForeignOwner))
  assert_true(reserve_capacity(copied_ledger, 0L, 0L) is Err(ForeignOwner))
  assert_eq(admits.val, 1)
  assert_eq(ledger_usage(ledger).planning_work, 0)
}

///|
test "imported child ledger Unknown admission keeps the same partial without retry" {
  let (value, _, admits, _, _) = imported_child_fixture(admit_code=-41)
  assert_true(start_imported_child_ledger(value) is Err(Unknown))
  assert_true(value.attempted && value.ledger is None)
  assert_true(
    value.original is Some(original) && physical_equal(original, value),
  )
  assert_true(start_imported_child_ledger(value) is Err(AlreadyConsumed))
  assert_true(take_imported_child_ledger(value) is Err(Unavailable))
  assert_eq(admits.val, 1)
}

///|
test "imported child ledger rejects missing Host overlarge capacities and foreign lifetime" {
  let (missing, _, missing_calls, _, _) = imported_child_fixture(host_bytes=-1L)
  assert_true(start_imported_child_ledger(missing) is Err(Unavailable))
  assert_true(missing.ledger is None && missing.wasm_capacity is None)
  assert_true(start_imported_child_ledger(missing) is Err(AlreadyConsumed))
  assert_eq(missing_calls.val, 1)
  let (unknown, _, _, _, _) = imported_child_fixture(host_bytes=-41L)
  assert_true(start_imported_child_ledger(unknown) is Err(Unknown))
  assert_true(unknown.ledger is None)
  let (short, _, _, _, _) = imported_child_fixture(execution_bytes=11L)
  assert_true(start_imported_child_ledger(short) is Err(InvalidOriginal))
  let (foreign, current, _, _, _) = imported_child_fixture()
  start_imported_child_ledger(foreign).unwrap()
  current.val = -41
  assert_true(
    take_imported_child_ledger(foreign)
    is Err(Resource(ChildFundingUnavailable)),
  )
  current.val = 0
  // Restoring visible currentness cannot erase an uncertain original import.
  assert_true(
    take_imported_child_ledger(foreign)
    is Err(Resource(ChildFundingUnavailable)),
  )
}

///|
test "shared allocation observes the imported owner once before each mutation" {
  let calls = Ref(0)
  let (value, current, _, _, _) = imported_child_fixture(observe_current=() => {
    calls.val += 1
  })
  start_imported_child_ledger(value).unwrap()
  let (_, capacity, _) = take_imported_child_ledger(value).unwrap()
  calls.val = 0
  let allocation = allocate_shared_capacity(capacity, 2L).unwrap()
  assert_eq(calls.val, 1)
  grow_unborrowed_shared_allocation(capacity, allocation, 2L, 3L).unwrap()
  assert_eq(calls.val, 2)
  let borrow = borrow_shared_capacity(capacity, allocation).unwrap()
  assert_eq(calls.val, 3)
  assert_eq(shared_capacity_usage(capacity).allocated, 3L)
  assert_eq(shared_allocation_usage(allocation).bytes, 3L)
  assert_eq(shared_allocation_usage(allocation).readers, 1)
  return_shared_capacity(borrow).unwrap()

  current.val = -41
  assert_true(
    allocate_shared_capacity(capacity, 1L) is Err(ChildFundingUnavailable),
  )
  current.val = 0
  assert_true(
    borrow_shared_capacity(capacity, allocation) is Err(ChildFundingUnavailable),
  )
  assert_eq(
    grow_unborrowed_shared_allocation(capacity, allocation, 3L, 4L),
    Err(ChildFundingUnavailable),
  )
  assert_eq(shared_capacity_usage(capacity).allocated, 3L)
  assert_eq(shared_allocation_usage(allocation).bytes, 3L)
  assert_eq(shared_allocation_usage(allocation).readers, 0)
}

///|
test "shared allocation refuses mutation after current closes the original owner" {
  for operation in ["allocate", "borrow", "grow"] {
    let close : Ref[SharedCapacity?] = Ref(None)
    let (value, _, _, _, _) = imported_child_fixture(observe_current=() => {
      if close.val is Some(capacity) {
        close.val = None
        close_shared_capacity(capacity).unwrap()
      }
    })
    start_imported_child_ledger(value).unwrap()
    let (_, capacity, _) = take_imported_child_ledger(value).unwrap()
    let allocation = allocate_shared_capacity(capacity, 2L).unwrap()
    close.val = Some(capacity)
    match operation {
      "allocate" =>
        assert_true(
          allocate_shared_capacity(capacity, 1L) is Err(ClosedReservation),
        )
      "borrow" =>
        assert_true(
          borrow_shared_capacity(capacity, allocation) is Err(ClosedHolding),
        )
      _ =>
        assert_eq(
          grow_unborrowed_shared_allocation(capacity, allocation, 2L, 3L),
          Err(ClosedHolding),
        )
    }
    assert_true(shared_capacity_usage(capacity).closing)
    assert_true(reservation_pending(capacity.reservation))
    assert_eq(shared_capacity_usage(capacity).allocated, 2L)
    assert_eq(shared_allocation_usage(allocation).bytes, 2L)
    assert_eq(shared_allocation_usage(allocation).readers, 0)
    retire_shared_capacity(allocation).unwrap()
    release_shared_capacity(allocation).unwrap()
    assert_eq(shared_capacity_usage(capacity).allocated, 0L)
  }
}

///|
test "imported child ledger closing keeps cleanup and fixed physical capacity responsibility" {
  let (value, current, _, _, _) = imported_child_fixture()
  start_imported_child_ledger(value).unwrap()
  let (ledger, wasm, host) = take_imported_child_ledger(value).unwrap()
  charge_planning(ledger, 2).unwrap()
  let sent = reserve_attempt(ledger, 4L, 0L, 0L).unwrap()
  consume_reserved_attempt(ledger, sent).unwrap()
  charge_transfer(ledger, sent, 3L).unwrap()
  settle_reservation(ledger, sent).unwrap()
  let allocation = allocate_shared_capacity(wasm, 2L).unwrap()
  let borrow = borrow_shared_capacity(wasm, allocation).unwrap()
  let before = ledger_usage(ledger)
  stop_imported_child_ledger(value).unwrap()
  current.val = 1
  assert_true(reserve_capacity(ledger, 0L, 0L) is Err(ClosedReservation))
  assert_true(reserve_attempt(ledger, 0L, 0L, 0L) is Err(ClosedReservation))
  assert_true(allocate_shared_capacity(wasm, 1L) is Err(ClosedReservation))
  assert_true(
    borrow_shared_capacity(wasm, allocation) is Err(ClosedReservation),
  )
  assert_eq(
    grow_unborrowed_shared_allocation(wasm, allocation, 2L, 3L),
    Err(ClosedReservation),
  )
  assert_eq(shared_capacity_usage(wasm).allocated, 2L)
  assert_eq(shared_allocation_usage(allocation).bytes, 2L)
  assert_eq(shared_allocation_usage(allocation).readers, 1)
  retire_shared_capacity(allocation).unwrap()
  return_shared_capacity(borrow).unwrap()
  release_shared_capacity(allocation).unwrap()
  close_shared_capacity(wasm).unwrap()
  close_shared_capacity(host).unwrap()
  assert_true(settle_shared_capacity(wasm) is Err(ChildFundingUnavailable))
  assert_true(
    settle_execution_reservation(ledger, host.reservation)
    is Err(ChildFundingUnavailable),
  )
  assert_true(
    settle_completed_output_reservation(ledger, wasm.reservation, None, 0L, 0L)
    is Err(ChildFundingUnavailable),
  )
  report_imported_child_ledger(value).unwrap()
  assert_eq(ledger_usage(ledger), before)
  assert_eq(ledger_usage(ledger).planning_work, 2)
  assert_eq(ledger_usage(ledger).attempts, 1)
  assert_eq(ledger_usage(ledger).transferred_bytes, 3L)
  assert_eq(ledger_usage(ledger).reserved_execution_bytes, 12L)
}

///|
test "imported child ledger lost report retains original snapshot without another send" {
  let (value, _, _, reports, observations) = imported_child_fixture(
    report_code=-41,
  )
  start_imported_child_ledger(value).unwrap()
  let (ledger, _, _) = take_imported_child_ledger(value).unwrap()
  charge_planning(ledger, 2).unwrap()
  assert_true(report_imported_child_ledger(value) is Err(Unknown))
  assert_true(value.pending_report is Some(usage) && usage.planning_work == 2)
  charge_planning(ledger, 1).unwrap()
  assert_true(report_imported_child_ledger(value) is Err(Unknown))
  assert_eq(reports.val, 1)
  assert_eq(observations[0].planning_work, 2)
  assert_eq(ledger_usage(ledger).planning_work, 3)
  let (refused, _, _, refused_reports, _) = imported_child_fixture(
    report_code=-1,
  )
  start_imported_child_ledger(refused).unwrap()
  assert_true(report_imported_child_ledger(refused) is Err(Unavailable))
  assert_true(report_imported_child_ledger(refused) is Err(Unavailable))
  assert_eq(refused_reports.val, 1)
}
