///|
fn retained_test_operation_owner(
  graph : @strategy.CheckedDAG,
  matches : (@context.OperationExecutionCheck) -> Bool,
) -> (Int32, Int32) raise {
  let owners : Array[(Int32, Int32)] = []
  for task in 0..<@strategy.graph_task_count(graph) {
    let count = @strategy.graph_task_operation_count(graph, task).unwrap()
    for index in 0..<count {
      let requirement = @strategy.graph_task_operation_at(graph, task, index).unwrap()
      if requirement.disposition is ExecutionCheck(check) && matches(check) {
        let occurrence = (task, requirement.site.step)
        if !owners.contains(occurrence) {
          owners.push(occurrence)
        }
      }
    }
  }
  assert_eq(owners.length(), 1)
  owners[0]
}

///|
fn check_retained_sequence_offer(
  registered : Bool,
  suffix~ : Bool = false,
) -> Unit raise {
  let (run, issuer) = captured_graph_fixture(
    local_values_sequence_chain=true,
    local_relation_family_suffix=suffix,
  )
  defer @mock.close_mock_query_issuer(issuer)
  defer @strategy.stop_captured_dag(run)
  let graph = @strategy.captured_dag_graph(run)
  let (matcher, step) = retained_test_operation_owner(graph, check => {
    check is SequenceMatch(_)
  })
  let interval = @strategy.graph_task_interval(graph, matcher).unwrap()
  let slot = matcher - @strategy.graph_captured_prefix(graph)
  let registry = search_registry()
  let limits = dispatch_test_limits()
  let generated = dispatch_test_generated(run)
  let capacity = @execution.generated_sequence_capacity(
    generated[slot],
    limits.local_execution,
    limits.guards,
  ).unwrap()
  let provider = @local_tea_provider.sequence_match_provider(
    carrier_events_storage_limits(),
    capacity,
  )
  let implementation = @local_connector.prepare_local_compute_module(
    registry,
    @connector.capability_registration_at(registry, 0).unwrap(),
    generated,
    limits.local_execution,
    limits.guards,
    limits.candidate_work,
    generated.length(),
    managed_providers=if registered { [provider] } else { [] },
  ).unwrap()
  assert_false(
    @local_connector.local_module_bounded_temporal_relation_obligation(
      implementation,
      slot,
      9,
      @local_connector.SequenceMatch,
    ),
  )
  assert_false(
    @local_connector.local_module_bounded_temporal_relation_obligation(
      implementation,
      slot,
      step,
      @local_connector.TimeSeries,
    ),
  )
  assert_eq(
    @local_connector.local_module_bounded_temporal_relation_obligation(
      implementation,
      slot,
      step,
      @local_connector.SequenceMatch,
    ),
    registered,
  )
  let selected = @local_driver.prepare_local_dispatch_module(
    @host_driver.open_dispatch_driver(run),
    registry,
    @connector.capability_registration_at(registry, 0).unwrap(),
    generated,
    limits.local_execution,
    limits.guards,
    limits.candidate_work,
    managed_providers=if registered { [provider] } else { [] },
  )
  if !registered {
    assert_true(
      selected is Err(UnsupportedManagedTask(task, first)) &&
      task == matcher &&
      first == interval.first,
    )
    assert_false(@strategy.captured_task_completed(run, matcher))
    return
  }
  let installed = selected.unwrap()
  let wire = {
    ..retained_attempt_wire_limits(),
    max_bytes: 10000,
    max_columns: 10,
  }
  @local_driver.configure_local_retained_inputs(
    installed,
    {
      max_rows: 100,
      values: limits.local_execution.rows.input_values,
      wire,
      row: {
        max_bytes: 10000,
        max_nodes: 1000,
        max_depth: 10,
        max_text_bytes: 1000,
      },
      max_batch_bytes: 1024,
    },
    None,
  ).unwrap()
  @local_driver.configure_local_retained_output(
    installed,
    {
      max_rows: 100,
      values: limits.local_execution.rows.output_values,
      wire,
      max_batch_bytes: 1024,
    },
    None,
  ).unwrap()
  assert_eq(@local_driver.local_dispatch_rejection(installed, matcher), None)
}

///|
test "retained sequence rejects a missing bounded matcher" {
  check_retained_sequence_offer(false)
}

///|
test "retained sequence admits its registered bounded matcher" {
  check_retained_sequence_offer(true)
}

///|
test "retained sequence chain requires its registered bounded matcher" {
  check_retained_sequence_offer(false, suffix=true)
  check_retained_sequence_offer(true, suffix=true)
}
