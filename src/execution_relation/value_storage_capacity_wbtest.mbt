///|
test "all-null retained rows still require a container and cell slots" {
  let row : Array[Value] = Array::make(15, Null)
  let names = Array::makei(15, index => "c" + index.to_string())
  let reference = logical_budget(
    {
      max_input_rows: 100000L,
      max_value_bytes: 1024L,
      max_live_value_bytes: 1024L,
      max_work: 1000L,
    },
    1024,
    32,
    2,
  ).unwrap()
  let row_bytes = charge_logical_row(reference, names, row).unwrap().storage_bytes
  assert_eq(estimated_runtime_value_storage_bytes(Null), 0L)
  assert_true(row_bytes * 100000L >= 16000000L)

  for short in [false, true] {
    let limit = row_bytes - (if short { 1L } else { 0L })
    let growth = {
      ..borrowed_input_root_growth(),
      reserve: fn(bytes) {
        if bytes <= limit {
          Ok(())
        } else {
          Err(WorkspaceBudgetUnavailable)
        }
      },
    }
    let budget = { ..reference, growth: Some(growth), work: 0L, }
    let actual = retain_logical_row(budget, names, row)
    if short {
      assert_true(actual is Err(LiveValueLimit))
      assert_eq(growth.measured, 0L)
    } else {
      let root = actual.unwrap()
      assert_eq(growth.measured, row_bytes)
      release_logical_root(budget, root).unwrap()
      assert_eq(growth.measured, 0L)
    }
  }
}

///|
test "100000 retained rows of 15 NULLs fund row storage without charging payloads" {
  let row : Array[Value] = Array::make(15, Null)
  let names = Array::makei(15, index => "c" + index.to_string())
  let row_bytes = estimated_row_storage_bytes(15)
  let bytes = 100000L * row_bytes
  for short in [false, true] {
    let limit = bytes - (if short { 1L } else { 0L })
    let growth = {
      ..borrowed_input_root_growth(),
      live_ceiling: limit,
      retained_outputs: Some(0L),
      reserve: fn(bytes) {
        if bytes <= limit {
          Ok(())
        } else {
          Err(WorkspaceBudgetUnavailable)
        }
      },
    }
    let budget = value_budget({
      max_nodes: 1600000,
      max_text_bytes: 4000000,
      max_depth: 2,
      max_work: 5600000,
    }).unwrap()
    budget.retention = Some(growth)
    for i in 0..<100000 {
      assert_true(retain_row(row, names, budget))
      assert_eq(
        fund_output_retention(budget, budget.nodes, budget.text),
        !short || i < 99999,
      )
    }
    assert_eq(budget.nodes, 1600000)
    assert_true(budget.text > 0)
    assert_eq(
      growth.retained_outputs,
      Some(if short { bytes - row_bytes } else { bytes }),
    )
    assert_eq(growth.failed, short)
  }
  assert_true(bytes >= 16000000L)
}
