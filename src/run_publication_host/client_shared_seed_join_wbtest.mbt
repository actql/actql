///|
fn shared_seed_join_document() -> String {
  // Independent machine Program, not query-compiler output. One Values root
  // reaches two branches through step 2, then exact JOIN ports meet at step 7.
  let document =
    #|{"version":"actql/0.1","id":"shared-seed-join","stages":[{"id":"main","inputs":{},"steps":[{"as":"unit","values":{"schema":{"unit":{"type":"boolean","nullable":false}},"rows":[{"unit":true}]}},{"from":"unit","derive":{"key":{"literal":1}},"as":"keyed"},{"from":"keyed","select":[{"id":"key"}],"as":"seed"},{"from":"seed","derive":{"left_score":{"literal":10}},"as":"left_derived"},{"from":"left_derived","select":["id","left_score"],"as":"left"},{"from":"seed","derive":{"right_score":{"literal":20}},"as":"right_derived"},{"from":"right_derived","select":["id","right_score"],"as":"right"},{"from":"left","join":{"kind":"inner","with":"right","on":[{"left":"id","right":"id"}],"select":{"joined_score":"left.left_score"},"max_output_rows":1},"as":"joined"},{"from":"joined","derive":{"score":{"field":"joined_score"}},"as":"derived"},{"from":"derived","select":["score"],"as":"selected"}],"results":{"rows":{"from":"selected","fields":["score"]}}}],"results":{"answer":{"from":{"stage":"main","result":"rows"}}}}
  document
}

///|
test "shared seed JOIN fuses normally and keeps every original Debug port" {
  let environment = admit_client_check_environment(
    run_materials_environment_wire,
    run_materials_environment_cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let limits = run_materials_limits()
  let prepared = prepare_effect_free_client_program(
    shared_seed_join_document(),
    Json,
    environment,
    None,
    { ..limits.preparation, max_tasks: 1, },
  ).unwrap()
  let normal = prepared_client_graph(prepared)
  let interval = @strategy.graph_task_interval(normal, 0).unwrap()
  assert_eq(@strategy.graph_task_count(normal), 1)
  assert_eq((interval.unit, interval.first, interval.end), (0, 0, 10))
  let checked = @strategy.graph_program(normal)
  let owners = debug_graph_stage_owners(prepared)
  let graph = @strategy.prepare_checked_debug_dag(
    checked,
    owners,
    10,
    100000,
    source_free_root=true,
  ).unwrap()
  assert_eq(@strategy.graph_task_count(graph), 10)
  assert_eq(@strategy.graph_data_count(graph), 10)
  assert_eq(@strategy.graph_captured_prefix(graph), 0)
  let owner = @strategy.graph_task_owner(graph, 0).unwrap()
  let input_counts = [0, 1, 1, 1, 1, 1, 1, 2, 1, 1]
  for task, inputs in input_counts {
    assert_eq(
      @strategy.graph_task_target(graph, task),
      Some(@pipeline.Step(task)),
    )
    let interval = @strategy.graph_task_interval(graph, task).unwrap()
    assert_eq(
      (interval.unit, interval.first, interval.end),
      (0, task, task + 1),
    )
    assert_eq(@strategy.graph_task_unit_index(graph, task), Some(0))
    assert_eq(@strategy.graph_task_input_count(graph, task), Some(inputs))
    assert_true(
      physical_equal(owner, @strategy.graph_task_owner(graph, task).unwrap()),
    )
  }
  // Every edge is independently fixed, including the shared producer and
  // both JOIN ports. A remap to the preceding task cannot satisfy this list.
  let expected_edges = [
    (0, 1, 0),
    (1, 2, 0),
    (2, 3, 0),
    (3, 4, 0),
    (2, 5, 0),
    (5, 6, 0),
    (4, 7, 0),
    (6, 7, 1),
    (7, 8, 0),
    (8, 9, 0),
  ]
  for index, expected in expected_edges {
    let edge = @strategy.graph_data_at(graph, index).unwrap()
    assert_eq((edge.producer, edge.consumer, edge.input), expected)
    assert_eq(edge.target, @pipeline.Step(expected.0))
    assert_eq(
      @strategy.data_edge_operation_input(edge),
      Some((expected.1, expected.2)),
    )
  }
  assert_eq(@strategy.graph_result_count(graph), 1)
  assert_eq(@strategy.graph_result_name(graph, 0), Some("answer"))
  assert_eq(@strategy.graph_result_task(graph, 0), Some(9))
  let occurrence = @strategy.graph_result_occurrence(graph, 0).unwrap()
  assert_true(
    physical_equal(
      owner,
      @execution.managed_result_occurrence_owner(occurrence),
    ),
  )
  assert_eq(
    @results.port_target(@execution.managed_result_occurrence_port(occurrence)),
    @pipeline.Step(9),
  )
  assert_eq(
    @strategy.graph_program_definition_cid(graph),
    prepared_client_identity(prepared).program_definition_cid,
  )
  let compilation = issue_prepared_client_task_compilation(
    prepared,
    run_materials_manifests(),
    client_standard_values_sequence_limits(),
    1000,
    1000,
    1000000,
    100000,
    100,
  ).unwrap()
  assert_eq(client_task_compilation_result_names(compilation), ["answer"])
  assert_true(
    @strategy.prepare_checked_debug_dag(
      checked,
      owners,
      9,
      100000,
      source_free_root=true,
    )
    is Err(Graph(TaskLimit)),
  )
  let run = open_prepared_source_free_client_run(prepared, {
    planning_work: 100000,
    attempts: 10,
    holdings: 10,
    transfer_bytes: 500000L,
    retained_bytes: 200000000L,
    execution_bytes: 536870912L,
  }).unwrap()
  let opened_graph = @strategy.captured_dag_graph(run)
  assert_true(
    @execution.managed_result_occurrence_same(
      @strategy.graph_result_occurrence(normal, 0).unwrap(),
      @strategy.graph_result_occurrence(opened_graph, 0).unwrap(),
    ),
  )
  @strategy.stop_captured_dag(run)
  @strategy.refresh_captured_retention(run)
  let usage = @resources.ledger_usage(@strategy.captured_dag_ledger(run))
  assert_eq(usage.attempts, 0)
  assert_eq(usage.holdings, 0)
  assert_eq(usage.held_bytes, 0L)
  assert_eq(usage.reserved_retention_bytes, 0L)
  assert_eq(usage.reserved_execution_bytes, 0L)
}

///|
test "a metered JOIN defers only its Result quote and both payloads keep the exact write bound" {
  let document =
    #|{"version":"actql/0.1","id":"result-quotes","stages":[{"id":"main","inputs":{},"steps":[{"as":"l","values":{"schema":{"k":{"type":"number","nullable":false}},"rows":[{"k":1},{"k":2}]}},{"as":"r","values":{"schema":{"k":{"type":"number","nullable":false}},"rows":[{"k":1},{"k":2}]}},{"as":"joined","from":"l","join":{"kind":"inner","with":"r","on":[{"left":"k","right":"k"}],"select":{"k":"left.k"}}},{"as":"separate","values":{"schema":{"k":{"type":"number","nullable":false}},"rows":[{"k":4},{"k":5}]}}],"results":{"joined":{"from":"joined","fields":["k"]},"separate":{"from":"separate","fields":["k"]}}}],"results":{"joined":{"from":{"stage":"main","result":"joined"}},"separate":{"from":{"stage":"main","result":"separate"}}}}
  let prepared = input_result_prepared(document)
  let graph = prepared_client_graph(prepared)
  assert_eq(@strategy.graph_result_count(graph), 2)
  assert_true(prepared_client_meters_inner_join(prepared))
  assert_eq(
    prepared_client_result_payload_quote(Some(prepared), "joined", true, 16.0),
    0.0,
  )
  assert_eq(
    prepared_client_result_payload_quote(Some(prepared), "separate", true, 16.0),
    16.0,
  )
  assert_eq(
    prepared_client_result_payload_quote(Some(prepared), "joined", false, 16.0),
    16.0,
  )

  let owner = @strategy.graph_task_owner(graph, 0).unwrap()
  let sequence = @lower.prepare_sequence(owner, run_materials_limits().sequence).unwrap()
  let contracts = @execution.admit_relation_registry(
    parse_plan_identity_value(
      compiler_registered_body_wire(),
      1000000,
      100000,
      100,
    ).unwrap(),
    parse_plan_identity_value(
      compiler_registered_values_wire(),
      1000000,
      100000,
      100,
    ).unwrap(),
    { max_body_bytes: 1000000, max_body_nodes: 100000, max_body_depth: 100, },
  ).unwrap()
  let retained = Array::makei(2, index => {
    let occurrence = @strategy.graph_result_occurrence(graph, index).unwrap()
    let port = @execution.managed_result_occurrence_port(occurrence)
    guard @results.port_target(port) is @pipeline.Step(step) else {
      abort("expected a Result produced by a step")
    }
    @lower.node_id(
      @lower.node_at(@lower.bound_preparation(owner), step).unwrap(),
    )
  })
  let generated = @execution.prepare_generated_sequence(
    contracts,
    sequence,
    [],
    retained,
    100000,
    10000,
  ).unwrap()
  let bounds = string_try_number_execution_limits()
  let completed = @execution.execute_generated_sequence(generated, [], bounds).unwrap()
  let wire : @execution.RowWireLimits = {
    max_columns: 10,
    max_order_work: 10000,
    max_bytes: 100000,
    max_nodes: 10000,
    max_depth: 100,
  }
  let limits : PublicationOutputExportLimits = {
    max_result_fields: 10,
    max_result_mapping_work: 10000,
    max_result_order_work: 10000,
    max_result_workspace_entries: 100,
    max_rows: 100,
    values: bounds.rows.output_values,
    payload_wire: wire,
    logical_wire: wire,
    schema: {
      max_fields: 10,
      max_bytes: 10000,
      max_nodes: 1000,
      max_depth: 10,
    },
    max_batch_bytes: 10000,
  }
  let (run, invocation, retention) = storage_binding_context()
  let cid = fn(ch : String) { "sha256:" + ch.repeat(64) }
  for result in 0..<2 {
    let selection = prepare_client_result_transformation(
      prepared, result, 100000, 10000, 100,
    ).unwrap()
    let target = @results.port_target(
      @execution.managed_result_occurrence_port(selection.occurrence),
    )
    let output = @execution.completed_output(completed, target).unwrap()
    let transform = start_client_result_transformation(
      selection, output, limits,
    ).unwrap()
    while !transform.advance(64).unwrap().0 {
      ()
    }
    let exported = transform.finish().unwrap()
    while exported.next().unwrap() is Some(_) {
      ()
    }
    exported.finish().unwrap() |> ignore
    let (name, expected) = if result == 0 {
      ("joined", "[{\"k\":1},{\"k\":2}]")
    } else {
      ("separate", "[{\"k\":4},{\"k\":5}]")
    }
    assert_eq(@strategy.graph_result_name(graph, result), Some(name))
    // A Result's sealed publication request always uses actual bytes, even
    // when the preflight quote is zero. One byte below its extent is refused.
    exported
    .issue_result_evidence(
      cid("1"),
      [cid("2")],
      @publication.publication_contract_identity(run),
      cid("4"),
      cid("5"),
      100000,
      10000,
      100,
    )
    .unwrap()
    exported.issue_artifact(invocation, retention, 100000, 10000, 100).unwrap()
    |> ignore
    assert_eq(exported.content_identity().unwrap().1, expected.length())
    assert_true(
      exported.prepare_payload_request(
        cid("a"),
        cid("b"),
        cid("c"),
        expected.length().to_int64() - 1L,
      )
      is Err(PayloadLimit),
    )
    let request = exported
      .prepare_payload_request(
        cid("a"),
        cid("b"),
        cid("c"),
        expected.length().to_int64(),
      )
      .unwrap()
    let replay = exported.replay_payload_request(request).unwrap()
    let actual = StringBuilder()
    while replay.next().unwrap() is Some(chunk) {
      actual.write_string(chunk)
    }
    actual.write_string(replay.finish().unwrap())
    assert_eq(actual.to_string(), expected)
    exported.cancel()
  }
}
