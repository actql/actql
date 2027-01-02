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
test "retained external Relation selector keeps its original producer and receiving ports" {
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
  let program = @strategy.graph_program(graph)
  let owners = Array::makei(3, stage => {
    let task = @strategy.graph_stage_operation_task(graph, stage, 0).unwrap()
    @strategy.graph_task_owner(graph, task).unwrap()
  })
  let requirement_inventory = @context.stage_requirement_operations(
    @program_check.requirements(program),
  )
  assert_eq(@context.operation_closure_count(requirement_inventory), 55)

  let task_count = @strategy.graph_task_count(graph)
  let plan_at = (max_tasks, max_work) => {
    @strategy.prepare_checked_dag(
      program,
      owners,
      max_tasks,
      max_work,
      source_free_root=true,
    )
  }
  // Keep the original work-refusal cutpoints. Find the exact budget for the
  // checked partition so the adjacent boundary remains covered.
  for work in [0, 43, 66, 70, 99, 122, 126, 152, 153, 208, 209, 215, 216, 226] {
    assert_true(plan_at(task_count, work) is Err(WorkLimit))
  }
  let mut short = 226
  // The checked graph first admitted work 255 on the linked baseline.
  let mut exact = 256
  while short + 1 < exact {
    let trial = short + (exact - short) / 2
    match plan_at(task_count, trial) {
      Ok(_) => exact = trial
      Err(WorkLimit) => short = trial
      Err(_) =>
        fail("the original graph must fail only on the candidate work budget")
    }
  }
  assert_true(plan_at(task_count, exact - 1) is Err(WorkLimit))
  assert_true(plan_at(task_count - 1, exact) is Err(TaskLimit))
  let bounded = checkpoint_graph_issue(plan_at(task_count, exact))

  // Each tuple uses the original Unit and operation coordinates. Consumer
  // operands identify nodes, edges, and the retained selector independently
  // of the assigned Task number or its actual input slot.
  let dependencies = [
    (0, 0, 1, 0, 0), // rows/nodes -> selections/Graph nodes
    (0, 1, 1, 0, 1), // rows/edges -> selections/Graph edges
    (1, 0, 1, 1, 0), // selections/Graph -> MATCH
    (0, 0, 2, 0, 0), // rows/nodes -> query/Graph nodes
    (0, 1, 2, 0, 1), // rows/edges -> query/Graph edges
    (2, 0, 2, 1, 0), // query/Graph -> SUBGRAPH
    (1, 1, 2, 1, 1), // selections/r -> SUBGRAPH selector
    (2, 1, 2, 2, 0), // query/SUBGRAPH -> MATCH
  ]
  for selected in [graph, bounded] {
    assert_true(physical_equal(@strategy.graph_program(selected), program))
    let covered = Set([])
    let operations_per_stage = [0, 0, 0]
    for task in 0..<@strategy.graph_task_count(selected) {
      let interval = @strategy.graph_task_interval(selected, task).unwrap()
      let owner = owners[interval.unit]
      assert_true(
        physical_equal(
          @strategy.graph_task_owner(selected, task).unwrap(),
          owner,
        ),
      )
      for step in interval.first..<interval.end {
        assert_eq(
          @strategy.graph_stage_operation_task(selected, interval.unit, step),
          Some(task),
        )
        assert_false(covered.contains((interval.unit, step)))
        covered.insert((interval.unit, step))
      }
      operations_per_stage[interval.unit] += @strategy.graph_task_operation_count(
        selected, task,
      ).unwrap()
      assert_eq(
        @strategy.graph_task_numeric_observation_count(selected, task),
        Some(0),
      )
    }
    for stage, steps in [2, 2, 3] {
      for step in 0..<steps {
        assert_true(covered.contains((stage, step)))
      }
    }
    assert_eq(covered.length(), 7)
    assert_eq(operations_per_stage, [2, 10, 21])

    let seen = Set([])
    for index in 0..<@strategy.graph_data_count(selected) {
      let edge = @strategy.graph_data_at(selected, index).unwrap()
      let producer = @strategy.graph_task_unit_index(selected, edge.producer).unwrap()
      let consumer = @strategy.graph_task_unit_index(selected, edge.consumer).unwrap()
      guard edge.target is @pipeline.Step(target) &&
        @strategy.data_edge_input_origin(edge)
        is @execution.OperationOperand(step, operand) else {
        fail("expected an exact checked producer Step and consumer operand")
      }
      let dependency = (producer, target, consumer, step, operand)
      assert_true(dependencies.contains(dependency))
      assert_false(seen.contains(dependency))
      seen.insert(dependency)
      assert_eq(
        @strategy.graph_stage_operation_task(selected, producer, target),
        Some(edge.producer),
      )
      assert_eq(
        @strategy.graph_stage_operation_task(selected, consumer, step),
        Some(edge.consumer),
      )
      assert_eq(
        @strategy.graph_task_input_origin_at(
          selected,
          edge.consumer,
          edge.input,
        ),
        Some(@execution.OperationOperand(step, operand)),
      )
    }
    assert_eq(seen.length(), dependencies.length())
    let subgraph = @strategy.graph_stage_operation_task(selected, 2, 1).unwrap()
    assert_eq(@strategy.graph_task_input_count(selected, subgraph), Some(2))
    assert_eq(@strategy.graph_control_count(selected), 2)
    assert_eq(@strategy.graph_result_count(selected), 1)
    assert_eq(@strategy.graph_result_name(selected, 0), Some("answer"))
    assert_eq(
      @strategy.graph_result_task(selected, 0),
      @strategy.graph_stage_operation_task(selected, 2, 2),
    )
  }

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
    provider_factory=capacity => {
      [
        @local_sga_provider.provider(
          carrier_graph_storage_limits(),
          4096L,
          capacity,
        ),
      ]
    },
  ).unwrap()
  let run = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(setup),
  )
  assert_true(physical_equal(graph, @strategy.captured_dag_graph(run)))
  let installed = @builtin.configured_local_module(
    @builtin.configured_host_modules(setup),
  ).unwrap()
  let ledger = @strategy.captured_dag_ledger(run)
  let before = @resources.ledger_usage(ledger)
  let edges = Map([])
  for index in 0..<@strategy.graph_data_count(graph) {
    let edge = @strategy.graph_data_at(graph, index).unwrap()
    edges[(edge.consumer, edge.input)] = edge.producer
  }
  let outputs : Map[Int32, @local_driver.LocalManagedAvailableOutput[Int32]] = Map([],
  )
  let rows : Map[Int32, Array[String]] = Map([])
  let closes : Array[(Int32, () -> Unit)] = []
  for _ in 0..<task_count {
    let task = @strategy.next_captured_task(run).unwrap()
    assert_false(outputs.contains(task))
    let producers = Array::makei(
      @strategy.graph_task_input_count(graph, task).unwrap(),
      slot => edges.get((task, slot)).unwrap(),
    )
    let inputs = producers.map(producer => outputs.get(producer).unwrap())
    let relation_rows = producers.filter_map(producer => rows.get(producer))
    let obligations = graph_publication_obligations(run, true)
    let owner = @strategy.graph_task_owner(graph, task).unwrap()
    let target = @strategy.captured_task_target(run, task).unwrap()
    let carrier = @lower.preparation_carrier_at(
      @lower.bound_preparation(owner),
      target,
    ).unwrap()
    if @carrier_contract.kind(carrier) is GraphKind {
      let (operations, output, material) = run_local_managed_carrier_test_task(
        installed,
        run,
        task,
        inputs,
        relation_rows,
        obligations?,
      )
      outputs[task] = @local_driver.local_managed_carrier_output(
        output, material,
      )
      closes.push(
        (
          task,
          () => {
            (operations.close)()
            (operations.cleanup_refresh)() |> ignore
          },
        ),
      )
    } else {
      let live = Ref(true)
      let (operations, output) = run_local_managed_test_task(
        installed,
        run,
        task,
        [],
        relation_rows,
        task,
        live,
        obligations?,
        ordered_outputs=Some(inputs),
      )
      outputs[task] = @local_driver.local_managed_relation_output(output)
      rows[task] = local_managed_test_rows(operations)
      closes.push(
        (
          task,
          () => {
            live.val = false
            (operations.close)()
            (operations.cleanup_refresh)() |> ignore
          },
        ),
      )
    }
    assert_true(@strategy.captured_task_completed(run, task))
  }
  let result_task = @strategy.graph_result_task(graph, 0).unwrap()
  assert_eq(rows.get(result_task), Some(["{\"id\":1}"]))
  assert_eq(@strategy.next_captured_task(run), None)
  assert_eq(
    @resources.ledger_usage(ledger).attempts - before.attempts,
    task_count,
  )
  for offset in 0..<closes.length() {
    let (task, close) = closes[closes.length() - 1 - offset]
    @strategy.close_captured_task_output(run, task)
    close()
  }
  @strategy.stop_captured_dag(run)
  @strategy.refresh_captured_retention(run)
  let after = @resources.ledger_usage(ledger)
  assert_eq(
    (
      after.held_bytes,
      after.reserved_transfer_bytes,
      after.reserved_retention_bytes,
      after.reserved_execution_bytes,
    ),
    (0L, 0L, 0L, 0L),
  )
}
