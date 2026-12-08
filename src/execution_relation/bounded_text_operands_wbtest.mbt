///|
test "mixed supplied JOIN Text operands preserve full row values" {
  let text = "x".repeat(128)
  let (_, execution, _) = bounded_join_fixture(
    left_rows="[{\"id\":\"" + text + "\",\"v\":10}]",
    right_rows="[{\"id\":\"" + text + "\",\"v\":20}]",
    key_type="string",
    supplied_right=true,
  )
  let output = finish_bounded_join_test(execution).unwrap()
  assert_eq(completed_row_count(output), 1)
  assert_eq(
    completed_output_row_wire(output, 0, 4096, 100, 10).unwrap(),
    "{\"k\":\"" + text + "\",\"l\":10,\"r\":20}",
  )
}

///|
fn reach_join_prepared_keys(execution : BoundedJoinExecution) -> Unit raise {
  for _ in 0..<30000 {
    assert_true(
      advance_bounded_join(execution, 1).unwrap() is BoundedJoinContinue(..),
    )
    if execution.state.pairs.phase is BuildIndex {
      return
    }
  }
  fail("JOIN join did not reach its prepared-key merge")
}

///|
test "JOIN Text operands recheck currentness after yield and clear on cancel" {
  for cancel in [false, true] {
    let live = Ref(true)
    let (engine, execution, reads) = bounded_join_fixture(
      left_rows="[{\"id\":\"" + "x".repeat(128) + "\",\"v\":10}]",
      right_rows="[{\"id\":\"" + "x".repeat(128) + "\",\"v\":20}]",
      key_type="string",
      left_current=Some(() => live.val),
    )
    reach_join_prepared_keys(execution)
    let before = execution.state.control.remaining
    if cancel {
      assert_true(@bounded.request_cancel(engine))
    } else {
      live.val = false
    }
    let poll = advance_bounded_join(execution, 2).unwrap()
    assert_true(
      if cancel {
        poll is BoundedJoinStopped(_, ..)
      } else {
        poll is BoundedJoinFailed(InvalidExecution, ..)
      },
    )
    assert_eq(execution.state.control.remaining, before)
    assert_true(execution.state.rows.val is None)
    assert_true(cleanup_bounded_join(execution).unwrap())
    assert_eq(execution.state.workspace.live, 0)
    assert_true(producer_read_available(reads[1]))
  }
}

///|
test "supplied JOIN Text operands preserve callback revocation and cancel cleanup after yield" {
  for cancel in [false, true] {
    let live = Ref(true)
    let calls = Ref(0)
    let text = "x".repeat(128)
    let (engine, execution, _) = bounded_join_fixture(
      left_rows="[{\"id\":\"" + text + "\",\"v\":10}]",
      right_rows="[{\"id\":\"" + text + "\",\"v\":20}]",
      key_type="string",
      supplied_right=true,
      right_current=Some(() => {
        calls.val += 1
        live.val
      }),
    )
    reach_join_prepared_keys(execution)
    let checked = calls.val
    assert_true(
      advance_bounded_join(execution, 1).unwrap() is BoundedJoinContinue(..),
    )
    assert_true(calls.val > checked)
    let before = execution.state.control.remaining
    if cancel {
      assert_true(@bounded.request_cancel(engine))
    } else {
      live.val = false
    }
    let poll = advance_bounded_join(execution, 1).unwrap()
    assert_true(
      if cancel {
        poll is BoundedJoinStopped(_, ..)
      } else {
        poll is BoundedJoinFailed(InvalidExecution, ..)
      },
    )
    assert_eq(execution.state.control.remaining, before)
    assert_true(cleanup_bounded_join(execution).unwrap())
    assert_eq(execution.state.workspace.live, 0)
  }
}

///|
test "bounded JOIN Text composite keys preserve exact tuples and work at every quantum" {
  let totals = []
  for quantum in [1, 2, 64] {
    let (_, execution, inputs) = bounded_join_fixture(
      left_rows="[{\"id\":\"resource-a\",\"v\":\"version-1\"},{\"id\":\"resource-a\",\"v\":\"version-2\"},{\"id\":\"resource-b\",\"v\":\"version-1\"}]",
      right_rows="[{\"id\":\"resource-a\",\"v\":\"version-2\"},{\"id\":\"resource-b\",\"v\":\"version-1\"}]",
      key_type="string",
      value_type="string",
      join_keys="[{\"left\":\"id\",\"right\":\"id\"},{\"left\":\"v\",\"right\":\"v\"}]",
    )
    let output = finish_bounded_join_test(execution, quantum~).unwrap()
    assert_eq(completed_row_count(output), 2)
    for
      (row, resource, version) in [
        (0, "resource-a", "version-2"),
        (1, "resource-b", "version-1"),
      ] {
      assert_true(
        completed_cell(output, row, 0) is Some(Text(value)) && value == resource,
      )
      assert_true(
        completed_cell(output, row, 1) is Some(Text(value)) && value == version,
      )
      assert_true(
        completed_cell(output, row, 2) is Some(Text(value)) && value == version,
      )
    }
    totals.push(execution.state.control.remaining)
    assert_true(cleanup_bounded_join(execution).unwrap())
    assert_eq(execution.state.workspace.live, 0)
    assert_true(inputs.all(producer_read_available))
  }
  assert_eq(totals[0], totals[1])
  assert_eq(totals[1], totals[2])
}

///|
test "JOIN Text cleanup stops an active index sorter before releasing the source" {
  let prefix = "x".repeat(128)
  let (engine, execution, inputs) = bounded_join_fixture(
    left_rows="[{\"id\":\"" + prefix + "a\",\"v\":10}]",
    right_rows="[{\"id\":\"" +
      prefix +
      "a\",\"v\":20},{\"id\":\"" +
      prefix +
      "b\",\"v\":21}]",
    key_type="string",
  )
  reach_join_prepared_keys(execution)
  assert_true(execution.state.pairs.phase is BuildIndex)
  guard execution.state.pairs.sorter is Some(sorter) else {
    fail("comparison must belong to the live index sort")
  }
  let before = execution.state.control.remaining
  assert_true(@bounded.request_cancel(engine))
  assert_true(
    advance_bounded_join(execution, 1).unwrap() is BoundedJoinStopped(_, ..),
  )
  assert_eq(execution.state.control.remaining, before)
  // Dropping borrowed Text DATA does not acknowledge physical ownership: the
  // exact source stays anchored until cleanup revokes and stops the child.
  assert_true(cleanup_bounded_join(execution).unwrap())
  assert_true(bounded_index_sort_stopped(sorter))
  assert_true(execution.state.pairs.right_keys is None)
  assert_eq(execution.state.workspace.live, 0)
  assert_true(inputs.all(producer_read_available))
}
