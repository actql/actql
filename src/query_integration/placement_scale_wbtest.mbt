///|
test "standard Host prepares bounded placement for twenty real module tasks" {
  let (run, _) = captured_graph_fixture(
    linear_compute_stages=20,
    // Graph preparation has its own work budget, separate from placement search.
    // The twenty-stage fixture exceeds the small-fixture default after bounded
    // Carrier discovery and predecessor scans are charged.
    preparation_work=10000,
    ledger_limits=Some({
      planning_work: 1000000,
      attempts: 40,
      holdings: 40,
      transfer_bytes: 3000000L,
      retained_bytes: 320000000L,
      execution_bytes: 134217728L,
    }),
  )
  let graph = @strategy.captured_dag_graph(run)
  assert_eq(@strategy.graph_task_count(graph), 21)
  let registry = search_registry()
  let host = adaptive_host(run, registry)
  let profiles : Array[@dbhost.DispatchEstimateProfile] = Array::makei(20, index => {
    local_rates: [
      {
        work_slots: [0, 1, 2, 3, 4],
        fixed_ms: Some((index + 1).to_int64()),
        per_row_ms: Some(0L),
        per_wire_byte_ms: Some(0L),
        per_pair_ms: Some(0L),
      },
    ],
    native_rates: [
      {
        work_slots: [0, 1, 2, 3, 4, 5, 6, 7],
        fixed_ms: Some((index + 2).to_int64()),
        per_row_ms: Some(0L),
        per_wire_byte_ms: Some(0L),
        per_pair_ms: Some(0L),
      },
    ],
    native_capacity: {
      transfer_bytes: 100000L,
      retained_bytes: 100L,
      execution_bytes: 134217728L,
    },
    output_rows_per_mille: Some(1000),
  })
  @dbhost.configure_dispatch_estimates(host, profiles, {
    max_offers: 40,
    max_strategies: 64,
    max_work: 1000000,
    max_revisions: 1,
  }).unwrap()
  let search_clock = @bench.monotonic_clock_start()
  assert_true(@dbhost.prepare_dispatch_policy_choice(host).unwrap())
  let search_microseconds = @bench.monotonic_clock_end(search_clock)
  let diagnostics = @dbhost.dispatch_policy_search_diagnostics(host).unwrap()
  assert_true(!diagnostics.complete)
  assert_eq(diagnostics.evaluated_assignments, 64)
  assert_eq(diagnostics.generated_prefixes, 1918)
  assert_eq(diagnostics.peak_frontier_states, 192)
  assert_eq(diagnostics.peak_index_cells, 3776)
  println("ACTQL_PLACEMENT_SEARCH " + search_microseconds.to_string())
  assert_true(@strategy.captured_dag_strategy(run) is None)
  @dbhost.commit_dispatch_offline_policy_choice(host).unwrap()
  let revision = @strategy.captured_dag_strategy(run).unwrap()
  assert_eq(
    @strategy.strategy_selection_source(revision),
    @strategy.BoundedLatency,
  )
  let explain = @strategy.explain_captured_strategy(run, 100000, 10000)
  assert_true(explain.contains("\"bounded_frontier\""))
  assert_true(explain.contains("\"assessment_complete\":false"))
  @dbhost.stop_strategy_dispatch(host)
}

///|
test "default standard Host search executes a four-task chain and six-task fork and refuses excess offers" {
  let limits = @client_local_host.client_local_adaptive_search_limits()
  let profile = adaptive_profiles()[0]
  for count in [4, 6, limits.max_offers / 2 + 1] {
    let linear = linear_compute_program(count)
    let text = if count == 6 {
      linear
      .replace(
        old="\"id\":\"linear_3\",\"inputs\":{\"x\":{\"result\":{\"stage\":\"linear_2\"",
        new="\"id\":\"linear_3\",\"inputs\":{\"x\":{\"result\":{\"stage\":\"linear_0\"",
      )
      .replace(
        old="\"results\":{\"out\":{\"from\":{\"stage\":\"linear_5\"",
        new="\"results\":{\"side\":{\"from\":{\"stage\":\"linear_2\",\"result\":\"r\"}},\"out\":{\"from\":{\"stage\":\"linear_5\"",
      )
    } else {
      linear
    }
    let checked = query_checked_program_fixture(
      program_text=Some(text),
      linear_compute_stages=count,
    )
    let (run, issuer) = captured_graph_fixture(
      checked_program=Some(checked),
      preparation_work=100000,
      ledger_limits=Some({
        planning_work: 1000000,
        attempts: 100,
        holdings: 100,
        transfer_bytes: 3000000L,
        retained_bytes: 320000000L,
        execution_bytes: 134217728L,
      }),
    )
    let graph = @strategy.captured_dag_graph(run)
    assert_eq(@strategy.graph_task_count(graph), count + 1)
    if count == 6 {
      assert_eq(@strategy.graph_result_count(graph), 2)
    }
    let host = adaptive_host(run, search_registry())
    if count <= 6 {
      let previous = {
        ..limits,
        max_offers: 6,
        max_strategies: 8,
        max_revisions: 4,
      }
      assert_true(
        @dbhost.configure_dispatch_estimates(
          host,
          Array::make(count, profile),
          previous,
        )
        is Err(InvalidConfiguration),
      )
    }
    let configured = @dbhost.configure_dispatch_estimates(
      host,
      Array::make(count, profile),
      limits,
    )
    if count > limits.max_offers / 2 {
      assert_true(configured is Err(InvalidConfiguration))
      assert_eq(
        @resources.ledger_usage(@strategy.captured_dag_ledger(run)).attempts,
        0,
      )
    } else {
      configured.unwrap()
      for expected in 1..<=count {
        let task = @dbhost.prepare_next_dispatch(host).unwrap().unwrap()
        assert_eq(@dbhost.dispatch_task(task), expected)
        let operations = @dbhost.take_local_dispatch(task).unwrap()
        (operations.execute)().unwrap()
        (operations.settle)().unwrap()
        (operations.complete)().unwrap()
      }
      assert_true(@dbhost.prepare_next_dispatch(host) is Ok(None))
      for index in 0..<@strategy.graph_result_count(graph) {
        let task = @strategy.graph_result_task(graph, index).unwrap()
        let target = @strategy.captured_task_target(run, task).unwrap()
        let output = @strategy.captured_task_output(run, task, target).unwrap()
        assert_eq(@execution.completed_row_count(output), 2)
        assert_true(@execution.completed_cell(output, 0, 0) is Some(Number(3)))
        assert_true(@execution.completed_cell(output, 1, 0) is Some(Number(2)))
      }
    }
    @dbhost.stop_strategy_dispatch(host)
    for task in 0..<=count {
      @strategy.close_captured_task_output(run, task)
    }
    @mock.close_mock_query_issuer(issuer)
  }
}
