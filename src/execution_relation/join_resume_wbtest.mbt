///|
test "JOIN refuses a lost side on resume" {
  for left in [true, false] {
    let live = Ref(true)
    let (_, execution, _) = bounded_join_fixture(
      left_current=Some(() => !left || live.val),
      right_current=Some(() => left || live.val),
      reserve=Some(_ => Ok(())),
    )
    for _ in 0..<10000 {
      if execution.state.pairs.phase is SearchRight {
        break
      }
      assert_true(
        advance_bounded_join(execution, 1).unwrap() is BoundedJoinContinue(..),
      )
    }
    assert_true(execution.state.pairs.phase is SearchRight)
    live.val = false
    assert_true(
      advance_bounded_join(execution, 512).unwrap()
      is BoundedJoinFailed(InvalidExecution, ..),
    )
    assert_true(execution.state.rows.val is None)
    assert_true(cleanup_bounded_join(execution).unwrap())
    assert_eq(execution.state.workspace.growth.unwrap().slots, 0)
    assert_eq(execution.state.workspace.live, 0)
  }
}

///|
test "JOIN drops a read when funding revokes the original" {
  let live = Ref(true)
  let armed = Ref(false)
  let (_, execution, _) = bounded_join_fixture(
    right_current=Some(() => live.val),
    reserve=Some(_ => {
      if armed.val {
        live.val = false
      }
      Ok(())
    }),
  )
  let growth = execution.state.workspace.growth.unwrap()
  armed.val = true
  growth.funded = 0L
  assert_true(
    finish_bounded_join_test(execution, quantum=4096) is Err(InvalidExecution),
  )
  assert_false(live.val)
  assert_true(execution.state.rows.val is None)
  assert_true(cleanup_bounded_join(execution).unwrap())
  assert_eq(execution.state.workspace.live, 0)
  assert_eq(execution.state.workspace.growth.unwrap().slots, 0)
}

///|
test "JOIN cannot yield after reference authorization revokes its other input" {
  let live = Ref(true)
  let armed = Ref(false)
  let (_, execution, _) = bounded_join_fixture(
    left_rows=join_input_text_row(),
    right_rows=join_input_text_row(),
    key_type="string",
    right_current=Some(() => live.val),
  )
  reach_join_input_text(execution)
  let value = issued_resource_value(
    select_checked_contract(
      "{\"type\":\"resource_ref\",\"nullable\":false,\"resource_kind\":\"mail/message\"}",
    ),
    "sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd",
    Ref(true),
    on_authorize=() => if armed.val { live.val = false },
  )
  let frames = execution.state.input_scan.frames
  frames[frames.length() - 1] = ScanValue(value.value, 2)
  armed.val = true
  assert_true(
    advance_bounded_join(execution, 1).unwrap()
    is BoundedJoinFailed(InvalidExecution, ..),
  )
  assert_false(live.val)
  assert_true(execution.state.rows.val is None)
  assert_true(cleanup_bounded_join(execution).unwrap())
  assert_eq(execution.state.workspace.live, 0)
}
