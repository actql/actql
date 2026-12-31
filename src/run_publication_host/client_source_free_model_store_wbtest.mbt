///|
/// Exact F31E-01 Program and the same registered local STORE used by the CI
/// AQL. The checked environment and execution contract are M's public fixture
/// originals. Compilation here creates no Run, Model start or write.
test "checked source-free JSON and AQL retain the original Model Content policy with and without STORE" {
  let environment =
    #|{"command_contracts":[],"connector_capabilities":[],"connector_catalogs":[],"contract_registry":[],"evidence_bundle_cid":"sha256:d38b4034bf1fe3702848c6442b43c4aec5708a364e14a0811f3003f23f25b97c","host_policy_profile":{"capacity":{"max_aggregate_array_items":1000,"max_analytic_frame_memberships":1000,"max_analytic_input_wire_bytes":1000,"max_analytic_output_wire_bytes":1000,"max_analytic_partition_wire_bytes":1000,"max_artifact_bytes":16777216,"max_artifact_rows":32,"max_effect_items":1000,"max_graph_input_edges":1000,"max_graph_input_nodes":1000,"max_graph_output_rows":1000,"max_graph_paths":1000,"max_infer_items":1000,"max_model_input_tokens_per_item":256,"max_model_request_bytes_per_item":32768,"max_model_total_duration_ms":6000,"max_nested_value_bytes":1000,"max_nested_value_depth":1000,"max_relation_output_rows":32,"max_temporal_matches_per_key":1000,"max_temporal_output_rows":1000,"version":"actql-capacity-host-policy/0.1"},"text_time_evaluation":{"max_input_codepoints":4096,"max_input_utf8_bytes":16384,"max_output_bytes":1048576,"max_pattern_bytes":4096,"max_replacements":4096,"version":"actql-text-time-host-policy/0.1"}},"mapping_contracts":[],"model_task_contracts":[{"authored_model_selector":"fixture-chat","connector_id":"models/http","contract_cid":"sha256:83e1d85e8cb70933ee0eaacc35e40bf001612848fff8a0542fb82f8fdfe9e595","data_handling":{"accepted_classifications":["public","internal"],"allowed_regions":["explicit-fixture-region"],"contract_cid":"sha256:e04bf6dc7a5a983f7813f491c3c6efa067b25ca21647799c804b456f0e2e461e","retention":"none","training_use":"forbidden"},"generation_config":{"max_output_tokens":100,"temperature":0,"top_p":1},"input_contract":{"additional_properties":false,"fields":{"text":{"nullable":false,"type":"string"}},"nullable":false,"type":"object"},"input_schema_cid":"sha256:a6024d9ff46caf34b34062fb7d445a690e8a5ab261d0bf1980a569bc29ff0c75","max_items":1,"output_contract":{"additional_properties":false,"fields":{"answer":{"nullable":false,"type":"boolean"}},"nullable":false,"type":"object"},"output_schema_cid":"sha256:05b4d1890e086629f9d335c43f2aba6b772fc36d0f21810b2c3025aefaa471f8","prompt_template_cid":"sha256:36a316156008a4b747f0fddbfc08c81b5ba7ce60f59956697460060cb36bb316","retrieval_policy":"none","schema":"actql.model_task/0.1","streaming":false,"task_id":"model-task:first.v1","task_kind":"structured_generate","tool_policy":"none","version":"model-task:first.v1"}],"schema_snapshots":[],"source_views":[],"version":"actql-check-environment/0.1"}
  let base = admit_client_check_environment(
    environment,
    "sha256:d38b4034bf1fe3702848c6442b43c4aec5708a364e14a0811f3003f23f25b97c",
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let connections =
    #|{"version":"actql-connectors/0.1","connections":{"destination":{"connector":"local","root":"../destination"}}}
  let limits : @row_host.LocalFileSourceDeclarationLimits = {
    max_files: 3,
    max_entries: 8,
    max_pages: 2,
    max_attempts: 2,
    max_listing_bytes: 65536,
    max_duration_ms: 1000,
    max_path_bytes: 100,
    max_page_bytes: 256,
  }
  let catalog = admit_client_project_connections(connections)
    .unwrap()
    .funded_local_files(0, limits.max_path_bytes, 32, _ => Ok(()), issue =>
      issue)
    .unwrap()
    .prepare_catalog_specification("/project/destination", limits)
    .unwrap()
    .issue()
    .unwrap()
  let account_wire =
    #|{"version":"actql-execution-account-config/0.1","account_id":"local","entries":[{"entry_id":"write-files","outcome":"allow","principal":{"any_of":["operator"]},"connection":{"any_of":["destination"]},"resource":{"any_of":["files"]},"operation":{"any_of":["files.write"]},"exclusions":[]}]}
  let account = @authorization.admit_account_configuration_json(account_wire).unwrap()
  let target = catalog
    .select_store_target(
      account,
      "operator",
      "sha256:" + "7".repeat(64),
      "sha256:" + "8".repeat(64),
    )
    .unwrap()
  let check = prepare_funded_client_project_local_file_check(
    base,
    [catalog],
    account,
    "operator",
    _ => Ok(()),
    issue => issue,
    store_targets=[target],
  ).unwrap()
  let context = @source_publication.bind_published_query_context(
    check.environment,
    check.publication,
    None,
  ).unwrap()
  let targets = @source_publication.published_store_targets(
    check.environment,
    check.publication,
  ).unwrap()
  let structured =
    #|{"version":"actql/0.1","id":"values-infer-store-local-https","stages":[{"id":"main","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false},"text":{"type":"string","nullable":false}},"rows":[{"id":"original-text","text":"first"}]},"as":"input"},{"assert_rows":{"unique_by":["id"]},"as":"unique"},{"infer":{"contract":"model-task:first.v1","key":"id","input":{"text":{"field":"text"}}},"as":"inferred"},{"as":"attachment","serialize":{"format":"jsonl","fields":["outcome"],"name":"one.jsonl","preserve_order":true,"bounds":{"max_rows":1,"max_bytes":512}}}],"results":{"answer":{"from":"attachment","fields":["name","content","media_type","size_bytes","row_count"]}},"effects":{"save00":{"command":{"from":{"result":"answer"},"target":{"published_store":{"target_ref":"connector://destination/files","mapping_ref":"mapping:destination.local.files.store.v1"}},"contract":"command:destination.local.files.store.v1","input":{"path":{"field":"name"},"content":{"field":"content"}}}}}}],"results":{"answer":{"from":{"stage":"main","result":"answer"}}}}
  let postposed =
    #|{"version":"actql/0.1","id":"values-infer-store-local-https","stages":[{"id":"main","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false},"text":{"type":"string","nullable":false}},"rows":[{"id":"original-text","text":"first"}]},"as":"input"},{"assert_rows":{"unique_by":["id"]},"as":"unique"},{"infer":{"contract":"model-task:first.v1","key":"id","input":{"text":{"field":"text"}}},"as":"inferred"}],"results":{"reviewed":{"from":"inferred","fields":["outcome"]}}},{"id":"store","inputs":{"reviewed":{"result":{"stage":"main","result":"reviewed"}}},"steps":[{"from":"reviewed","select":["outcome"],"as":"rows"},{"as":"attachment","serialize":{"format":"jsonl","fields":["outcome"],"name":"one.jsonl","order_by":[{"outcome":"asc"}],"bounds":{"max_rows":1,"max_bytes":512}}}],"results":{"answer":{"from":"attachment","fields":["name","content","media_type","size_bytes","row_count"]}},"effects":{"save00":{"command":{"from":{"result":"answer"},"target":{"published_store":{"target_ref":"connector://destination/files","mapping_ref":"mapping:destination.local.files.store.v1"}},"contract":"command:destination.local.files.store.v1","input":{"path":{"field":"name"},"content":{"field":"content"}}}}}}],"results":{"answer":{"from":{"stage":"store","result":"answer"}}}}
  let original_two_unit =
    #|{"version":"actql/0.1","id":"f20-09-b-m1-w1","stages":[{"id":"main","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false},"text":{"type":"string","nullable":false}},"rows":[{"id":"original-text","text":"first"}]},"as":"input"},{"from":"input","assert_rows":{"unique_by":["id"]},"as":"unique"},{"infer":{"contract":"model-task:first.v1","key":"id","input":{"text":{"field":"text"}}},"as":"inferred","from":"unique"},{"from":"inferred","select":[{"outcome":"outcome"}],"as":"projected"}],"results":{"rows":{"from":"projected","fields":["outcome"]}}},{"id":"publish","inputs":{"previous":{"result":{"stage":"main","result":"rows"}}},"steps":[{"from":"previous","select":["outcome"],"as":"projected"},{"as":"attachment","serialize":{"format":"jsonl","fields":["outcome"],"name":"one.jsonl","bounds":{"max_rows":1,"max_bytes":512},"order_by":[{"field":"outcome","dir":"asc","nulls":"last"}]},"from":"projected"}],"effects":{"save00":{"command":{"from":{"result":"answer"},"target":{"published_store":{"target_ref":"connector://destination/files","mapping_ref":"mapping:destination.local.files.store.v1"}},"contract":"command:destination.local.files.store.v1","input":{"path":{"field":"name"},"content":{"field":"content"}}}}},"results":{"answer":{"from":"attachment","fields":["name","content","media_type","size_bytes","row_count"]}}}],"results":{"answer":{"from":{"stage":"publish","result":"answer"}}}}
  let text =
    #|SELECT 'key-a' AS id, 'alpha' AS text
    #||> ASSERT UNIQUE BY (id)
    #||> INFER `model-task:first.v1` ITEM KEY (id) INPUT (text = text) AS assessment
    #||> SELECT assessment.outcome AS outcome
    #||> SERIALIZE FORMAT JSONL ORDER BY outcome OPTIONS (name = 'one.jsonl', max_rows = 1, max_bytes = 512)
    #||> RESULT answer
    #||> EFFECT STORE destination.files SET (path = name, content = content)
  let serial_text =
    #|SELECT 'key-a' AS id, 'first' AS text
    #||> ASSERT UNIQUE BY (id)
    #||> INFER `model-task:first.v1` ITEM KEY (id) INPUT (text = text) KEEP (id) AS assessment
    #||> SELECT id, assessment.outcome AS text
    #||> ASSERT UNIQUE BY (id)
    #||> INFER `model-task:first.v1` ITEM KEY (id) INPUT (text = text) AS assessment
    #||> SELECT assessment.outcome AS outcome
    #||> SERIALIZE FORMAT JSONL ORDER BY outcome OPTIONS (name = 'one.jsonl', max_rows = 1, max_bytes = 512)
    #||> RESULT answer
    #||> EFFECT STORE destination.files SET (path = name, content = content)
  let limits = client_standard_effect_computation_limits()
  let bounds = limits.program.checking.compilation
  let restore_limits : ClientValuesRunMaterialsLimits = {
    preparation: limits.program,
    sequence: client_standard_values_sequence_limits(),
    max_sequence_steps: bounds.structure.steps,
    max_sequence_work: bounds.work,
    max_evidence_bytes: bounds.artifacts.bytes,
    max_evidence_nodes: bounds.artifacts.nodes,
    max_evidence_depth: bounds.artifacts.depth,
  }
  let graph_limits = client_standard_pure_compilation_limits()
  let contract =
    #|{"backoff_contract_cid":"sha256:739f886f72a9d0393470b92ccc3eb6a3a00f0616ed2d6f61df714f429de99d56","default_publication":"outcomes","max_attempts_per_slot":1,"max_total_attempts":1,"max_total_cost_units":0,"max_total_duration_ms":6000,"max_total_token_reservation":1024,"max_total_wire_bytes":131072,"media_input_contracts":{},"model_task_contract_cid":"sha256:83e1d85e8cb70933ee0eaacc35e40bf001612848fff8a0542fb82f8fdfe9e595","retry_classification_contract_cid":"sha256:0c53e62a9c01afcf23a2036a06dd0b5e47653e943cae76d48bee1c84c11efb90","self_cid":"sha256:3b83bf9f7bf98ff36e6da540e303f5a2b408ea00808dc0f6b12ef38ab48ea923","version":"actql-model-execution-contract/0.1"}
  let policy = serialization_plan_test_policy()
  fn model(occurrence : ClientInferOccurrence) -> ClientInferPlanGraph {
    let execution = @environment.read_model_execution_contract(
      client_infer_occurrence_original_task(occurrence).unwrap(),
      @utf8.encode(contract),
      "sha256:3b83bf9f7bf98ff36e6da540e303f5a2b408ea00808dc0f6b12ef38ab48ea923",
      client_local_model_task_limits().bodies,
      100000,
    ).unwrap()
    issue_installed_client_composed_infer_plan_graph(
      occurrence,
      execution,
      restore_limits.sequence,
      graph_limits.max_wire_bytes,
      graph_limits.max_nodes,
      graph_limits.max_depth,
    ).unwrap()
  }
  let store_member =
    #|,"effects":{"save00":{"command":{"from":{"result":"answer"},"target":{"published_store":{"target_ref":"connector://destination/files","mapping_ref":"mapping:destination.local.files.store.v1"}},"contract":"command:destination.local.files.store.v1","input":{"path":{"field":"name"},"content":{"field":"content"}}}}}
  let store_then_audit = terminal_model_content_test_document(
    "model-task:first.v1", 0, store_member,
  )
  let audit_then_store = terminal_model_content_test_document(
    "model-task:first.v1", 1, store_member,
  )
  for
    (document, format, expected_slot) in [
      (structured, @source_frontend.Json, 0),
      (postposed, @source_frontend.Json, 0),
      (original_two_unit, @source_frontend.Json, 0),
      (text, @source_frontend.Text, 0),
      (serial_text, @source_frontend.Text, 1),
      (store_then_audit, @source_frontend.Json, 0),
      (audit_then_store, @source_frontend.Json, 1),
      (
        same_unit_model_content_test_document(
          "model-task:first.v1", 0, store_member,
        ),
        @source_frontend.Json,
        0,
      ),
      (
        same_unit_model_content_test_document(
          "model-task:first.v1", 1, store_member,
        ),
        @source_frontend.Json,
        1,
      ),
    ] {
    let lowered = @source_frontend.lower(
      document,
      format,
      Some(context),
      store_targets=targets,
    ).unwrap()
    let parsed = match lowered.program {
      Some(program) => program
      None =>
        @syntax.parse(
          lowered.document,
          limits.program.checking.input,
          format=lowered.format,
        ).unwrap()
    }
    let original = prepare_parsed_client_effect_computation(
      Unsubmitted,
      parsed,
      check.environment,
      None,
      [],
      limits,
      store_targets=targets,
    ).unwrap()
    assert_true(prepared_client_effect_published_store_selected(original))
    let occurrences = prepared_client_effect_infer_occurrences(original).unwrap()
    let models = occurrences.map(model)
    let occurrence = occurrences[expected_slot]
    for slot, candidate in occurrences {
      if slot != expected_slot {
        assert_true(
          client_terminal_model_content_coordinates(candidate) is None,
        )
      }
    }
    let normalization = issue_prepared_client_effect_selected_normalization(
      original,
      allow_source_completion=true,
      allow_file_mutation=true,
      allow_registered_command=true,
    ).unwrap()
    let manifests = run_materials_manifests()
    assert_true(
      checked_client_content_requires_source_free_policy(
        @strategy.checked_effect_computation_graph(original.graph),
      ),
    )
    assert_true(
      compile_selected_client_effect(
        original,
        manifests,
        normalization,
        models,
        source_free_policy=None,
      )
      is Err(Graph(Serialization(UnsupportedGraph))),
    )
    let compiled = match
      compile_selected_client_effect(
        original,
        manifests,
        normalization,
        models,
        source_free_policy=Some(policy),
      ) {
      Ok(value) => value
      Err(Graph(Serialization(UnsupportedGraph))) =>
        fail("selected Model Content dependency refused")
      Err(Graph(Serialization(Policy(_)))) =>
        fail("original Content policy refused")
      Err(Graph(Serialization(Preparation(_)))) =>
        fail("original Content preparation refused")
      Err(Graph(Serialization(Input(_)))) =>
        fail("original Content input refused")
      Err(Graph(Serialization(_))) => fail("original Content geometry refused")
      Err(Graph(_)) => fail("enclosing Effect graph refused")
      Err(Plan(_)) => fail("enclosing Effect plan refused")
      Err(Material(_)) => fail("effect execution material refused")
      Err(Compilation(_)) => fail("compiled Effect contract refused")
      Err(_) => fail("selected Effect compiler refused before issuing the Plan")
    }
    let (slot, producer, content) = client_task_terminal_model_content_binding(
      compiled.compiled,
    ).unwrap()
    assert_eq(slot, expected_slot)
    assert_true(physical_equal(producer, models[expected_slot]))
    assert_eq(
      client_serialization_plan_graph_coordinates(content),
      client_terminal_model_content_coordinates(occurrence).unwrap(),
    )
    assert_eq(
      @publication.captured_effect_dependency_body_cid(content.policy),
      @publication.captured_effect_dependency_body_cid(policy),
    )
    if document == original_two_unit {
      let graph = @strategy.checked_effect_computation_graph(original.graph)
      let (model_task, model_unit, _) = client_infer_occurrence_coordinates(
        occurrence,
      )
      assert_eq(model_unit, 0)
      let (content_task, content_step) = client_serialization_plan_graph_coordinates(
        content,
      )
      assert_eq(@strategy.graph_task_unit_index(graph, content_task), Some(1))
      let interval = @strategy.graph_task_interval(graph, content_task).unwrap()
      assert_eq(
        (interval.unit, interval.first, interval.end),
        (1, content_step, content_step + 1),
      )
      let serialization_input = graph
        .data_iter()
        .find_first(edge => {
          edge.consumer == content_task &&
          edge.operation_input == Some((content_step, 0))
        })
        .unwrap()
      let projected = serialization_input.producer
      assert_eq(@strategy.graph_task_unit_index(graph, projected), Some(1))
      assert_eq(serialization_input.target, @pipeline.Step(0))
      let imports = Array::makei(@strategy.graph_data_count(graph), index => {
        let edge = @strategy.graph_data_at(graph, index).unwrap()
        (index, edge)
      })
      let (index, _) = imports
        .iter()
        .find_first(entry => {
          entry.1.consumer == projected && entry.1.producer == model_task
        })
        .unwrap()
      assert_true(
        @strategy_view.graph_result_input_port(graph, index) is Ok(Some(_)),
      )
    }
    let cid = @publication.publication_contract_identity(
      client_effect_compilation_compiled_plan(compiled),
    )
    let wire = issue_client_effect_prepared_original(compiled, before_body=(
      _,
      _,
      _,
      _,
    ) => true).unwrap()
    let restore = wire => {
      admit_client_effect_prepared_original(
        wire,
        cid,
        { text_time: false, veca: false, },
        {
          rela: true,
          sga: false,
          tea: false,
          calendar: false,
          text_rank: false,
        },
        manifests,
        restore_limits,
        limits,
        before_body=(_, _, _, _) => true,
      )
    }
    let restored = restore(wire).unwrap()
    assert_eq(
      issue_client_effect_prepared_original(restored.compilation, before_body=(
        _,
        _,
        _,
        _,
      ) => true).unwrap(),
      wire,
    )
    let policy_removed = target_selection_replace_field(
      wire,
      "source_free_result_policy_json",
      None,
    )
    assert_true(restore(policy_removed) is Err(_))
    let scope = "sha256:" + "a".repeat(64)
    let configuration = "sha256:" + "b".repeat(64)
    let at = "2026-12-30T00:00:00.000Z"
    let until = "2099-01-01T00:00:00.000Z"
    let request = prepare_client_original_effect_request_identity(
      original, scope, "original-model-content-store",
    ).unwrap()
    let allowed = issue_client_effect_allowed_run(
      compiled, scope, configuration, until,
    ).unwrap()
    if occurrences.length() == 2 && occurrences[0].stage == occurrences[1].stage {
      assert_same_unit_effect_model_invocation(allowed)
    }
    let (effect_definition, _, issued) = issue_bound_client_effect_run_originals(
      allowed,
      scope,
      "original-model-content-store",
      at,
      until,
      normalization,
      request,
      before_body=(_, _, _, _) => true,
    ).unwrap()
    let effect_wire = client_effect_issued_normalization_materials_wire(issued)
    fn restore_effect_run(candidate : String) {
      admit_client_effect_run_materials(
        candidate,
        @publication.publication_contract_identity(effect_definition),
        { text_time: false, veca: false, },
        {
          rela: true,
          sga: false,
          tea: false,
          calendar: false,
          text_rank: false,
        },
        manifests,
        explicit_client_effect_material_limits(restore_limits),
        limits,
        expected_request=Some(request),
        graph=true,
        before_typed_environment=None,
        before_compilation=None,
      )
    }
    let restored_effect = restore_effect_run(effect_wire).unwrap()
    assert_eq(
      @publication.publication_contract_identity(
        client_effect_compilation_compiled_plan(restored_effect.compilation),
      ),
      cid,
    )
    assert_true(
      restore_effect_run(
        target_selection_replace_field(
          effect_wire,
          "source_free_result_policy_json",
          None,
        ),
      )
      is Err(Input(MaterialsMalformed)),
    )

    let pure_document = if format is @source_frontend.Json {
      guard @json.parse(document) is Object(fields) &&
        fields.get("stages") is Some(Array(stages)) else {
        fail("original JSON stages")
      }
      for stage in stages {
        guard stage is Object(members) else { fail("original JSON stage") }
        members.remove("effects") |> ignore
      }
      Json::object(fields).stringify()
    } else {
      document.replace(
        old="\n|> EFFECT STORE destination.files SET (path = name, content = content)",
        new="",
      )
    }
    let pure_lowered = @source_frontend.lower(
      pure_document,
      format,
      Some(context),
    ).unwrap()
    let pure_parsed = match pure_lowered.program {
      Some(program) => program
      None =>
        @syntax.parse(
          pure_lowered.document,
          limits.program.checking.input,
          format=pure_lowered.format,
        ).unwrap()
    }
    let pure = prepare_parsed_effect_free_client_program(
      pure_parsed,
      check.environment,
      None,
      limits.program,
    ).unwrap()
    assert_true(checked_client_content_requires_source_free_policy(pure.graph))
    let pure_models = prepared_client_composed_infer_occurrences(pure)
      .unwrap()
      .map(model)
    fn prepare_pure(original : @publication.CapturedEffectDependencyBody?) {
      issue_prepared_client_multi_infer_compilation(
        pure,
        pure_models,
        manifests,
        restore_limits.sequence,
        graph_limits.max_facts,
        graph_limits.max_witnesses,
        graph_limits.max_wire_bytes,
        graph_limits.max_nodes,
        graph_limits.max_depth,
        source_free_policy=original,
      )
    }
    assert_true(
      prepare_pure(None) is Err(Graph(Serialization(UnsupportedGraph))),
    )
    let tasks = prepare_pure(Some(policy)).unwrap()
    let pure_run = issue_client_task_compiled_run(
      pure, tasks, scope, configuration, until,
    ).unwrap()
    let (pure_slot, pure_producer, _) = client_compiled_run_terminal_model_content(
      pure_run,
    ).unwrap()
    assert_eq(pure_slot, expected_slot)
    assert_true(physical_equal(pure_producer, pure_models[expected_slot]))
    let definition = issue_client_compiled_run_definition(
      pure_run, scope, "original-model-content", "2026-12-30T00:00:00.000Z", until,
    ).unwrap()
    assert_eq(
      @publication.captured_effect_dependency_body_json(
        client_compiled_run_source_free_result_policy_body(pure_run).unwrap(),
      ),
      @publication.captured_effect_dependency_body_json(policy),
    )
    let saved = issue_original_client_infer_run_materials(
      pure_run,
      definition,
      None,
      (_, _, _, _) => true,
    ).unwrap()
    fn restore_pure(original : String) {
      admit_client_infer_run_materials(
        original,
        @publication.publication_contract_identity(definition),
        { text_time: false, veca: false, },
        {
          rela: true,
          sga: false,
          tea: false,
          calendar: false,
          text_rank: false,
        },
        manifests,
        restore_limits,
        graph=true,
        before_typed_environment=None,
        before_compilation=None,
      )
    }
    let restored_pure = restore_pure(saved).unwrap()
    let restored_run = client_task_run_materials_compiled_original(
      restored_pure,
    ).unwrap()
    assert_eq(
      issue_original_client_infer_run_materials(
        restored_run,
        restored_pure.run_definition,
        None,
        (_, _, _, _) => true,
      ).unwrap(),
      saved,
    )
    let missing_policy = target_selection_replace_field(
      saved,
      "source_free_result_policy_json",
      None,
    )
    assert_true(restore_pure(missing_policy) is Err(Input(MaterialsMalformed)))
  }
}
