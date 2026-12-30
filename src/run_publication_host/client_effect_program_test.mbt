///|
fn client_effect_fixture() -> (
  String,
  @checked.CheckEnvironment,
  @run_publication_host.ClientEffectComputationLimits,
) {
  let document =
    #|{"version":"actql/0.1","id":"client-effect","stages":[{"id":"source","inputs":{},"steps":[{"values":{"schema":{"value":{"type":"number","nullable":false}},"rows":[{"value":1}]},"as":"selected"}],"results":{"out":{"from":"selected","fields":["value"]}},"effects":{"save":{"create":{"target":"connector://crm/account","mapping":"mapping:crm.account.v1","from":{"result":"out"}}}}}],"results":{"published":{"from":{"stage":"source","result":"out"}}}}
  let schema = "{\"additional_properties\":false,\"fields\":{\"Id\":{\"nullable\":false,\"type\":\"string\"},\"Name\":{\"nullable\":true,\"type\":\"number\"}},\"nullable\":false,\"type\":\"object\"}"
  let schema_cid = "sha256:" + @sha.hex(@utf8.encode(schema))
  let before = "{\"connector_manifest_cid\":\"sha256:b1b75d3b468de053f98c678ec9eedfb2f1fe7b6fcb76562b0f392121378ec7c1\",\"conversions\":[],"
  let after = "\"mapping_ref\":\"mapping:crm.account.v1\",\"permission_rules\":[{\"effect_kind\":\"create\",\"permissions\":[\"scope:create\"],\"selector_class\":\"none\",\"write_fields\":[\"Name\"]}],\"primary_identity\":\"Id\",\"required_fields\":[],\"required_permissions\":[],\"resource_identity_cid\":\"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\"row_mapping\":{\"Name\":{\"field\":\"value\",\"null_behavior\":\"reject\"}},\"schema\":\"actql.mapping_contract/0.1\",\"target_ref\":\"connector://crm/account\",\"target_schema\":" +
    schema +
    ",\"target_schema_identity\":\"" +
    schema_cid +
    "\",\"version\":\"salesforce-v1\",\"writable_fields\":[\"Name\"]}"
  let mapping_cid = "sha256:" + @sha.hex(@utf8.encode(before + after))
  let mapping = before +
    "\"mapping_contract_cid\":\"" +
    mapping_cid +
    "\"," +
    after
  let prefix = "{\"command_contracts\":[],\"connector_capabilities\":[],\"connector_catalogs\":[{\"catalog_cid\":\"sha256:9faf09f5a3177d36dc7c9fab868f6fe4437e4597dd12bcdc051166ec2e6ad8fd\",\"commands\":[],\"connector_id\":\"crm\",\"connector_version\":\"fixture\",\"contracts\":[],\"schema\":\"actql.connector_catalog/0.1\",\"source_views\":[]}],\"connector_manifest\":{\"connectors\":[{\"connector\":\"crm\",\"connector_id\":\"crm\",\"connector_version\":\"fixture\"}],\"version\":\"actql-connectors/0.1\"},\"contract_registry\":[],"
  let suffix = "\"host_policy_profile\":{\"capacity\":{\"max_aggregate_array_items\":1000,\"max_artifact_bytes\":1000,\"max_artifact_rows\":1000,\"max_effect_items\":1000,\"max_graph_input_edges\":1000,\"max_graph_input_nodes\":1000,\"max_graph_output_rows\":1000,\"max_graph_paths\":1000,\"max_infer_items\":1000,\"max_model_input_tokens_per_item\":1000,\"max_model_request_bytes_per_item\":1000,\"max_model_total_duration_ms\":1000,\"max_nested_value_bytes\":1000,\"max_nested_value_depth\":1000,\"max_relation_output_rows\":1000,\"max_temporal_matches_per_key\":1000,\"max_temporal_output_rows\":1000,\"version\":\"actql-capacity-host-policy/0.1\"}},\"mapping_contracts\":[" +
    mapping +
    "],\"model_task_contracts\":[],\"schema_snapshots\":[],\"source_views\":[],\"version\":\"actql-check-environment/0.1\"}"
  let environment_cid = "sha256:" + @sha.hex(@utf8.encode(prefix + suffix))
  let wire = @environment.read(
    @utf8.encode(
      prefix + "\"evidence_bundle_cid\":\"" + environment_cid + "\"," + suffix,
    ),
    environment_cid,
    { max_bytes: 20000, max_nodes: 2000, max_depth: 100, max_members: 100, },
  ).unwrap()
  let environment = @checked.checking_environment(
    wire,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  )
  let input : @syntax.Limits = {
    source: { max_input_bytes: 10000, max_nodes: 1000, max_depth: 100, },
    tree: {
      max_nodes: 1000,
      max_depth: 100,
      max_string_bytes: 10000,
      max_total_string_bytes: 10000,
    },
    max_stages: 2,
  }
  let limits : @run_publication_host.ClientEffectComputationLimits = {
    program: {
      values_max_rows: None,
      checking: {
        input,
        compilation: {
          work: 10000000,
          artifacts: { bytes: 10000000, nodes: 1000000, depth: 100, },
          structure: {
            stages: 2,
            steps: 10,
            results: 10,
            parameters: 1,
            bindings: 100,
            slots: 1000,
            references: 1000,
            requirements: 1000,
            tokens: 10000,
          },
          traversal: {
            nodes: 100000,
            depth: 100,
            text_bytes: 10000000,
            string_bytes: 100000,
            name_bytes: 1000000,
            pointer_units: 1000000,
            comparison_pairs: 1000000,
          },
          values: { nodes: 1000000, depth: 100, text_bytes: 100000, },
          policy: { bytes: 10000, nodes: 1000000, depth: 100, },
          patterns: { bytes: 1000000, nodes: 1000000, depth: 100, },
        },
      },
      lowering: {
        max_nodes: 100,
        max_references: 100,
        max_work: 100000,
        max_identifier_bytes: 10000,
      },
      max_parameters: 10,
      max_parameter_name_bytes: 1000,
      max_tasks: 2,
      max_graph_work: 10000,
    },
    max_members: 1,
    max_header_work: 100,
    mapping: {
      max_bytes: 20000,
      max_nodes: 2000,
      max_depth: 100,
      max_members: 100,
    },
    max_mapping_work: 1000,
    effects: {
      max_members: 1,
      max_work: 1000,
      max_admission_nodes: 100,
      max_admission_depth: 10,
      max_admission_text_bytes: 1000,
    },
  }
  (document, environment, limits)
}

///|
test "private intermediate Effect input retains its exact task without a public export" {
  let (source, environment, limits) = client_effect_fixture()
  let document = source
    .replace(
      old="\"as\":\"selected\"}]",
      new="\"as\":\"selected\"},{\"derive\":{\"extra\":{\"literal\":1}},\"as\":\"effect_input\"},{\"select\":[\"value\"],\"as\":\"public_rows\"}]",
    )
    .replace(
      old="\"out\":{\"from\":\"selected\",\"fields\":[\"value\"]}",
      new="\"out\":{\"from\":\"public_rows\",\"fields\":[\"value\"]},\"private\":{\"from\":\"effect_input\",\"fields\":[\"value\",\"extra\"]}",
    )
    .replace(
      old="\"from\":{\"result\":\"out\"}",
      new="\"from\":{\"result\":\"private\"}",
    )
  // The original Values completion and both exact row completions are three
  // tasks; retaining the private port must not bypass the selected task budget.
  assert_true(
    @run_publication_host.prepare_client_effect_computation(
      Unsubmitted,
      document,
      @syntax.Json,
      environment,
      None,
      [],
      limits,
    )
    is Err(Graph(@strategy.GraphIssue::TaskLimit)),
  )
  let limits = { ..limits, program: { ..limits.program, max_tasks: 3, }, }
  let outcome = @run_publication_host.prepare_client_effect_computation(
    Unsubmitted,
    document,
    @syntax.Json,
    environment,
    None,
    [],
    limits,
  )
  let prepared = match outcome {
    Ok(value) => value
    Err(Graph(@strategy.GraphIssue::UnsupportedEffectSource(index))) =>
      fail(
        "private Effect graph: UnsupportedEffectSource(" +
        index.to_string() +
        ")",
      )
    Err(Graph(@strategy.GraphIssue::ForeignEffectSource(index))) =>
      fail(
        "private Effect graph: ForeignEffectSource(" + index.to_string() + ")",
      )
    Err(Graph(@strategy.GraphIssue::ForeignPort(stage, input))) =>
      fail(
        "private Effect graph: ForeignPort(" +
        stage.to_string() +
        "," +
        input.to_string() +
        ")",
      )
    Err(Graph(@strategy.GraphIssue::WorkLimit)) =>
      fail("private Effect graph: WorkLimit")
    Err(Graph(@strategy.GraphIssue::TaskLimit)) =>
      fail("private Effect graph: TaskLimit")
    Err(Graph(_)) => fail("private Effect graph: another original Graph issue")
    Err(_) => fail("private Effect preparation failed before Graph")
  }
  let effects = @run_publication_host.prepared_client_effect_computation_graph(
    prepared,
  )
  let graph = @strategy.checked_effect_computation_graph(effects)
  assert_eq(@strategy.graph_result_count(graph), 1)
  assert_eq(@strategy.graph_result_name(graph, 0), Some("published"))
  let input = @strategy.checked_effect_source_at(effects, 0).unwrap()
  assert_eq(@strategy.checked_effect_source_stage(input), 0)
  let task = @strategy.checked_effect_source_task(input)
  assert_eq(@strategy.graph_task_target(graph, task), Some(@pipeline.Step(1)))
  assert_eq(
    @strategy.graph_stage_target_task(graph, 0, @pipeline.Step(1)),
    Some(task),
  )
  let output = @strategy.graph_result_task(graph, 0).unwrap()
  assert_eq(@strategy.graph_task_target(graph, output), Some(@pipeline.Step(2)))
  assert_true(task != output)
}

///|
test "original submitted read-only restriction rejects the same complete Effect preparation" {
  let (document, environment, limits) = client_effect_fixture()
  let read = @run_publication_host.prepare_client_submitted_intent(
    "{\"kind\":\"program\",\"input\":{},\"parameters\":null,\"readOnly\":true}",
    4096, 128, 16,
  ).unwrap()
  let ordinary = @run_publication_host.prepare_client_submitted_intent(
    "{\"kind\":\"program\",\"input\":{},\"parameters\":null}", 4096, 128, 16,
  ).unwrap()
  for source in [document, document.replace(old="[{\"value\":1}]", new="[]")] {
    let prepared = @run_publication_host.prepare_client_effect_computation(
      Unsubmitted,
      source,
      @syntax.Json,
      environment,
      None,
      [],
      limits,
    ).unwrap()
    assert_false(
      @run_publication_host.client_submitted_intent_effect_compatible(
        read, prepared,
      ),
    )
    assert_true(
      @run_publication_host.client_submitted_intent_effect_compatible(
        ordinary, prepared,
      ),
    )
  }
}

///|
test "Effect-only compilation retains checked tasks without a public Result root" {
  let (source, environment, limits) = client_effect_fixture()
  let document = source
    .replace(
      old="\"results\":{\"out\":{\"from\":\"selected\",\"fields\":[\"value\"]}}",
      new="\"results\":{}",
    )
    .replace(
      old="\"from\":{\"result\":\"out\"}",
      new="\"payload\":{\"Name\":1}",
    )
    .replace(
      old="\"results\":{\"published\":{\"from\":{\"stage\":\"source\",\"result\":\"out\"}}}",
      new="\"results\":{}",
    )
  let prepared = @run_publication_host.prepare_client_effect_computation(
    Unsubmitted,
    document,
    Json,
    environment,
    None,
    [],
    limits,
  ).unwrap()
  let graph = @strategy.checked_effect_computation_graph(
    @run_publication_host.prepared_client_effect_computation_graph(prepared),
  )
  assert_eq(@strategy.graph_result_count(graph), 0)
  assert_eq(@strategy.graph_task_count(graph), 1)
  let candidate = @run_publication_host.prepared_client_effect_computation_candidate(
    prepared,
  )
  assert_eq(
    @syntax.effect_header_count(
      @checked.effect_program_static_headers(candidate),
    ),
    1,
  )
  // Binding errors still fail before producing a checked execution graph.
  assert_true(
    @run_publication_host.prepare_client_effect_computation(
      Unsubmitted,
      document.replace(
        old="mapping:crm.account.v1",
        new="mapping:crm.absent.v1",
      ),
      Json,
      environment,
      None,
      [],
      limits,
    )
    is Err(_),
  )
}

///|
test "Effect serialization task enumeration and boundary retain the original checked owner" {
  let (_, environment, limits) = client_effect_fixture()
  let document =
    #|{"version":"actql/0.1","id":"effect-generation-boundary","stages":[{"id":"source","inputs":{},"steps":[{"values":{"schema":{"value":{"type":"number","nullable":false}},"rows":[{"value":1}]},"as":"selected"},{"serialize":{"format":"jsonl","fields":["value"],"name":"out.jsonl","preserve_order":true,"bounds":{"max_rows":1,"max_bytes":32}},"as":"attachment"},{"derive":{"value":"row_count"}},{"select":["value"],"as":"statistics"}],"results":{"out":{"from":"statistics","fields":["value"]}},"effects":{"save":{"create":{"target":"connector://crm/account","mapping":"mapping:crm.account.v1","from":{"result":"out"}}}}}],"results":{"published":{"from":{"stage":"source","result":"out"}}}}
  let prepared = match
    @run_publication_host.prepare_client_effect_computation(
      Unsubmitted,
      document,
      Json,
      environment,
      None,
      [],
      limits,
    ) {
    Ok(value) => value
    Err(Candidate(Computation(issue))) => raise issue
    Err(Syntax(_)) => fail("Unexpected fixture syntax failure")
    Err(_) => fail("Unexpected checked Effect preparation failure")
  }
  assert_eq(
    @run_publication_host.prepared_client_effect_serialization_occurrences(
      prepared,
    ),
    [(0, 1)],
  )
  let graph = @strategy.checked_effect_computation_graph(
    @run_publication_host.prepared_client_effect_computation_graph(prepared),
  )
  let original = @strategy.graph_task_owner(graph, 0).unwrap()
  let sequence = @lower.prepare_sequence_with_serialization_boundary(
    original,
    1,
    @run_publication_host.client_standard_values_sequence_limits(),
  ).unwrap()
  assert_true(physical_equal(@lower.sequence_owner(sequence), original))
  assert_true(
    @lower.sequence_step(sequence, 1) is Some(@lower.SerializationBoundary(1)),
  )
  assert_true(@lower.sequence_step(sequence, 0) is Some(@lower.ValuesStep(_)))
  assert_true(@lower.sequence_step(sequence, 2) is Some(@lower.RowStep(_)))
  let (plain, environment, limits) = client_effect_fixture()
  let plain = @run_publication_host.prepare_client_effect_computation(
    Unsubmitted,
    plain,
    Json,
    environment,
    None,
    [],
    limits,
  ).unwrap()
  assert_eq(
    @run_publication_host.prepared_client_effect_serialization_occurrences(
      plain,
    ),
    [],
  )
}

///|
test "Effect compilation shares the checked Values Fragment issuer" {
  let (document, environment, limits) = client_effect_fixture()
  let prepared = @run_publication_host.prepare_client_effect_computation(
    Unsubmitted,
    document,
    Json,
    environment,
    None,
    [],
    limits,
  ).unwrap()
  let graph = @run_publication_host.prepared_client_effect_computation_graph(
    prepared,
  )
  let owner = @run_publication_host.prepared_client_effect_computation_candidate(
    prepared,
  )
  let sequence_limits : @lower.SequenceLimits = {
    max_steps: 10,
    max_rows: 10,
    max_cells: 10,
    max_bindings: 10,
    max_name_bytes: 1000,
    expressions: {
      max_nodes: 100,
      max_work: 1000,
      max_depth: 10,
      max_literal_nodes: 100,
      max_literal_text_bytes: 1000,
    },
  }
  let fragment = @run_publication_host.issue_prepared_client_effect_values_fragment(
    prepared, 0, sequence_limits, 20000, 2000, 100,
  ).unwrap()
  // Independent SHA-256 of the canonical Values pipeline for {value: 1}.
  assert_eq(
    @run_publication_host.client_values_fragment_logical_cid(fragment),
    "sha256:dbbd1b8a7e0751ce96aece5ac9a85a67eaabfb1ec9e4cf5d86c5a40c64d5afc2",
  )
  assert_eq(
    @run_publication_host.client_values_fragment_node_id(fragment),
    "values_0",
  )
  assert_eq(
    @run_publication_host.client_values_fragment_output_contract_wire(fragment),
    "{\"additional_properties\":false,\"fields\":{\"value\":{\"nullable\":false,\"type\":\"number\"}},\"nullable\":false,\"type\":\"object\"}",
  )
  assert_eq(
    @run_publication_host.client_values_fragment_wire(
      @run_publication_host.admit_prepared_client_effect_values_fragment(
        prepared,
        0,
        @run_publication_host.client_values_fragment_wire(fragment),
        sequence_limits,
        20000,
        2000,
        100,
      ).unwrap(),
    ),
    @run_publication_host.client_values_fragment_wire(fragment),
  )
  let changed = @run_publication_host.prepare_client_effect_computation(
    Unsubmitted,
    document.replace(old="\"value\":1", new="\"value\":2"),
    Json,
    environment,
    None,
    [],
    limits,
  ).unwrap()
  assert_true(
    @run_publication_host.admit_prepared_client_effect_values_fragment(
      changed,
      0,
      @run_publication_host.client_values_fragment_wire(fragment),
      sequence_limits,
      20000,
      2000,
      100,
    )
    is Err(
      @run_publication_host.ClientValuesFragmentAdmissionIssue::MismatchedNode,
    ),
  )
  assert_true(
    @run_publication_host.issue_prepared_client_effect_values_fragment(
      prepared, 1, sequence_limits, 20000, 2000, 100,
    )
    is Err(_),
  )
  assert_true(
    @run_publication_host.issue_prepared_client_effect_values_fragment(
      prepared, 0, sequence_limits, 1, 2000, 100,
    )
    is Err(_),
  )
  assert_true(
    physical_equal(@strategy.checked_effect_computation_owner(graph), owner),
  )
  assert_eq(@strategy.checked_effect_source_count(graph), 1)
  assert_true(
    @strategy.graph_program_has_effects(
      @strategy.checked_effect_computation_graph(graph),
    ),
  )
}

///|
test "standard Client preparation retains source-free Effect closure" {
  let (document, environment, limits) = client_effect_fixture()
  let prepared = match
    @run_publication_host.prepare_client_effect_computation(
      Unsubmitted,
      document,
      Json,
      environment,
      None,
      [],
      limits,
    ) {
    Ok(value) => value
    Err(_) => fail("Effect computation preparation failed")
  }
  let graph = @run_publication_host.prepared_client_effect_computation_graph(
    prepared,
  )
  assert_eq(
    @strategy.graph_task_count(
      @strategy.checked_effect_computation_graph(graph),
    ),
    1,
  )
  assert_true(
    @strategy.graph_program_has_effects(
      @strategy.checked_effect_computation_graph(graph),
    ),
  )
  assert_eq(@strategy.checked_effect_source_count(graph), 1)
  assert_true(@strategy.checked_effect_source_at(graph, 0) is Some(_))
  assert_true(
    physical_equal(
      @strategy.checked_effect_computation_owner(graph),
      @run_publication_host.prepared_client_effect_computation_candidate(
        prepared,
      ),
    ),
  )
  assert_true(
    @run_publication_host.prepare_effect_free_client_program(
      document,
      Json,
      environment,
      None,
      limits.program,
    )
    is Err(EffectNotSupported(_)),
  )
  assert_true(
    @run_publication_host.prepare_client_effect_computation(
      Unsubmitted,
      document,
      Json,
      environment,
      None,
      [],
      { ..limits, max_members: 0, },
    )
    is Err(Candidate(_)),
  )
  assert_true(
    @run_publication_host.prepare_client_effect_computation(
      Unsubmitted,
      document.replace(
        old="mapping:crm.account.v1",
        new="mapping:crm.foreign.v1",
      ),
      Json,
      environment,
      None,
      [],
      limits,
    )
    is Err(_),
  )
}

///|
test "parsed frontend Program retains the original Effect owner and closure checks" {
  let (document, environment, limits) = client_effect_fixture()
  let parsed = @syntax.parse(
    document,
    limits.program.checking.input,
    format=Json,
  ).unwrap()
  let prepared = @run_publication_host.prepare_parsed_client_effect_computation(
    Unsubmitted,
    parsed,
    environment,
    None,
    [],
    limits,
  ).unwrap()
  assert_true(
    physical_equal(
      parsed,
      @run_publication_host.prepared_client_effect_computation_source(prepared),
    ),
  )
  assert_eq(
    @run_publication_host.prepared_client_effect_result_count(prepared),
    1,
  )
  assert_eq(
    @run_publication_host.prepared_client_effect_result_name(prepared, 0),
    Some("published"),
  )
  let descriptor = @run_publication_host.client_effect_member_descriptor(
    prepared, 0, "save", 16,
  ).unwrap()
  assert_eq(descriptor.2, "create")
  assert_eq(descriptor.3, "connector://crm/account")
  assert_eq(descriptor.4, "mapping:crm.account.v1")
  assert_eq(descriptor.6, Some("out"))
  assert_true(
    @run_publication_host.prepare_parsed_effect_free_client_program(
      parsed,
      environment,
      None,
      limits.program,
    )
    is Err(EffectNotSupported("source")),
  )
  assert_true(
    @run_publication_host.prepare_parsed_client_effect_computation(
      Unsubmitted,
      parsed,
      environment,
      None,
      [],
      { ..limits, max_members: 0, },
    )
    is Err(Candidate(_)),
  )
  let foreign = @syntax.parse(
    document.replace(old="mapping:crm.account.v1", new="mapping:crm.foreign.v1"),
    limits.program.checking.input,
    format=Json,
  ).unwrap()
  assert_true(
    @run_publication_host.prepare_parsed_client_effect_computation(
      Unsubmitted,
      foreign,
      environment,
      None,
      [],
      limits,
    )
    is Err(_),
  )
}

///|
test "checked source-free Effect owner issues its local Invocation" {
  let (document, environment, limits) = client_effect_fixture()
  let prepared = @run_publication_host.prepare_client_effect_computation(
    Unsubmitted,
    document,
    Json,
    environment,
    None,
    [],
    limits,
  ).unwrap()
  let issued = @run_publication_host.issue_source_free_client_effect_local_invocation(
    prepared, 0, 4096, 32, 8,
  ).unwrap()
  let program = @checked.effect_program_static_checked_computation(
    @run_publication_host.prepared_client_effect_computation_candidate(prepared),
  )
  let preimage = "{\"local_contracts_cid\":\"" +
    @checked.unit_contracts_cid(program, 0).unwrap() +
    "\",\"observation_cids\":[],\"policy_cid\":\"" +
    @checked.checked_local_policy_cid(program) +
    "\",\"unit_definition_cid\":\"" +
    @checked.unit_definition_cid(program, 0).unwrap() +
    "\",\"used_values_cid\":\"" +
    @checked.unit_used_values_cid(program, 0).unwrap() +
    "\",\"version\":\"actql-local-computation-semantics/0.1\"}"
  assert_eq(
    @run_publication_host.client_effect_local_invocation_cid(issued),
    "sha256:" + @sha.hex(@utf8.encode(preimage)),
  )
  assert_true(
    @run_publication_host.client_effect_local_invocation_json(issued).contains(
      "\"self_cid\":\"" +
      @run_publication_host.client_effect_local_invocation_cid(issued) +
      "\"",
    ),
  )
  assert_true(
    @run_publication_host.client_effect_local_invocation_matches(
      issued, prepared, 0,
    ),
  )
  assert_true(
    !@run_publication_host.client_effect_local_invocation_matches(
      issued, prepared, 1,
    ),
  )
  let foreign = @run_publication_host.prepare_client_effect_computation(
    Unsubmitted,
    document,
    Json,
    environment,
    None,
    [],
    limits,
  ).unwrap()
  let replayed = @run_publication_host.issue_source_free_client_effect_local_invocation(
    foreign, 0, 4096, 32, 8,
  ).unwrap()
  assert_eq(
    @run_publication_host.client_effect_local_invocation_cid(replayed),
    @run_publication_host.client_effect_local_invocation_cid(issued),
  )
  assert_true(
    !@run_publication_host.client_effect_local_invocation_matches(
      issued, foreign, 0,
    ),
  )
  assert_true(
    @run_publication_host.issue_source_free_client_effect_local_invocation(
      prepared, 1, 4096, 32, 8,
    )
    is Err(MissingUnit),
  )
}

///|
test "checked owner issues Unit-local Result Definition only for its Result" {
  let (document, environment, limits) = client_effect_fixture()
  let prepared = @run_publication_host.prepare_client_effect_computation(
    Unsubmitted,
    document,
    Json,
    environment,
    None,
    [],
    limits,
  ).unwrap()
  let issued = @run_publication_host.issue_client_effect_local_result_definition(
    prepared, 0, "out", 4096, 16, 4,
  ).unwrap()
  let program = @checked.effect_program_static_checked_computation(
    @run_publication_host.prepared_client_effect_computation_candidate(prepared),
  )
  let preimage = "{\"result_name\":\"out\",\"unit_definition_cid\":\"" +
    @checked.unit_definition_cid(program, 0).unwrap() +
    "\",\"version\":\"actql-local-result-definition/0.1\"}"
  assert_eq(
    @run_publication_host.client_effect_local_result_definition_cid(issued),
    "sha256:" + @sha.hex(@utf8.encode(preimage)),
  )
  assert_true(
    @run_publication_host.client_effect_local_result_definition_json(issued).contains(
      "\"self_cid\":\"" +
      @run_publication_host.client_effect_local_result_definition_cid(issued) +
      "\"",
    ),
  )
  assert_true(
    @run_publication_host.client_effect_local_result_definition_matches(
      issued, prepared, 0, "out",
    ),
  )
  assert_true(
    !@run_publication_host.client_effect_local_result_definition_matches(
      issued, prepared, 1, "out",
    ),
  )
  assert_true(
    !@run_publication_host.client_effect_local_result_definition_matches(
      issued, prepared, 0, "other",
    ),
  )
  assert_true(
    @run_publication_host.issue_client_effect_local_result_definition(
      prepared, 0, "other", 4096, 16, 4,
    )
    is Err(MissingResult),
  )
  assert_true(
    @run_publication_host.issue_client_effect_local_result_definition(
      prepared, 1, "out", 4096, 16, 4,
    )
    is Err(MissingUnit),
  )
  let foreign = @run_publication_host.prepare_client_effect_computation(
    Unsubmitted,
    document,
    Json,
    environment,
    None,
    [],
    limits,
  ).unwrap()
  assert_true(
    !@run_publication_host.client_effect_local_result_definition_matches(
      issued, foreign, 0, "out",
    ),
  )
  let run_bound = @publication.prepare_result_definition(
    @run_publication_host.prepared_client_effect_computation_definition_cid(
      prepared,
    ),
    "out",
  ).unwrap()
  assert_true(
    @run_publication_host.client_effect_local_result_definition_cid(issued) !=
    @publication.result_definition_cid(run_bound),
  )
}

///|
test "same Result name in another checked Unit has another local definition" {
  let (_, environment, limits) = client_effect_fixture()
  let document =
    #|{"version":"actql/0.1","id":"two-unit-effect","stages":[{"id":"source","inputs":{},"steps":[{"values":{"schema":{"value":{"type":"number","nullable":false}},"rows":[{"value":1}]},"as":"selected"}],"results":{"out":{"from":"selected","fields":["value"]}}},{"id":"other","inputs":{},"steps":[{"values":{"schema":{"value":{"type":"number","nullable":false}},"rows":[{"value":2}]},"as":"selected"}],"results":{"out":{"from":"selected","fields":["value"]}},"effects":{"save":{"create":{"target":"connector://crm/account","mapping":"mapping:crm.account.v1","from":{"result":"out"}}}}}],"results":{"published":{"from":{"stage":"source","result":"out"}}}}
  let prepared = @run_publication_host.prepare_client_effect_computation(
    Unsubmitted,
    document,
    Json,
    environment,
    None,
    [],
    limits,
  ).unwrap()
  let first = @run_publication_host.issue_client_effect_local_result_definition(
    prepared, 0, "out", 4096, 16, 4,
  ).unwrap()
  let second = @run_publication_host.issue_client_effect_local_result_definition(
    prepared, 1, "out", 4096, 16, 4,
  ).unwrap()
  assert_true(
    @run_publication_host.client_effect_local_result_definition_cid(first) !=
    @run_publication_host.client_effect_local_result_definition_cid(second),
  )
  assert_true(
    !@run_publication_host.client_effect_local_result_definition_matches(
      first, prepared, 1, "out",
    ),
  )
  assert_true(
    @run_publication_host.client_effect_local_result_definition_matches(
      second, prepared, 1, "out",
    ),
  )
}

///|
test "checked Effect member resolution retains the exact Stage and Mapping" {
  let (document, environment, limits) = client_effect_fixture()
  let prepared = @run_publication_host.prepare_client_effect_computation(
    Unsubmitted,
    document,
    Json,
    environment,
    None,
    [],
    limits,
  ).unwrap()
  let descriptor = @run_publication_host.client_effect_member_descriptor(
    prepared, 0, "save", 16,
  ).unwrap()
  assert_eq(descriptor.0, 0)
  assert_eq(descriptor.1, "save")
  assert_eq(descriptor.2, "create")
  assert_eq(descriptor.3, "connector://crm/account")
  assert_eq(descriptor.4, "mapping:crm.account.v1")
  assert_eq(descriptor.6, Some("out"))
  assert_true(
    @run_publication_host.client_effect_member_descriptor(
      prepared, 1, "save", 16,
    )
    is Err(InvalidMember),
  )
  assert_true(
    @run_publication_host.client_effect_member_descriptor(
      prepared, 0, "foreign", 16,
    )
    is Err(InvalidMember),
  )
  assert_true(
    @run_publication_host.client_effect_member_descriptor(
      prepared, 0, "save", 1,
    )
    is Err(WorkLimit),
  )
}

///|
test "Effectful Client request uses the common checked intent and scope" {
  let (document, environment, limits) = client_effect_fixture()
  let prepared = @run_publication_host.prepare_client_effect_computation(
    Unsubmitted,
    document,
    Json,
    environment,
    None,
    [],
    limits,
  ).unwrap()
  let scope = "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  let input = "sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
  let request = @run_publication_host.prepare_client_effect_request_identity(
    prepared, scope, "write-request", input,
  ).unwrap()
  assert_eq(
    @run_publication_host.client_request_program_cid(request),
    @run_publication_host.prepared_client_effect_computation_definition_cid(
      prepared,
    ),
  )
  let body = "{\"caller_input_intent_cid\":\"" +
    input +
    "\",\"parameter_values_cid\":\"" +
    @run_publication_host.client_request_parameters_cid(request) +
    "\",\"program_definition_cid\":\"" +
    @run_publication_host.prepared_client_effect_computation_definition_cid(
      prepared,
    ) +
    "\",\"version\":\"actql-logical-request-intent/0.1\"}"
  assert_eq(
    @run_publication_host.client_request_intent_cid(request),
    "sha256:" + @sha.hex(@utf8.encode(body)),
  )
  let replay = @run_publication_host.prepare_client_effect_request_identity(
    prepared, scope, "write-request", input,
  ).unwrap()
  assert_true(
    @run_publication_host.client_request_identity_relation(request, replay)
    is SameRequest,
  )
  let effect_scope = @run_publication_host.prepared_client_effect_request_scope(
    prepared, request,
  ).unwrap()
  assert_eq(
    @request_scope.logical_request_scope_cid(effect_scope),
    @run_publication_host.client_request_scope_cid(request),
  )
  assert_eq(
    effect_scope,
    @run_publication_host.client_request_logical_scope(replay),
  )
  let restored = @run_publication_host.admit_client_request_identity_record(
    @run_publication_host.client_request_authority_scope_cid(request),
    @run_publication_host.client_request_caller_id(request),
    @run_publication_host.client_request_program_cid(request),
    @run_publication_host.client_request_parameters_cid(request),
    @run_publication_host.client_request_input_cid(request),
    @run_publication_host.client_request_scope_cid(request),
    @run_publication_host.client_request_intent_cid(request),
  ).unwrap()
  assert_eq(
    @run_publication_host.prepared_client_effect_request_scope(
      prepared, restored,
    ).unwrap(),
    effect_scope,
  )
  let other_program = @run_publication_host.prepare_client_effect_computation(
    Unsubmitted,
    document.replace(old="client-effect", new="another-effect"),
    Json,
    environment,
    None,
    [],
    limits,
  ).unwrap()
  assert_true(
    @run_publication_host.prepared_client_effect_request_scope(
      other_program, request,
    )
    is Err(IdentityMismatch),
  )
  let changed = @run_publication_host.prepare_client_effect_request_identity(
    prepared, scope, "write-request", "sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc",
  ).unwrap()
  assert_true(
    @run_publication_host.client_request_identity_relation(request, changed)
    is ChangedIntent,
  )
  assert_true(
    @run_publication_host.prepare_client_effect_request_identity(
      prepared, scope, "", input,
    )
    is Err(InvalidRequestId),
  )
}

///|
test "Effectful compiler issues owner-bound Plan and Template" {
  let (document, environment, limits) = client_effect_fixture()
  let owner = @run_publication_host.prepare_client_effect_computation(
    Unsubmitted,
    document,
    Json,
    environment,
    None,
    [],
    limits,
  ).unwrap()
  let manifests = @run_publication_host.admit_client_compilation_manifests(
    @environment.compiler_grammar_manifest_wire(),
    @environment.compiler_barrier_contract_manifest_wire(),
    100000,
    10000,
    100,
  ).unwrap()
  let sequence : @lower.SequenceLimits = {
    max_steps: 10,
    max_rows: 10,
    max_cells: 10,
    max_bindings: 10,
    max_name_bytes: 1000,
    expressions: {
      max_nodes: 100,
      max_work: 1000,
      max_depth: 10,
      max_literal_nodes: 100,
      max_literal_text_bytes: 1000,
    },
  }
  let compiled = @run_publication_host.issue_prepared_client_effect_compilation(
    owner,
    manifests,
    sequence,
    1000,
    10000,
    1000000,
    100000,
    100,
    source_free_policy=None,
  ).unwrap()
  assert_true(
    physical_equal(
      @run_publication_host.client_effect_compilation_owner(compiled),
      owner,
    ),
  )
  assert_true(
    @run_publication_host.client_effect_compilation_result_transformation(
      compiled, owner, 0,
    )
    is Ok(None),
  )
  assert_true(
    @run_publication_host.client_effect_compilation_result_transformation(
      compiled, owner, -1,
    )
    is Err(MismatchedCompilation),
  )
  assert_true(
    @run_publication_host.client_effect_compilation_result_transformation(
      compiled, owner, 1,
    )
    is Err(MismatchedCompilation),
  )
  let plan = @run_publication_host.client_effect_compilation_plan(compiled)
  let wire = @run_publication_host.client_task_executable_plan_wire(plan)
  let facts = @run_publication_host.client_task_executable_plan_fact_manifest_wire(
    plan,
  )
  let template = @publication.run_evidence_value_json(
    @run_publication_host.client_effect_compilation_template(compiled),
  )
  let envelope = @publication.publication_contract_json(
    @run_publication_host.client_effect_compilation_compiled_plan(compiled),
  )
  assert_true(wire.contains("\"effect_result\""))
  assert_true(wire.contains("\"effects\":{\"save\":"))
  assert_true(wire.contains("\"effect_plan_logical_cids\":{}"))
  assert_true(
    template.contains(
      @run_publication_host.prepared_client_effect_computation_definition_cid(
        owner,
      ),
    ),
  )
  let policy = "sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd"
  let (observation, invocation) = @run_publication_host.issue_client_effect_source_free_invocation(
    compiled, policy, 100000, 10000, 100,
  ).unwrap()
  assert_true(
    @publication.run_evidence_value_json(observation).contains(
      @publication.run_evidence_value_identity(
        @run_publication_host.client_effect_compilation_template(compiled),
      ),
    ),
  )
  assert_true(
    @publication.publication_contract_json(invocation).contains(
      @publication.run_evidence_value_identity(observation),
    ),
  )
  assert_true(
    @run_publication_host.issue_client_effect_source_free_invocation(
      compiled, "", 100000, 10000, 100,
    )
    is Err(_),
  )
  assert_true(
    envelope.contains(
      @run_publication_host.client_task_executable_plan_cid(plan),
    ),
  )
  let restored = @run_publication_host.admit_prepared_client_effect_compilation(
    owner,
    wire,
    facts,
    template,
    envelope,
    manifests,
    sequence,
    1000,
    10000,
    1000000,
    100000,
    100,
    source_free_policy=None,
  ).unwrap()
  assert_true(
    physical_equal(
      @run_publication_host.client_effect_compilation_owner(restored),
      owner,
    ),
  )
  let changed = @run_publication_host.prepare_client_effect_computation(
    Unsubmitted,
    document.replace(old="\"save\":", new="\"other\":"),
    Json,
    environment,
    None,
    [],
    limits,
  ).unwrap()
  assert_true(
    @run_publication_host.admit_prepared_client_effect_compilation(
      changed,
      wire,
      facts,
      template,
      envelope,
      manifests,
      sequence,
      1000,
      10000,
      1000000,
      100000,
      100,
      source_free_policy=None,
    )
    is Err(
      @run_publication_host.ClientEffectCompilationAdmissionIssue::MismatchedCompilation,
    ),
  )
  assert_true(
    @run_publication_host.admit_prepared_client_effect_compilation(
      owner,
      wire,
      facts,
      "{}",
      envelope,
      manifests,
      sequence,
      1000,
      10000,
      1000000,
      100000,
      100,
      source_free_policy=None,
    )
    is Err(
      @run_publication_host.ClientEffectCompilationAdmissionIssue::MismatchedCompilation,
    ),
  )
  assert_true(
    @run_publication_host.issue_prepared_client_effect_compilation(
      owner,
      manifests,
      sequence,
      1000,
      10000,
      1,
      100000,
      100,
      source_free_policy=None,
    )
    is Err(_),
  )
  let allowed = @run_publication_host.issue_client_effect_allowed_run(
    compiled, "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
    "sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb", "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = @run_publication_host.issue_client_effect_run_definition(
    allowed, "namespace-a", "effect-run", "2026-09-26T00:00:00.000Z", "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let bound = @run_publication_host.bind_client_effect_compiled_run(
    owner, allowed, definition,
  ).unwrap()
  assert_true(
    physical_equal(
      @run_publication_host.prepared_client_effect_run_computation(bound),
      owner,
    ),
  )
  assert_true(
    @run_publication_host.bind_client_effect_compiled_run(
      changed, allowed, definition,
    )
    is Err(
      @run_publication_host.ClientEffectCompiledRunIssue::ForeignCompilation,
    ),
  )
  let equal_owner = @run_publication_host.prepare_client_effect_computation(
    Unsubmitted,
    document,
    Json,
    environment,
    None,
    [],
    limits,
  ).unwrap()
  assert_true(
    @run_publication_host.bind_client_effect_compiled_run(
      equal_owner, allowed, definition,
    )
    is Err(
      @run_publication_host.ClientEffectCompiledRunIssue::ForeignCompilation,
    ),
  )
  let restored_allowed = @run_publication_host.admit_client_effect_allowed_run(
    compiled,
    @run_publication_host.client_effect_allowed_run_prepared(allowed),
    @run_publication_host.client_effect_allowed_run_authorization(allowed),
  ).unwrap()
  assert_true(
    @run_publication_host.client_effect_compilation_result_transformation(
      compiled, equal_owner, 0,
    )
    is Err(MismatchedCompilation),
  )
  ignore(
    @run_publication_host.bind_client_effect_compiled_run(
      owner, restored_allowed, definition,
    ).unwrap(),
  )
  let foreign_compilation = @run_publication_host.issue_prepared_client_effect_compilation(
    changed,
    manifests,
    sequence,
    1000,
    10000,
    1000000,
    100000,
    100,
    source_free_policy=None,
  ).unwrap()
  assert_true(
    @run_publication_host.admit_client_effect_allowed_run(
      foreign_compilation,
      @run_publication_host.client_effect_allowed_run_prepared(allowed),
      @run_publication_host.client_effect_allowed_run_authorization(allowed),
    )
    is Err(@run_publication_host.ClientEffectCompiledRunIssue::Admission(_)),
  )
}

///|
test "two independent acquisitions retain the checked Effect graph owner" {
  // Independent two-Source JSON fixture plus the existing create Mapping.
  // Expected prefix and Effect source count are authored, not compiler output.
  let wire =
    #|{"command_contracts":[],"connector_capabilities":[{"capability_contract_cids":["sha256:47112468a7a5ff4ab42cc78e92dc667230a320ba3d9961bca3f738ae9f50c6f3"],"read_mode":"snapshot","source_contract_cid":"sha256:ffa240d28d8b7253cd0f9750544576ab92aac05eee6ee95626210b41978e5eb3","source_ref":"connector://crm/main/r#v","source_view_contract_cid":"sha256:ffa240d28d8b7253cd0f9750544576ab92aac05eee6ee95626210b41978e5eb3"},{"capability_contract_cids":["sha256:47112468a7a5ff4ab42cc78e92dc667230a320ba3d9961bca3f738ae9f50c6f3"],"read_mode":"snapshot","source_contract_cid":"sha256:3e9acc1b4279fc56faba3fd1fd060d15305bb0c2f3e4e1bd2de827e4991e6246","source_ref":"connector://crm/right/r#v","source_view_contract_cid":"sha256:3e9acc1b4279fc56faba3fd1fd060d15305bb0c2f3e4e1bd2de827e4991e6246"}],"connector_catalogs":[{"catalog_cid":"sha256:b256d9e2361b791cc2df19e1f87f9d53feb0616c539f07dd62e8bc566259e162","commands":[],"connector_id":"crm/right","connector_version":"fixture","contracts":[{"body":{"additional_properties":false,"fields":{"amount":{"nullable":true,"type":"number"},"id":{"nullable":false,"type":"number"}},"nullable":false,"type":"object"},"cid":"sha256:2fe8005dbfa26b68a2e50a3fc86a54b14f4d845275acfd3770b09ba7d4316bc4","id":"fixture-1","kind":"carrier_schema","schema":"actql.contract/0.1","version":"fixture"},{"body":{"classification":"unknown","source_ref":"connector://crm/right/r#v","version":"actql-source-data-policy/0.1"},"cid":"sha256:605efefa0cce486485b8d8bc350cfe7a7d84de4741496b8466503038714da786","id":"fixture-right-data-policy","kind":"data_policy","schema":"actql.contract/0.1","version":"fixture"},{"body":{},"cid":"sha256:804b56a824b1f2249b87fefa25e45e7e327d3aaf519b264df52bc6296d86c905","id":"fixture-3","kind":"carrier_facts","schema":"actql.contract/0.1","version":"fixture"},{"body":{},"cid":"sha256:b1632a74e9ccd886ba08fb5082e7e053fe9cc1b141e8a48da7fec928a2e9fc24","id":"fixture-4","kind":"pushdown","schema":"actql.contract/0.1","version":"fixture"},{"body":{"additional_properties":false,"fields":{},"nullable":false,"type":"object"},"cid":"sha256:bcb09919b8eef2947328d975739353f2717a7781b6ae42617da071a54930aa74","id":"fixture-0","kind":"request_schema","schema":"actql.contract/0.1","version":"fixture"}],"schema":"actql.connector_catalog/0.1","source_views":[{"acquisition":{"authority":"read_metadata","default_mode":"snapshot","kind":"scan","modes":[{"bounded":true,"mode":"snapshot"}],"request_schema":{"cid":"sha256:bcb09919b8eef2947328d975739353f2717a7781b6ae42617da071a54930aa74","id":"fixture-0","version":"fixture"}},"connector_id":"crm/right","connector_version":"fixture","contract_cid":"sha256:3e9acc1b4279fc56faba3fd1fd060d15305bb0c2f3e4e1bd2de827e4991e6246","output":{"carrier":"relation","data_policy":{"cid":"sha256:605efefa0cce486485b8d8bc350cfe7a7d84de4741496b8466503038714da786","id":"fixture-right-data-policy","version":"fixture"},"facts":{"cid":"sha256:804b56a824b1f2249b87fefa25e45e7e327d3aaf519b264df52bc6296d86c905","id":"fixture-3","version":"fixture"},"schema":{"cid":"sha256:2fe8005dbfa26b68a2e50a3fc86a54b14f4d845275acfd3770b09ba7d4316bc4","id":"fixture-1","version":"fixture"}},"pushdown":{"contract":{"cid":"sha256:b1632a74e9ccd886ba08fb5082e7e053fe9cc1b141e8a48da7fec928a2e9fc24","id":"fixture-4","version":"fixture"},"operations":[]},"request_processing":{"mutates_business_state":false},"resource_kind":"record","schema":"actql.source_view/0.1","view_id":"v","view_version":"fixture"}]},{"catalog_cid":"sha256:71498e8a82b1fe64683daf4a0b2e9fa9e4cc8a5e02ab801e42520fb27460ea4a","commands":[],"connector_id":"crm/main","connector_version":"fixture","contracts":[{"body":{"additional_properties":false,"fields":{"amount":{"nullable":true,"type":"number"},"id":{"nullable":false,"type":"number"}},"nullable":false,"type":"object"},"cid":"sha256:2fe8005dbfa26b68a2e50a3fc86a54b14f4d845275acfd3770b09ba7d4316bc4","id":"fixture-1","kind":"carrier_schema","schema":"actql.contract/0.1","version":"fixture"},{"body":{},"cid":"sha256:804b56a824b1f2249b87fefa25e45e7e327d3aaf519b264df52bc6296d86c905","id":"fixture-3","kind":"carrier_facts","schema":"actql.contract/0.1","version":"fixture"},{"body":{},"cid":"sha256:b1632a74e9ccd886ba08fb5082e7e053fe9cc1b141e8a48da7fec928a2e9fc24","id":"fixture-4","kind":"pushdown","schema":"actql.contract/0.1","version":"fixture"},{"body":{"additional_properties":false,"fields":{},"nullable":false,"type":"object"},"cid":"sha256:bcb09919b8eef2947328d975739353f2717a7781b6ae42617da071a54930aa74","id":"fixture-0","kind":"request_schema","schema":"actql.contract/0.1","version":"fixture"},{"body":{"classification":"unknown","source_ref":"connector://crm/main/r#v","version":"actql-source-data-policy/0.1"},"cid":"sha256:e29dbae5d01c451177772ccd55550b9ec4be9b47eb12e56afffea74cfdd879bf","id":"fixture-2","kind":"data_policy","schema":"actql.contract/0.1","version":"fixture"}],"schema":"actql.connector_catalog/0.1","source_views":[{"acquisition":{"authority":"read_metadata","default_mode":"snapshot","kind":"scan","modes":[{"bounded":true,"mode":"snapshot"}],"request_schema":{"cid":"sha256:bcb09919b8eef2947328d975739353f2717a7781b6ae42617da071a54930aa74","id":"fixture-0","version":"fixture"}},"connector_id":"crm/main","connector_version":"fixture","contract_cid":"sha256:ffa240d28d8b7253cd0f9750544576ab92aac05eee6ee95626210b41978e5eb3","output":{"carrier":"relation","data_policy":{"cid":"sha256:e29dbae5d01c451177772ccd55550b9ec4be9b47eb12e56afffea74cfdd879bf","id":"fixture-2","version":"fixture"},"facts":{"cid":"sha256:804b56a824b1f2249b87fefa25e45e7e327d3aaf519b264df52bc6296d86c905","id":"fixture-3","version":"fixture"},"schema":{"cid":"sha256:2fe8005dbfa26b68a2e50a3fc86a54b14f4d845275acfd3770b09ba7d4316bc4","id":"fixture-1","version":"fixture"}},"pushdown":{"contract":{"cid":"sha256:b1632a74e9ccd886ba08fb5082e7e053fe9cc1b141e8a48da7fec928a2e9fc24","id":"fixture-4","version":"fixture"},"operations":[]},"request_processing":{"mutates_business_state":false},"resource_kind":"record","schema":"actql.source_view/0.1","view_id":"v","view_version":"fixture"}]},{"catalog_cid":"sha256:9faf09f5a3177d36dc7c9fab868f6fe4437e4597dd12bcdc051166ec2e6ad8fd","commands":[],"connector_id":"crm","connector_version":"fixture","contracts":[],"schema":"actql.connector_catalog/0.1","source_views":[]}],"connector_manifest":{"connectors":[{"connector":"crm/main","connector_id":"crm/main","connector_version":"fixture"},{"connector":"crm/right","connector_id":"crm/right","connector_version":"fixture"},{"connector":"crm","connector_id":"crm","connector_version":"fixture"}],"version":"actql-connectors/0.1"},"contract_registry":[{"body":{"classification":"unknown","source_ref":"connector://crm/right/r#v","version":"actql-source-data-policy/0.1"},"cid":"sha256:605efefa0cce486485b8d8bc350cfe7a7d84de4741496b8466503038714da786","id":"fixture-right-data-policy","kind":"data_policy","schema":"actql.contract/0.1","version":"fixture"},{"body":{},"cid":"sha256:804b56a824b1f2249b87fefa25e45e7e327d3aaf519b264df52bc6296d86c905","id":"fixture-3","kind":"carrier_facts","schema":"actql.contract/0.1","version":"fixture"},{"body":{},"cid":"sha256:b1632a74e9ccd886ba08fb5082e7e053fe9cc1b141e8a48da7fec928a2e9fc24","id":"fixture-4","kind":"pushdown","schema":"actql.contract/0.1","version":"fixture"},{"body":{"additional_properties":false,"fields":{},"nullable":false,"type":"object"},"cid":"sha256:bcb09919b8eef2947328d975739353f2717a7781b6ae42617da071a54930aa74","id":"fixture-0","kind":"request_schema","schema":"actql.contract/0.1","version":"fixture"},{"body":{"additional_properties":false,"fields":{"amount":{"nullable":true,"type":"number"},"id":{"nullable":false,"type":"number"}},"nullable":false,"type":"object"},"cid":"sha256:2fe8005dbfa26b68a2e50a3fc86a54b14f4d845275acfd3770b09ba7d4316bc4","id":"fixture-1","kind":"carrier_schema","schema":"actql.contract/0.1","version":"fixture"},{"body":{"classification":"unknown","source_ref":"connector://crm/main/r#v","version":"actql-source-data-policy/0.1"},"cid":"sha256:e29dbae5d01c451177772ccd55550b9ec4be9b47eb12e56afffea74cfdd879bf","id":"fixture-2","kind":"data_policy","schema":"actql.contract/0.1","version":"fixture"}],"evidence_bundle_cid":"sha256:1217d8beb5008e7f6ff144033d8747d78fc327c16553c48db9b3d7b047b64108","host_policy_profile":{"capacity":{"max_aggregate_array_items":1000,"max_artifact_bytes":1000,"max_artifact_rows":1000,"max_effect_items":1000,"max_graph_input_edges":1000,"max_graph_input_nodes":1000,"max_graph_output_rows":1000,"max_graph_paths":1000,"max_infer_items":1000,"max_model_input_tokens_per_item":1000,"max_model_request_bytes_per_item":1000,"max_model_total_duration_ms":1000,"max_nested_value_bytes":1000,"max_nested_value_depth":1000,"max_relation_output_rows":1000,"max_temporal_matches_per_key":1000,"max_temporal_output_rows":1000,"version":"actql-capacity-host-policy/0.1"}},"mapping_contracts":[{"connector_manifest_cid":"sha256:b1b75d3b468de053f98c678ec9eedfb2f1fe7b6fcb76562b0f392121378ec7c1","conversions":[],"mapping_contract_cid":"sha256:0a8c805c4328453da81700fb8e9e62b39492e4dea0207289fd216cb48a648816","mapping_ref":"mapping:crm.account.v1","permission_rules":[{"effect_kind":"create","permissions":["scope:create"],"selector_class":"none","write_fields":["Name"]}],"primary_identity":"Id","required_fields":[],"required_permissions":[],"resource_identity_cid":"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","row_mapping":{"Name":{"field":"value","null_behavior":"reject"}},"schema":"actql.mapping_contract/0.1","target_ref":"connector://crm/account","target_schema":{"additional_properties":false,"fields":{"Id":{"nullable":false,"type":"string"},"Name":{"nullable":true,"type":"number"}},"nullable":false,"type":"object"},"target_schema_identity":"sha256:1208f407bf69f466944f865797ce7407361d822605d1fbbb502177af4b63958f","version":"salesforce-v1","writable_fields":["Name"]}],"model_task_contracts":[],"schema_snapshots":[{"carrier_schema_contract_cid":"sha256:2fe8005dbfa26b68a2e50a3fc86a54b14f4d845275acfd3770b09ba7d4316bc4","data_classification":"unknown","output_carrier":"relation","read_mode":"snapshot","source_contract_cid":"sha256:ffa240d28d8b7253cd0f9750544576ab92aac05eee6ee95626210b41978e5eb3","source_data_policy_cid":"sha256:e29dbae5d01c451177772ccd55550b9ec4be9b47eb12e56afffea74cfdd879bf","source_ref":"connector://crm/main/r#v","source_view_contract_cid":"sha256:ffa240d28d8b7253cd0f9750544576ab92aac05eee6ee95626210b41978e5eb3"},{"carrier_schema_contract_cid":"sha256:2fe8005dbfa26b68a2e50a3fc86a54b14f4d845275acfd3770b09ba7d4316bc4","data_classification":"unknown","output_carrier":"relation","read_mode":"snapshot","source_contract_cid":"sha256:3e9acc1b4279fc56faba3fd1fd060d15305bb0c2f3e4e1bd2de827e4991e6246","source_data_policy_cid":"sha256:605efefa0cce486485b8d8bc350cfe7a7d84de4741496b8466503038714da786","source_ref":"connector://crm/right/r#v","source_view_contract_cid":"sha256:3e9acc1b4279fc56faba3fd1fd060d15305bb0c2f3e4e1bd2de827e4991e6246"}],"source_views":[{"acquisition":{"authority":"read_metadata","default_mode":"snapshot","kind":"scan","modes":[{"bounded":true,"mode":"snapshot"}],"request_schema":{"cid":"sha256:bcb09919b8eef2947328d975739353f2717a7781b6ae42617da071a54930aa74","id":"fixture-0","version":"fixture"}},"connector_id":"crm/right","connector_version":"fixture","contract_cid":"sha256:3e9acc1b4279fc56faba3fd1fd060d15305bb0c2f3e4e1bd2de827e4991e6246","output":{"carrier":"relation","data_policy":{"cid":"sha256:605efefa0cce486485b8d8bc350cfe7a7d84de4741496b8466503038714da786","id":"fixture-right-data-policy","version":"fixture"},"facts":{"cid":"sha256:804b56a824b1f2249b87fefa25e45e7e327d3aaf519b264df52bc6296d86c905","id":"fixture-3","version":"fixture"},"schema":{"cid":"sha256:2fe8005dbfa26b68a2e50a3fc86a54b14f4d845275acfd3770b09ba7d4316bc4","id":"fixture-1","version":"fixture"}},"pushdown":{"contract":{"cid":"sha256:b1632a74e9ccd886ba08fb5082e7e053fe9cc1b141e8a48da7fec928a2e9fc24","id":"fixture-4","version":"fixture"},"operations":[]},"request_processing":{"mutates_business_state":false},"resource_kind":"record","schema":"actql.source_view/0.1","view_id":"v","view_version":"fixture"},{"acquisition":{"authority":"read_metadata","default_mode":"snapshot","kind":"scan","modes":[{"bounded":true,"mode":"snapshot"}],"request_schema":{"cid":"sha256:bcb09919b8eef2947328d975739353f2717a7781b6ae42617da071a54930aa74","id":"fixture-0","version":"fixture"}},"connector_id":"crm/main","connector_version":"fixture","contract_cid":"sha256:ffa240d28d8b7253cd0f9750544576ab92aac05eee6ee95626210b41978e5eb3","output":{"carrier":"relation","data_policy":{"cid":"sha256:e29dbae5d01c451177772ccd55550b9ec4be9b47eb12e56afffea74cfdd879bf","id":"fixture-2","version":"fixture"},"facts":{"cid":"sha256:804b56a824b1f2249b87fefa25e45e7e327d3aaf519b264df52bc6296d86c905","id":"fixture-3","version":"fixture"},"schema":{"cid":"sha256:2fe8005dbfa26b68a2e50a3fc86a54b14f4d845275acfd3770b09ba7d4316bc4","id":"fixture-1","version":"fixture"}},"pushdown":{"contract":{"cid":"sha256:b1632a74e9ccd886ba08fb5082e7e053fe9cc1b141e8a48da7fec928a2e9fc24","id":"fixture-4","version":"fixture"},"operations":[]},"request_processing":{"mutates_business_state":false},"resource_kind":"record","schema":"actql.source_view/0.1","view_id":"v","view_version":"fixture"}],"version":"actql-check-environment/0.1"}
  let document =
    #|{"id":"fixture.two-independent-duckdb-join","results":{"joined":{"from":{"result":"rows","stage":"join_sources"}}},"stages":[{"id":"acquire_left","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"results":{"rows":{"fields":["id","amount"],"from":"captured"}},"steps":[{"as":"filtered","filter":"id >= 0"},{"as":"captured","select":["id","amount"]}]},{"id":"acquire_right","inputs":{"remote":{"connector":"crm/right","resource":"r"}},"results":{"rows":{"fields":["id","amount"],"from":"captured"}},"steps":[{"as":"filtered","filter":"id >= 0"},{"as":"captured","select":["id","amount"]}]},{"effects":{"save":{"create":{"from":{"result":"rows"},"mapping":"mapping:crm.account.v1","target":"connector://crm/account"}}},"id":"join_sources","inputs":{"left_rows":{"result":{"result":"rows","stage":"acquire_left"}},"right_rows":{"result":{"result":"rows","stage":"acquire_right"}}},"results":{"rows":{"fields":["id","left_amount","right_amount","value"],"from":"for_effect"}},"steps":[{"from":"left_rows","join":{"kind":"inner","max_output_rows":100,"on":[{"left":"id","right":"id"}],"select":{"id":"left.id","left_amount":"left.amount","right_amount":"right.amount"},"with":"right_rows"}},{"as":"ordered","sort":[{"id":"asc"},{"left_amount":"asc"},{"right_amount":"asc"}]},{"as":"for_effect","derive":{"value":{"literal":1}}}]}],"version":"actql/0.1"}
  let downstream_document =
    #|{"id":"fixture.two-independent-duckdb-join","results":{"joined":{"from":{"result":"rows","stage":"apply"}}},"stages":[{"id":"acquire_left","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"results":{"rows":{"fields":["id","amount"],"from":"captured"}},"steps":[{"as":"filtered","filter":"id >= 0"},{"as":"captured","select":["id","amount"]}]},{"id":"acquire_right","inputs":{"remote":{"connector":"crm/right","resource":"r"}},"results":{"rows":{"fields":["id","amount"],"from":"captured"}},"steps":[{"as":"filtered","filter":"id >= 0"},{"as":"captured","select":["id","amount"]}]},{"id":"join_sources","inputs":{"left_rows":{"result":{"result":"rows","stage":"acquire_left"}},"right_rows":{"result":{"result":"rows","stage":"acquire_right"}}},"results":{"rows":{"fields":["id","left_amount","right_amount","value"],"from":"for_effect"}},"steps":[{"from":"left_rows","join":{"kind":"inner","max_output_rows":100,"on":[{"left":"id","right":"id"}],"select":{"id":"left.id","left_amount":"left.amount","right_amount":"right.amount"},"with":"right_rows"}},{"as":"ordered","sort":[{"id":"asc"},{"left_amount":"asc"},{"right_amount":"asc"}]},{"as":"for_effect","derive":{"value":{"literal":1}}}]},{"id":"apply","inputs":{"joined":{"result":{"stage":"join_sources","result":"rows"}}},"steps":[{"select":["id","left_amount","right_amount","value"],"as":"for_effect"}],"results":{"rows":{"from":"for_effect","fields":["id","left_amount","right_amount","value"]}},"effects":{"save":{"create":{"from":{"result":"rows"},"mapping":"mapping:crm.account.v1","target":"connector://crm/account"}}}}],"version":"actql/0.1"}
  let environment = @run_publication_host.admit_client_check_environment(
    wire,
    "sha256:1217d8beb5008e7f6ff144033d8747d78fc327c16553c48db9b3d7b047b64108",
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let (_, _, effect_limits) = client_effect_fixture()
  let limits = {
    ..effect_limits,
    program: @run_publication_host.client_standard_program_preparation_limits(),
  }
  assert_true(
    @run_publication_host.prepare_client_effect_computation(
      Unsubmitted,
      document,
      Json,
      environment,
      None,
      [],
      { ..limits, program: { ..limits.program, max_tasks: 2, }, },
    )
    is Err(Graph(@strategy.GraphIssue::TaskLimit)),
  )
  assert_true(
    @run_publication_host.prepare_client_effect_computation(
      Unsubmitted,
      document,
      Json,
      environment,
      None,
      [],
      { ..limits, program: { ..limits.program, max_graph_work: 0, }, },
    )
    is Err(Graph(@strategy.GraphIssue::WorkLimit)),
  )
  for input in [document, downstream_document] {
    let prepared = @run_publication_host.prepare_client_effect_computation(
      Unsubmitted,
      input,
      Json,
      environment,
      None,
      [],
      limits,
    ).unwrap()
    let effect_graph = @run_publication_host.prepared_client_effect_computation_graph(
      prepared,
    )
    let graph = @strategy.checked_effect_computation_graph(effect_graph)
    assert_eq(@strategy.graph_captured_prefix(graph), 2)
    assert_eq(
      @run_publication_host.prepared_client_effect_publication_data_policy_cid(
        prepared,
      ),
      Some(
        "sha256:bfb29a3ad6c5f1f3e72e2a59b17ee8df772f88fa8b37ee0f958d6b07cb20c670",
      ),
    )
    let policy_bodies = @run_publication_host.prepared_client_effect_publication_policy_bodies(
      prepared, 100000, 10000, 32,
    ).unwrap()
    let admitted = policy_bodies.map(body => {
      @publication.admit_captured_effect_dependency_body(
        body.0,
        Some(body.1),
        body.2,
        100000,
        10000,
        32,
      ).unwrap()
    })
    let closure_limits : @publication.CapturedEffectDependencyLimits = {
      max_entries: 16,
      max_total_bytes: 100000,
      max_depth: 32,
      max_references: 64,
    }
    assert_true(
      @publication.validate_captured_effect_dependency_bodies(
        admitted,
        [admitted[0]],
        0,
        closure_limits,
      )
      is Ok(_),
    )
    // Independently pinned from the same Catalog preimages as the ordinary
    // two-Direct policy vector; individual body admission is not a closure.
    let identities = policy_bodies.map(body => body.1)
    identities.sort()
    let expected = [
      "sha256:bfb29a3ad6c5f1f3e72e2a59b17ee8df772f88fa8b37ee0f958d6b07cb20c670",
      "sha256:3cb8e71bd9a1e3a94be47534bd54e21c0e9367b2b5cfa6acd1022a131b12aecc",
      "sha256:63add453865c70e632fc7d5c48708701382e3618db01480fa07967730abf5043",
      "sha256:605efefa0cce486485b8d8bc350cfe7a7d84de4741496b8466503038714da786",
      "sha256:e29dbae5d01c451177772ccd55550b9ec4be9b47eb12e56afffea74cfdd879bf",
      "sha256:3e9acc1b4279fc56faba3fd1fd060d15305bb0c2f3e4e1bd2de827e4991e6246",
      "sha256:ffa240d28d8b7253cd0f9750544576ab92aac05eee6ee95626210b41978e5eb3",
    ]
    expected.sort()
    assert_eq(identities, expected)
    assert_eq(
      policy_bodies[0].1,
      "sha256:bfb29a3ad6c5f1f3e72e2a59b17ee8df772f88fa8b37ee0f958d6b07cb20c670",
    )
    let missing = admitted.filter(body => {
      @publication.captured_effect_dependency_body_cid(body) !=
      "sha256:e29dbae5d01c451177772ccd55550b9ec4be9b47eb12e56afffea74cfdd879bf"
    })
    assert_true(
      @publication.validate_captured_effect_dependency_bodies(
        missing,
        [admitted[0]],
        0,
        closure_limits,
      )
      is Err(@publication.MissingDependency),
    )
    assert_true(
      @run_publication_host.prepared_client_effect_publication_policy_bodies(
        prepared, 1, 10000, 32,
      )
      is Err(_),
    )
    assert_true(
      @run_publication_host.prepared_client_effect_publication_policy_bodies(
        prepared, 100000, 0, 32,
      )
      is Err(_),
    )
    assert_eq(@strategy.checked_effect_source_count(effect_graph), 1)
    assert_true(
      @run_publication_host.prepare_client_effect_query_acquisition(
        prepared, 0, 0,
      )
      is Ok(_),
    )
    assert_true(
      @run_publication_host.prepare_client_effect_query_acquisition(
        prepared, 1, 0,
      )
      is Ok(_),
    )
    let manifests = @run_publication_host.admit_client_compilation_manifests(
      @environment.compiler_grammar_manifest_wire(),
      @environment.compiler_barrier_contract_manifest_wire(),
      100000,
      10000,
      100,
    ).unwrap()
    let sequence : @lower.SequenceLimits = {
      max_steps: 100,
      max_rows: 100,
      max_cells: 1000,
      max_bindings: 100,
      max_name_bytes: 10000,
      expressions: {
        max_nodes: 1000,
        max_work: 10000,
        max_depth: 100,
        max_literal_nodes: 1000,
        max_literal_text_bytes: 10000,
      },
    }
    let compiled = @run_publication_host.issue_prepared_client_effect_compilation(
      prepared,
      manifests,
      sequence,
      1000,
      10000,
      1000000,
      100000,
      100,
      source_free_policy=None,
    ).unwrap()
    assert_true(
      physical_equal(
        @run_publication_host.client_effect_compilation_owner(compiled),
        prepared,
      ),
    )

    let allowed = @run_publication_host.issue_client_effect_allowed_run(
      compiled, "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
      "sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
      "2099-01-01T00:00:00.000Z",
    ).unwrap()
    let definition = @run_publication_host.issue_client_effect_run_definition(
      allowed, "namespace-a", "two-source-effect", "2026-10-02T00:00:00.000Z", "2099-01-01T00:00:00.000Z",
    ).unwrap()
    let admission = @run_publication_host.client_effect_allowed_run_admission(
      allowed,
    )
    let run = @run_publication_host.bind_client_effect_compiled_run(
      prepared, allowed, definition,
    ).unwrap()
    let ledger = @resources.create_ledger({
      planning_work: 100000,
      attempts: 32,
      holdings: 32,
      transfer_bytes: 1000000L,
      retained_bytes: 1000000L,
      execution_bytes: 1000000L,
    }).unwrap()
    // Both acquisition Results belong to the static dependency closure.
    // The empty capture list fails the existing multi-capture arity guard;
    // it cannot substitute for either of the two original Source captures.
    assert_true(
      @run_publication_host.open_prepared_multi_captured_client_effect_run(
        run,
        [],
        ledger,
      )
      is Err(Run(@strategy.UnsupportedGraph)),
    )
    let occurrences = @run_publication_host.select_client_effect_direct_acquisition_occurrences(
      prepared, 1000000,
    ).unwrap()
    assert_eq(
      @run_publication_host.client_direct_acquisition_occurrence_count(
        occurrences,
      ),
      2,
    )
    // A bound Run and matching owner cannot substitute for actual captures.
    assert_true(
      @run_publication_host.prepare_client_effect_direct_sources_publication(
        prepared,
        compiled,
        admission,
        definition,
        occurrences,
        [],
        [],
        [],
        [],
        [],
        "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
        "sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
        "2026-10-02T00:00:00.000Z",
        "2026-10-02T00:00:01.000Z",
        1000000,
        100000,
        100,
        retained_source_metadata=0L,
      )
      is Err(@publication.RunEvidenceReferenceMismatch("source_coverage")),
    )
    let equal_program = @run_publication_host.prepare_client_effect_computation(
      Unsubmitted,
      input,
      Json,
      environment,
      None,
      [],
      limits,
    ).unwrap()
    // Equal bytes do not substitute for the compilation's original owner.
    assert_true(
      @run_publication_host.prepare_client_effect_direct_sources_publication(
        equal_program,
        compiled,
        admission,
        definition,
        occurrences,
        [],
        [],
        [],
        [],
        [],
        "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
        "sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
        "2026-10-02T00:00:00.000Z",
        "2026-10-02T00:00:01.000Z",
        1000000,
        100000,
        100,
        retained_source_metadata=0L,
      )
      is Err(@publication.RunEvidenceReferenceMismatch("effect_run")),
    )
  }
}
