///|
fn assert_data_set_steps_owned(
  graph : @strategy.CheckedDAG,
  step_count : Int32,
) -> Unit raise {
  for step in 0..<step_count {
    let task = @strategy.graph_stage_operation_task(graph, 0, step).unwrap()
    let interval = @strategy.graph_task_interval(graph, task).unwrap()
    assert_eq(interval.unit, 0)
    assert_true(interval.first <= step && step < interval.end)
  }
  let append = @strategy.graph_stage_operation_task(graph, 0, 2).unwrap()
  let owner = @strategy.graph_task_owner(graph, append).unwrap()
  let node = @lower.node_at(@lower.bound_preparation(owner), 2).unwrap()
  assert_eq(@lower.node_input_count(node), 2)
  assert_eq(@lower.node_input_target(node, 0), Some(@pipeline.Step(0)))
  assert_eq(@lower.node_input_target(node, 1), Some(@pipeline.Step(1)))
}

///|
test "independent ordered DATA machine Program owns every bounded Relation step" {
  // Authored independently of the query compiler: two Values roots, append,
  // one evaluated sort slot, ordering, projection and LIMIT. Expected public
  // rows are [{id: 1}]; packed execution separately checks that expectation.
  let document =
    #|{"version":"actql/0.1","id":"independent-data-set","stages":[{"id":"main","inputs":{},"steps":[{"as":"left","values":{"schema":{"id":{"type":"number","nullable":false}},"rows":[{"id":2}]}},{"as":"right","values":{"schema":{"id":{"type":"number","nullable":false}},"rows":[{"id":1}]}},{"from":"left","append":{"with":"right"},"as":"combined"},{"from":"combined","derive":{"sort_slot":{"add":[{"field":"id"},{"literal":1}]}},"as":"derived"},{"from":"derived","sort":[{"field":"sort_slot","dir":"asc","nulls":"first"}],"as":"ordered"},{"from":"ordered","select":["id"],"as":"projected"},{"from":"projected","take":{"count":1,"offset":0},"as":"limited"}],"results":{"rows":{"from":"limited","fields":["id"]}}}],"results":{"nodes":{"from":{"stage":"main","result":"rows"}}}}
  let environment = admit_client_check_environment(
    run_materials_environment_wire,
    run_materials_environment_cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let limits = run_materials_limits()
  let prepared = prepare_effect_free_client_program(
    document,
    Json,
    environment,
    None,
    limits.preparation,
  ).unwrap()
  let graph = prepared_client_graph(prepared)
  assert_data_set_steps_owned(graph, 7)
  let task_count = @strategy.graph_task_count(graph)
  assert_true(task_count > 0)
  let result_task = @strategy.graph_result_task(graph, 0).unwrap()
  assert_eq(
    @strategy.graph_task_target(graph, result_task),
    Some(@pipeline.Step(6)),
  )
  let compilation = issue_prepared_client_task_compilation(
    prepared,
    run_materials_manifests(),
    limits.sequence,
    1000,
    1000,
    1000000,
    100000,
    100,
  ).unwrap()
  assert_eq(client_task_compilation_result_names(compilation), ["nodes"])
  assert_true(
    prepare_effect_free_client_program(document, Json, environment, None, {
      ..limits.preparation,
      max_tasks: task_count - 1,
    })
    is Err(Graph(TaskLimit)),
  )
  let exact = prepare_effect_free_client_program(
    document,
    Json,
    environment,
    None,
    { ..limits.preparation, max_tasks: task_count, },
  ).unwrap()
  assert_eq(
    @strategy.graph_task_count(prepared_client_graph(exact)),
    task_count,
  )
}

///|
test "multiple Values roots retain an independently selected distinct aggregate" {
  // General GROUP now has a selected provider. The two Values roots, append,
  // and distinct aggregate retain exact task boundaries and result ownership.
  let document =
    #|{"version":"actql/0.1","id":"unselected-multi-root","stages":[{"id":"main","inputs":{},"steps":[{"as":"left","values":{"schema":{"id":{"type":"number","nullable":false}},"rows":[{"id":2}]}},{"as":"right","values":{"schema":{"id":{"type":"number","nullable":false}},"rows":[{"id":1}]}},{"from":"left","append":{"with":"right"},"as":"combined"},{"from":"combined","group":{"by":[],"aggregates":{"total":{"fn":"count","field":"id","distinct":true}}},"as":"summed"}],"results":{"rows":{"from":"summed","fields":["total"]}}}],"results":{"answer":{"from":{"stage":"main","result":"rows"}}}}
  let environment = admit_client_check_environment(
    run_materials_environment_wire,
    run_materials_environment_cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let prepared = prepare_effect_free_client_program(
    document,
    Json,
    environment,
    None,
    run_materials_limits().preparation,
  ).unwrap()
  let graph = prepared_client_graph(prepared)
  assert_data_set_steps_owned(graph, 4)
  let result = @strategy.graph_result_task(graph, 0).unwrap()
  assert_eq(@strategy.graph_task_target(graph, result), Some(@pipeline.Step(3)))
  let limits = run_materials_limits()
  let compilation = issue_prepared_client_task_compilation(
    prepared,
    run_materials_manifests(),
    limits.sequence,
    1000,
    1000,
    1000000,
    100000,
    100,
  ).unwrap()
  assert_eq(client_task_compilation_result_names(compilation), ["answer"])
}
