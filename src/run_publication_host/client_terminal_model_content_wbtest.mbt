///|
fn assert_terminal_model_content_original(
  owner : PreparedClientProgram,
  policy : @publication.CapturedEffectDependencyBody?,
) -> Unit raise {
  assert_true(prepared_client_has_terminal_model_content(owner))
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
  let tasks = issue_prepared_client_multi_infer_compilation(
    owner,
    [first, second],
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
  assert_eq(slot, 1)
  assert_true(physical_equal(model, second))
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
  assert_true(client_serialization_model_component_matches(compiled, second))
  assert_false(client_serialization_model_component_matches(compiled, first))
  let foreign = issue_model(occurrences[1])
  assert_false(client_serialization_model_component_matches(compiled, foreign))
  assert_false(
    original_serialized_infer_material_supported(
      { ..tasks, infers: [second, first], },
      content,
    ),
  )
  assert_false(
    original_serialized_infer_material_supported(
      { ..tasks, infers: [first, foreign], },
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
  assert_true(physical_equal(restored_model, models[1]))
  assert_true(client_serialization_model_component_matches(original, models[1]))
  assert_false(
    client_serialization_model_component_matches(original, models[0]),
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
  )
  assert_terminal_model_content_original(file, None)
}
