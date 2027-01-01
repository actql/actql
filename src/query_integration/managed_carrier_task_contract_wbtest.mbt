///|
test "the installed compute registry owns each checked Carrier task before a Run" {
  let (_, environment, limits) = local_effect_export_fixture(graph=true)
  let registry = @connector.prepare_capability_registry(
    [{ name: "local", acquisition: false, fixed_compute: true, effect: false, }],
    1,
    100,
  ).unwrap()
  let registration = @connector.capability_registration_at(registry, 0).unwrap()
  let capacity = @execution.execution_capacity(67108864L, 134217728L).unwrap()
  let providers = @installed_families.providers(capacity)
  let dispatch = dispatch_test_limits()
  for projection in ["node_rows", "edge_rows"] {
    let document =
      #|{"version":"actql/0.1","id":"carrier-task-entry","stages":[{
      #|  "id":"source","inputs":{},"steps":[
      #|    {"values":{"schema":{"k":{"type":"number","nullable":false}},"rows":[{"k":1}]},"as":"nodes"},
      #|    {"values":{"schema":{"k":{"type":"number","nullable":false},"src":{"type":"number","nullable":false},"dst":{"type":"number","nullable":false}},"rows":[{"k":2,"src":1,"dst":1}]},"as":"edges"},
      #|    {"graph":{"version":"actql-graph-constructor/0.1","nodes":[{"name":"N","from":"nodes","key":["k"],"labels":[{"name":"N","properties":{"mode":"all_columns"}}]}],"edges":[{"name":"E","from":"edges","key":["k"],"source":{"definition":"N","key":["src"]},"target":{"definition":"N","key":["dst"]},"labels":[{"name":"E","properties":{"mode":"all_columns"}}]}]},"as":"g"},
      #|    {"from":"g","PROJECT_CARRIER":true,"as":"rows"},
      #|    {"from":"rows","select":["id","labels"],"as":"selected"},
      #|    {"from":"selected","filter":"true","as":"out"}
      #|  ],"results":{"r":{"from":"out","fields":["id","labels"]}}
      #|}],"results":{"answer":{"from":{"stage":"source","result":"r"}}}}
    let prepared = @publication_host.prepare_effect_free_client_program(
      document.replace(old="PROJECT_CARRIER", new=projection),
      Json,
      environment,
      None,
      { ..limits.program, max_tasks: 12, max_graph_work: 100000, },
    ).unwrap()
    let graph = @publication_host.prepared_client_graph(prepared)
    let first = @strategy.graph_captured_prefix(graph)
    let count = @strategy.graph_task_count(graph)
    let sequences = []
    let mut carrier_tasks = 0
    for task in first..<count {
      let owner = @strategy.graph_task_owner(graph, task).unwrap()
      let interval = @strategy.graph_task_interval(graph, task).unwrap()
      let sequence = task_test_generated(owner)
      sequences.push(sequence)
      if interval.execution is CarrierTask {
        carrier_tasks += 1
        assert_eq(interval.end, interval.first + 1)
        let selected = @execution.borrow_generated_task_interval(
          sequence,
          owner,
          interval.first,
          interval.end,
        ).unwrap()
        assert_eq(
          providers
          .filter(provider => {
            @local_connector.managed_provider_accepts(provider, selected)
          })
          .length(),
          1,
        )
      }
    }
    assert_eq(carrier_tasks, 2)
    let projection_task = @strategy.graph_stage_operation_task(graph, 0, 3).unwrap()
    let suffix = @strategy.graph_stage_operation_task(graph, 0, 4).unwrap()
    assert_false(projection_task == suffix)
    assert_eq(@strategy.graph_stage_operation_task(graph, 0, 5), Some(suffix))
    let selected = @local_driver.prepare_local_dispatch_plan(
      graph,
      registry,
      registration,
      sequences,
      dispatch.local_execution,
      dispatch.guards,
      100000,
      managed_providers=providers,
    )
    assert_true(selected is Ok(_))
    let unowned = @local_driver.prepare_local_dispatch_plan(
      graph,
      registry,
      registration,
      sequences,
      dispatch.local_execution,
      dispatch.guards,
      100000,
    )
    let construction = @strategy.graph_stage_operation_task(graph, 0, 2).unwrap()
    assert_true(
      unowned is Err(UnsupportedManagedTask(task, 2)) && task == construction,
    )
  }
}
