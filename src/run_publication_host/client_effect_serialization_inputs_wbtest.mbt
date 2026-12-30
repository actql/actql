///|
fn effect_serialization_inputs_owner(
  model : Bool,
) -> PreparedClientEffectComputation raise {
  let base = admit_client_check_environment(
    bound_effect_source_environment,
    "sha256:1217d8beb5008e7f6ff144033d8747d78fc327c16553c48db9b3d7b047b64108",
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let join =
    #|{"from":"left_rows","join":{"with":"right_rows","kind":"inner","on":[{"left":"id","right":"id"}],"max_output_rows":4,"select":{"id":"left.id"}},"as":"joined"},{"assert_rows":{"unique_by":["id"]}}
  let inference =
    #|{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"literal":"fixture"}}},"as":"classified"},{"select":["id","outcome"]}
  let content =
    #|{"serialize":{"format":"jsonl","fields":["id"],"order_by":[{"id":"asc"}],"name":"joined.jsonl","bounds":{"max_rows":4,"max_bytes":512}},"as":"attachment"},{"select":["name"],"as":"named"}
  let program =
    #|{"version":"actql/0.1","id":"two-source-effect-content","stages":[{"id":"joined","inputs":{"left_rows":{"connector":"crm/main","resource":"r"},"right_rows":{"connector":"crm/right","resource":"r"}},"steps":[CONTENT_STEPS],"results":{"file":{"from":"named","fields":["name"]}}},{"id":"apply","inputs":{"attachment":{"result":{"stage":"joined","result":"file"}}},"steps":[{"select":["name"]},{"derive":{"value":{"literal":1}},"as":"selected"}],"results":{"out":{"from":"selected","fields":["value"]}},"effects":{"save":{"create":{"target":"connector://crm/account","mapping":"mapping:crm.account.v1","from":{"result":"out"}}}}}],"results":{"file":{"from":{"stage":"joined","result":"file"}}}}
  prepare_client_effect_computation(
    Unsubmitted,
    program.replace(
      old="CONTENT_STEPS",
      new=join +
        "," +
        (if model {
          inference +
          "," +
          content.replace(
            old="\"fields\":[\"id\"]",
            new="\"fields\":[\"id\",\"outcome\"]",
          )
        } else {
          content
        }),
    ),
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
  assert_true(physical_equal(content.input, initial.output))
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
