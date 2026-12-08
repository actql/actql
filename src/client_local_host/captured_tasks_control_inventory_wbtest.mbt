///|
test "captured guard constructors have a separate fixed original control quote" {
  // One current closure carries four borrowed originals and no payload.
  assert_eq(captured_local_tasks_control_units.record_headers, 1L)
  assert_eq(captured_local_tasks_control_units.reference_slots, 4L)
  assert_eq(captured_local_tasks_control_units.scalar_words, 0L)
  assert_eq(captured_local_tasks_control_units.owned_utf16_units, 0L)
  assert_eq(captured_local_tasks_control_units.owned_wire_bytes, 0L)
  let quote = captured_local_tasks_control_capacity().unwrap()
  assert_eq(@execution.execution_capacity_retained_bytes(quote), 48L)
  assert_eq(@execution.execution_capacity_execution_bytes(quote), 48L)
  // Existing per-output JS cleanup is a different owner and unchanged.
  assert_eq(client_local_cleanup_retained_bytes(), 584L)
  let limits = captured_tasks_requirements(captured_tasks_prepared()).unwrap()
  assert_eq(limits.maximum_limits().retained_bytes, 200000000L)
  assert_eq(limits.maximum_limits().execution_bytes, 536870912L)
  for missing in ["retained", "execution"] {
    let ledger = @resources.create_ledger({
      planning_work: 0,
      attempts: 0,
      holdings: 0,
      transfer_bytes: 0L,
      retained_bytes: if missing == "retained" {
        47L
      } else {
        48L
      },
      execution_bytes: if missing == "execution" {
        47L
      } else {
        48L
      },
    }).unwrap()
    assert_true(@resources.reserve_capacity(ledger, 48L, 48L) is Err(_))
    let usage = @resources.ledger_usage(ledger)
    assert_eq(usage.attempts, 0)
    assert_eq(usage.reserved_retention_bytes, 0L)
    assert_eq(usage.reserved_execution_bytes, 0L)
  }
}

///|
test "captured currentness guard retains the same funded original until cleanup" {
  let value = captured_tasks_fixture(simultaneous=true)
  assert_true(
    @resources.capacity_reservation_matches(
      value.controls_ledger,
      value.controls,
      48L,
      48L,
    ),
  )
  let checks = Ref(0)
  let execution = execute_captured_local_tasks_guarded(
    value.setup,
    value.capture,
    value.requirements,
    64,
    100000,
    () => {
      checks.val += 1
      true
    },
  ).unwrap()
  assert_true(checks.val > 0)
  assert_eq(execution.rows().unwrap(), ["{\"id\":2}"])
  assert_true(execution.close())
  assert_true(@resources.capacity_reservation_open(value.controls))
  captured_tasks_close_source(value)
  assert_false(@resources.capacity_reservation_open(value.controls))
}
