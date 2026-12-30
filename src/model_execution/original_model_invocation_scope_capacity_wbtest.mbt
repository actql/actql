///|
test "pre-Entry scope backing preserves original sibling funding and refuses one byte short" {
  let rows = prepared_capacity_test_rows()
  let parent_limit = 536870912L
  let retained = 400000L
  let working = 4500000L
  for
    (one_byte_short, execution_short) in [
      (false, false),
      (true, false),
      (false, true),
    ] {
    let base = prepared_capacity_test_limits(parent_limit)
    let limits = {
      ..base,
      ledger: { ..base.ledger, execution_bytes: parent_limit, },
    }
    let startup = original_startup_test_grant(rows, limits, None)
    let active = original_startup_test_start(rows, startup, limits, None).unwrap()
    let ledger = startup.ledger
    let prior = @resources.ledger_usage(ledger)
    let sibling = @resources.reserve_capacity(
      ledger,
      parent_limit -
      prior.reserved_retention_bytes -
      retained +
      (if one_byte_short { 1L } else { 0L }),
      parent_limit -
      prior.reserved_execution_bytes -
      working +
      (if execution_short { 1L } else { 0L }),
    ).unwrap()
    let before = @resources.ledger_usage(ledger)
    let result = reserve_original_model_invocation_scope(
      active.state,
      retained,
      working,
    )
    if one_byte_short || execution_short {
      if one_byte_short {
        assert_true(result is Err(Ledger(@resources.RetentionLimit)))
      } else {
        assert_true(result is Err(Ledger(@resources.ExecutionLimit)))
      }
      assert_eq(@resources.ledger_usage(ledger), before)
      assert_true(active.state.invocation_scope_capacity is None)
    } else {
      result.unwrap()
      let funded = @resources.ledger_usage(ledger)
      assert_eq(funded.reserved_retention_bytes, parent_limit)
      assert_eq(funded.reserved_execution_bytes, parent_limit)
      assert_true(
        reserve_original_model_invocation_scope(active.state, retained, working)
        is Err(RequestIdentity),
      )
    }
    assert_eq(@resources.ledger_usage(ledger).attempts, 0)
    assert_true(request_model_cancel(active))
    advance_model_execution(active, 1).unwrap() |> ignore
    assert_true(cleanup_model_execution(active).unwrap())
    assert_true(active.state.invocation_scope_capacity is None)
    assert_eq(@resources.ledger_usage(ledger).live_reservations, 1)
    @resources.settle_capacity(ledger, sibling).unwrap()
    assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  }
}
