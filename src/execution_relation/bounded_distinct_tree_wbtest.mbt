///|
fn nested_distinct_fixture(
  max_work~ : Int32 = 100000,
  max_entries~ : Int32 = 10000,
  max_frames~ : Int32 = 100,
) -> (@bounded.Control, BoundedBindingRowsExecution, ProducerRead) raise {
  let schema = "{\"id\":{\"type\":\"object\",\"nullable\":false," +
    "\"fields\":{\"p\":{\"type\":\"array\",\"nullable\":false," +
    "\"items\":{\"type\":\"string\",\"nullable\":true}}}}}"
  let row = fn(suffix : String) {
    "{\"id\":{\"p\":[\"" + String::make(256, 'g') + suffix + "\",null]}}"
  }
  let (owner, source) = bounded_append_source(
    "[" + row("a") + "," + row("b") + "," + row("a") + "]",
    schema~,
  )
  let receiver = bounded_binding_rows_receiver(owner, distinct=true)
  let generated = prepare_generated_sequence(
    registered_relation_contracts(),
    prepared_sequence(receiver),
    [],
    [
      @lower.node_id(
        @lower.node_at(@lower.bound_preparation(receiver), 0).unwrap(),
      ),
    ],
    100000,
    10000,
  ).unwrap()
  let input = prepare_producer_read(
    receiver,
    bind_completed_input(receiver, 0, owner, source).unwrap(),
    100,
    10000,
  ).unwrap()
  let control = @bounded.control()
  let execution = start_bounded_binding_rows(
    control,
    generated,
    input,
    100,
    run_limits().input_values,
    run_limits().output_values,
    max_work,
    max_frames,
    max_entries,
    10000,
  ).unwrap()
  (control, execution, input)
}

///|
fn nested_distinct_texts(output : CompletedOutput) -> Array[String] raise {
  let texts : Array[String] = []
  for row in 0..<completed_row_count(output) {
    guard completed_cell(output, row, 0)
      is Some(Captured(@admitted.Object(properties))) &&
      @admitted.element_at(properties, 0) is Some(("p", @admitted.Array(items))) &&
      @admitted.element_at(items, 0) is Some(@admitted.Text(text)) &&
      @admitted.element_at(items, 1) is Some(@admitted.Null) else {
      fail("unexpected nested DISTINCT survivor")
    }
    texts.push(text)
  }
  texts
}

///|
test "whole-row DISTINCT preserves nested equality and prepays ordering work" {
  let mut prior : Int32? = None
  for quantum in [1, 7] {
    let (_, execution, input) = nested_distinct_fixture()
    let mut output : CompletedOutput? = None
    for _ in 0..<20000 {
      let before = execution.state.control.remaining
      let comparing = execution.state.phase
        is (MergePreparedSort | MarkDistinct)
      let poll = advance_bounded_binding_rows(execution, quantum).unwrap()
      if comparing &&
        execution.state.phase is (MergePreparedSort | MarkDistinct) &&
        quantum == 1 {
        assert_eq(before, execution.state.control.remaining)
      }
      match poll {
        BoundedBindingRowsContinue(..) => ()
        BoundedBindingRowsComplete(value, ..) => {
          output = Some(value)
          break
        }
        _ => fail("nested DISTINCT did not complete")
      }
    }
    guard output is Some(output) else {
      fail("nested DISTINCT exceeded the polling bound")
    }
    assert_eq(nested_distinct_texts(output), [
      String::make(256, 'g') + "a",
      String::make(256, 'g') + "b",
    ])
    let spent = 100000 - execution.state.control.remaining
    if prior is Some(expected) {
      assert_eq(spent, expected)
    }
    prior = Some(spent)
    assert_true(completed_output_matches_inputs(output, [input]))
    assert_true(cleanup_bounded_binding_rows(execution).unwrap())
    assert_false(cleanup_bounded_binding_rows(execution).unwrap())
    assert_eq(execution.state.workspace.live, 0)
    assert_true(producer_read_available(input))
  }
}

///|
test "whole-row DISTINCT retains prepared keys until the child has stopped" {
  let (engine, execution, input) = nested_distinct_fixture()
  for _ in 0..<20000 {
    if execution.state.phase is MergePreparedSort {
      break
    }
    assert_true(
      advance_bounded_binding_rows(execution, 1).unwrap()
      is BoundedBindingRowsContinue(..),
    )
  }
  guard execution.state.prepared_sort is Some(keys) &&
    execution.state.sort_execution is Some(sort) else {
    fail("DISTINCT did not prepare its nested keys")
  }
  assert_eq(keys.filled, 3)
  let reserved = execution.state.workspace.live
  assert_true(@bounded.request_cancel(engine))
  assert_true(
    advance_bounded_binding_rows(execution, 1).unwrap()
    is BoundedBindingRowsStopped(_, ..),
  )
  assert_false(bounded_index_sort_stopped(sort))
  assert_eq(execution.state.workspace.live, reserved)
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  assert_true(bounded_index_sort_stopped(sort))
  assert_true(execution.state.prepared_sort is None)
  assert_true(producer_read_available(input))
}
