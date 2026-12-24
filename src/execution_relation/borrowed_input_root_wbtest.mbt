///|
fn borrowed_input_root_row() -> (BoundedBindingRow, Array[String]) raise {
  let (control, execution, input) = bounded_binding_rows_fixture(
    "[{\"id\":1,\"tag\":\"é\"}]",
    distinct=true,
  )
  assert_true(@bounded.request_cancel(control))
  assert_true(
    advance_bounded_binding_rows(execution, 1)
    is Ok(BoundedBindingRowsStopped(@bounded.Cancelled, ..)),
  )
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  assert_true(producer_read_available(input))
  let schema = producer_read_schema(input)
  let names = Array::makei(@schema.field_count(schema), index => {
    @schema.reference_name(@schema.field_at(schema, index).unwrap().name)
  })
  (
    { input: CompletedBindingInput(input), row: 0, width: names.length(), },
    names,
  )
}

///|
fn borrowed_input_root_growth() -> WorkspaceGrowth {
  {
    ..working_growth_fixture(_ => Ok(())),
    initial_slots: 0,
    initial_live: 0L,
    live_ceiling: 536870912L,
  }
}

///|
test "borrowed input root keeps full semantic bytes and work with paid registry storage" {
  let (row, names) = borrowed_input_root_row()
  let growth = borrowed_input_root_growth()
  let workspace = { ..row_workspace(10), growth: Some(growth), }
  let budget = { ..test_logical_budget(100L, 100L), growth: Some(growth), }
  assert_true(reserve_slots(workspace, 1))
  let root = retain_bounded_input_logical_row(budget, names, row).unwrap()
  // Canonical UTF-8 {"id":1,"tag":"é"}: full occurrence debit remains19.
  assert_eq((root.bytes, root.workspace_bytes), (19L, 0L))
  assert_eq((budget.live, budget.work), (19L, 10L))
  assert_eq(growth.logical, 0L)
  assert_eq(growth.funded, 256L)
  release_logical_root(budget, root).unwrap()
  release_slots(workspace, 1)
  assert_eq(
    (budget.live, budget.work, growth.logical, growth.slots),
    (0L, 10L, 0L, 0),
  )
  assert_eq(growth.funded, 256L)
}

///|
test "borrowed input root preserves live byte work and lifetime refusal" {
  let (row, names) = borrowed_input_root_row()
  let short = test_logical_budget(100L, 18L)
  assert_true(
    retain_bounded_input_logical_row(short, names, row) is Err(LiveValueLimit),
  )
  assert_eq((short.live, short.work), (0L, 10L))
  let work = test_logical_budget(9L, 100L)
  assert_true(retain_bounded_input_logical_row(work, names, row) is Err(_))
  assert_true(work.failed)
  let original = test_logical_budget(100L, 100L)
  let root = retain_bounded_input_logical_row(original, names, row).unwrap()
  let scope = expression_roots(original, 10)
  let lease = register_scope_root(scope, root).unwrap()
  // This read root cannot silently become a mutable uncharged object body.
  assert_true(grow_object_root(lease, 1L) is Err(InvalidRootLifetime))
  release_expression_root(lease).unwrap()
  assert_eq((original.live, original.work), (0L, 10L))
}

///|
test "stepped binding input keeps its original row through completion, stop and revocation" {
  let payload = String::make(256, 'g')
  let rows = "[{\"id\":2,\"tag\":\"" + payload + "\"}]"
  for (cancel, revoke) in [(false, false), (true, false), (false, true)] {
    let available = Ref(true)
    let (control, execution, input) = bounded_binding_rows_fixture(
      rows,
      compare_text=true,
      source_current=Some(_ => available.val),
    )
    let mut measuring = false
    for _ in 0..<4000 {
      if execution.state.input_logical is Some(row) &&
        row.measure is Some(cell) &&
        cell.text is Some((_, offset)) &&
        offset > 0 {
        measuring = true
        break
      }
      assert_true(
        advance_bounded_binding_rows(execution, 1).unwrap()
        is BoundedBindingRowsContinue(..),
      )
    }
    assert_true(measuring)
    assert_true(
      producer_read_cell(input, 0, 1) is Some(Text(value)) && value == payload,
    )
    if cancel {
      assert_true(@bounded.request_cancel(control))
      assert_true(
        advance_bounded_binding_rows(execution, 1).unwrap()
        is BoundedBindingRowsStopped(@bounded.Cancelled, ..),
      )
    } else if revoke {
      available.val = false
      assert_true(
        advance_bounded_binding_rows(execution, 1).unwrap()
        is BoundedBindingRowsFailed(InvalidExecution, ..),
      )
    } else {
      let mut checked = false
      let mut completed = false
      for _ in 0..<4000 {
        match advance_bounded_binding_rows(execution, 1).unwrap() {
          BoundedBindingRowsContinue(..) =>
            if !checked && execution.state.input_roots.get(0) is Some(lease) {
              assert_eq(
                (
                  lease.root.bytes,
                  lease.root.workspace_bytes,
                  lease.root.workspace_nodes,
                ),
                (273L, 0L, 0L),
              )
              checked = true
            }
          BoundedBindingRowsComplete(output, ..) => {
            assert_eq(completed_row_count(output), 1)
            assert_true(
              completed_cell(output, 0, 1) is Some(Text(value)) &&
              value == payload,
            )
            completed = true
            break
          }
          _ => fail("borrowed input did not complete")
        }
      }
      assert_true(checked && completed)
    }
    assert_eq(execution.accepted.val, !cancel && !revoke)
    assert_true(cleanup_bounded_binding_rows(execution).unwrap())
    assert_true(execution.state.input_logical is None)
    assert_true(execution.state.input_roots.is_empty())
    available.val = true
    assert_true(
      producer_read_cell(input, 0, 1) is Some(Text(value)) && value == payload,
    )
  }
}

///|
test "owned rows and recursive values retain calibrated backing until release" {
  let (row, names) = borrowed_input_root_row()
  let growth = borrowed_input_root_growth()
  let budget = { ..test_logical_budget(100L, 100L), growth: Some(growth), }
  let root = retain_logical_row(budget, names, row).unwrap()
  let row_bytes = estimated_row_storage_bytes(2) +
    value_storage_coefficients.integer +
    estimated_text_storage_bytes(1)
  assert_eq((root.bytes, growth.logical, growth.measured), (19L, 0L, row_bytes))
  assert_eq(growth.funded, row_bytes)
  release_logical_root(budget, root).unwrap()
  assert_eq(growth.logical, 0L)
  let recursive = retain_logical_value(budget, logical_literal("{\"x\":[1,2]}")).unwrap()
  assert_eq(recursive.workspace_bytes, 0L)
  assert_true(recursive.estimated_storage > recursive.bytes)
  assert_eq(growth.measured, recursive.estimated_storage)
  release_logical_root(budget, recursive).unwrap()
  assert_eq((budget.live, growth.measured), (0L, 0L))
}

///|
test "borrowed and zero byte roots cannot revive failed or reentered growth" {
  let (row, names) = borrowed_input_root_row()
  for failed in [true, false] {
    let growth = borrowed_input_root_growth()
    growth.failed = failed
    growth.busy = !failed
    let budget = { ..test_logical_budget(100L, 100L), growth: Some(growth), }
    assert_true(
      retain_bounded_input_logical_row(budget, names, row)
      is Err(LiveValueLimit),
    )
    assert_true(growth.failed)
    assert_eq((budget.live, growth.logical), (0L, 0L))
    let generic = { ..test_logical_budget(100L, 100L), growth: Some(growth), }
    assert_true(reserve_logical_bytes(generic, 0L) is Err(LiveValueLimit))
    assert_eq((generic.live, growth.logical), (0L, 0L))
  }
}

///|
test "revoking the input within the final binding slice prevents completion" {
  let available = Ref(true)
  let armed = Ref(false)
  let calls = Ref(0)
  let (_, execution, _) = bounded_binding_rows_fixture(
    "[{\"id\":2,\"tag\":\"input\"}]",
    compare_text=true,
    source_current=Some(_ => {
      let current = available.val
      if armed.val {
        calls.val += 1
        available.val = false
      }
      current
    }),
  )
  for _ in 0..<4000 {
    if execution.state.row == 1 && execution.state.phase is BeginRow {
      break
    }
    assert_true(
      advance_bounded_binding_rows(execution, 1).unwrap()
      is BoundedBindingRowsContinue(..),
    )
  }
  assert_eq(execution.state.row, 1)
  assert_true(execution.state.phase is BeginRow)
  armed.val = true
  assert_true(
    advance_bounded_binding_rows(execution, 8192).unwrap()
    is BoundedBindingRowsFailed(InvalidExecution, ..),
  )
  assert_true(calls.val >= 2)
  assert_false(execution.accepted.val)
  assert_true(execution.state.rows.val is None)
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
}
