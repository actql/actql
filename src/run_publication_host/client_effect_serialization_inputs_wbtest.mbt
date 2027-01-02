///|
fn effect_serialization_inputs_owner(
  model : Bool,
) -> PreparedClientEffectComputation raise {
  let joined =
    #|{"id":"capture","inputs":{"left_rows":{"connector":"crm/main","resource":"r"},"right_rows":{"connector":"crm/right","resource":"r"}},"steps":[{"from":"left_rows","join":{"with":"right_rows","kind":"inner","on":[{"left":"id","right":"id"}],"max_output_rows":4,"select":{"id":"left.id","amount":"right.amount"}},"as":"captured"}],"results":{"rows":{"from":"captured","fields":["id","amount"]}}}
  let model_content =
    #|{"id":"classify","inputs":{"rows":{"result":{"stage":"capture","result":"rows"}}},"steps":[{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"literal":"fixture"}}},"as":"classified"},{"select":["id","outcome"]},{"serialize":{"format":"jsonl","fields":["id","outcome"],"order_by":[{"id":"asc"}],"name":"joined.jsonl","bounds":{"max_rows":4,"max_bytes":512}},"as":"attachment"},{"select":["name"],"as":"named"}],"results":{"rows":{"from":"named","fields":["name"]}}}
  let apply =
    #|{"id":"apply","inputs":{"attachment":{"result":{"stage":"classify","result":"rows"}}},"steps":[{"select":["name"]},{"derive":{"value":{"literal":1}},"as":"selected"}],"results":{"out":{"from":"selected","fields":["value"]}},"effects":{"save":{"create":{"target":"connector://crm/account","mapping":"mapping:crm.account.v1","from":{"result":"out"}}}}}
  let program = if model {
    "{\"version\":\"actql/0.1\",\"id\":\"two-source-model-content-effect\",\"stages\":[" +
    joined +
    "," +
    model_content +
    "," +
    apply +
    "],\"results\":{\"published\":{\"from\":{\"stage\":\"apply\",\"result\":\"out\"}}}}"
  } else {
    let content =
      #|,{"assert_rows":{"unique_by":["id"]}},{"serialize":{"format":"jsonl","fields":["id","amount"],"order_by":[{"id":"asc"}],"name":"joined.jsonl","bounds":{"max_rows":4,"max_bytes":512}},"as":"attachment"},{"select":["name"],"as":"named"}],"results":{"rows":{"from":"named","fields":["name"]}}}
    let steps_end =
      #|],"results":{"rows":{"from":"captured","fields":["id","amount"]}}}
    "{\"version\":\"actql/0.1\",\"id\":\"two-source-effect-content\",\"stages\":[" +
    joined.replace(old=steps_end, new=content) +
    "," +
    apply.replace(old="\"classify\"", new="\"capture\"") +
    "],\"results\":{\"published\":{\"from\":{\"stage\":\"apply\",\"result\":\"out\"}}}}"
  }
  prepare_effect_serialization_inputs_for_test(program)
}

///|
fn prepare_effect_serialization_inputs_for_test(
  program : String,
) -> PreparedClientEffectComputation raise {
  let base = admit_client_check_environment(
    bound_effect_source_environment,
    "sha256:1217d8beb5008e7f6ff144033d8747d78fc327c16553c48db9b3d7b047b64108",
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  prepare_client_effect_computation(
    Unsubmitted,
    program,
    Json,
    client_composed_effect_test_environment(base),
    None,
    [],
    client_standard_effect_computation_limits(),
  ).unwrap()
}

///|
test "Effect serialization retains both checked Source ports of its input" {
  let original = effect_serialization_inputs_owner(false)
  let compilation = issue_prepared_client_effect_compilation(
    original,
    run_materials_manifests(),
    run_materials_limits().sequence,
    1000000,
    1000000,
    1000000,
    100000,
    100,
    source_free_policy=None,
  ).unwrap()
  let content = compilation.compiled.serialization.unwrap()
  let inputs = client_serialization_plan_direct_occurrences(
    content,
    compilation.compiled.owner,
  ).unwrap()
  let selected = select_client_effect_direct_acquisition_occurrences(
    original, 10000,
  ).unwrap()
  assert_eq(client_direct_acquisition_occurrence_count(inputs), 2)
  for index in 0..<2 {
    assert_eq(
      client_direct_acquisition_occurrence_at(inputs, index),
      client_direct_acquisition_occurrence_at(selected, index),
    )
    assert_eq(
      client_direct_acquisition_binding_at(inputs, index),
      client_direct_acquisition_binding_at(selected, index),
    )
    assert_true(physical_equal(inputs.checks[index], selected.checks[index]))
  }
  assert_true(
    client_serialization_plan_direct_occurrences(
      content,
      client_effect_program_view(effect_serialization_inputs_owner(false)),
    )
    is None,
  )
}

///|
test "Effect serialization retains both original Query captures in graph order" {
  let program =
    #|{"version":"actql/0.1","id":"two-query-effect-content","stages":[
    #|{"id":"left","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"steps":[{"as":"selected","filter":"id >= 0"},{"as":"rows","select":["id","amount"]}],"results":{"rows":{"from":"rows","fields":["id","amount"]}}},
    #|{"id":"right","inputs":{"remote":{"connector":"crm/right","resource":"r"}},"steps":[{"as":"selected","filter":"id >= 0"},{"as":"rows","select":["id","amount"]}],"results":{"rows":{"from":"rows","fields":["id","amount"]}}},
    #|{"id":"main","inputs":{"a":{"result":{"stage":"left","result":"rows"}},"b":{"result":{"stage":"right","result":"rows"}}},"steps":[{"from":"a","join":{"with":"b","kind":"inner","on":[{"left":"id","right":"id"}],"max_output_rows":4,"select":{"id":"left.id","amount":"right.amount"}}},{"assert_rows":{"unique_by":["id"]}},{"serialize":{"format":"jsonl","fields":["id","amount"],"order_by":[{"id":"asc"}],"name":"joined.jsonl","bounds":{"max_rows":4,"max_bytes":512}},"as":"attachment"},{"select":["name"],"as":"named"}],"results":{"rows":{"from":"named","fields":["name"]}}},
    #|{"id":"apply","inputs":{"attachment":{"result":{"stage":"main","result":"rows"}}},"steps":[{"select":["name"]},{"derive":{"value":{"literal":1}},"as":"selected"}],"results":{"out":{"from":"selected","fields":["value"]}},"effects":{"save":{"create":{"target":"connector://crm/account","mapping":"mapping:crm.account.v1","from":{"result":"out"}}}}}
    #|],"results":{"published":{"from":{"stage":"apply","result":"out"}}}}
  let original = prepare_effect_serialization_inputs_for_test(program)
  let compile = owner => {
    issue_prepared_client_effect_compilation(
      owner,
      run_materials_manifests(),
      run_materials_limits().sequence,
      1000000,
      1000000,
      1000000,
      100000,
      100,
      source_free_policy=None,
    )
  }
  let initial = compile(original).unwrap()
  let restored = compile(original).unwrap()
  let selected = select_client_effect_direct_acquisition_occurrences(
    original, 10000,
  ).unwrap()
  assert_eq(selected.bindings, [CaptureTask(0), CaptureTask(1)])
  for compiled in [initial, restored] {
    let component = compiled.compiled.serialization.unwrap()
    let retained = client_serialization_plan_direct_occurrences(
      component,
      compiled.compiled.owner,
    ).unwrap()
    let graph = component.owner.graph
    let unit = @strategy.graph_task_unit_index(graph, component.task).unwrap()
    let policy = @checked.prepare_serialization_output_source_policy(
      @strategy.graph_program(graph),
      unit,
      component.step,
      10000,
      1000000,
      100000,
      100,
    ).unwrap()
    assert_false(@checked.publication_policy_has_unknown_values(policy))
    assert_true(policy.unknown_provenance)
    assert_eq(
      @checked.publication_policy_classification(policy),
      @environment.Unknown,
    )
    assert_eq(
      @publication.captured_effect_dependency_body_cid(component.policy),
      policy.cid,
    )
    assert_eq(retained.bindings, selected.bindings)
    for index in 0..<2 {
      assert_true(
        physical_equal(retained.checks[index], selected.checks[index]),
      )
    }
  }
  let foreign = prepare_effect_serialization_inputs_for_test(program)
  assert_true(
    client_serialization_plan_direct_occurrences(
      initial.compiled.serialization.unwrap(),
      client_effect_program_view(foreign),
    )
    is None,
  )
  assert_eq(
    client_task_executable_plan_wire(initial.compiled.plan),
    client_task_executable_plan_wire(restored.compiled.plan),
  )
  let introduced =
    #|{"id":"right","inputs":{"remote":{"connector":"crm/right","resource":"r"}},"steps":[{"as":"selected","filter":"id >= 0"},{"as":"rows","derive":{"derived_amount":{"literal":9}}}],"results":{"rows":{"from":"rows","fields":["id","derived_amount"]}}},
  let before =
    #|{"id":"right","inputs":{"remote":{"connector":"crm/right","resource":"r"}},"steps":[{"as":"selected","filter":"id >= 0"},{"as":"rows","select":["id","amount"]}],"results":{"rows":{"from":"rows","fields":["id","amount"]}}},
  let different = prepare_effect_serialization_inputs_for_test(
    program
    .replace(old=before, new=introduced)
    .replace(old="right.amount", new="right.derived_amount"),
  )
  let component = compile(different).unwrap().compiled.serialization.unwrap()
  let graph = component.owner.graph
  let unit = @strategy.graph_task_unit_index(graph, component.task).unwrap()
  let policy = @checked.prepare_serialization_output_source_policy(
    @strategy.graph_program(graph),
    unit,
    component.step,
    10000,
    1000000,
    100000,
    100,
  ).unwrap()
  assert_true(@checked.publication_policy_has_unknown_values(policy))
  assert_eq(
    @checked.publication_policy_classification(policy),
    @environment.Unknown,
  )
  assert_eq(
    @publication.captured_effect_dependency_body_cid(component.policy),
    policy.cid,
  )
}

///|
test "Model completion is the checked Content input for a multi-Source Effect" {
  let original = effect_serialization_inputs_owner(true)
  let occurrence = prepared_client_effect_infer_occurrence(original).unwrap()
  let execution = client_infer_graph_test_execution(
    occurrence.owner,
    occurrence=Some(occurrence),
  )
  let sequence = run_materials_limits().sequence
  let initial = issue_installed_client_composed_infer_plan_graph(
    occurrence, execution, sequence, 1000000, 100000, 100,
  ).unwrap()
  let reconstructed = issue_installed_client_composed_infer_plan_graph(
    occurrence, execution, sequence, 1000000, 100000, 100,
  ).unwrap()
  let compile = model => {
    issue_prepared_client_effect_compilation(
      original,
      run_materials_manifests(),
      sequence,
      1000000,
      1000000,
      1000000,
      100000,
      100,
      infer=Some(model),
      source_free_policy=None,
    )
  }
  let prepared = compile(initial).unwrap()
  let resumed = compile(reconstructed).unwrap()
  let content = client_task_compilation_terminal_model_content(
    prepared.compiled,
  ).unwrap()
  assert_true(
    content.model_producer is Some(model) && physical_equal(model, initial),
  )
  let graph = prepared_client_graph(occurrence.owner)
  let (model_task, stage, model_step) = client_infer_occurrence_coordinates(
    occurrence,
  )
  let (producer, producer_step) = client_serialization_relation_producer(
    graph,
    content.task,
    content.barrier,
  ).unwrap()
  assert_eq(producer_step, model_step + 1)
  assert_eq(
    @strategy.graph_stage_operation_task(graph, stage, producer_step),
    Some(producer),
  )
  for
    (receiver, step, upstream, target) in [
      (producer, producer_step, model_task, model_step),
      (content.task, content.step, producer, producer_step),
    ] {
    let provenance = @strategy_view.checked_operand_provenance(
      graph, receiver, step, 0,
    ).unwrap()
    let edge = @strategy.graph_data_at(
      graph,
      provenance.operand_edge(graph, receiver).unwrap(),
    ).unwrap()
    assert_eq(@strategy.data_edge_producer(edge), upstream)
    assert_eq(@strategy.data_edge_target(edge), @pipeline.Step(target))
  }
  assert_eq(
    client_task_executable_plan_wire(prepared.compiled.plan),
    client_task_executable_plan_wire(resumed.compiled.plan),
  )
  assert_eq(
    client_direct_acquisition_occurrence_count(
      select_client_effect_direct_acquisition_occurrences(original, 10000).unwrap(),
    ),
    2,
  )
  let foreign = prepared_client_effect_infer_occurrence(
    effect_serialization_inputs_owner(true),
  ).unwrap()
  let foreign_execution = client_infer_graph_test_execution(
    foreign.owner,
    occurrence=Some(foreign),
  )
  let foreign = issue_installed_client_composed_infer_plan_graph(
    foreign, foreign_execution, sequence, 1000000, 100000, 100,
  ).unwrap()
  assert_true(compile(foreign) is Err(ForeignInferOwner))
}
