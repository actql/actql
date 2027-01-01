///|
// Two independently checked tasks remain two physical occurrences. Native
// profile selection cannot collapse them to the first task or admit a Run.
test "Native source-free Values profile retains every original task" {
  let document =
    #|{"version":"actql/0.1","id":"native-multi-values-profile","stages":[{"id":"first","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false}},"rows":[{"id":1}]},"as":"selected"}],"results":{"rows":{"from":"selected","fields":["id"]}}},{"id":"second","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false}},"rows":[{"id":2}]},"as":"selected"}],"results":{"rows":{"from":"selected","fields":["id"]}}}],"results":{"first":{"from":{"stage":"first","result":"rows"}},"second":{"from":{"stage":"second","result":"rows"}}}}
  let prepared = @host.prepare_effect_free_client_program(
    document,
    Json,
    preparation_environment(),
    None,
    @host.client_standard_program_preparation_limits(),
  ).unwrap()
  let graph = @host.prepared_client_graph(prepared)
  assert_eq(@strategy.graph_task_count(graph), 2)
  assert_eq(@host.prepared_client_result_count(prepared), 2)
  assert_eq(@host.prepared_client_captured_prefix_count(prepared), 0)
  assert_true(@strategy.graph_source_free_inputs_complete(graph))
  assert_false(@strategy.graph_program_has_effects(graph))
  assert_true(native_client_local_values_profile_supported(prepared))
}

///|
test "Native Values shape funds the fused checked UNION task" {
  let assets = @host.client_local_product_assets()
  guard @json.parse(assets.environment) is Object(fields) &&
    fields.get("evidence_bundle_cid") is Some(String(cid)) else {
    fail("packaged Environment evidence missing")
  }
  let environment = @host.admit_client_check_environment(
    assets.environment,
    cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
    numeric_profile_cid=Some(
      "sha256:d771391b2e4f3e52a3cf48810571a09c6c272df64fbb77c245dfabcf456be5df",
    ),
  ).unwrap()
  let contracts = native_values_work_test_installed_contracts()
  for branches in [7, 8, 9, 17, 24] {
    let selects : Array[String] = []
    for index in 0..<branches {
      selects.push("SELECT \{index} AS v")
    }
    let context = @frontend.bind_query_context([], cid).unwrap()
    let lowered = @frontend.lower(
      "WITH t AS (" +
      selects.join(" UNION ALL ") +
      ") SELECT SUM(v) AS n FROM t",
      @frontend.Sql,
      Some(context),
    ).unwrap()
    let prepared = @host.prepare_parsed_effect_free_client_program(
      lowered.program.unwrap(),
      environment,
      None,
      @host.client_standard_program_preparation_limits(),
    ).unwrap()
    let graph = @host.prepared_client_graph(prepared)
    assert_eq(@strategy.graph_task_count(graph), 1)
    let interval = @strategy.graph_task_interval(graph, 0).unwrap()
    assert_true(interval.end - interval.first > branches)
    assert_true(native_client_local_values_profile_supported(prepared))
    let requirements = @local.prepare_source_free_runtime_requirements_result(
      prepared,
      contracts,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
    ).unwrap()
    assert_eq(requirements.maximum_limits().attempts, 1)
    assert_true(requirements.finalization_round_limit(prepared).unwrap() > 0)
  }
}

///|
test "Native Values shape funds every task in a checked 33-task graph" {
  let stages : Array[String] = []
  let results : Array[String] = []
  for index in 0..<33 {
    let name = "stage_" + index.to_string()
    stages.push(
      "{\"id\":\"" +
      name +
      "\",\"inputs\":{},\"steps\":[{\"as\":\"selected\",\"values\":{\"schema\":{\"id\":{\"type\":\"number\",\"nullable\":false}},\"rows\":[{\"id\":" +
      index.to_string() +
      "}]}}],\"results\":{\"out\":{\"from\":\"selected\",\"fields\":[\"id\"]}}}",
    )
    results.push(
      "\"" +
      name +
      "\":{\"from\":{\"stage\":\"" +
      name +
      "\",\"result\":\"out\"}}",
    )
  }
  let document = "{\"version\":\"actql/0.1\",\"id\":\"native-many-values-tasks\",\"stages\":[" +
    stages.join(",") +
    "],\"results\":{" +
    results.join(",") +
    "}}"
  let limits = @host.client_standard_program_preparation_limits()
  let checking = limits.checking
  let compilation = checking.compilation
  let prepared = @host.prepare_effect_free_client_program(
    document,
    Json,
    preparation_environment(),
    None,
    {
      ..limits,
      checking: {
        input: {
          source: checking.input.source,
          tree: checking.input.tree,
          max_stages: 33,
        },
        compilation: {
          ..compilation,
          structure: { ..compilation.structure, stages: 33, },
        },
      },
    },
  ).unwrap()
  let graph = @host.prepared_client_graph(prepared)
  assert_eq(@strategy.graph_task_count(graph), 33)
  assert_eq(@host.prepared_client_result_count(prepared), 33)
  assert_true(native_client_local_values_profile_supported(prepared))
  let assets = @host.client_local_product_assets()
  let requirements = @local.prepare_source_free_runtime_requirements_result(
    prepared,
    native_values_work_test_installed_contracts(),
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  assert_eq(requirements.maximum_limits().attempts, 33)
}

///|
test "installed Effect policy accepts checked internal inputs and rejects a foreign graph" {
  let prelude =
    #|{"id":"before","inputs":{},"steps":[{"as":"selected","values":{"rows":[{"value":"prior"}],"schema":{"value":{"nullable":false,"type":"string"}}}}],"results":{"out":{"fields":["value"],"from":"selected"}}}
  let write =
    #|{"create":{"from":{"result":"out"},"mapping":"mapping:crm.account.v1","target":"connector://crm/account"}}
  let pair = native_client_effect_fixture_document.replace(
    old="\"save\":" + write,
    new="\"save\":" + write + ",\"other\":" + write,
  )
  let staged = pair.replace(
    old="\"stages\":[",
    new="\"stages\":[" + prelude + ",",
  )
  let own_values =
    #|"inputs":{},"results":{"out":{"fields":["value"],"from":"selected"}},"steps":[{"as":"selected","values":{"rows":[{"value":"e\u0301\r\n"}],"schema":{"value":{"nullable":false,"type":"string"}}}}]
  let imported_values =
    #|"inputs":{"input":{"result":{"stage":"before","result":"out"}}},"results":{"out":{"fields":["value"],"from":"selected"}},"steps":[{"as":"selected","select":["value"]}]
  let dependent = staged.replace(old=own_values, new=imported_values)
  let manifests = @host.admit_client_compilation_manifests(
    @environment.compiler_grammar_manifest_wire(),
    @environment.compiler_barrier_contract_manifest_wire(),
    10000,
    1000,
    20,
  ).unwrap()
  let checked = document => {
    @host.prepare_client_effect_computation(
      Unsubmitted,
      document,
      Json,
      native_client_effect_fixture_environment(),
      None,
      [],
      @host.client_standard_effect_computation_limits(),
    )
  }
  let prepare = document => {
    let prepared = checked(document).unwrap()
    let normalization = @host.issue_prepared_client_effect_selected_normalization(
      prepared,
      allow_source_completion=true,
    ).unwrap()
    let compiled = @host.compile_selected_client_effect(
      prepared,
      manifests,
      normalization,
      [],
      source_free_policy=None,
    ).unwrap()
    let allowed = @host.issue_client_effect_allowed_run(
      compiled,
      "sha256:" + "a".repeat(64),
      "sha256:" + "b".repeat(64),
      "2099-01-01T00:00:00.000Z",
    ).unwrap()
    let graph = @strategy.checked_effect_computation_graph(
      @host.prepared_client_effect_computation_graph(prepared),
    )
    (allowed, graph)
  }
  let (single, first) = prepare(pair)
  assert_true(native_effect_values_policy_inputs(single, first))
  let (allowed, graph) = prepare(staged)
  assert_eq(@strategy.graph_task_count(graph), 2)
  assert_true(native_effect_uses_host_result_policy(allowed.compilation.owner))
  assert_true(native_effect_values_policy_inputs(allowed, graph))
  let (foreign, _) = prepare(staged)
  assert_false(native_effect_values_policy_inputs(foreign, graph))
  let (imported, chain) = prepare(dependent)
  assert_eq(@strategy.graph_task_input_count(chain, 1), Some(1))
  assert_true(native_effect_values_policy_inputs(imported, chain))
}
