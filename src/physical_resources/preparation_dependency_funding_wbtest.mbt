///|
test "three dependent stages add only retained bytes and share a single execution peak" {
  let (access, input, admission, body, ledger, frame, retirement, holder) = backed_prepared_operation_fixture()
  reserve_prepared_run_native_work_capacity(admission, body, ledger, 6L, 2L).unwrap()
  let before = ledger_usage(ledger)
  let values = prepared_run_native_dependency_funding(admission, body, ledger).unwrap()
  let whole = prepared_run_native_dependency_funding(admission, body, ledger).unwrap()
  let effect = preparation_dependency_funding(holder, body)
  let quotes = [
    (1L, 7L, 8L, (7L, 15L)),
    (2L, 9L, 11L, (9L, 20L)),
    (3L, 5L, 8L, (12L, 20L)),
  ]
  for index, (retained, execution, scratch, expected) in quotes {
    // Each entrance uses its actual original borrower. Alternate both
    // operations across the same owner, as successive Model stages do.
    let entrances = [values, whole, effect]
    entrances[index].reserve(retained, execution).unwrap()
    entrances[(index + 1) % 3].reserve(0L, scratch).unwrap()
    assert_eq(preparation_body_borrow_reserved_extents(holder), Ok(expected))
  }
  let full = ledger_usage(ledger)
  assert_eq(full.live_reservations, before.live_reservations)
  assert_eq(full.attempts, before.attempts)
  assert_eq(full.transferred_bytes, before.transferred_bytes)
  assert_true(values.reserve(0L, 9L) is Err(Resource(ExecutionLimit)))
  assert_true(effect.reserve(1L, 0L) is Err(Resource(RetentionLimit)))
  assert_eq(ledger_usage(ledger), full)
  let foreign = preparation_dependency_funding(holder, Ref(4))
  assert_true(foreign.reserve(0L, 0L) is Err(ForeignOriginal))
  let current = frame.origin.current
  frame.origin.current = _ => 1
  assert_true(whole.reserve(0L, 1L) is Err(Resource(_)))
  assert_eq(ledger_usage(ledger), full)
  frame.origin.current = current
  assert_false(retire_transferred_preparation(retirement).unwrap())
  assert_true(values.reserve(0L, 0L) is Err(Retired))
  assert_false(return_preparation_body_borrow(holder).unwrap())
  release_prepared_run_holder(admission).unwrap() |> ignore
  assert_true(retire_transferred_preparation(retirement).unwrap())
  report_imported_child_ledger(frame).unwrap()
  retire_backed_execution_live_child_after_owner_ack(access, input).unwrap()
  assert_eq(ledger_usage(ledger).live_reservations, 0)
}
