///|
fn assert_terminal_model_content_original(
  owner : PreparedClientProgram,
  policy : @publication.CapturedEffectDependencyBody?,
  expected_slot : Int32,
) -> Unit raise {
  assert_true(checked_client_has_terminal_model_content(owner.graph))
  let occurrences = prepared_client_composed_infer_occurrences(owner).unwrap()
  assert_eq(occurrences.length(), 2)
  let bounds = run_materials_limits()
  fn issue_model(occurrence : ClientInferOccurrence) -> ClientInferPlanGraph {
    issue_installed_client_composed_infer_plan_graph(
      occurrence,
      client_infer_graph_test_execution(owner, occurrence=Some(occurrence)),
      bounds.sequence,
      bounds.max_evidence_bytes,
      bounds.max_evidence_nodes,
      bounds.max_evidence_depth,
    ).unwrap()
  }
  let first = issue_model(occurrences[0])
  let second = issue_model(occurrences[1])
  let components = [first, second]
  let expected = components[expected_slot]
  let unrelated = components[1 - expected_slot]
  let tasks = issue_prepared_client_multi_infer_compilation(
    owner,
    components,
    run_materials_manifests(),
    bounds.sequence,
    bounds.max_sequence_steps,
    bounds.max_sequence_work,
    bounds.max_evidence_bytes,
    bounds.max_evidence_nodes,
    bounds.max_evidence_depth,
    source_free_policy=policy,
  ).unwrap()
  let planned = client_task_compilation_terminal_model_content(tasks).unwrap()
  let compiled = issue_client_task_compiled_run(
    owner,
    tasks,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let (slot, model, content) = client_compiled_run_terminal_model_content(
    compiled,
  ).unwrap()
  assert_eq(slot, expected_slot)
  assert_true(physical_equal(model, expected))
  assert_true(physical_equal(content, planned))
  let producer = client_serialization_relation_producer(
    owner.graph,
    content.task,
    content.barrier,
  )
  let (_, producer_step) = producer.unwrap()
  assert_eq(producer_step, content.step - 1)
  assert_true(
    client_serialization_relation_producer(
      owner.graph,
      content.task - 1,
      content.barrier,
    )
    is None,
  )
  @lower.prepare_serialization_input_sequence(
    content.barrier,
    bounds.sequence,
    producer=Some(producer_step),
  ).unwrap()
  |> ignore
  assert_true(client_serialization_model_component_matches(compiled, expected))
  assert_false(
    client_serialization_model_component_matches(compiled, unrelated),
  )
  let foreign = issue_model(occurrences[expected_slot])
  assert_false(client_serialization_model_component_matches(compiled, foreign))
  assert_false(
    original_serialized_infer_material_supported(
      { ..tasks, infers: [second, first], },
      content,
    ),
  )
  assert_false(
    original_serialized_infer_material_supported(
      {
        ..tasks,
        infers: if expected_slot == 0 {
          [foreign, second]
        } else {
          [first, foreign]
        },
      },
      content,
    ),
  )
  let altered = { ..content, max_bytes: content.max_bytes - 1, }
  assert_false(
    original_serialized_infer_material_supported(
      { ..tasks, serialization: Some(altered), },
      altered,
    ),
  )
  let definition = issue_client_compiled_run_definition(
    compiled, "terminal-content-scope", "original-terminal-content", "2026-10-01T00:00:00.000Z",
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let wire = issue_original_client_infer_run_materials(
    compiled,
    definition,
    None,
    (_, _, _, _) => true,
  ).unwrap()
  let restored = infer_run_materials_admit(wire, definition).unwrap()
  let original = client_task_run_materials_compiled_original(restored).unwrap()
  let models = client_compiled_run_infers(original)
  let (restored_slot, restored_model, restored_content) = client_compiled_run_terminal_model_content(
    original,
  ).unwrap()
  assert_eq(models.map(model => model.graph.wire), [
    first.graph.wire,
    second.graph.wire,
  ])
  assert_eq(restored_slot, slot)
  assert_true(physical_equal(restored_model, models[expected_slot]))
  assert_true(
    client_serialization_model_component_matches(
      original,
      models[expected_slot],
    ),
  )
  assert_false(
    client_serialization_model_component_matches(
      original,
      models[1 - expected_slot],
    ),
  )
  assert_eq(
    (restored_content.task, restored_content.step),
    (content.task, content.step),
  )
  assert_eq((restored_content.max_rows, restored_content.max_bytes), (1, 512))
  assert_eq(
    @publication.publication_contract_json(restored.run_definition),
    @publication.publication_contract_json(definition),
  )
}

///|
test "terminal Content selects the second Model original with or without Source acquisition" {
  let stages =
    #|,{"id":"main","inputs":{"items":{"result":{"stage":"seed","result":"rows"}}},"steps":[{"from":"items","assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"literal":"original"}}},"as":"first"},{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"outcome"}}},"as":"second"},{"select":["outcome","value"],"as":"projected"},{"serialize":{"format":"jsonl","fields":["outcome","value"],"name":"one.jsonl","preserve_order":true,"bounds":{"max_rows":1,"max_bytes":512}},"as":"attachment"}],"results":{"answer":{"from":"attachment","fields":["name","content","media_type","size_bytes","row_count"]}}}],"results":{"answer":{"from":{"stage":"main","result":"answer"}}}}
  let values =
    #|{"id":"seed","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false}},"rows":[{"id":"a"}]},"as":"items"}],"results":{"rows":{"from":"items","fields":["id"]}}}
  let acquired =
    #|{"id":"seed","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"steps":[{"from":"remote","filter":"id >= 0","as":"filtered"},{"select":["id"],"as":"items"}],"results":{"rows":{"from":"items","fields":["id"]}}}
  let start =
    #|{"version":"actql/0.1","id":"terminal-dependent-model-content","stages":[
  let base = admit_client_check_environment(
    bound_effect_source_environment,
    "sha256:1217d8beb5008e7f6ff144033d8747d78fc327c16553c48db9b3d7b047b64108",
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let pure = client_composed_infer_test_program(
    authored=Some(start + values + stages),
  )
  let file = prepare_effect_free_client_program(
    start + acquired + stages,
    Json,
    client_composed_effect_test_environment(base),
    None,
    client_standard_program_preparation_limits(),
  ).unwrap()
  assert_eq(prepared_client_captured_prefix_count(pure), 0)
  assert_eq(prepared_client_captured_prefix_count(file), 1)
  assert_terminal_model_content_original(
    pure,
    Some(serialization_plan_test_policy()),
    1,
  )
  assert_terminal_model_content_original(file, None, 1)
}

///|
fn terminal_model_content_test_document(
  model_task : String,
  expected_slot : Int32,
  effect : String,
) -> String {
  let producer =
    #|{"id":"produce","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false}},"rows":[{"id":"a"}]},"as":"items"},{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"$model-task","key":"id","input":{"text":{"literal":"first"}}},"as":"classified"}],"results":{"rows":{"from":"classified","fields":["outcome"]}}}
  let audit =
    #|{"id":"audit","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false}},"rows":[{"id":"b"}]},"as":"items"},{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"$model-task","key":"id","input":{"text":{"literal":"second"}}},"as":"classified"}],"results":{"note":{"from":"classified","fields":["outcome"]}}}
  let download =
    #|{"id":"download","inputs":{"original":{"result":{"stage":"produce","result":"rows"}}},"steps":[{"from":"original","select":["outcome"],"as":"projected"},{"from":"projected","serialize":{"format":"jsonl","fields":["outcome"],"name":"one.jsonl","order_by":[{"field":"outcome","dir":"asc","nulls":"last"}],"bounds":{"max_rows":1,"max_bytes":512}},"as":"attachment"}],"results":{"answer":{"from":"attachment","fields":["name","content","media_type","size_bytes","row_count"]}}
  let models = if expected_slot == 0 {
    producer + "," + audit
  } else {
    audit + "," + producer
  }
  let stages = models + "," + download + effect + "}"
  let start =
    #|{"version":"actql/0.1","id":"independent-model-content","stages":[
  let end =
    #|],"results":{"answer":{"from":{"stage":"download","result":"answer"}},"note":{"from":{"stage":"audit","result":"note"}}}}
  (start + stages + end).replace_all(old="$model-task", new=model_task)
}

///|
test "terminal Content binds the checked producer independently of Model declaration order" {
  for expected_slot in [0, 1] {
    let authored = terminal_model_content_test_document(
      "model-task:risk-score.v1", expected_slot, "",
    )
    let prepared = client_composed_infer_test_program(authored=Some(authored))
    assert_true(
      checked_client_content_requires_source_free_policy(prepared.graph),
    )
    assert_terminal_model_content_original(
      prepared,
      Some(serialization_plan_test_policy()),
      expected_slot,
    )
  }
}

///|
fn same_unit_model_content_test_document(
  model_task : String,
  expected_slot : Int32,
  effect : String,
) -> String {
  let start =
    #|{"version":"actql/0.1","id":"same-unit-independent-model-content","stages":[{"id":"shared","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false}},"rows":[{"id":"a"}]},"as":"items"},{"from":"items","assert_rows":{"unique_by":["id"]},"as":"keyed"},
  let producer =
    #|{"from":"keyed","infer":{"contract":"$model-task","key":"id","input":{"text":{"literal":"first"}}},"as":"first"}
  let audit =
    #|{"from":"keyed","infer":{"contract":"$model-task","key":"id","input":{"text":{"literal":"second"}}},"as":"second"}
  let download =
    #|],"results":{"rows":{"from":"first","fields":["outcome"]},"note":{"from":"second","fields":["outcome"]}}},{"id":"download","inputs":{"original":{"result":{"stage":"shared","result":"rows"}}},"steps":[{"from":"original","select":["outcome"],"as":"projected"},{"from":"projected","serialize":{"format":"jsonl","fields":["outcome"],"name":"one.jsonl","order_by":[{"field":"outcome","dir":"asc","nulls":"last"}],"bounds":{"max_rows":1,"max_bytes":512}},"as":"attachment"}],"results":{"answer":{"from":"attachment","fields":["name","content","media_type","size_bytes","row_count"]}}
  let end =
    #|}],"results":{"answer":{"from":{"stage":"download","result":"answer"}},"note":{"from":{"stage":"shared","result":"note"}}}}
  let models = if expected_slot == 0 {
    producer + "," + audit
  } else {
    audit + "," + producer
  }
  (start + models + download + effect + end).replace_all(
    old="$model-task",
    new=model_task,
  )
}

///|
test "terminal Content retains the original Model slot within a shared Unit" {
  for expected_slot in [0, 1] {
    let authored = same_unit_model_content_test_document(
      "model-task:risk-score.v1", expected_slot, "",
    )
    let prepared = client_composed_infer_test_program(authored=Some(authored))
    let occurrences = prepared_client_composed_infer_occurrences(prepared).unwrap()
    assert_eq(occurrences.length(), 2)
    let (producer_task, producer_unit, producer_step) = client_infer_occurrence_coordinates(
      occurrences[expected_slot],
    )
    let (other_task, other_unit, other_step) = client_infer_occurrence_coordinates(
      occurrences[1 - expected_slot],
    )
    assert_eq(producer_unit, other_unit)
    assert_true(producer_task != other_task && producer_step != other_step)
    let (content_task, _) = client_terminal_model_content_coordinates(
      occurrences[expected_slot],
    ).unwrap()
    let content_unit = @strategy.graph_task_unit_index(
      prepared.graph,
      content_task,
    ).unwrap()
    assert_true(content_unit != producer_unit)
    let edges = prepared.graph.data_iter()
    assert_true(
      edges.any(edge => {
        edge.producer == producer_task &&
        @strategy.graph_task_unit_index(prepared.graph, edge.consumer) ==
        Some(content_unit)
      }),
    )
    assert_false(
      prepared.graph
      .data_iter()
      .any(edge => {
        edge.producer == other_task &&
        @strategy.graph_task_unit_index(prepared.graph, edge.consumer) ==
        Some(content_unit)
      }),
    )
    assert_true(
      client_terminal_model_content_coordinates(occurrences[1 - expected_slot])
      is None,
    )
    assert_terminal_model_content_original(
      prepared,
      Some(serialization_plan_test_policy()),
      expected_slot,
    )
  }
}

///|
test "ordinary serialization has no Model producer when an independent Model is present" {
  let authored =
    #|{"version":"actql/0.1","id":"ordinary-content-and-model","stages":[{"id":"download","inputs":{},"steps":[{"values":{"schema":{"a":{"type":"string","nullable":false}},"rows":[{"a":"ordinary"}]},"as":"items"},{"serialize":{"format":"jsonl","fields":["a"],"name":"one.jsonl","preserve_order":true,"bounds":{"max_rows":1,"max_bytes":512}},"as":"attachment"}],"results":{"answer":{"from":"attachment","fields":["name","content","media_type","size_bytes","row_count"]}}},{"id":"audit","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false}},"rows":[{"id":"b"}]},"as":"items"},{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"literal":"second"}}},"as":"classified"}],"results":{"note":{"from":"classified","fields":["outcome"]}}}],"results":{"answer":{"from":{"stage":"download","result":"answer"}},"note":{"from":{"stage":"audit","result":"note"}}}}
  let prepared = client_composed_infer_test_program(authored=Some(authored))
  let model = prepared_client_composed_infer_occurrence(prepared).unwrap()
  assert_true(
    checked_client_content_producer(prepared.graph) is RelationContent,
  )
  let (task, step) = client_graph_serialization_occurrences(prepared.graph)[0]
  assert_true(
    @strategy_view.graph_serialization_original_models(
      prepared.graph,
      task,
      step,
    )
    is Some([]),
  )
  assert_true(
    @strategy_view.graph_serialization_original_models(
      prepared.graph,
      task,
      step + 1,
    )
    is None,
  )
  assert_true(client_terminal_model_content_coordinates(model) is None)
  assert_false(checked_client_has_terminal_model_content(prepared.graph))
  assert_true(
    checked_client_content_requires_source_free_policy(prepared.graph),
  )
}

///|
test "Content projection without its original Model output keeps the checked refusal" {
  let authored = terminal_model_content_test_document(
    "model-task:risk-score.v1", 0, "",
  )
  let prepared = client_composed_infer_test_program(authored=Some(authored))
  let (content_task, _) = client_graph_serialization_occurrences(prepared.graph)[0]
  assert_true(checked_client_has_terminal_model_content(prepared.graph))
  // The selected serializer's immediate SELECT is present, but the earlier
  // Model that owns the original output is not part of this retained view.
  let projected = @strategy_view.prepare_retained_task_projection(
    prepared.graph,
    content_task,
  ).unwrap()
  let graph = @strategy_view.retained_task_projection_graph(projected)
  let (task, step) = client_graph_serialization_occurrences(graph)[0]
  assert_true(
    @strategy_view.graph_serialization_original_models(graph, task, step)
    is Some([_]),
  )
  assert_true(checked_client_content_producer(graph) is UnsupportedContent)
}

///|
test "terminal Content refuses two Models on the original input paths" {
  let authored =
    #|{"version":"actql/0.1","id":"ambiguous-model-content","stages":[{"id":"main","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false}},"rows":[{"id":"a"}]},"as":"items"},{"from":"items","assert_rows":{"unique_by":["id"]},"as":"keyed"},{"from":"keyed","infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"literal":"first"}}},"as":"first"},{"from":"keyed","infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"literal":"second"}}},"as":"second"},{"from":"first","join":{"with":"second","kind":"inner","cardinality":"one_to_one","max_output_rows":1,"on":[{"left":"id","right":"id"}],"select":{"left_outcome":"left.outcome","right_outcome":"right.outcome"}},"as":"joined"},{"from":"joined","serialize":{"format":"jsonl","fields":["left_outcome","right_outcome"],"name":"one.jsonl","preserve_order":true,"bounds":{"max_rows":1,"max_bytes":512}},"as":"attachment"}],"results":{"answer":{"from":"attachment","fields":["name","content","media_type","size_bytes","row_count"]}}}],"results":{"answer":{"from":{"stage":"main","result":"answer"}}}}
  let prepared = client_composed_infer_test_program(authored=Some(authored))
  let models = prepared_client_composed_infer_occurrences(prepared).unwrap()
  assert_eq(models.length(), 2)
  assert_true(
    checked_client_content_producer(prepared.graph) is UnsupportedContent,
  )
  assert_false(checked_client_has_terminal_model_content(prepared.graph))
  assert_false(
    checked_client_content_requires_source_free_policy(prepared.graph),
  )
  let limits = run_materials_limits()
  for model in models {
    assert_true(client_terminal_model_content_coordinates(model) is None)
    assert_true(
      issue_installed_client_composed_infer_plan_graph(
        model,
        client_infer_graph_test_execution(prepared, occurrence=Some(model)),
        limits.sequence,
        limits.max_evidence_bytes,
        limits.max_evidence_nodes,
        limits.max_evidence_depth,
      )
      is Err(UnsupportedProgram),
    )
  }
}
