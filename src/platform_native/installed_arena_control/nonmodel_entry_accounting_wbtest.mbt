///|
test "nonmodel pristine precondition refuses unrelated original reservation and pending attempt" {
  let ledger = @resources.create_ledger({
    planning_work: 1,
    attempts: 1,
    holdings: 1,
    transfer_bytes: 8L,
    retained_bytes: 32L,
    execution_bytes: 32L,
  }).unwrap()
  assert_true(nonmodel_entry_pristine(ledger))
  let bytes = @resources.reserve_capacity(ledger, 1L, 1L).unwrap()
  assert_false(nonmodel_entry_pristine(ledger))
  @resources.settle_capacity(ledger, bytes).unwrap()
  assert_true(nonmodel_entry_pristine(ledger))
  let attempt = @resources.reserve_attempt(ledger, 1L, 1L, 1L).unwrap()
  assert_false(nonmodel_entry_pristine(ledger))
  @resources.settle_reservation(ledger, attempt).unwrap()
  assert_true(nonmodel_entry_pristine(ledger))
  assert_eq(@resources.ledger_usage(ledger).attempts, 0)
  assert_eq(@resources.ledger_usage(ledger).transferred_bytes, 0L)
}
