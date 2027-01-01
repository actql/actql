///|
test "checked Lookups in one task preserve separate source originals and input slots" {
  let (environment, _) = client_keyed_plan_test_environment(declared=true)
  let document =
    #|{"version":"actql/0.1","id":"shared-task-lookups","stages":[{"id":"capture","inputs":{"files":{"connector":"lookup-fixture","resource":"files"}},"steps":[{"from":"files","filter":"id <> ''"},{"select":["id"],"as":"captured"}],"results":{"rows":{"from":"captured","fields":["id"]}}},{"id":"read","inputs":{"listed":{"result":{"stage":"capture","result":"rows"}},"remote_a":{"connector":"lookup-fixture","resource":"contents","request":{"tenant":"first"}},"remote_b":{"connector":"lookup-fixture","resource":"contents","request":{"tenant":"second"}}},"steps":[{"from":"listed","join":{"with":"remote_a","kind":"inner","on":[{"left":"id","right":"id"}],"select":{"id":"left.id","text":"right.text"}},"as":"a"},{"from":"listed","join":{"with":"remote_b","kind":"inner","on":[{"left":"id","right":"id"}],"select":{"id":"left.id","text":"right.text"}},"as":"b"},{"from":"a","join":{"with":"b","kind":"inner","max_output_rows":10,"on":[{"left":"id","right":"id"}],"select":{"id":"left.id","a":"left.text","b":"right.text"}},"as":"both"}],"results":{"rows":{"from":"both","fields":["id","a","b"]}}}],"results":{"answer":{"from":{"stage":"read","result":"rows"}}}}
  let prepared = prepare_effect_free_client_program(
    document,
    Json,
    environment,
    None,
    client_standard_program_preparation_limits(),
  ).unwrap()
  let direct = select_client_direct_acquisition_occurrences(prepared, 1000000).unwrap()
  let query = prepare_client_query_acquisition(prepared, 0, 0).unwrap()
  let graph = prepared_client_graph(prepared)
  let assessment = @planning.assess_checked_source_pushdown(
    QueryRoute(query),
    @strategy.graph_task_owner(graph, 0).unwrap(),
    None,
    {
      work: 1000,
      bindings: 100,
      name_bytes: 1000,
      expression: {
        max_work: 1000,
        max_nodes: 100,
        max_depth: 10,
        max_literal_nodes: 100,
        max_literal_text_bytes: 1000,
      },
    },
  ).unwrap()
  let graph = plan_client_source_decisions(
      direct,
      [QueryRead(query, assessment, UnspecifiedQueryPlacement)],
      1000000,
    )
    .unwrap()
    .bind()
    .unwrap()
  let task = @strategy.graph_stage_operation_task(graph, 1, 0).unwrap()
  assert_eq(@strategy.graph_stage_operation_task(graph, 1, 1), Some(task))
  let ports = @strategy_view.graph_bound_source_lookup_ports(graph, task).collect()
  guard ports is [(first, a), (second, b)] else {
    fail("both exact checked slots must be retained")
  }
  assert_true(first != second && a.input != b.input)
  assert_eq(a.consumer, task)
  assert_eq(b.consumer, task)
  assert_true(
    @strategy_view.graph_bound_source_lookup_ports(graph, 0).next() is None,
  )
  let decisions = graph.bound_source_decisions().unwrap()
  let (left, _) = decisions.direct_entry(0).unwrap()
  for step, (decision, slot) in ports {
    let bound = decisions.at(decision).unwrap()
    guard bound.delivery is @strategy_view.Lookup(_, binding, _) else {
      fail("the receiving port must borrow a Lookup decision")
    }
    assert_eq(@acquisition.keyed_join_step(binding.join), step)
    let original = @checked.source_execution_subject(bound.original)
    let lookup = prepare_client_keyed_acquisition(
      prepared,
      original.stage,
      original.input,
      1000000,
      join_step=Some(step),
    ).unwrap()
    let (selected, exact, original_decisions) = bound_client_keyed_source_port(
      lookup, graph,
    ).unwrap()
    assert_eq(selected, decision)
    assert_true(physical_equal(exact, slot))
    assert_true(physical_equal(original_decisions, decisions))
    assert_eq(
      original_decisions.lookup_left_acquisitions(selected).unwrap().to_owned(),
      [left],
    )
    assert_eq(
      @strategy.graph_task_input_origin_at(graph, task, slot.input),
      Some(@execution.DeclaredInput(slot.source_input)),
    )
  }
}
