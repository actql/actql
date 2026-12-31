///|
test "named prefix and limited primary Results compile through the normal task owner" {
  let document =
    #|{"version":"actql/0.1","id":"prefix-results","stages":[{"id":"main","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false},"amount":{"type":"number","nullable":true}},"rows":[{"id":3,"amount":30},{"id":1,"amount":null},{"id":2,"amount":20},{"id":3,"amount":30}]},"as":"source"},{"from":"source","sort":[{"field":"id","dir":"asc","nulls":"first"}]},{"select":["id","amount"],"as":"original"},{"take":{"count":1,"offset":0},"as":"limited"}],"results":{"original":{"from":"original","fields":["id","amount"]},"limited":{"from":"limited","fields":["id","amount"]}}}],"results":{"original":{"from":{"stage":"main","result":"original"}},"answer":{"from":{"stage":"main","result":"limited"}}}}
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
  let compilation = issue_prepared_client_task_compilation(
    prepared,
    run_materials_manifests(),
    limits.sequence,
    1000,
    1000,
    1000000,
    100000,
    100,
  )
  let compilation = match compilation {
    Ok(value) => value
    Err(Plan(TaskGraph(Root(Root(RequiresResultTransformation))))) =>
      fail("prefix requires Result transformation")
    Err(Plan(TaskGraph(Root(Root(TaskFragment(_)))))) =>
      fail("prefix Result task fragment rejected")
    Err(Plan(TaskGraph(Root(Root(ResultPlan(_)))))) =>
      fail("prefix Result Plan rejected")
    Err(Plan(TaskGraph(Root(Root(_))))) =>
      fail("prefix direct Result root rejected")
    Err(Plan(TaskGraph(Root(Transformation(_))))) =>
      fail("prefix transformation rejected")
    Err(Plan(TaskGraph(Fragment(_)))) => fail("task fragment rejected")
    Err(Plan(TaskGraph(_))) => fail("another task graph issue")
    Err(Plan(_)) => fail("another executable Plan issue")
    Err(_) => fail("another task compilation issue")
  }
  let names = client_task_compilation_result_names(compilation)
  assert_eq(names.length(), 2)
  assert_true(names.contains("answer") && names.contains("original"))
  let graph = prepared_client_graph(prepared)
  assert_eq(@strategy.graph_task_count(graph), 2)
  let prefix = @strategy.graph_task_interval(graph, 0).unwrap()
  let suffix = @strategy.graph_task_interval(graph, 1).unwrap()
  assert_eq((prefix.first, prefix.end), (0, 3))
  assert_eq((suffix.first, suffix.end), (3, 4))
  for result in 0..<prepared_client_result_count(prepared) {
    let task = @strategy.graph_result_task(graph, result).unwrap()
    let occurrence = @strategy.graph_result_occurrence(graph, result).unwrap()
    assert_eq(
      @strategy.graph_task_target(graph, task),
      Some(
        @results.port_target(
          @execution.managed_result_occurrence_port(occurrence),
        ),
      ),
    )
  }
  assert_true(
    prepare_effect_free_client_program(document, Json, environment, None, {
      ..limits.preparation,
      max_tasks: 1,
    })
    is Err(Graph(TaskLimit)),
  )
  // A final-only linear Relation remains one task. Intermediate Results,
  // not the operation spelling or a new source mode, require this split.
  let final_only = document.replace(
    old="\"original\":{\"from\":{\"stage\":\"main\",\"result\":\"original\"}},",
    new="",
  )
  let final_prepared = prepare_effect_free_client_program(
    final_only,
    Json,
    environment,
    None,
    limits.preparation,
  ).unwrap()
  assert_eq(
    @strategy.graph_task_count(prepared_client_graph(final_prepared)),
    1,
  )
}

///|
test "a shared Relation JOIN retains its sorted prefix before LIMIT" {
  // A single producer supplies both join inputs. This independent machine
  // Program exercises task ownership without using the query lowerer.
  let document =
    #|{"version":"actql/0.1","id":"shared-prefix-results","stages":[{"id":"base","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false}},"rows":[{"id":3},{"id":1},{"id":2},{"id":3}]},"as":"source"}],"results":{"rows":{"from":"source","fields":["id"]}}},{"id":"main","inputs":{"l":{"result":{"stage":"base","result":"rows"}},"r":{"result":{"stage":"base","result":"rows"}}},"steps":[{"from":"l","join":{"with":"r","kind":"inner","on":[{"left":"id","right":"id"}],"max_output_rows":1000,"select":{"id":"left.id"}},"as":"joined"},{"from":"joined","sort":[{"field":"id","dir":"asc","nulls":"first"}]},{"select":["id"],"as":"original"},{"take":{"count":1,"offset":0},"as":"limited"}],"results":{"original":{"from":"original","fields":["id"]},"limited":{"from":"limited","fields":["id"]}}}],"results":{"original":{"from":{"stage":"main","result":"original"}},"answer":{"from":{"stage":"main","result":"limited"}}}}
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
  match
    issue_prepared_client_task_compilation(
      prepared,
      run_materials_manifests(),
      limits.sequence,
      1000,
      1000,
      1000000,
      100000,
      100,
    ) {
    Ok(_) => ()
    Err(Plan(TaskGraph(Root(Root(RequiresResultTransformation))))) =>
      fail("JOIN prefix requires Result transformation")
    Err(Plan(TaskGraph(Root(Root(TaskFragment(_)))))) =>
      fail("JOIN prefix task fragment rejected")
    Err(Plan(TaskGraph(Root(Root(ResultPlan(_)))))) =>
      fail("JOIN prefix Result Plan rejected")
    Err(_) => fail("another JOIN prefix task compilation issue")
  }
  let graph = prepared_client_graph(prepared)
  assert_eq(@strategy.graph_task_count(graph), 3)
  let prefix = @strategy.graph_task_interval(graph, 1).unwrap()
  let suffix = @strategy.graph_task_interval(graph, 2).unwrap()
  assert_eq((prefix.unit, prefix.first, prefix.end), (1, 0, 3))
  assert_eq((suffix.unit, suffix.first, suffix.end), (1, 3, 4))
  assert_true(
    prepare_effect_free_client_program(document, Json, environment, None, {
      ..limits.preparation,
      max_tasks: 2,
    })
    is Err(Graph(TaskLimit)),
  )
  for result in 0..<prepared_client_result_count(prepared) {
    let task = @strategy.graph_result_task(graph, result).unwrap()
    let occurrence = @strategy.graph_result_occurrence(graph, result).unwrap()
    assert_eq(
      @strategy.graph_task_target(graph, task),
      Some(
        @results.port_target(
          @execution.managed_result_occurrence_port(occurrence),
        ),
      ),
    )
  }
}

///|
test "a fused task borrows distinct authored result operands through one checked port list" {
  let document =
    #|{"version":"actql/0.1","id":"fused-result-inputs","stages":[{"id":"base","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false}},"rows":[{"id":1}]},"as":"seed"}],"results":{"left_side":{"from":"seed","fields":["id"]},"right_side":{"from":"seed","fields":["id"]}}},{"id":"main","inputs":{"l":{"result":{"stage":"base","result":"left_side"}},"r":{"result":{"stage":"base","result":"right_side"}}},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false}},"rows":[{"id":1}]},"as":"entry"},{"from":"entry","join":{"with":"l","kind":"inner","on":[{"left":"id","right":"id"}],"max_output_rows":1000,"select":{"id":"left.id"}},"as":"first"},{"from":"first","join":{"with":"r","kind":"inner","on":[{"left":"id","right":"id"}],"max_output_rows":1000,"select":{"id":"left.id"}},"as":"last"}],"results":{"anchor":{"from":"entry","fields":["id"]},"answer":{"from":"last","fields":["id"]}}}],"results":{"anchor":{"from":{"stage":"main","result":"anchor"}},"answer":{"from":{"stage":"main","result":"answer"}}}}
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
  let last = @strategy.graph_stage_operation_task(graph, 1, 2).unwrap()
  assert_eq(@strategy.graph_stage_operation_task(graph, 1, 1), Some(last))
  let interval = @strategy.graph_task_interval(graph, last).unwrap()
  assert_eq((interval.unit, interval.first, interval.end), (1, 1, 3))
  assert_eq(@strategy.graph_task_input_count(graph, last), Some(3))
  assert_eq(
    @strategy.graph_task_input_origin_at(graph, last, 0),
    Some(OperationOperand(1, 0)),
  )
  assert_eq(
    @strategy.graph_task_input_origin_at(graph, last, 1),
    Some(OperationOperand(1, 1)),
  )
  assert_eq(
    @strategy.graph_task_input_origin_at(graph, last, 2),
    Some(OperationOperand(2, 1)),
  )
  let borrowed = []
  for edge in 0..<@strategy.graph_data_count(graph) {
    let original = @strategy.graph_data_at(graph, edge).unwrap()
    if original.consumer == last &&
      @strategy_view.graph_result_input_port(graph, edge) is Ok(Some(port)) {
      borrowed.push((original.input, @results.name(@results.port_result(port))))
    }
  }
  assert_eq(borrowed, [(1, "left_side"), (2, "right_side")])
  let bundle = issue_prepared_client_task_compilation(
    prepared,
    run_materials_manifests(),
    limits.sequence,
    1000,
    1000,
    1000000,
    100000,
    100,
  ).unwrap()
  assert_eq(client_task_compilation_result_names(bundle), ["anchor", "answer"])
  let fragment = issue_prepared_client_task_fragment(
    prepared,
    last,
    limits.sequence,
    1000000,
    100000,
    100,
  ).unwrap()
  let body = parse_plan_identity_value(fragment.wire, 1000000, 100000, 100).unwrap()
  let pipeline = @canonical.object_field(body, "pipeline").unwrap()
  guard @canonical.object_field(pipeline, "steps")
    is Some(@canonical.Array(steps)) else {
    fail("missing the checked fused fragment")
  }
  let joins = []
  for node in @canonical.array_values(steps) {
    if @canonical.object_field(node, "op")
      is Some(@canonical.String("REL.join")) {
      guard @canonical.object_field(node, "in")
        is Some(@canonical.Array(inputs)) else {
        fail("missing the checked Join inputs")
      }
      joins.push(
        @canonical.array_values(inputs).map(input => {
          guard input is @canonical.String(label) else {
            fail("missing input label")
          }
          label
        }),
      )
    }
  }
  let owner = @strategy.graph_task_owner(graph, last).unwrap()
  let first = @lower.node_at(@lower.bound_preparation(owner), 1).unwrap()
  assert_eq(joins, [["input_0", "input_1"], [@lower.node_id(first), "input_2"]])
}
