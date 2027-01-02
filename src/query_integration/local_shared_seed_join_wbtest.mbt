///|
test "product retained shared seed JOIN executes once per task and releases custody" {
  // The same independently authored ten-step shape as the graph regression;
  // its expected row is fixed here without reading compiler output.
  let document =
    #|{"version":"actql/0.1","id":"shared-seed-join","stages":[{"id":"main","inputs":{},"steps":[{"as":"unit","values":{"schema":{"unit":{"type":"boolean","nullable":false}},"rows":[{"unit":true}]}},{"from":"unit","derive":{"key":{"literal":1}},"as":"keyed"},{"from":"keyed","select":[{"id":"key"}],"as":"seed"},{"from":"seed","derive":{"left_score":{"literal":10}},"as":"left_derived"},{"from":"left_derived","select":["id","left_score"],"as":"left"},{"from":"seed","derive":{"right_score":{"literal":20}},"as":"right_derived"},{"from":"right_derived","select":["id","right_score"],"as":"right"},{"from":"left","join":{"kind":"inner","with":"right","on":[{"left":"id","right":"id"}],"select":{"joined_score":"left.left_score"},"max_output_rows":1},"as":"joined"},{"from":"joined","derive":{"score":{"field":"joined_score"}},"as":"derived"},{"from":"derived","select":["score"],"as":"selected"}],"results":{"rows":{"from":"selected","fields":["score"]}}}],"results":{"answer":{"from":{"stage":"main","result":"rows"}}}}
  let (_, environment, limits) = local_effect_export_fixture()
  let prepared = @publication_host.prepare_effect_free_client_program(
    document,
    Json,
    environment,
    None,
    { ..limits.program, max_tasks: 10, },
  ).unwrap()
  let setup = @client_local_host.open_source_free_local_retained_host(
    prepared,
    registered_installed_sequence_contracts(),
    @identity.stringify_value(registered_values(), 100000, 10000, 100),
    1L,
    0L,
    0L,
    0L,
    fragment_body=Some(
      @identity.stringify_value(registered_fragment(), 100000, 10000, 100),
    ),
  ).unwrap()
  let run = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(setup),
  )
  let installed = @builtin.configured_local_module(
    @builtin.configured_host_modules(setup),
  ).unwrap()
  let graph = @strategy.captured_dag_graph(run)
  let ledger = @strategy.captured_dag_ledger(run)
  let task_count = @strategy.graph_task_count(graph)
  assert_eq(
    @strategy.next_captured_task(run),
    Some(@strategy.captured_compute_first_task(run)),
  )
  assert_true(@strategy.captured_dag_strategy(run) is None)
  assert_eq(@resources.ledger_limits(ledger).execution_bytes, 536870912L)
  // The authored positions are the seed SELECT and the first DERIVE of
  // each branch. Resolve their owners from the checked intervals.
  let seed_step = 2
  let tasks_for_step = (step : Int32) => {
    let owners = []
    for task in 0..<task_count {
      if @strategy.graph_task_interval(graph, task) is Some(interval) &&
        interval.unit == 0 &&
        interval.first <= step &&
        step < interval.end {
        owners.push(task)
      }
    }
    owners
  }
  guard tasks_for_step(seed_step) is [seed] else {
    fail("The authored seed must have exactly one Task owner")
  }
  for step in [3, 5] {
    guard tasks_for_step(step) is [consumer] else {
      fail("Each authored branch must have exactly one Task owner")
    }
    let producers = []
    for edge_index in 0..<@strategy.graph_data_count(graph) {
      let edge = @strategy.graph_data_at(graph, edge_index).unwrap()
      if edge.consumer == consumer &&
        @strategy.data_edge_operation_input(edge) == Some((step, 0)) {
        assert_eq(edge.target, @pipeline.Step(seed_step))
        producers.push(edge.producer)
      }
    }
    if consumer == seed {
      assert_true(producers.is_empty())
    } else {
      assert_eq(producers, [seed])
    }
  }
  let before = @resources.ledger_usage(ledger)
  // Keep the authored shared seed and JOIN. The checked graph may execute its
  // branches inside one Task or lend the retained producers to separate Tasks.
  check_local_managed_graph_results(installed, run, [
    ("main", "rows", ["{\"score\":10}"], 1),
  ])
  assert_eq(@strategy.next_captured_task(run), None)
  let usage = @resources.ledger_usage(ledger)
  assert_eq(usage.attempts - before.attempts, task_count)
  assert_eq(usage.reserved_transfer_bytes, 0L)
}
