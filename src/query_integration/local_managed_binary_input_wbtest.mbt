///|
fn run_binary_receiver_input_boundary(
  cross : Bool,
  cancel_during_scan : Bool,
) -> Unit raise {
  let (run, issuer) = captured_graph_fixture(
    local_values_cross_external_chain=cross,
    local_values_append_chain=!cross,
    local_values_append_variant="imported",
    ledger_limits=Some({
      planning_work: 10000,
      attempts: 10,
      holdings: 10,
      transfer_bytes: 300000L,
      retained_bytes: 64000000L,
      execution_bytes: 268435456L,
    }),
  )
  let registry = search_registry()
  let limits = dispatch_test_limits()
  let base = limits.local_execution
  let rows = base.rows
  let producer_installed = @local_driver.prepare_local_dispatch_module(
    @host_driver.open_dispatch_driver(run),
    registry,
    @connector.capability_registration_at(registry, 0).unwrap(),
    dispatch_test_generated(run),
    base,
    limits.guards,
    limits.candidate_work,
  ).unwrap()
  let execution : @execution.SequenceExecutionLimits = {
    rows: {
      max_rows: rows.max_rows,
      metadata_entries: rows.metadata_entries,
      retained_entries: rows.retained_entries,
      operation_entries: rows.operation_entries,
      input_values: {
        max_nodes: if cancel_during_scan {
          rows.input_values.max_nodes
        } else {
          0
        },
        max_text_bytes: rows.input_values.max_text_bytes,
        max_depth: rows.input_values.max_depth,
        max_work: rows.input_values.max_work,
      },
      output_values: rows.output_values,
    },
    max_work: base.max_work,
    max_frames: base.max_frames,
  }
  let installed = @local_driver.prepare_local_dispatch_module(
    @host_driver.open_dispatch_driver(run),
    registry,
    @connector.capability_registration_at(registry, 0).unwrap(),
    dispatch_test_generated(run),
    execution,
    limits.guards,
    limits.candidate_work,
  ).unwrap()
  @local_driver.configure_local_retained_inputs(
    installed,
    {
      max_rows: 100,
      values: rows.input_values,
      wire: retained_attempt_wire_limits(),
      row: { max_bytes: 100, max_nodes: 20, max_depth: 4, max_text_bytes: 100, },
      max_batch_bytes: 256,
    },
    None,
  ).unwrap()
  @local_driver.configure_local_retained_inputs(
    producer_installed,
    {
      max_rows: 100,
      values: rows.input_values,
      wire: retained_attempt_wire_limits(),
      row: { max_bytes: 100, max_nodes: 20, max_depth: 4, max_text_bytes: 100, },
      max_batch_bytes: 256,
    },
    None,
  ).unwrap()
  let graph = @strategy.captured_dag_graph(run)
  let (receiver, _) = local_managed_graph_test_result(
    graph,
    if cross {
      "crossed"
    } else {
      "appended"
    },
    "r",
  )
  let reached = Ref(false)
  walk_local_managed_test_graph(run, (task, inputs) => {
    let outputs = inputs.map(input => input.output)
    let frames = inputs.map(input => input.rows)
    if task != receiver {
      let live = Ref(true)
      let (operations, output) = run_local_managed_test_task(
        producer_installed, run, task, outputs, frames, task, live,
      )
      return Some({
        operations,
        output,
        rows: local_managed_test_rows(operations),
        live,
      })
    }
    reached.val = true
    assert_eq(inputs.length(), 2)
    let operations = start_local_managed_test_task_operations(
      installed,
      run,
      task,
      outputs,
      frames,
      require_provider=true,
    )
    if cancel_during_scan {
      let first = (operations.advance)(1).unwrap()
      assert_false(first.complete)
      assert_eq(first.progress, 0L)
      assert_true(first.work <= 1L)
      assert_true((operations.request_cancel)())
      assert_true((operations.advance)(1) is Err(_))
    } else {
      let mut rejected = false
      let mut polls = 0
      while !rejected && polls < 100 {
        polls += 1
        match (operations.advance)(1) {
          Err(
            @local_driver.Configuration(
              @connector.Execution(@execution.InputLimit),
            ),
          ) => rejected = true
          Ok(observation) => {
            assert_false(observation.complete)
            assert_true(observation.work <= 1L)
          }
          _ => fail("binary receiver did not report its input value limit")
        }
      }
      assert_true(rejected)
    }
    assert_true((operations.execution_stopped)())
    assert_true((operations.output_row)(0) is Err(_))
    assert_true(
      (operations.complete)(task, operations.storage_bytes, fn() { true })
      is Err(_),
    )
    assert_true((operations.settle)().unwrap() is InputsRetained)
    (operations.close)()
    assert_true((operations.cleanup_refresh)())
    assert_false(@strategy.captured_task_completed(run, task))
    for producer in outputs {
      assert_true(@execution.managed_completed_output_available(producer))
    }
    None
  })
  assert_true(reached.val)
  @mock.close_mock_query_issuer(issuer)
}

///|
test "standard Host rejects cross join receiving input value limit" {
  run_binary_receiver_input_boundary(true, false)
}

///|
test "standard Host rejects append receiving input value limit" {
  run_binary_receiver_input_boundary(false, false)
}

///|
test "standard Host cancels binary receivers during input admission" {
  run_binary_receiver_input_boundary(true, true)
  run_binary_receiver_input_boundary(false, true)
}
