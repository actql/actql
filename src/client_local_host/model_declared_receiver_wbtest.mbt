///|
// This control reaches the installed sequence selector without starting a
// Source, submitting a Run, or borrowing someone else's Provider execution.
test "a first-operation Model selects the actual declared Result receiver" {
  let (environment, _) = effect_model_plan_source()
  let direct =
    #|{"version":"actql/0.1","id":"model-declared-receiver","stages":[{"id":"producer","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false},"text":{"type":"string","nullable":true}},"rows":[{"id":"a","text":"first"}]},"as":"seed"},{"from":"seed","assert_rows":{"unique_by":["id"]},"as":"keyed"},{"from":"keyed","infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"first"}],"results":{"rows":{"from":"first","fields":["id","outcome","value"]}}},{"id":"consumer","inputs":{"original":{"result":{"stage":"producer","result":"rows"}}},"steps":[{"from":"original","infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"outcome"}}},"as":"second"}],"results":{"rows":{"from":"second","fields":["id","outcome"]}}}],"results":{"answer":{"from":{"stage":"consumer","result":"rows"}}}}
  let projected = direct.replace(
    old="\"steps\":[{\"from\":\"original\",\"infer\"",
    new="\"steps\":[{\"from\":\"original\",\"select\":[\"id\",\"outcome\",\"value\"],\"as\":\"selected\"},{\"from\":\"selected\",\"infer\"",
  )
  assert_true(direct != projected)
  let assets = @publication_host.client_local_product_assets()
  let contracts = prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let receivers = []
  for index, document in [direct, projected] {
    let prepared = @publication_host.prepare_effect_free_client_program(
      document,
      Json,
      environment,
      None,
      @publication_host.client_standard_program_preparation_limits(),
    ).unwrap()
    guard @publication_host.prepared_client_composed_infer_occurrences(prepared).unwrap()
      is [producer, receiver] else {
      fail("expected both original Model occurrences")
    }
    let (task, unit, step) = @publication_host.client_infer_occurrence_coordinates(
      receiver,
    )
    let (producer_task, _, _) = @publication_host.client_infer_occurrence_coordinates(
      producer,
    )
    assert_true(producer_task < task)
    assert_eq(unit, 1)
    assert_eq(step, index)
    assert_eq(
      @publication_host.client_infer_occurrence_has_result_operand(receiver),
      index == 0,
    )
    let graph = @publication_host.prepared_client_graph(prepared)
    let origin = @strategy.graph_task_input_origin_at(graph, task, 0)
    if index == 0 {
      assert_true(origin is Some(@execution.DeclaredInput(0)))
    } else {
      assert_true(origin is Some(@execution.OperationOperand(1, 0)))
    }
    let sequence = prepare_client_local_sequences_owned(
        Pure(prepared),
        contracts,
        assets.values,
        Some(assets.fragment),
        assets.ordered,
        selected_task=Some(task),
        complete_input_rows=None,
      ).unwrap()[0]
    assert_eq(@execution.generated_sequence_step_count(sequence), 1)
    assert_eq(
      @execution.generated_sequence_step_index_at(sequence, 0),
      Some(step),
    )
    receivers.push((receiver, sequence))
  }
  let (direct_receiver, direct_sequence) = receivers[0]
  let (projected_receiver, projected_sequence) = receivers[1]
  assert_true(
    select_installed_model_component(projected_sequence, direct_receiver)
    is None,
  )
  assert_true(
    select_installed_model_component(direct_sequence, projected_receiver)
    is None,
  )
  guard select_installed_model_component(projected_sequence, projected_receiver)
    is Some((projected_model, None)) else {
    fail("the SELECT control must select its checked Model task")
  }
  assert_true(physical_equal(projected_model, projected_sequence))
  guard select_installed_model_component(direct_sequence, direct_receiver)
    is Some((direct_model, None)) else {
    fail(
      "the declared Result must use the receiving Model sequence without a prefix",
    )
  }
  assert_true(physical_equal(direct_model, direct_sequence))
}

///|
test "a checked Source supply selects the Model operand without a producer edge" {
  let schema =
    #|{"id":{"nullable":false,"type":"string"},"text":{"nullable":false,"type":"string"}}
  let declaration = @row_source_host.generate_relation_row_declaration(
    "model/source-fixture",
    "model_fixture",
    "model_fixture/0.1",
    [
      {
        resource: "r",
        resource_kind: "record",
        schema_wire: schema,
        schema_cid: "sha256:" + @sha.hex(@utf8.encode(schema)),
        request_schema_wire: None,
        facts_wire: Some("{\"relation_keys\":{\"candidate_keys\":[[\"id\"]]}}"),
        acquisition_wire: None,
      },
    ],
    {
      max_bytes: 1000000,
      max_nodes: 100000,
      max_depth: 100,
      max_views: 1,
      max_fields: 2,
    },
    classifications=Some([@environment.Internal]),
  ).unwrap()
  let (environment, _) = effect_model_plan_source(declaration=Some(declaration))
  let document =
    #|{"version":"actql/0.1","id":"supplied-model-operand","stages":[{"id":"main","inputs":{"rows":{"connector":"model/source-fixture","resource":"r"}},"steps":[{"from":"rows","infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"classified"},{"from":"classified","select":["id","outcome"],"as":"answer"}],"results":{"rows":{"from":"answer","fields":["id","outcome"]}}}],"results":{"answer":{"from":{"stage":"main","result":"rows"}}}}
  let prepared = @publication_host.prepare_effect_free_client_program(
    document,
    Json,
    environment,
    None,
    @publication_host.client_standard_program_preparation_limits(),
  ).unwrap()
  let occurrence = @publication_host.prepared_client_composed_infer_occurrence(
    prepared,
  ).unwrap()
  let (task, _, step) = @publication_host.client_infer_occurrence_coordinates(
    occurrence,
  )
  let graph = @publication_host.prepared_client_graph(prepared)
  let slot = @graph.graph_task_operation_receiving_slot(
    graph,
    task,
    @publication_host.client_infer_occurrence_preparation(occurrence),
    step,
    0,
  ).unwrap()
  let source = @publication_host.prepare_client_source_acquisition(
    prepared, 0, 0,
  ).unwrap()
  let supplied = @strategy.prepare_source_inputs_dag(graph, [source]).unwrap()
  assert_true(
    supplied
    .supplied_slots_iter()
    .any(port => {
      port.consumer == task &&
      port.input == slot &&
      port.source_input == 0 &&
      port.operation_input == Some((step, 0))
    }),
  )
  assert_false(
    supplied
    .data_iter()
    .any(edge => edge.consumer == task && edge.input == slot),
  )
  assert_true(
    @publication_host.client_infer_occurrence_operand_slot(occurrence)
    is Some(_),
  )
  assert_false(
    @publication_host.client_infer_occurrence_has_result_operand(occurrence),
  )
  let assets = @publication_host.client_local_product_assets()
  let contracts = prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let sequence = prepare_client_local_sequences_owned(
      Pure(prepared),
      contracts,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
      selected_task=Some(task),
      complete_input_rows=None,
    ).unwrap()[0]
  guard select_installed_model_component(sequence, occurrence)
    is Some((selected, None)) else {
    fail("the supplied Source must keep its selected Model task")
  }
  assert_true(physical_equal(selected, sequence))
}
