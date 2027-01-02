///|
fn run_local_managed_join_case(
  kind : String,
  expected_joined : Array[String],
  expected_second : Array[String],
  imported_full~ : Bool = false,
) -> Unit raise {
  let ledger_limits : @resources.LedgerLimits = {
    planning_work: 10000,
    attempts: 20,
    holdings: 20,
    transfer_bytes: 300000L,
    retained_bytes: 134217728L,
    execution_bytes: 536870912L,
  }
  let (run, issuer) = captured_graph_fixture(
    local_values_join_chain=true,
    local_values_join_kind=kind,
    local_values_join_imported_full=imported_full,
    ledger_limits=Some(ledger_limits),
  )
  let registry = search_registry()
  let limits = dispatch_test_limits()
  let installed = @local_driver.prepare_local_dispatch_module(
    @host_driver.open_dispatch_driver(run),
    registry,
    @connector.capability_registration_at(registry, 0).unwrap(),
    dispatch_test_generated(run),
    limits.local_execution,
    limits.guards,
    limits.candidate_work,
  ).unwrap()
  @local_driver.configure_local_retained_inputs(
    installed,
    {
      max_rows: 100,
      values: limits.local_execution.rows.input_values,
      wire: {
        ..retained_attempt_wire_limits(),
        max_bytes: 1000,
        max_nodes: 200,
        max_columns: 4,
      },
      row: { max_bytes: 100, max_nodes: 20, max_depth: 4, max_text_bytes: 100, },
      max_batch_bytes: 256,
    },
    None,
  ).unwrap()

  let left_rows = if imported_full {
    [
      "{\"id\":1,\"l\":\"l1\"}", "{\"id\":1,\"l\":\"l2\"}", "{\"id\":2,\"l\":\"l3\"}",
    ]
  } else {
    [
      "{\"id\":1,\"l\":\"l1\"}", "{\"id\":1,\"l\":\"l2\"}", "{\"id\":null,\"l\":\"ln\"}",
      "{\"id\":2,\"l\":\"l3\"}",
    ]
  }
  let right_rows = if imported_full {
    [
      "{\"id\":1,\"r\":\"r1\"}", "{\"id\":1,\"r\":\"r2\"}", "{\"id\":3,\"r\":\"r3\"}",
      "{\"id\":4,\"r\":\"r4\"}",
    ]
  } else {
    [
      "{\"id\":1,\"r\":\"r1\"}", "{\"id\":1,\"r\":\"r2\"}", "{\"id\":null,\"r\":\"rn\"}",
      "{\"id\":3,\"r\":\"r3\"}", "{\"id\":4,\"r\":\"r4\"}",
    ]
  }
  check_local_managed_graph_results(installed, run, [
    ("left_values", "r", left_rows, 0),
    ("right_values", "r", right_rows, 0),
    ("joined", "r", expected_joined, 1),
    ("consumer_a", "r", expected_joined, 0),
    ("consumer_b", "r", expected_second, 0),
  ])
  @mock.close_mock_query_issuer(issuer)
}

///|
fn run_local_full_join_branches(cancel : Bool) -> Unit raise {
  let ledger_limits : @resources.LedgerLimits = {
    planning_work: 10000,
    attempts: 20,
    holdings: 20,
    transfer_bytes: 300000L,
    retained_bytes: 134217728L,
    execution_bytes: 536870912L,
  }
  let (run, issuer) = captured_graph_fixture(
    local_values_join_chain=true,
    local_values_join_kind="full",
    local_values_join_imported_full=cancel,
    ledger_limits=Some(ledger_limits),
  )
  let registry = search_registry()
  let limits = dispatch_test_limits()
  let installed = @local_driver.prepare_local_dispatch_module(
    @host_driver.open_dispatch_driver(run),
    registry,
    @connector.capability_registration_at(registry, 0).unwrap(),
    dispatch_test_generated(run),
    limits.local_execution,
    limits.guards,
    limits.candidate_work,
  ).unwrap()
  @local_driver.configure_local_retained_inputs(
    installed,
    {
      max_rows: 100,
      values: limits.local_execution.rows.input_values,
      wire: {
        ..retained_attempt_wire_limits(),
        max_bytes: 1000,
        max_nodes: 200,
        max_columns: 4,
      },
      row: { max_bytes: 100, max_nodes: 20, max_depth: 4, max_text_bytes: 100, },
      max_batch_bytes: 256,
    },
    None,
  ).unwrap()

  if !cancel {
    let rows = [
      "{\"id\":1,\"l\":\"l1\",\"r\":\"r1\"}", "{\"id\":1,\"l\":\"l1\",\"r\":\"r2\"}",
      "{\"id\":1,\"l\":\"l2\",\"r\":\"r1\"}", "{\"id\":1,\"l\":\"l2\",\"r\":\"r2\"}",
      "{\"id\":2,\"l\":\"l3\",\"r\":null}", "{\"id\":null,\"l\":null,\"r\":\"r3\"}",
      "{\"id\":null,\"l\":null,\"r\":\"r4\"}",
    ]
    let reordered = [
      "{\"r\":\"r1\",\"l\":\"l1\",\"id\":1}", "{\"r\":\"r2\",\"l\":\"l1\",\"id\":1}",
      "{\"r\":\"r1\",\"l\":\"l2\",\"id\":1}", "{\"r\":\"r2\",\"l\":\"l2\",\"id\":1}",
      "{\"r\":null,\"l\":\"l3\",\"id\":2}", "{\"r\":\"r3\",\"l\":null,\"id\":null}",
      "{\"r\":\"r4\",\"l\":null,\"id\":null}",
    ]
    check_local_managed_graph_results(installed, run, [
      ("joined", "r", rows, 1),
      ("consumer_a", "r", rows, 0),
      ("consumer_b", "r", reordered, 0),
    ])
    @mock.close_mock_query_issuer(issuer)
    return
  }

  // Use the authored imported JOIN so both inputs have distinct completed
  // owners before cancellation starts. The same-Unit chain above proves
  // independent consumers of a single completed output.
  let graph = @strategy.captured_dag_graph(run)
  let (receiver, _) = local_managed_graph_test_result(graph, "joined", "r")
  let reached = Ref(false)
  walk_local_managed_test_graph(run, (task, inputs) => {
    let outputs = inputs.map(input => input.output)
    let rows = inputs.map(input => input.rows)
    if task != receiver {
      let live = Ref(true)
      let (operations, output) = run_local_managed_test_task(
        installed, run, task, outputs, rows, task, live,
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
      rows,
      require_provider=true,
    )
    for _ in 0..<8 {
      let observation = (operations.advance)(1).unwrap()
      assert_false(observation.complete)
      assert_eq(observation.work, 1L)
    }
    assert_false((operations.execution_stopped)())
    assert_true((operations.request_cancel)())
    assert_true(outputs.all(@execution.managed_completed_output_available))
    assert_true((operations.advance)(1) is Err(_))
    assert_true((operations.execution_stopped)())
    assert_true((operations.output_row)(0) is Err(_))
    assert_true(
      (operations.complete)(task, operations.storage_bytes, fn() { true })
      is Err(_),
    )
    assert_true((operations.settle)().unwrap() is InputsRetained)
    assert_true((operations.cleanup_refresh)())
    assert_false(@strategy.captured_task_completed(run, task))
    for output in outputs {
      assert_true(@execution.managed_completed_output_available(output))
    }
    None
  })
  assert_true(reached.val)
  @mock.close_mock_query_issuer(issuer)
}

///|
test "Local managed full join retains stable identities for two consumers" {
  run_local_full_join_branches(false)
}

///|
test "Local full join cancels without reclaiming its imported branches" {
  run_local_full_join_branches(true)
}

///|
test "Local managed full join imports both producer identities" {
  run_local_managed_join_case(
    "full",
    [
      "{\"id\":1,\"l\":\"l1\",\"r\":\"r1\"}", "{\"id\":1,\"l\":\"l1\",\"r\":\"r2\"}",
      "{\"id\":1,\"l\":\"l2\",\"r\":\"r1\"}", "{\"id\":1,\"l\":\"l2\",\"r\":\"r2\"}",
      "{\"id\":2,\"l\":\"l3\",\"r\":null}", "{\"id\":null,\"l\":null,\"r\":\"r3\"}",
      "{\"id\":null,\"l\":null,\"r\":\"r4\"}",
    ],
    [
      "{\"r\":\"r1\",\"l\":\"l1\",\"id\":1}", "{\"r\":\"r2\",\"l\":\"l1\",\"id\":1}",
      "{\"r\":\"r1\",\"l\":\"l2\",\"id\":1}", "{\"r\":\"r2\",\"l\":\"l2\",\"id\":1}",
      "{\"r\":null,\"l\":\"l3\",\"id\":2}", "{\"r\":\"r3\",\"l\":null,\"id\":null}",
      "{\"r\":\"r4\",\"l\":null,\"id\":null}",
    ],
    imported_full=true,
  )
}

///|
test "Local managed equality joins bind both ports and feed two Computes" {
  run_local_managed_join_case(
    "inner",
    [
      "{\"id\":1,\"l\":\"l1\",\"r\":\"r1\"}", "{\"id\":1,\"l\":\"l1\",\"r\":\"r2\"}",
      "{\"id\":1,\"l\":\"l2\",\"r\":\"r1\"}", "{\"id\":1,\"l\":\"l2\",\"r\":\"r2\"}",
    ],
    [
      "{\"r\":\"r1\",\"l\":\"l1\",\"id\":1}", "{\"r\":\"r2\",\"l\":\"l1\",\"id\":1}",
      "{\"r\":\"r1\",\"l\":\"l2\",\"id\":1}", "{\"r\":\"r2\",\"l\":\"l2\",\"id\":1}",
    ],
  )
  run_local_managed_join_case(
    "left",
    [
      "{\"id\":1,\"l\":\"l1\",\"r\":\"r1\"}", "{\"id\":1,\"l\":\"l1\",\"r\":\"r2\"}",
      "{\"id\":1,\"l\":\"l2\",\"r\":\"r1\"}", "{\"id\":1,\"l\":\"l2\",\"r\":\"r2\"}",
      "{\"id\":null,\"l\":\"ln\",\"r\":null}", "{\"id\":2,\"l\":\"l3\",\"r\":null}",
    ],
    [
      "{\"r\":\"r1\",\"l\":\"l1\",\"id\":1}", "{\"r\":\"r2\",\"l\":\"l1\",\"id\":1}",
      "{\"r\":\"r1\",\"l\":\"l2\",\"id\":1}", "{\"r\":\"r2\",\"l\":\"l2\",\"id\":1}",
      "{\"r\":null,\"l\":\"ln\",\"id\":null}", "{\"r\":null,\"l\":\"l3\",\"id\":2}",
    ],
  )
  run_local_managed_join_case(
    "semi",
    ["{\"id\":1,\"l\":\"l1\"}", "{\"id\":1,\"l\":\"l2\"}"],
    ["{\"l\":\"l1\",\"id\":1}", "{\"l\":\"l2\",\"id\":1}"],
  )
  run_local_managed_join_case(
    "anti",
    ["{\"id\":null,\"l\":\"ln\"}", "{\"id\":2,\"l\":\"l3\"}"],
    ["{\"l\":\"ln\",\"id\":null}", "{\"l\":\"l3\",\"id\":2}"],
  )
}
