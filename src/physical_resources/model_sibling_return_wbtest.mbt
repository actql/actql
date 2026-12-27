///|
test "a later Model holding returns only after its own ACK and keeps the completed sibling output" {
  let installation = Ref(0)
  let admission = issue_model_io_admission(installation, 2, 2).unwrap()
  let access = issue_model_io_access(admission, installation).unwrap()
  let (ledger, _, first) = model_io_test_run()
  let later = reserve_attempt(ledger, 1L, 7L, 8L).unwrap()
  let first_lease = claim_model_io_access(access, ledger, first, 0, 1).unwrap()
  let later_lease = claim_model_io_access(access, ledger, later, 1, 1).unwrap()
  consume_reserved_attempt(ledger, first).unwrap()
  consume_reserved_attempt(ledger, later).unwrap()

  let output = retain_allocation(ledger, first, 6L).unwrap()
  settle_model_io_lease_after_owner_ack(
    access, first_lease, ledger, first, 0, 1,
  ).unwrap()
  settle_model_io_lease_holding_after_owner_ack(
    access, first_lease, ledger, first, 0, 1,
  ).unwrap()
  settle_completed_output_reservation(ledger, first, Some(output), 6L, 0L).unwrap()
  let pending = retain_allocation(ledger, later, 3L).unwrap()
  let before = ledger_usage(ledger)
  assert_eq((before.attempts, before.held_bytes, before.holdings), (2, 9L, 3))
  assert_eq(model_io_admission_counts(admission, installation), Some((1, 1)))

  assert_true(
    settle_model_io_lease_holding_after_owner_ack(
      access, later_lease, ledger, later, 1, 1,
    )
    is Err(CleanupPending),
  )
  assert_eq(ledger_usage(ledger), before)
  assert_false(close_model_io_access(access).unwrap())
  settle_model_io_lease_after_owner_ack(
    access, later_lease, ledger, later, 1, 1,
  ).unwrap()
  assert_false(close_model_io_access(access).unwrap())
  assert_eq(model_io_admission_counts(admission, installation), Some((0, 1)))
  assert_true(
    settle_model_io_lease_holding_after_owner_ack(
      access, later_lease, ledger, first, 0, 1,
    )
    is Err(ForeignTicket),
  )
  assert_eq(ledger_usage(ledger), before)
  assert_true(
    holding_available(ledger, output) && holding_available(ledger, pending),
  )

  // This acknowledgement stands for the Model owner's verified return; the
  // test exercises ownership and accounting, not the provider or Store I/O.
  release_allocation(ledger, pending).unwrap()
  settle_model_io_lease_holding_after_owner_ack(
    access, later_lease, ledger, later, 1, 1,
  ).unwrap()
  settle_reservation(ledger, later).unwrap()
  assert_true(
    settle_model_io_lease_holding_after_owner_ack(
      access, later_lease, ledger, later, 1, 1,
    )
    is Err(TicketRetired),
  )
  let after = ledger_usage(ledger)
  assert_eq((after.attempts, after.held_bytes, after.holdings), (2, 6L, 1))
  assert_eq(
    after.reserved_retention_bytes,
    before.reserved_retention_bytes - 4L,
  )
  assert_eq(
    after.reserved_execution_bytes,
    before.reserved_execution_bytes - 8L,
  )
  assert_true(holding_available(ledger, output))
  assert_false(holding_available(ledger, pending))
  assert_true(close_model_io_access(access).unwrap())
  release_allocation(ledger, output).unwrap()
  assert_true(finish_original_ledger_inventory(ledger, true).unwrap())
}
