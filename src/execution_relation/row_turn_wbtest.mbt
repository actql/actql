///|
fn dense_turn_owner() -> @lower.BoundPrepared {
  let seed = capture_values(
    bound_pipeline(
      "[{\"values\":{\"schema\":{\"a\":{\"type\":\"number\",\"nullable\":false},\"b\":{\"type\":\"number\",\"nullable\":false},\"c\":{\"type\":\"number\",\"nullable\":false},\"d\":{\"type\":\"number\",\"nullable\":false},\"e\":{\"type\":\"number\",\"nullable\":false},\"f\":{\"type\":\"number\",\"nullable\":false},\"g\":{\"type\":\"number\",\"nullable\":false},\"h\":{\"type\":\"number\",\"nullable\":false},\"i\":{\"type\":\"string\",\"nullable\":false}},\"rows\":[{\"a\":3,\"b\":3,\"c\":3,\"d\":3,\"e\":3,\"f\":3,\"g\":3,\"h\":3,\"i\":\"é\"}]},\"as\":\"v\"}]",
    ),
    0,
    max_rows=2,
    { max_nodes: 100, max_text_bytes: 100, max_depth: 10, max_work: 200, },
  ).unwrap()
  let pipeline = @pipeline.check(
    input_cursor(
      "[{\"select\":[\"a\",\"b\",\"c\",\"d\",\"e\",\"f\",\"g\",\"h\",\"i\"]}]",
    ),
    [("select_0", captured_schema(seed))],
    None,
    Some(input_cursor("\"select_0\"")),
    {
      max_steps: 100,
      max_work: 10000,
      max_text_bytes: 10000,
      max_nodes: 1000,
      max_tokens: 1000,
      max_depth: 100,
    },
  ).unwrap()
  @lower.bind_parameters(
    @lower.prepare(pipeline, {
      max_nodes: 100,
      max_references: 100,
      max_work: 1000,
      max_identifier_bytes: 1000,
    }).unwrap(),
    None,
    max_parameters=0,
    max_name_bytes=0,
  ).unwrap()
}

///|
test "dense turn boundary, counters, budget, cancel and expiry" {
  let owner = dense_turn_owner()
  let limits : ValueLimits = {
    max_nodes: 100,
    max_text_bytes: 100,
    max_depth: 10,
    max_work: 200,
  }
  let data = capture_input(
    owner,
    0,
    [
      input_cursor(
        "{\"a\":3,\"b\":3,\"c\":3,\"d\":3,\"e\":3,\"f\":3,\"g\":3,\"h\":3,\"i\":\"é\"}",
      ),
    ],
    max_rows=1,
    limits,
  ).unwrap()
  let node = @lower.node_at(@lower.bound_preparation(owner), 0).unwrap()
  let generated = prepare_generated_sequence(
    registered_relation_contracts(),
    prepared_sequence(owner),
    [],
    [@lower.node_id(node)],
    10000,
    1000,
  ).unwrap()
  let mut peak = 0
  let mut total = 0L
  for
    (size, nodes, text, mode) in [
      (1, 10, 11, 0),
      (2, 10, 11, 0),
      (3, 10, 11, 0),
      (4, 10, 11, 0),
      (27, 10, 11, 0),
      (28, 10, 11, 0),
      (8192, 10, 11, 0),
      (28, 9, 11, 1),
      (28, 10, 10, 1),
      (28, 10, 11, 2),
      (28, 10, 11, 3),
    ] {
    let live = Ref(true)
    let read = prepare_supplied_relation_read(owner, 0, data, () => live.val).unwrap()
    let control = @bounded.control()
    let active = start_bounded_binding_rows(
      control,
      generated,
      trusted_output_supplied_relation_input(read),
      1,
      limits,
      { ..limits, max_nodes: nodes, max_text_bytes: text, },
      10000,
      100,
      10000,
      1000,
    ).unwrap()
    for _ in 0..<10000 {
      if active.state.phase is BuildOutputRow {
        break
      }
      assert_true(
        advance_bounded_binding_rows(active, 1).unwrap()
        is BoundedBindingRowsContinue(..),
      )
    }
    assert_true(active.state.phase is BuildOutputRow)
    let mut done = false
    for i in 0..<1000 {
      match advance_bounded_binding_rows(active, size).unwrap() {
        BoundedBindingRowsContinue(..) => {
          if i == 0 && mode == 2 {
            assert_true(@bounded.request_cancel(control))
          }
          if i == 0 && mode == 3 {
            live.val = false
          }
        }
        BoundedBindingRowsComplete(output, work~, ..) => {
          assert_eq(mode, 0)
          assert_eq(completed_row_count(output), 1)
          if size == 1 {
            peak = active.state.workspace.peak
            total = work
          }
          assert_eq(active.state.workspace.peak, peak)
          assert_eq(work, total)
          done = true
        }
        BoundedBindingRowsFailed(Capture(CaptureLimit), ..) => {
          assert_eq(mode, 1)
          done = true
        }
        BoundedBindingRowsFailed(InvalidExecution, ..) => {
          assert_eq(mode, 3)
          done = true
        }
        BoundedBindingRowsStopped(_, ..) => {
          assert_eq(mode, 2)
          done = true
        }
        _ => fail("wrong outcome")
      }
      if done {
        break
      }
    }
    assert_true(done)
    if mode != 0 {
      assert_true(active.state.rows.val is None)
    }
    assert_true(cleanup_bounded_binding_rows(active).unwrap())
  }
}
