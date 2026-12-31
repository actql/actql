///|
test "formal Graph Plan retains typed graph ports and keyed parallel-edge constructor without legacy conversion" {
  let (_, environment, limits) = local_effect_export_fixture(graph=true)
  let document =
    #|{"version":"actql/0.1","id":"keyed-graph-plan","stages":[{"id":"source","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false}},"rows":[{"id":1}]},"as":"nodes"},{"values":{"schema":{"key":{"type":"number","nullable":false},"src":{"type":"number","nullable":false},"dst":{"type":"number","nullable":false}},"rows":[{"key":10,"src":1,"dst":1},{"key":11,"src":1,"dst":1}]},"as":"edges"},{"graph":{"version":"actql-graph-constructor/0.1","nodes":[{"name":"N","from":"nodes","key":["id"],"labels":[{"name":"Node","properties":{"mode":"all_columns"}}]}],"edges":[{"name":"E","from":"edges","key":["key"],"source":{"definition":"N","key":["src"]},"target":{"definition":"N","key":["dst"]},"labels":[{"name":"R","properties":{"mode":"all_columns"}}]}]},"as":"g"},{"match_edges":{"definition":"E","label":"R","where":"key > 0","fields":["key"]},"as":"matched"}],"results":{"out":{"from":"matched","fields":["key"]}}}],"results":{"answer":{"from":{"stage":"source","result":"out"}}}}
  let prepared = @publication_host.prepare_effect_free_client_program(
    document,
    Json,
    environment,
    None,
    { ..limits.program, max_tasks: 10, max_graph_work: 100000, },
  ).unwrap()
  // The existing checked DAG owns all four tasks and the graph handoff.
  assert_eq(
    @strategy.graph_task_count(
      @publication_host.prepared_client_graph(prepared),
    ),
    4,
  )
  let sequence : @lower.SequenceLimits = {
    max_steps: 100,
    max_rows: 100,
    max_cells: 10000,
    max_bindings: 100,
    max_name_bytes: 100000,
    expressions: {
      max_nodes: 10000,
      max_work: 100000,
      max_depth: 100,
      max_literal_nodes: 10000,
      max_literal_text_bytes: 10000,
    },
  }
  let issued = @publication_host.issue_prepared_client_task_plan_graph(
    prepared, sequence, 1000000, 100000, 100,
  )
  if issued is Err(Fragment(UnrepresentableContract)) {
    fail("the new typed Graph task port has no representable contract")
  }
  assert_true(issued is Ok(_))
  let wire = @publication_host.client_task_plan_graph_wire(issued.unwrap())
  guard @json.parse(wire) is Object(plan) &&
    plan.get("nodes") is Some(Array(tasks)) &&
    tasks.length() == 4 &&
    tasks[2] is Object(producer) &&
    producer.get("pipeline") is Some(Object(construction_pipeline)) &&
    construction_pipeline.get("steps") is Some(Array(construction_steps)) &&
    !construction_steps.is_empty() &&
    construction_steps[0] is Object(construction) &&
    construction.get("id") is Some(String(construction_id)) &&
    construction.get("params") is Some(Object(construction_params)) &&
    construction_params.get("contract") is Some(contract) &&
    tasks[3] is Object(consumer) &&
    consumer.get("input_contracts") is Some(Object(input_contracts)) &&
    consumer.get("pipeline") is Some(Object(match_pipeline)) &&
    match_pipeline.get("steps") is Some(Array(match_steps)) &&
    !match_steps.is_empty() &&
    match_steps[0] is Object(match_step) &&
    match_step.get("params") is Some(Object(match_params)) &&
    plan.get("data_edges") is Some(Array(data_edges)) else {
    fail("expected the checked constructor and its exact Graph consumer")
  }
  assert_eq(construction.get("op"), Some(Json::string("BRIDGE.rows.to_graph")))
  assert_eq(
    construction.get("in"),
    Some(@json.parse("[\"input_0\",\"input_1\"]")),
  )
  let nodes =
    #|[{"definition":"N","input":0,"keys":[0],"properties":[0]}]
  let edges =
    #|[{"element":{"definition":"E","input":1,"keys":[1],"properties":[0,1,2]},"source":[2],"target":[0]}]
  assert_eq(construction_params.get("nodes"), Some(@json.parse(nodes)))
  assert_eq(construction_params.get("edges"), Some(@json.parse(edges)))
  let graph_edges = data_edges.filter(fn(edge) {
    edge is Object(fields) && fields.get("carrier") is Some(String("graph"))
  })
  guard graph_edges.length() == 1 &&
    graph_edges[0] is Object(edge) &&
    edge.get("from") is Some(Object(origin)) &&
    edge.get("to") is Some(Object(destination)) else {
    fail("expected one Graph handoff from the constructor to MATCH")
  }
  assert_eq(origin.get("node_id"), Some(Json::string("task_2")))
  assert_eq(origin.get("port"), Some(Json::string(construction_id)))
  assert_eq(destination.get("node_id"), Some(Json::string("task_3")))
  assert_eq(destination.get("port"), Some(Json::string("input_0")))
  let contract_cid = @identity.cid_value(
    @identity.from_json(contract, 10000, 100, 100000),
    100000,
    10000,
    100,
  )
  assert_eq(edge.get("contract_cid"), Some(Json::string(contract_cid)))
  assert_eq(input_contracts.get("input_0"), Some(Json::string(contract_cid)))
  assert_eq(match_params.get("definition"), Some(Json::string("E")))
  assert_true(wire.contains("actql-graph-contract/0.1"))
  assert_false(wire.contains("\"op\":\"BRIDGE.rows.to_property_graph\""))
  assert_false(wire.contains("actql-property-graph-contract/0.1"))
  assert_true(
    wire.contains(
      "\"key_contracts\":[{\"nullable\":false,\"type\":\"number\"}]",
    ),
  )
  assert_true(
    @publication_host.admit_prepared_client_task_plan_graph(
      prepared, wire, sequence, 1000000, 100000, 100,
    )
    is Ok(_),
  )
  assert_true(
    @publication_host.admit_prepared_client_task_plan_graph(
      prepared,
      wire.replace(
        old="BRIDGE.rows.to_graph",
        new="BRIDGE.rows.to_property_graph",
      ),
      sequence,
      1000000,
      100000,
      100,
    )
    is Err(MismatchedGraph),
  )
  let manifests = @publication_host.admit_client_compilation_manifests(
    @environment.compiler_grammar_manifest_wire(),
    @environment.compiler_barrier_contract_manifest_wire(),
    10000,
    1000,
    20,
  ).unwrap()
  let compilation = @publication_host.issue_prepared_client_task_compilation(
    prepared, manifests, sequence, 1000, 1000, 1000000, 100000, 100,
  )
  assert_true(compilation is Ok(_))
  let compiled = @publication.publication_contract_json(
    @publication_host.client_task_compilation_compiled_plan(
      compilation.unwrap(),
    ),
  )
  // The current contract is a pinned machine preimage, not a product-generated expectation.
  assert_true(
    compiled.contains(
      "\"aoa_contract_cid\":\"sha256:e18127ed4aa31d226bc9723f254dde57b645005eea0b1503bc99126783487335\"",
    ),
  )
  assert_eq(
    @publication_host.client_task_compilation_result_names(compilation.unwrap()),
    ["answer"],
  )
}

///|
test "current Graph and external TRAIL starts split before Relation filter" {
  let (_, environment, limits) = local_effect_export_fixture(graph=true)
  let document =
    #|{"version":"actql/0.1","id":"selected-current-trail","stages":[{"id":"seed_source","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false}},"rows":[{"id":1}]},"as":"nodes"},{"values":{"schema":{"key":{"type":"number","nullable":false},"src":{"type":"number","nullable":false},"dst":{"type":"number","nullable":false}},"rows":[{"key":10,"src":1,"dst":1}]},"as":"edges"},{"graph":{"version":"actql-graph-constructor/0.1","nodes":[{"name":"N","from":"nodes","key":["id"],"labels":[{"name":"Node","properties":{"mode":"all_columns"}}]}],"edges":[{"name":"E","from":"edges","key":["key"],"source":{"definition":"N","key":["src"]},"target":{"definition":"N","key":["dst"]},"labels":[{"name":"R","properties":{"mode":"all_columns"}}]}]},"as":"g"},{"from":"g","match_nodes":{"definition":"N","bindings":{"identity":"element"},"where":"true","fields":["element"]},"as":"seeds"}],"results":{"r":{"from":"seeds","fields":["element"]}}},{"id":"query","inputs":{"seeds":{"result":{"stage":"seed_source","result":"r"}}},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false}},"rows":[{"id":1}]},"as":"nodes"},{"values":{"schema":{"key":{"type":"number","nullable":false},"src":{"type":"number","nullable":false},"dst":{"type":"number","nullable":false}},"rows":[{"key":10,"src":1,"dst":1}]},"as":"edges"},{"graph":{"version":"actql-graph-constructor/0.1","nodes":[{"name":"N","from":"nodes","key":["id"],"labels":[{"name":"Node","properties":{"mode":"all_columns"}}]}],"edges":[{"name":"E","from":"edges","key":["key"],"source":{"definition":"N","key":["src"]},"target":{"definition":"N","key":["dst"]},"labels":[{"name":"R","properties":{"mode":"all_columns"}}]}]},"as":"g"},{"from":"g","traverse":{"start":{"from":"seeds","id":"element"},"direction":"out","min_hops":1,"max_hops":1,"path_mode":"trail","emit":"paths"},"as":"paths"},{"from":"paths","filter":"hop_count > 0","as":"out"}],"results":{"r":{"from":"out","fields":["hop_count"]}}}],"results":{"answer":{"from":{"stage":"query","result":"r"}}}}
  let prepared = @publication_host.prepare_effect_free_client_program(
    document,
    Json,
    environment,
    None,
    { ..limits.program, max_tasks: 20, max_graph_work: 100000, },
  ).unwrap()
  let graph = @publication_host.prepared_client_graph(prepared)
  assert_eq(@strategy.graph_task_count(graph), 9)
  assert_eq(@strategy.graph_task_unit_index(graph, 7), Some(1))
  assert_eq(
    @strategy.graph_task_interval(graph, 6).map(interval => {
      (interval.first, interval.end)
    }),
    Some((2, 3)),
  )
  assert_eq(
    @strategy.graph_task_interval(graph, 7).map(interval => {
      (interval.first, interval.end)
    }),
    Some((3, 4)),
  )
  assert_eq(@strategy.graph_task_input_count(graph, 7), Some(2))
  assert_eq(
    @strategy.graph_task_interval(graph, 8).map(interval => {
      (interval.first, interval.end)
    }),
    Some((4, 5)),
  )
}

///|
test "external Relation-selected subgraph keeps both checked input ports" {
  let (_, environment, limits) = local_effect_export_fixture(graph=true)
  let document =
    #|{"version":"actql/0.1","id":"selected-current-subgraph","stages":[{"id":"seed_source","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false}},"rows":[{"id":1}]},"as":"nodes"},{"values":{"schema":{"key":{"type":"number","nullable":false},"src":{"type":"number","nullable":false},"dst":{"type":"number","nullable":false}},"rows":[{"key":10,"src":1,"dst":1}]},"as":"edges"},{"graph":{"version":"actql-graph-constructor/0.1","nodes":[{"name":"N","from":"nodes","key":["id"],"labels":[{"name":"Node","properties":{"mode":"all_columns"}}]}],"edges":[{"name":"E","from":"edges","key":["key"],"source":{"definition":"N","key":["src"]},"target":{"definition":"N","key":["dst"]},"labels":[{"name":"R","properties":{"mode":"all_columns"}}]}]},"as":"g"},{"from":"g","match_nodes":{"definition":"N","bindings":{"identity":"element"},"where":"true","fields":["element"]},"as":"seeds"}],"results":{"r":{"from":"seeds","fields":["element"]}}},{"id":"query","inputs":{"seeds":{"result":{"stage":"seed_source","result":"r"}}},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false}},"rows":[{"id":1}]},"as":"nodes"},{"values":{"schema":{"key":{"type":"number","nullable":false},"src":{"type":"number","nullable":false},"dst":{"type":"number","nullable":false}},"rows":[{"key":10,"src":1,"dst":1}]},"as":"edges"},{"graph":{"version":"actql-graph-constructor/0.1","nodes":[{"name":"N","from":"nodes","key":["id"],"labels":[{"name":"Node","properties":{"mode":"all_columns"}}]}],"edges":[{"name":"E","from":"edges","key":["key"],"source":{"definition":"N","key":["src"]},"target":{"definition":"N","key":["dst"]},"labels":[{"name":"R","properties":{"mode":"all_columns"}}]}]},"as":"g"},{"from":"g","subgraph":{"nodes":{"from":"seeds","id":"element"}},"as":"slice"},{"from":"slice","match_nodes":{"definition":"N","where":"true","fields":["id"]},"as":"projected"},{"from":"projected","filter":"true","as":"out"}],"results":{"r":{"from":"out","fields":["id"]}}}],"results":{"answer":{"from":{"stage":"query","result":"r"}}}}
  let prepared = @publication_host.prepare_effect_free_client_program(
    document,
    Json,
    environment,
    None,
    { ..limits.program, max_tasks: 20, max_graph_work: 100000, },
  ).unwrap()
  let graph = @publication_host.prepared_client_graph(prepared)
  assert_eq(@strategy.graph_task_count(graph), 10)
  assert_eq(
    @strategy.graph_task_interval(graph, 7).map(interval => {
      (interval.first, interval.end)
    }),
    Some((3, 4)),
  )
  assert_eq(@strategy.graph_task_input_count(graph, 7), Some(2))
  let domain_at = fn(task : Int32) {
    let owner = @strategy.graph_task_owner(graph, task).unwrap()
    guard @lower.preparation_carrier_at(
        @lower.bound_preparation(owner),
        @pipeline.Step(2),
      )
      is Some(@carrier_contract.GraphValue(contract)) else {
      abort("expected keyed Graph carrier")
    }
    @carrier_contract.graph_domain(@carrier_contract.graph_definition(contract))
  }
  assert_eq(domain_at(2), domain_at(6))
}

///|
test "retained external Relation selector keeps its fused task and original producer ports" {
  let (_, environment, limits) = local_effect_export_fixture(graph=true)
  let document =
    #|{"version":"actql/0.1","id":"external-constructor-subgraph","stages":[
    #|{"id":"rows","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false}},"rows":[{"id":1}]},"as":"nodes"},{"values":{"schema":{"key":{"type":"number","nullable":false},"src":{"type":"number","nullable":false},"dst":{"type":"number","nullable":false}},"rows":[{"key":10,"src":1,"dst":1}]},"as":"edges"}],"results":{"nodes":{"from":"nodes","fields":["id"]},"edges":{"from":"edges","fields":["key","src","dst"]}}},
    #|{"id":"selections","inputs":{"nodes":{"result":{"stage":"rows","result":"nodes"}},"edges":{"result":{"stage":"rows","result":"edges"}}},"steps":[{"graph":{"version":"actql-graph-constructor/0.1","nodes":[{"name":"N","from":"nodes","key":["id"],"labels":[{"name":"Node","properties":{"mode":"all_columns"}}]}],"edges":[{"name":"E","from":"edges","key":["key"],"source":{"definition":"N","key":["src"]},"target":{"definition":"N","key":["dst"]},"labels":[{"name":"R","properties":{"mode":"all_columns"}}]}]},"as":"g"},{"from":"g","match_nodes":{"definition":"N","bindings":{"identity":"element"},"where":"true","fields":["element"]},"as":"selected"}],"results":{"r":{"from":"selected","fields":["element"]}}},
    #|{"id":"query","inputs":{"nodes":{"result":{"stage":"rows","result":"nodes"}},"edges":{"result":{"stage":"rows","result":"edges"}},"seeds":{"result":{"stage":"selections","result":"r"}}},"steps":[{"graph":{"version":"actql-graph-constructor/0.1","nodes":[{"name":"N","from":"nodes","key":["id"],"labels":[{"name":"Node","properties":{"mode":"all_columns"}}]}],"edges":[{"name":"E","from":"edges","key":["key"],"source":{"definition":"N","key":["src"]},"target":{"definition":"N","key":["dst"]},"labels":[{"name":"R","properties":{"mode":"all_columns"}}]}]},"as":"g"},{"from":"g","subgraph":{"nodes":{"from":"seeds","id":"element"}},"as":"slice"},{"from":"slice","match_nodes":{"definition":"N","where":"true","fields":["id"]},"as":"out"}],"results":{"r":{"from":"out","fields":["id"]}}}],"results":{"answer":{"from":{"stage":"query","result":"r"}}}}
  let preparation = @publication_host.prepare_effect_free_client_program(
    document,
    Json,
    environment,
    None,
    {
      ..limits.program,
      checking: {
        input: { ..limits.program.checking.input, max_stages: 3, },
        compilation: {
          ..limits.program.checking.compilation,
          structure: {
            ..limits.program.checking.compilation.structure,
            stages: 3,
          },
        },
      },
      max_tasks: 20,
      max_graph_work: 100000,
    },
  )
  if preparation is Err(Check(diagnostic)) {
    raise @program_check.diagnostic_cause(diagnostic)
  }
  let prepared = preparation.unwrap()
  let graph = @publication_host.prepared_client_graph(prepared)
  assert_eq(@strategy.graph_task_count(graph), 6)
  let program = @strategy.graph_program(graph)
  let owners = [
    @strategy.graph_task_owner(graph, 0).unwrap(),
    @strategy.graph_task_owner(graph, 2).unwrap(),
    @strategy.graph_task_owner(graph, 3).unwrap(),
  ]
  let requirement_inventory = @context.stage_requirement_operations(
    @program_check.requirements(program),
  )
  assert_eq(@context.operation_closure_count(requirement_inventory), 55)
  // Initial DAG admission still costs 99, including 55 contextual obligations
  // and the root Result. Private Result classification visits the producer
  // edges, then remaps each Values requirement to its own task. The earlier
  // 216-work plan did not map both private Results to exact task outputs.
  // Keep all earlier refusal cutpoints and check the new one-work boundary.
  for work in [0, 43, 66, 70, 99, 122, 126, 152, 153, 208, 209, 215, 216, 226] {
    assert_true(
      @strategy.prepare_checked_dag(
        program,
        owners,
        20,
        work,
        source_free_root=true,
      )
      is Err(WorkLimit),
    )
  }
  assert_true(
    @strategy.prepare_checked_dag(
      program,
      owners,
      5,
      227,
      source_free_root=true,
    )
    is Err(TaskLimit),
  )
  let bounded = checkpoint_graph_issue(
    @strategy.prepare_checked_dag(
      program,
      owners,
      6,
      227,
      source_free_root=true,
    ),
  )
  // Both plans bind separate Values producers, keep the selector fused and
  // give each step of the subsequent Carrier consumer its own task.
  let task_intervals = [
    (0, 1),
    (1, 2),
    (0, @lower.node_count(@lower.bound_preparation(owners[1]))),
    (0, 1),
    (1, 2),
    (2, 3),
  ]
  let task_stages = [0, 0, 1, 2, 2, 2]
  let task_operations = [1, 1, 10, 5, 11, 5]
  let ports = [
    (1, 2, 1, 1),
    (0, 2, 0, 0),
    (0, 3, 0, 0),
    (1, 3, 1, 1),
    (3, 4, 0, 0),
    (2, 4, 1, 1),
    (4, 5, 0, 1),
  ]
  for selected in [graph, bounded] {
    assert_true(physical_equal(@strategy.graph_program(selected), program))
    assert_eq(@strategy.graph_task_count(selected), 6)
    for task, interval in task_intervals {
      assert_eq(
        @strategy.graph_task_interval(selected, task).map(value => {
          (value.first, value.end)
        }),
        Some(interval),
      )
      assert_eq(
        @strategy.graph_task_unit_index(selected, task),
        Some(task_stages[task]),
      )
      assert_true(
        physical_equal(
          @strategy.graph_task_owner(selected, task).unwrap(),
          owners[task_stages[task]],
        ),
      )
      assert_eq(
        @strategy.graph_task_operation_count(selected, task),
        Some(task_operations[task]),
      )
      assert_eq(
        @strategy.graph_task_numeric_observation_count(selected, task),
        Some(0),
      )
    }
    assert_eq(
      @strategy.graph_stage_target_task(selected, 0, @pipeline.Step(0)),
      Some(0),
    )
    assert_eq(
      @strategy.graph_stage_target_task(selected, 0, @pipeline.Step(1)),
      Some(1),
    )
    assert_eq(@strategy.graph_task_input_count(selected, 4), Some(2))
    assert_eq(@strategy.graph_data_count(selected), ports.length())
    for index, (producer, consumer, input, step) in ports {
      let edge = @strategy.graph_data_at(selected, index).unwrap()
      assert_eq(
        (edge.producer, edge.consumer, edge.input, edge.target),
        (producer, consumer, input, @pipeline.Step(step)),
      )
    }
    assert_eq(@strategy.graph_control_count(selected), 2)
    assert_eq(@strategy.graph_result_count(selected), 1)
    assert_eq(@strategy.graph_result_task(selected, 0), Some(5))
  }
}
