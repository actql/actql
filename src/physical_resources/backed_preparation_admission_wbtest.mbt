///|
// Actual portable Resource/capacity/adoption/lease ownership. These existing
// nominal region ports and after-owner-ACK calls are explicit physical stand-
// ins, not a real VM, Native context, Source, Run or ordinary funding claim.
test "backed Request preparation transfers same child and two holders without Node or Host retirement" {
  let (parent, access, projection, input) = backed_original_child_fixture()
  let before = ledger_usage(parent)
  let initial = prepare_backed_preparation_admission(projection, input).unwrap()
  let frame = backed_preparation_original_frame(initial, input).unwrap()
  let ledger = start_backed_preparation_admission(initial, input).unwrap()
  assert_true(physical_equal(frame.ledger.unwrap(), ledger))
  assert_eq(
    backed_preparation_limits(initial, input).unwrap(),
    backed_test_limits(),
  )
  let capacity : PreparationCapacity[Ref[Int32], Ref[Int32]] = reserve_preparation_capacity_inventory(
    ledger,
    input,
    6L,
    4L,
    max_borrowers=4,
  ).unwrap()
  let body = Ref(4)
  complete_preparation_capacity(capacity, input, body, 4L, 0L).unwrap()
  let (run, same, retirement, run_holder) = adopt_backed_preparation_admission(
    initial, input, capacity, body,
  ).unwrap()
  assert_true(physical_equal(ledger, same))
  assert_true(physical_equal(run.child, frame))
  check_backed_prepared_run_admission(run, body, same).unwrap()
  assert_true(
    adopt_backed_preparation_admission(initial, input, capacity, body)
    is Err(AlreadyConsumed),
  )
  assert_true(
    cleanup_backed_preparation_admission(initial) is Err(AlreadyConsumed),
  )
  assert_true(release_backed_preparation_holder(run) is Err(Unavailable))
  assert_false(retire_transferred_preparation(retirement).unwrap())
  assert_false(return_preparation_body_borrow(run_holder).unwrap())
  assert_eq(ledger_usage(ledger).reserved_retention_bytes, 4L)
  assert_true(release_backed_preparation_holder(run).unwrap())
  assert_true(retire_transferred_preparation(retirement).unwrap())
  assert_true(cleanup_backed_prepared_run_admission(run) is Err(Unavailable))
  assert_false(run.cleaned)
  assert_true(projection.access is Some(_))
  report_imported_child_ledger(frame).unwrap()
  retire_backed_execution_live_child_after_owner_ack(access, input).unwrap()
  cleanup_backed_prepared_run_admission(run).unwrap()
  cleanup_backed_prepared_run_admission(run).unwrap()
  assert_eq(ledger_usage(parent), before)
}

///|
test "backed Request preparation rejects copied foreign and stopped originals before holder escape" {
  let (_, access, projection, input) = backed_original_child_fixture()
  assert_true(
    prepare_backed_preparation_admission({ ..projection, }, input)
    is Err(ForeignOriginal),
  )
  assert_true(
    prepare_backed_preparation_admission(projection, Ref(3))
    is Err(ForeignOriginal),
  )
  let initial = prepare_backed_preparation_admission(projection, input).unwrap()
  assert_true(
    prepare_backed_preparation_admission(projection, input)
    is Err(AlreadyConsumed),
  )
  assert_true(
    check_backed_preparation_input({ ..initial, }, input)
    is Err(ForeignOriginal),
  )
  let frame = backed_preparation_original_frame(initial, input).unwrap()
  let ledger = start_backed_preparation_admission(initial, input).unwrap()
  assert_true(
    start_backed_preparation_admission(initial, input) is Err(AlreadyConsumed),
  )
  let capacity : PreparationCapacity[Ref[Int32], Ref[Int32]] = reserve_preparation_capacity_inventory(
    ledger,
    input,
    6L,
    4L,
    max_borrowers=4,
  ).unwrap()
  let body = Ref(4)
  complete_preparation_capacity(capacity, input, body, 4L, 0L).unwrap()
  let before = preparation_capacity_accounting(capacity)
  assert_true(
    adopt_backed_preparation_admission(initial, Ref(3), capacity, body)
    is Err(ForeignOriginal),
  )
  assert_true(
    adopt_backed_preparation_admission(initial, input, capacity, Ref(4))
    is Err(ForeignOriginal),
  )
  assert_eq(preparation_capacity_accounting(capacity), before)
  stop_backed_execution_live_child(access, input).unwrap()
  assert_true(
    adopt_backed_preparation_admission(initial, input, capacity, body) is Err(_),
  )
  assert_eq(capacity.borrowers, 0)
  assert_true(capacity.phase == Ready)
  assert_false(initial.transferred)
  assert_true(retire_preparation_capacity(capacity).unwrap())
  report_imported_child_ledger(frame).unwrap()
  retire_backed_execution_live_child_after_owner_ack(access, input).unwrap()
  cleanup_backed_preparation_admission(initial).unwrap()
}

///|
test "backed Request failed constructor retains same input capacity and physical cleanup until real return" {
  let (parent, access, projection, input) = backed_original_child_fixture()
  let before = ledger_usage(parent)
  let initial = prepare_backed_preparation_admission(projection, input).unwrap()
  let frame = backed_preparation_original_frame(initial, input).unwrap()
  let ledger = start_backed_preparation_admission(initial, input).unwrap()
  let capacity : PreparationCapacity[Ref[Int32], Unit] = reserve_preparation_capacity_inventory(
    ledger,
    input,
    6L,
    4L,
    max_borrowers=4,
  ).unwrap()
  let original = Ref(4)
  let construction_input = reserve_preparation_construction_input(
    capacity, input, original, 6L, 4L,
  ).unwrap()
  assert_false(
    abort_preparation_capacity_after_cleanup(capacity, input).unwrap(),
  )
  assert_true(cleanup_backed_preparation_admission(initial) is Err(Unavailable))
  assert_true(
    preparation_body_borrow_value(construction_input) is Some(value) &&
    physical_equal(value, original),
  )
  assert_eq(ledger_usage(ledger).reserved_retention_bytes, 6L)
  assert_true(return_preparation_body_borrow(construction_input).unwrap())
  assert_true(preparation_capacity_reservation_retired(capacity))
  assert_true(cleanup_backed_preparation_admission(initial) is Err(Unavailable))
  report_imported_child_ledger(frame).unwrap()
  retire_backed_execution_live_child_after_owner_ack(access, input).unwrap()
  cleanup_backed_preparation_admission(initial).unwrap()
  assert_true(initial.initial.cleanup_phase is InputAliasRetired)
  assert_eq(ledger_usage(parent), before)
}

///|
fn backed_prepared_operation_fixture() -> (
  BackedExecutionLiveAccess[Ref[Int32], Ref[Int32], Ref[Int32]],
  Ref[Int32],
  PreparedRunAdmission[Ref[Int32]],
  Ref[Int32],
  Ledger,
  ImportedChildLedger,
  PreparationRetirement,
  PreparationBodyBorrow[Ref[Int32]],
) {
  let (_, access, projection, input) = backed_original_child_fixture()
  let initial = prepare_backed_preparation_admission(projection, input).unwrap()
  let frame = backed_preparation_original_frame(initial, input).unwrap()
  let ledger = start_backed_preparation_admission(initial, input).unwrap()
  let capacity : PreparationCapacity[Ref[Int32], Ref[Int32]] = reserve_preparation_capacity_inventory(
    ledger,
    input,
    6L,
    4L,
    max_borrowers=4,
  ).unwrap()
  let body = Ref(4)
  complete_preparation_capacity(capacity, input, body, 4L, 0L).unwrap()
  let (admission, _, retirement, holder) = adopt_backed_preparation_admission(
    initial, input, capacity, body,
  ).unwrap()
  (
    access,
    input,
    backed_prepared_run_admission(admission),
    body,
    ledger,
    frame,
    retirement,
    holder,
  )
}

///|
test "Native Work constructor grows the same preparation reservation without a second token or refund" {
  let (access, input, admission, body, ledger, frame, retirement, holder) = backed_prepared_operation_fixture()
  let current = frame.origin.current
  let calls = Ref(0)
  frame.origin.current = nonce => {
    calls.val += 1
    current(nonce)
  }
  assert_eq(prepared_run_native_capacity(admission, body, ledger), Ok((4L, 0L)))
  assert_eq(calls.val, 0)
  let before = ledger_usage(ledger)
  reserve_prepared_run_native_work_capacity(admission, body, ledger, 6L, 2L).unwrap()
  assert_eq(calls.val, 1)
  assert_eq(prepared_run_native_capacity(admission, body, ledger), Ok((6L, 2L)))
  assert_eq(calls.val, 1)
  assert_eq(ledger_usage(ledger).live_reservations, before.live_reservations)
  assert_eq(ledger_usage(ledger).attempts, before.attempts)
  assert_eq(ledger_usage(ledger).reserved_retention_bytes, 6L)
  assert_eq(ledger_usage(ledger).reserved_execution_bytes, 2L)
  let grown = ledger_usage(ledger)
  reserve_prepared_run_native_work_capacity(admission, body, ledger, 6L, 2L).unwrap()
  assert_eq(ledger_usage(ledger), grown)
  assert_true(
    reserve_prepared_run_native_work_capacity(admission, Ref(4), ledger, 8L, 4L)
    is Err(_),
  )
  let foreign = create_ledger(ledger_limits(ledger)).unwrap()
  assert_true(
    reserve_prepared_run_native_work_capacity(admission, body, foreign, 8L, 4L)
    is Err(_),
  )
  let extra = reserve_capacity(ledger, 0L, 0L).unwrap()
  let coheld = ledger_usage(ledger)
  assert_true(
    reserve_prepared_run_native_work_capacity(admission, body, ledger, 8L, 4L)
    is Err(Unavailable),
  )
  assert_eq(ledger_usage(ledger), coheld)
  settle_capacity(ledger, extra).unwrap()
  frame.origin.current = current
  assert_false(retire_transferred_preparation(retirement).unwrap())
  assert_true(
    reserve_prepared_run_native_work_capacity(admission, body, ledger, 8L, 4L)
    is Err(_),
  )
  assert_false(return_preparation_body_borrow(holder).unwrap())
  release_prepared_run_holder(admission).unwrap() |> ignore
  assert_true(retire_transferred_preparation(retirement).unwrap())
  report_imported_child_ledger(frame).unwrap()
  retire_backed_execution_live_child_after_owner_ack(access, input).unwrap()
  cleanup_prepared_run_admission(admission).unwrap()
}

///|
test "Native Work preflight grows backing without a logical debit before the Journal resize" {
  let (_, _, admission, body, ledger, frame, _, _) = backed_prepared_operation_fixture()
  let window = Ref(5L)
  let entered = Ref(false)
  let acquires = Ref(0)
  let current = frame.origin.current
  let currents = Ref(0)
  frame.origin.current = nonce => {
    currents.val += 1
    current(nonce)
  }
  frame.origin.current_window = Some(window)
  frame.origin.acquire_window = Some((retained, execution) => {
    if !entered.val {
      return Err(ChildFundingUnavailable)
    }
    acquires.val += 1
    window.val = retained + execution
    Ok(())
  })
  let before = ledger_usage(ledger)
  let serial = ledger.next_capacity_serial
  // Original Journal entry cannot acquire beyond the current window while
  // the physical business Read is not entered.
  assert_true(
    reserve_prepared_run_native_work_capacity(admission, body, ledger, 6L, 2L)
    is Err(Resource(ChildFundingUnavailable)),
  )
  assert_eq(ledger_usage(ledger), before)
  currents.val = 0
  entered.val = true
  prepare_prepared_run_native_work_backing(admission, body, ledger, 6L, 2L).unwrap()
  assert_eq(window.val, 8L)
  assert_eq(acquires.val, 1)
  // One original current before acquisition; one required post-acquire fence.
  assert_eq(currents.val, 2)
  assert_eq(ledger_usage(ledger), before)
  assert_eq(ledger.next_capacity_serial, serial)
  assert_eq(prepared_run_native_capacity(admission, body, ledger), Ok((4L, 0L)))
  entered.val = false
  currents.val = 0
  prepare_prepared_run_native_work_backing(admission, body, ledger, 6L, 2L).unwrap()
  assert_eq(currents.val, 1)
  assert_eq(acquires.val, 1)
  assert_eq(ledger_usage(ledger), before)
  reserve_prepared_run_native_work_capacity(admission, body, ledger, 6L, 2L).unwrap()
  assert_eq(acquires.val, 1)
  assert_eq(prepared_run_native_capacity(admission, body, ledger), Ok((6L, 2L)))
  let grown = ledger_usage(ledger)
  assert_eq(grown.reserved_retention_bytes, 6L)
  assert_eq(grown.reserved_execution_bytes, 2L)
  assert_eq(grown.live_reservations, before.live_reservations)
  assert_eq(grown.attempts, before.attempts)
  assert_eq(grown.planning_work, before.planning_work)
  assert_eq(ledger.next_capacity_serial, serial)
  reserve_prepared_run_native_work_capacity(admission, body, ledger, 6L, 2L).unwrap()
  assert_eq(ledger_usage(ledger), grown)
}

///|
test "Native Work backing preflight preserves exact limits original identity and isolation" {
  let (_, _, admission, body, ledger, frame, _, _) = backed_prepared_operation_fixture()
  let window = Ref(5L)
  let calls = Ref(0)
  frame.origin.current_window = Some(window)
  frame.origin.acquire_window = Some((retained, execution) => {
    calls.val += 1
    window.val = retained + execution
    Ok(())
  })
  let before = ledger_usage(ledger)
  // The original fixture admits exactly 12 retained and 20 execution bytes.
  assert_true(
    prepare_prepared_run_native_work_backing(admission, body, ledger, 13L, 20L)
    is Err(Resource(RetentionLimit)),
  )
  assert_true(
    prepare_prepared_run_native_work_backing(admission, body, ledger, 12L, 21L)
    is Err(Resource(ExecutionLimit)),
  )
  assert_true(
    prepare_prepared_run_native_work_backing(admission, body, ledger, 3L, 0L)
    is Err(Unavailable),
  )
  assert_true(
    prepare_prepared_run_native_work_backing(
      admission,
      Ref(4),
      ledger,
      12L,
      20L,
    )
    is Err(ForeignOriginal),
  )
  let foreign = create_ledger(ledger_limits(ledger)).unwrap()
  assert_true(
    prepare_prepared_run_native_work_backing(admission, body, foreign, 12L, 20L)
    is Err(ForeignOriginal),
  )
  assert_eq(calls.val, 0)
  assert_eq(ledger_usage(ledger), before)
  let sibling = reserve_capacity(ledger, 0L, 0L).unwrap()
  let coheld = ledger_usage(ledger)
  assert_true(
    prepare_prepared_run_native_work_backing(admission, body, ledger, 12L, 20L)
    is Err(Unavailable),
  )
  assert_eq(calls.val, 0)
  assert_eq(ledger_usage(ledger), coheld)
  settle_capacity(ledger, sibling).unwrap()
  prepare_prepared_run_native_work_backing(admission, body, ledger, 12L, 20L).unwrap()
  assert_eq(calls.val, 1)
  assert_eq(window.val, 32L)
  assert_eq(ledger_usage(ledger), before)
  assert_eq(prepared_run_native_capacity(admission, body, ledger), Ok((4L, 0L)))
}

///|
test "Native Work backing preflight fences reentry and keeps acquired backing on current loss" {
  let (_, _, admission, body, ledger, frame, _, _) = backed_prepared_operation_fixture()
  let window = Ref(5L)
  let stopped = Ref(false)
  let current = frame.origin.current
  frame.origin.current = nonce => if stopped.val { 1 } else { current(nonce) }
  frame.origin.current_window = Some(window)
  let reentry = Ref(0)
  frame.origin.acquire_window = Some((retained, execution) => {
    if prepare_prepared_run_native_work_backing(admission, body, ledger, 6L, 2L)
      is Err(Unavailable) {
      reentry.val += 1
    }
    if reserve_prepared_run_native_work_capacity(
        admission, body, ledger, 6L, 2L,
      )
      is Err(Unavailable) {
      reentry.val += 1
    }
    window.val = retained + execution
    stopped.val = true
    Ok(())
  })
  let before = ledger_usage(ledger)
  assert_true(
    prepare_prepared_run_native_work_backing(admission, body, ledger, 6L, 2L)
    is Err(Resource(ClosedReservation)),
  )
  assert_eq(reentry.val, 2)
  assert_eq(window.val, 8L)
  assert_eq(ledger_usage(ledger), before)
  assert_eq(prepared_run_native_capacity(admission, body, ledger), Ok((4L, 0L)))
  assert_true(
    prepare_prepared_run_native_work_backing(admission, body, ledger, 6L, 2L)
    is Err(Resource(ClosedReservation)),
  )
}

///|
test "Native Work backing preflight rejects custody changed by original current" {
  let (_, _, admission, body, ledger, frame, _, _) = backed_prepared_operation_fixture()
  // Adoption returns a different constructor borrower. This check must return
  // the SAME borrower selected by the prepared admission, not that sibling.
  let holder = match admission {
    BackedPreparedRun(original) => original.holder.unwrap()
    NodePreparedRun(_) => fail("expected original backed admission")
  }
  let window = Ref(5L)
  frame.origin.current_window = Some(window)
  frame.origin.acquire_window = Some((retained, execution) => {
    window.val = retained + execution
    Ok(())
  })
  let before = ledger_usage(ledger)
  let current = frame.origin.current
  let returned = Ref(false)
  frame.origin.current = nonce => {
    if !returned.val {
      returned.val = true
      return_preparation_body_borrow(holder).unwrap() |> ignore
    }
    current(nonce)
  }
  assert_true(
    prepare_prepared_run_native_work_backing(admission, body, ledger, 6L, 2L)
    is Err(Unavailable),
  )
  assert_eq(window.val, 8L)
  assert_eq(ledger_usage(ledger), before)
  assert_true(preparation_body_borrow_value(holder) is None)
}

///|
test "Native Work backing preflight rejects a new zero-byte sibling from original current" {
  let (_, _, admission, body, ledger, frame, _, _) = backed_prepared_operation_fixture()
  let window = Ref(5L)
  frame.origin.current_window = Some(window)
  frame.origin.acquire_window = Some((retained, execution) => {
    window.val = retained + execution
    Ok(())
  })
  let before = ledger_usage(ledger)
  let current = frame.origin.current
  let sibling : Ref[CapacityReservation?] = Ref(None)
  frame.origin.current = nonce => {
    frame.origin.current = current
    sibling.val = Some(reserve_capacity(ledger, 0L, 0L).unwrap())
    current(nonce)
  }
  assert_true(
    prepare_prepared_run_native_work_backing(admission, body, ledger, 6L, 2L)
    is Err(Unavailable),
  )
  assert_eq(window.val, 8L)
  assert_eq(
    ledger_usage(ledger).live_reservations,
    before.live_reservations + 1,
  )
  assert_eq(
    ledger_usage(ledger).reserved_retention_bytes,
    before.reserved_retention_bytes,
  )
  assert_eq(
    ledger_usage(ledger).reserved_execution_bytes,
    before.reserved_execution_bytes,
  )
  settle_capacity(ledger, sibling.val.unwrap()).unwrap()
  assert_eq(ledger_usage(ledger), before)
}

///|
test "backed prepared operation retains same control and constructor until actual retirement" {
  let (access, input, admission, body, ledger, frame, retirement, holder) = backed_prepared_operation_fixture()
  let (control, backing) = reserve_prepared_run_operation(
    admission,
    body,
    ledger,
    () => (Ok(()) : Result[Unit, Unit]),
    None,
    1L,
    1L,
    false,
    0L,
    2L,
    2L,
  ).unwrap()
  guard backing.unwrap() is Construction(construction) else {
    fail("constructor must retain its original byte reservation")
  }
  let before = ledger_usage(ledger)
  assert_eq(before.reserved_retention_bytes, 7L)
  begin_prepared_run_operation_construction(
    admission,
    body,
    ledger,
    () => (Ok(()) : Result[Unit, Unit]),
    Construction(construction),
    3L,
  ).unwrap()
  assert_eq(ledger_usage(ledger).reserved_execution_bytes, 4L)
  let remaining_execution = complete_prepared_run_operation_construction(
    admission,
    body,
    ledger,
    () => (Ok(()) : Result[Unit, Unit]),
    Construction(construction),
  ).unwrap()
  assert_eq(remaining_execution, 2L)
  // Completion returns only the original scratch, not the retained output.
  assert_eq(ledger_usage(ledger).reserved_retention_bytes, 7L)
  assert_eq(ledger_usage(ledger).reserved_execution_bytes, 3L)
  settle_capacity(ledger, construction).unwrap()
  assert_eq(ledger_usage(ledger).reserved_retention_bytes, 5L)
  settle_capacity(ledger, control).unwrap()
  assert_false(retire_transferred_preparation(retirement).unwrap())
  return_preparation_body_borrow(holder).unwrap() |> ignore
  release_prepared_run_holder(admission).unwrap() |> ignore
  assert_true(retire_transferred_preparation(retirement).unwrap())
  assert_true(cleanup_prepared_run_admission(admission) is Err(Unavailable))
  report_imported_child_ledger(frame).unwrap()
  retire_backed_execution_live_child_after_owner_ack(access, input).unwrap()
  cleanup_prepared_run_admission(admission).unwrap()
}

///|
test "backed prepared operation preserves original consumer refusal and post-consumer current fence" {
  let (access, input, admission, body, ledger, _, _, _) = backed_prepared_operation_fixture()
  let before = ledger_usage(ledger)
  assert_true(
    reserve_prepared_run_operation(
      admission,
      body,
      ledger,
      () => Err("original-consumer"),
      None,
      1L,
      1L,
      false,
      0L,
      2L,
      2L,
    )
    is Err(Original("original-consumer")),
  )
  assert_eq(ledger_usage(ledger), before)
  assert_true(
    reserve_prepared_run_operation(
      admission,
      body,
      ledger,
      () => {
        stop_backed_execution_live_child(access, input).unwrap()
        (Ok(()) : Result[Unit, Unit])
      },
      None,
      1L,
      1L,
      false,
      0L,
      2L,
      2L,
    )
    is Err(Admission(_)),
  )
  assert_eq(ledger_usage(ledger), before)
  // Stopping that physical original is not ACK and cannot dispose its holders.
  assert_true(cleanup_prepared_run_admission(admission) is Err(Unavailable))
}

///|
test "original prepared response projection refuses foreign and closed physical tokens without returning other bytes" {
  let (access, input, admission, body, ledger, frame, retirement, holder) = backed_prepared_operation_fixture()
  let (control, backing) = reserve_prepared_run_operation(
    admission,
    body,
    ledger,
    () => (Ok(()) : Result[Unit, Unit]),
    None,
    1L,
    1L,
    true,
    2L,
    2L,
    6L,
  ).unwrap()
  guard backing.unwrap() is Physical(reservation) else {
    fail("Expected original physical reservation")
  }
  consume_reserved_attempt(ledger, reservation).unwrap()
  charge_transfer(ledger, reservation, 1L).unwrap()
  let before = ledger_usage(ledger)
  // A different supplied Ledger cannot replace the admitted original.
  let foreign = create_ledger(backed_test_limits()).unwrap()
  assert_true(
    complete_prepared_run_operation_response_projection(
      admission,
      body,
      foreign,
      () => (Ok(()) : Result[Unit, Unit]),
      Physical(reservation),
    )
    is Err(_),
  )
  assert_eq(ledger_usage(ledger), before)
  let foreign_token = reserve_attempt(foreign, 1L, 1L, 2L).unwrap()
  let foreign_before = ledger_usage(foreign)
  assert_true(
    complete_prepared_run_operation_response_projection(
      admission,
      body,
      ledger,
      () => (Ok(()) : Result[Unit, Unit]),
      Physical(foreign_token),
    )
    is Err(Control(ForeignOwner)),
  )
  assert_eq(ledger_usage(ledger), before)
  assert_eq(ledger_usage(foreign), foreign_before)
  settle_reservation(foreign, foreign_token).unwrap()
  complete_prepared_run_operation_response_projection(
    admission,
    body,
    ledger,
    () => (Ok(()) : Result[Unit, Unit]),
    Physical(reservation),
  ).unwrap()
  assert_eq(ledger_usage(ledger), {
    ..before,
    reserved_execution_bytes: before.reserved_execution_bytes - 4L,
  })
  settle_reservation(ledger, reservation).unwrap()
  let settled = ledger_usage(ledger)
  assert_true(
    complete_prepared_run_operation_response_projection(
      admission,
      body,
      ledger,
      () => (Ok(()) : Result[Unit, Unit]),
      Physical(reservation),
    )
    is Err(Control(ClosedReservation)),
  )
  assert_eq(ledger_usage(ledger), settled)
  settle_capacity(ledger, control).unwrap()
  assert_false(retire_transferred_preparation(retirement).unwrap())
  return_preparation_body_borrow(holder).unwrap() |> ignore
  release_prepared_run_holder(admission).unwrap() |> ignore
  assert_true(retire_transferred_preparation(retirement).unwrap())
  assert_true(cleanup_prepared_run_admission(admission) is Err(Unavailable))
  report_imported_child_ledger(frame).unwrap()
  retire_backed_execution_live_child_after_owner_ack(access, input).unwrap()
  cleanup_prepared_run_admission(admission).unwrap()
}

///|
test "initialized Native Request preserves the original started frame and one Host take" {
  let (parent, access, projection, input) = backed_original_child_fixture()
  let before = ledger_usage(parent)
  let initial = prepare_backed_initialization_admission(projection, input).unwrap()
  assert_true(
    prepare_initialized_backed_preparation_admission(initial, input)
    is Err(Unavailable),
  )
  let ledger = start_backed_initialization_admission(initial).unwrap()
  let frame = backed_initialization_original_frame(initial, input).unwrap()
  assert_true(
    prepare_initialized_backed_preparation_admission({ ..initial, }, input)
    is Err(ForeignOriginal),
  )
  assert_true(
    prepare_initialized_backed_preparation_admission(initial, Ref(3))
    is Err(ForeignOriginal),
  )
  let request = prepare_initialized_backed_preparation_admission(initial, input).unwrap()
  assert_true(
    prepare_initialized_backed_preparation_admission(initial, input)
    is Err(AlreadyConsumed),
  )
  assert_true(
    take_backed_initialization_admission(initial, input) is Err(AlreadyConsumed),
  )
  let original = start_backed_preparation_admission(request, input).unwrap()
  assert_true(physical_equal(original, ledger))
  assert_true(
    physical_equal(
      backed_preparation_original_frame(request, input).unwrap(),
      frame,
    ),
  )
  assert_true(
    start_backed_preparation_admission(request, input) is Err(AlreadyConsumed),
  )
  let body : PreparationCapacity[Ref[Int32], Unit] = reserve_preparation_capacity_inventory(
    original,
    input,
    3L,
    2L,
    max_borrowers=4,
  ).unwrap()
  abort_preparation_capacity_after_cleanup(body, input).unwrap() |> ignore
  assert_true(cleanup_backed_preparation_admission(request) is Err(Unavailable))
  report_imported_child_ledger(frame).unwrap()
  retire_backed_execution_live_child_after_owner_ack(access, input).unwrap()
  cleanup_backed_preparation_admission(request).unwrap()
  assert_eq(ledger_usage(parent), before)
}

///|
test "initialized Native Request rejects an already installed Source bootstrap" {
  let (parent, access, projection, input) = backed_original_child_fixture()
  let before_parent = ledger_usage(parent)
  let initial = prepare_backed_initialization_admission(projection, input).unwrap()
  let ledger = start_backed_initialization_admission(initial).unwrap()
  let bootstrap = reserve_capacity(ledger, 3L, 2L).unwrap()
  begin_original_ledger_inventory(ledger, bootstrap, 1, 0, 0).unwrap() |> ignore
  let before = ledger_usage(ledger)
  assert_true(
    prepare_initialized_backed_preparation_admission(initial, input)
    is Err(Unavailable),
  )
  assert_eq(ledger_usage(ledger), before)
  // Its original Source/Native take remains intact; refusing the Request
  // cannot spend that other purpose or remove its bootstrap/history.
  assert_true(
    physical_equal(
      take_backed_initialization_admission(initial, input).unwrap(),
      ledger,
    ),
  )
  let frame = backed_initialization_original_frame(initial, input).unwrap()
  assert_true(finish_original_ledger_inventory(ledger, true).unwrap())
  assert_true(
    cleanup_backed_initialization_admission(initial) is Err(Unavailable),
  )
  report_imported_child_ledger(frame).unwrap()
  retire_backed_execution_live_child_after_owner_ack(access, input).unwrap()
  cleanup_backed_initialization_admission(initial).unwrap()
  assert_eq(ledger_usage(parent), before_parent)
}

///|
test "Native publication growth preserves the same body while its original children coexist" {
  let (access, input, admission, body, ledger, frame, retirement, holder) = backed_prepared_operation_fixture()
  reserve_prepared_run_native_work_capacity(admission, body, ledger, 6L, 2L).unwrap()
  let child = reserve_capacity(ledger, 0L, 0L).unwrap()
  let before = ledger_usage(ledger)
  let original_current = frame.origin.current
  let calls = Ref(0)
  frame.origin.current = nonce => {
    calls.val += 1
    original_current(nonce)
  }
  grow_prepared_run_native_work_capacity(admission, body, ledger, 6L, 4L).unwrap()
  assert_eq(calls.val, 1)
  let after = ledger_usage(ledger)
  assert_eq(after.live_reservations, before.live_reservations)
  assert_eq(after.attempts, before.attempts)
  assert_eq(after.reserved_attempts, before.reserved_attempts)
  assert_eq(after.transferred_bytes, before.transferred_bytes)
  assert_eq(after.reserved_retention_bytes, 6L)
  assert_eq(after.reserved_execution_bytes, 4L)
  assert_true(
    grow_prepared_run_native_work_capacity(admission, Ref(4), ledger, 6L, 4L)
    is Err(_),
  )
  let foreign = create_ledger(ledger_limits(ledger)).unwrap()
  assert_true(
    grow_prepared_run_native_work_capacity(admission, body, foreign, 6L, 4L)
    is Err(_),
  )
  assert_eq(calls.val, 1)
  assert_eq(ledger_usage(ledger), after)
  // A larger absolute quote must fail before any part of the increase
  // becomes available. The existing reservation stays with this owner.
  assert_true(
    grow_prepared_run_native_work_capacity(admission, body, ledger, 13L, 20L)
    is Err(Resource(RetentionLimit)),
  )
  assert_true(
    grow_prepared_run_native_work_capacity(admission, body, ledger, 12L, 21L)
    is Err(Resource(ExecutionLimit)),
  )
  assert_eq(ledger_usage(ledger), after)
  settle_capacity(ledger, child).unwrap()
  frame.origin.current = original_current
  assert_false(retire_transferred_preparation(retirement).unwrap())
  assert_true(
    grow_prepared_run_native_work_capacity(admission, body, ledger, 6L, 4L)
    is Err(_),
  )
  assert_false(return_preparation_body_borrow(holder).unwrap())
  release_prepared_run_holder(admission).unwrap() |> ignore
  assert_true(retire_transferred_preparation(retirement).unwrap())
  report_imported_child_ledger(frame).unwrap()
  retire_backed_execution_live_child_after_owner_ack(access, input).unwrap()
  cleanup_prepared_run_admission(admission).unwrap()
}
