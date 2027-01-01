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
