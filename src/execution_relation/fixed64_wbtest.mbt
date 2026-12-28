///|
test "fixed terms read once and retain the original JOIN debits" {
  let orders : Array[ColumnOrder] = [
    { column: 0, descending: false, nulls_first: false, },
  ]
  for
    value in [
      Null,
      Number(1.0),
      Boolean(true),
      capture(@admitted.signed64_value(2L)),
    ] {
    for units in 0..<7 {
      let budget : ControlBudget = { remaining: units, max_frames: 0, }
      let reads = Ref(0)
      let cursor = initial_numeric_sort_test_comparison()
      let result = bounded_row_comparison_step_with(
        cursor,
        orders,
        budget,
        (_, _) => {
          reads.val += 1
          Some(value)
        },
        0,
        1,
        1,
        join_pair_debits=true,
      )
      assert_eq(reads.val, 2)
      if units < 5 {
        assert_true(result is Err(Limit))
        assert_eq(budget.remaining, 0)
      } else {
        assert_true(result is Ok(Some(0)))
        assert_eq(budget.remaining, units - 5)
        assert_eq(cursor.phase, -1)
      }
    }
  }
}

///|
test "a fixed term never borrows the next key across a resume" {
  let orders : Array[ColumnOrder] = [
    { column: 0, descending: false, nulls_first: false, },
    { column: 1, descending: false, nulls_first: false, },
  ]
  let cursor = initial_numeric_sort_test_comparison()
  let budget : ControlBudget = { remaining: 10, max_frames: 0, }
  let live = Ref(true)
  let read : (Int32, Int32) -> Value? = (_, _) => {
    if live.val {
      Some(Boolean(false))
    } else {
      None
    }
  }
  assert_true(
    bounded_row_comparison_step_with(
      cursor,
      orders,
      budget,
      read,
      0,
      1,
      2,
      join_pair_debits=true,
    )
    is Ok(None),
  )
  assert_eq(budget.remaining, 6)
  live.val = false
  assert_true(
    bounded_row_comparison_step_with(
      cursor,
      orders,
      budget,
      read,
      0,
      1,
      2,
      join_pair_debits=true,
    )
    is Err(InvalidInput),
  )
  assert_eq(budget.remaining, 6)
}

///|
test "JOIN rechecks the original before the next numeric probe" {
  for revoke_left in [true, false] {
    let live = Ref(true)
    let (_, execution, _) = bounded_join_fixture(
      left_current=Some(() => !revoke_left || live.val),
      right_current=Some(() => revoke_left || live.val),
    )
    let state = execution.state
    let mut reached = false
    for _ in 0..<10000 {
      if state.phase is BeginPair && state.pairs.phase is SearchRight {
        reached = true
        break
      }
      assert_true(
        advance_bounded_join(execution, 1).unwrap() is BoundedJoinContinue(..),
      )
    }
    assert_true(reached)
    live.val = false
    let before = state.control.remaining
    assert_true(
      advance_bounded_join(execution, 1).unwrap()
      is BoundedJoinFailed(InvalidExecution, ..),
    )
    assert_eq(state.control.remaining, before)
    assert_true(state.rows.val is None)
    assert_true(cleanup_bounded_join(execution).unwrap())
    assert_eq(state.workspace.live, 0)
  }
}
