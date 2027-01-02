///|
fn debug_graph_stage_owners(
  prepared : PreparedClientProgram,
) -> Array[@lower.BoundPrepared] {
  let graph = prepared_client_graph(prepared)
  let checked = @strategy.graph_program(graph)
  let owners = []
  for stage in 0..<@checked.unit_count(checked) {
    let pipeline = @checked.unit_pipeline(checked, stage).unwrap()
    let task = if @pipeline.step_count(pipeline) > 0 {
      @strategy.graph_stage_operation_task(graph, stage, 0).unwrap()
    } else {
      // This fixture's input-only Stage retains its first original port.
      @strategy.graph_stage_target_task(graph, stage, @pipeline.Input(0)).unwrap()
    }
    owners.push(@strategy.graph_task_owner(graph, task).unwrap())
  }
  owners
}

///|
let debug_graph_chain_document : String =
  #|{"version":"actql/0.1","id":"debug-original-chain","stages":[{"id":"main","inputs":{},"steps":[{"as":"original","values":{"schema":{"id":{"type":"number","nullable":false}},"rows":[{"id":1},{"id":2}]}},{"from":"original","filter":"id > 1","as":"filtered"},{"from":"filtered","select":["id"],"as":"selected"}],"results":{"rows":{"from":"selected","fields":["id"]}}}],"results":{"answer":{"from":{"stage":"main","result":"rows"}}}}

///|
test "Debug prepares real selected operations before work while Normal remains fused" {
  let prepared = input_result_prepared(debug_graph_chain_document)
  let normal = prepared_client_graph(prepared)
  let owners = debug_graph_stage_owners(prepared)
  let checked = @strategy.graph_program(normal)
  let debug = @strategy.prepare_checked_debug_dag(
    checked,
    owners,
    16,
    100000,
    source_free_root=true,
  ).unwrap()
  assert_eq(@strategy.graph_task_count(normal), 1)
  let interval = @strategy.graph_task_interval(normal, 0).unwrap()
  assert_eq((interval.unit, interval.first, interval.end), (0, 0, 3))
  assert_true(@strategy.graph_task_interval(normal, -1) is None)
  assert_true(@strategy.graph_task_interval(normal, 1) is None)
  assert_eq(@strategy.graph_task_count(debug), 3)
  assert_true(physical_equal(@strategy.graph_program(debug), checked))
  for step in 0..<3 {
    let interval = @strategy.graph_task_interval(debug, step).unwrap()
    assert_eq(
      (interval.unit, interval.first, interval.end),
      (0, step, step + 1),
    )
    assert_eq(
      @strategy.graph_task_target(debug, step),
      Some(@pipeline.Step(step)),
    )
    assert_true(
      physical_equal(
        @strategy.graph_task_owner(debug, step).unwrap(),
        owners[0],
      ),
    )
    assert_eq(@strategy.graph_stage_operation_task(debug, 0, step), Some(step))
  }
  assert_eq(@strategy.graph_data_count(debug), 2)
  assert_true(@strategy.graph_ordered_inputs_complete(debug))
  let old = @strategy.graph_result_occurrence(normal, 0).unwrap()
  let next = @strategy.graph_result_occurrence(debug, 0).unwrap()
  // These are two before-compilation candidates, not an existing Run replan.
  // The ordinary constructor issues each candidate's private occurrence; both
  // retain the SAME checked public ResultPort and lower owner through remap.
  assert_true(
    physical_equal(
      @execution.managed_result_occurrence_port(old),
      @execution.managed_result_occurrence_port(next),
    ),
  )
  assert_true(
    physical_equal(
      @execution.managed_result_occurrence_owner(old),
      @execution.managed_result_occurrence_owner(next),
    ),
  )
  assert_eq(@execution.managed_result_occurrence_name(next), "answer")
}

///|
test "Debug keeps original repeated peer ports and effective parameter owners" {
  let prepared = structural_explanation_prepared(
    "{\"gt\":[{\"field\":\"id\"},{\"$param\":\"threshold\"}]}",
    parameter=true,
  )
  let normal = prepared_client_graph(prepared)
  let owners = debug_graph_stage_owners(prepared)
  let debug = @strategy.prepare_checked_debug_dag(
    @strategy.graph_program(normal),
    owners,
    16,
    100000,
    source_free_root=true,
  ).unwrap()
  assert_eq(@strategy.graph_task_count(debug), 4)
  assert_eq(@strategy.graph_task_input_count(debug, 3), Some(2))
  let mut left = -1
  let mut right = -1
  for index in 0..<@strategy.graph_data_count(debug) {
    let edge = @strategy.graph_data_at(debug, index).unwrap()
    if edge.consumer == 3 && edge.input == 0 {
      left = edge.producer
    }
    if edge.consumer == 3 && edge.input == 1 {
      right = edge.producer
    }
  }
  assert_eq(left, 2)
  assert_eq(right, 0)
  assert_true(@strategy.graph_ordered_inputs_complete(debug))
  for task in 0..<4 {
    assert_true(
      physical_equal(
        @strategy.graph_task_owner(debug, task).unwrap(),
        owners[0],
      ),
    )
  }
  let foreign = structural_explanation_prepared(
    "{\"gt\":[{\"field\":\"id\"},{\"$param\":\"threshold\"}]}",
    parameter=true,
  )
  assert_true(
    @strategy.prepare_checked_debug_dag(
      @strategy.graph_program(normal),
      debug_graph_stage_owners(foreign),
      16,
      100000,
      source_free_root=true,
    )
    is Err(Graph(ForeignPipeline(0))),
  )
}

///|
test "Debug preserves input-only identity and refuses insufficient task or work construction" {
  let input = input_result_prepared(input_result_document)
  let debug = @strategy.prepare_checked_debug_dag(
    @strategy.graph_program(input.graph),
    debug_graph_stage_owners(input),
    16,
    100000,
    source_free_root=true,
  ).unwrap()
  assert_eq(@strategy.graph_task_count(debug), 2)
  assert_eq(@strategy.graph_task_target(debug, 1), Some(@pipeline.Input(0)))
  let interval = @strategy.graph_task_interval(debug, 1).unwrap()
  assert_eq((interval.unit, interval.first, interval.end), (1, 0, 0))
  let prepared = input_result_prepared(debug_graph_chain_document)
  let checked = @strategy.graph_program(prepared.graph)
  let owners = debug_graph_stage_owners(prepared)
  assert_true(
    @strategy.prepare_checked_debug_dag(
      checked,
      owners,
      2,
      100000,
      source_free_root=true,
    )
    is Err(Graph(TaskLimit)),
  )
  assert_true(
    @strategy.prepare_checked_debug_dag(
      checked,
      owners,
      16,
      0,
      source_free_root=true,
    )
    is Err(Graph(WorkLimit)),
  )
  assert_eq(@strategy.graph_task_count(prepared.graph), 1)
}

///|
test "Debug missing selected provider remains a boundary capability refusal" {
  let prepared = client_composed_infer_test_program()
  assert_true(
    @strategy.prepare_checked_debug_dag(
      @strategy.graph_program(prepared.graph),
      debug_graph_stage_owners(prepared),
      32,
      100000,
      source_free_root=true,
    )
    is Err(BoundaryUnavailable(_, _)),
  )
  // This is checked graph preparation only. No Model constructor/provider,
  // Source, Run, Sample, control operation or execution has been invoked.
}

///|
test "checked intervals retain each named intermediate output and receiving edge" {
  let document =
    #|{"version":"actql/0.1","id":"task-interval-output-ports","stages":[{"id":"main","inputs":{},"steps":[{"as":"seed","values":{"schema":{"id":{"type":"number","nullable":false},"aux":{"type":"number","nullable":false}},"rows":[{"id":1,"aux":9}]}},{"from":"seed","filter":"id > 0","as":"middle"},{"from":"middle","select":["id"],"as":"last"}],"results":{"ids":{"from":"middle","fields":["id"]},"extra":{"from":"middle","fields":["aux"]},"final":{"from":"last","fields":["id"]}}},{"id":"first","inputs":{"received":{"result":{"stage":"main","result":"ids"}}},"steps":[],"results":{"rows":{"from":"received","fields":["id"]}}},{"id":"second","inputs":{"received":{"result":{"stage":"main","result":"extra"}}},"steps":[],"results":{"rows":{"from":"received","fields":["aux"]}}}],"results":{"ids":{"from":{"stage":"main","result":"ids"}},"extra":{"from":{"stage":"main","result":"extra"}},"final":{"from":{"stage":"main","result":"final"}},"first":{"from":{"stage":"first","result":"rows"}},"second":{"from":{"stage":"second","result":"rows"}}}}
  let graph = input_result_prepared(document).graph
  let producer = @strategy.graph_stage_operation_task(graph, 0, 1).unwrap()
  let interval = @strategy.graph_task_interval(graph, producer).unwrap()
  assert_eq((interval.unit, interval.first, interval.end), (0, 0, 2))
  assert_eq(@strategy.graph_stage_operation_task(graph, 0, 0), Some(producer))
  let next = @strategy.graph_stage_operation_task(graph, 0, 2).unwrap()
  assert_true(producer != next)
  let following = @strategy.graph_task_interval(graph, next).unwrap()
  assert_eq((following.first, following.end), (2, 3))
  let consumers = Set([])
  let names = Set([])
  for port in @strategy.graph_task_output_ports(graph, producer).unwrap() {
    match port {
      @strategy_view.TaskDataOutput(edge) => {
        assert_eq(@strategy.data_edge_producer(edge), producer)
        assert_eq(@strategy.data_edge_target(edge), @pipeline.Step(1))
        let task = @strategy.data_edge_consumer(edge)
        let slot = @strategy.data_edge_input(edge)
        assert_eq(
          @strategy.graph_task_input_origin_at(graph, task, slot),
          Some(@strategy.data_edge_input_origin(edge)),
        )
        consumers.insert(task)
      }
      @strategy_view.TaskNamedOutput(result) => {
        let port = @execution.managed_result_occurrence_port(result)
        assert_eq(@results.port_target(port), @pipeline.Step(1))
        names.insert(@execution.managed_result_occurrence_name(result))
      }
    }
  }
  assert_eq(names, Set(["ids", "extra"]))
  assert_eq(consumers, Set([next, 2, 3]))
  assert_true(@strategy.graph_ordered_inputs_complete(graph))
}

///|
test "post-Model Filter and Select retain their half-open interval and original input" {
  let program =
    #|{"version":"actql/0.1","id":"interval-after-model","stages":[{"id":"main","inputs":{},"steps":[{"as":"seed","values":{"schema":{"id":{"type":"string","nullable":false},"text":{"type":"string","nullable":true}},"rows":[{"id":"a","text":"hello"}]}},{"from":"seed","assert_rows":{"unique_by":["id"]},"as":"unique"},{"from":"unique","infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"classified"},{"from":"classified","filter":"outcome = 'ok'","as":"kept"},{"from":"kept","select":["id"],"as":"selected"}],"results":{"rows":{"from":"selected","fields":["id"]}}}],"results":{"answer":{"from":{"stage":"main","result":"rows"}}}}
  let graph = client_composed_infer_test_program(authored=Some(program)).graph
  let model = @strategy.graph_stage_operation_task(graph, 0, 2).unwrap()
  let tail = @strategy.graph_stage_operation_task(graph, 0, 3).unwrap()
  assert_true(model != tail)
  assert_eq(@strategy.graph_stage_operation_task(graph, 0, 4), Some(tail))
  let interval = @strategy.graph_task_interval(graph, tail).unwrap()
  assert_eq((interval.unit, interval.first, interval.end), (0, 3, 5))
  assert_eq(@strategy.graph_task_input_count(graph, tail), Some(1))
  assert_eq(
    @strategy.graph_task_input_origin_at(graph, tail, 0),
    Some(@execution.OperationOperand(3, 0)),
  )
  assert_eq(@strategy.graph_task_target(graph, tail), Some(@pipeline.Step(4)))
  assert_true(@strategy.graph_ordered_inputs_complete(graph))
}

///|
test "a split listing Lookup supplies the right operand and only its dependent Model" {
  let (environment, _) = client_keyed_plan_test_environment()
  let program =
    #|{"version":"actql/0.1","id":"interval-lookup-model","stages":[{"id":"main","inputs":{"files":{"connector":"lookup-fixture","resource":"files"},"remote":{"connector":"lookup-fixture","resource":"contents","request":{"tenant":"original"}}},"steps":[{"from":"files","filter":"id <> ''","as":"left"},{"from":"left","join":{"with":"remote","kind":"inner","on":[{"left":"id","right":"id"}],"select":{"id":"left.id","text":"right.text"}},"as":"joined"},{"from":"joined","assert_rows":{"unique_by":["id"]},"as":"unique"},{"from":"unique","infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"classified"}],"results":{"rows":{"from":"classified","fields":["id","outcome","value"]}}}],"results":{"answer":{"from":{"stage":"main","result":"rows"}}}}
  let graph = prepare_effect_free_client_program(
      program,
      Json,
      environment,
      None,
      client_standard_program_preparation_limits(),
    ).unwrap().graph
  let filter = @strategy.graph_stage_operation_task(graph, 0, 0).unwrap()
  let lookup = @strategy.graph_stage_operation_task(graph, 0, 1).unwrap()
  let model = @strategy.graph_stage_operation_task(graph, 0, 3).unwrap()
  assert_true(filter != lookup && lookup != model)
  assert_eq(
    @strategy.graph_task_input_origin_at(graph, lookup, 0),
    Some(@execution.OperationOperand(1, 0)),
  )
  assert_eq(
    @strategy.graph_task_input_origin_at(graph, lookup, 1),
    Some(@execution.OperationOperand(1, 1)),
  )
  assert_true(@strategy.graph_keyed_model_plan_inputs_complete(graph, model, 3))
  assert_false(
    @strategy.graph_keyed_model_plan_inputs_complete(graph, filter, 0),
  )
}

///|
test "a Lookup in the first Task requires both original ports for the downstream Model plan" {
  let (environment, _) = client_keyed_plan_test_environment()
  let program =
    #|{"version":"actql/0.1","id":"initial-lookup-result-model","stages":[{"id":"lookup","inputs":{"files":{"connector":"lookup-fixture","resource":"files"},"remote":{"connector":"lookup-fixture","resource":"contents","request":{"tenant":"original"}}},"steps":[{"from":"files","join":{"with":"remote","kind":"inner","on":[{"left":"id","right":"id"}],"select":{"id":"left.id","text":"right.text"}},"as":"joined"},{"from":"joined","assert_rows":{"unique_by":["id"]},"as":"unique"}],"results":{"rows":{"from":"unique","fields":["id","text"]}}},{"id":"model","inputs":{"input_rows":{"result":{"stage":"lookup","result":"rows"}}},"steps":[{"from":"input_rows","filter":"id <> ''","as":"selected"},{"from":"selected","infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"classified"}],"results":{"rows":{"from":"classified","fields":["id","outcome","value"]}}}],"results":{"answer":{"from":{"stage":"model","result":"rows"}}}}
  let graph = prepare_effect_free_client_program(
      program,
      Json,
      environment,
      None,
      client_standard_program_preparation_limits(),
    ).unwrap().graph
  let lookup = @strategy.graph_stage_operation_task(graph, 0, 0).unwrap()
  let model = @strategy.graph_stage_operation_task(graph, 1, 1).unwrap()
  assert_eq(lookup, 0)
  assert_eq(@strategy.graph_captured_prefix(graph), 1)
  assert_eq(@strategy.graph_task_input_count(graph, lookup), Some(2))
  assert_true(@strategy.graph_keyed_model_plan_inputs_complete(graph, model, 1))
  assert_false(
    @strategy.graph_keyed_model_plan_inputs_complete(graph, model, 0),
  )
  assert_eq(@strategy.graph_captured_prefix(graph), 1)
}
