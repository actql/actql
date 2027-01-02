///|
fn file_model_program(
  count : Int32,
  kind : @local.ClientRequestComputationKind,
  graph_rows~ : Bool = false,
  file_source_count~ : Int32 = 0,
) -> (@checked.CheckEnvironment, String) raise {
  let task =
    #|{"authored_model_selector":"fixture-risk-model","connector_id":"models/fixture","contract_cid":"sha256:cfb4c49389dd5ecbcd97d4b60276549dcf6fd2ce62584707b5c661d94dce4560","data_handling":{"accepted_classifications":["public","internal"],"allowed_regions":["fixture-region"],"contract_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","retention":"none","training_use":"forbidden"},"generation_config":{"max_output_tokens":32,"seed_requested":-7,"temperature":0,"top_p":1},"input_contract":{"additional_properties":false,"fields":{"text":{"nullable":true,"type":"string"}},"nullable":false,"type":"object"},"input_schema_cid":"sha256:57887e29c270383ae1e005ba3476a81c8b0012a8b566db860c75abba9c786dd7","max_items":2,"output_contract":{"additional_properties":false,"fields":{"reason":{"nullable":true,"type":"string"},"risk":{"nullable":false,"type":"string"}},"nullable":false,"type":"object"},"output_schema_cid":"sha256:d67003c78c0eb8b7ab0499bbed57bc8d5895c43ed0b3ce27755b656a65fd49f3","prompt_template_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","retrieval_policy":"none","schema":"actql.model_task/0.1","streaming":false,"task_id":"model-task:risk-score.v1","task_kind":"structured_generate","tool_policy":"none","version":"1"}
  // Borrow the existing Catalog and Mapping declaration. The demand fixture
  // selects the same target with an UPDATE permission and bindable row field.
  let fixture = @json.parse(native_client_effect_fixture_environment_wire)
  guard fixture is Object(fields) &&
    fields["mapping_contracts"] is Array([Object(mapping)]) &&
    mapping["row_mapping"] is Object(row_mapping) &&
    row_mapping["Name"] is Object(name) else {
    fail("Expected the original File Effect fixture Mapping")
  }
  mapping["permission_rules"] = @json.parse(
    (
      #|[{"effect_kind":"update","permissions":["scope:update"],"selector_class":"id","write_fields":["Name"]}]
    ),
  )
  name["field"] = Json::string("id")
  mapping["mapping_contract_cid"] = Json::string(
    "sha256:b33be9bd0858236f6fb818543facbcbecc01d9c19a0e38db553cb8c0a651a9c8",
  )
  let selected = "sha256:0d3208a010e5d667f2b5199abda44aa07bf5f179e477bdae9a8fe9e2411b0e7c"
  fields["evidence_bundle_cid"] = Json::string(selected)
  fields["model_task_contracts"] = Json::array([@json.parse(task)])
  let wire = @canonical.stringify_value(
    @canonical.from_json(fixture, 8192, 64, 65536),
    65536,
    8192,
    64,
  )
  let environment = if graph_rows {
    let graph_wire = runtime_operator_fixture(
      wire.replace(
        old="\"capacity\":{",
        new="\"capacity\":{\"max_graph_construction_edges\":1000,\"max_graph_construction_input_rows\":1000,\"max_graph_construction_nodes\":1000,",
      ),
    )
    guard @json.parse(graph_wire) is Object(graph_fields) &&
      graph_fields.get("evidence_bundle_cid") is Some(String(cid)) else {
      fail("Graph fixture identity")
    }
    @host.admit_local_relation_check_environment(graph_wire, cid, graph=true).unwrap()
  } else if file_source_count > 0 {
    let resources = ["first", "second", "third", "later"][:file_source_count]
    let declared = @rows.generate_row_declaration(
      "effect-input",
      "effect_input",
      "effect_input/0.1",
      resources
      .to_owned()
      .map(resource => {
        resource,
        resource_kind: "record",
        fields: [{ name: "id", value_type: "string", nullable: false, }],
      }),
      {
        max_bytes: 1000000,
        max_nodes: 100000,
        max_depth: 100,
        max_views: 4,
        max_fields: 1,
      },
    ).unwrap()
    guard fields["connector_manifest"] is Object(manifest) &&
      manifest["connectors"] is Array(connectors) &&
      fields["connector_catalogs"] is Array(catalogs) else {
      fail("Expected both installed Effect and Source connectors")
    }
    let entries = connectors.map(value => value.stringify())
    entries.push(declared.manifest_entry)
    manifest["connectors"] = source_policy_members(entries)
    let original_catalogs = catalogs.map(value => value.stringify())
    original_catalogs.push(declared.catalog)
    fields["connector_catalogs"] = source_policy_members(original_catalogs)
    let (schemas, capabilities) = @rows.row_declaration_evidence_members(
      declared,
    )
    fields["contract_registry"] = source_policy_members(declared.contracts)
    fields["source_views"] = source_policy_members(declared.view_bodies)
    fields["schema_snapshots"] = source_policy_members(schemas)
    fields["connector_capabilities"] = source_policy_members(capabilities)
    let source_wire = runtime_operator_fixture(fixture.stringify())
    guard @json.parse(source_wire) is Object(source_fields) &&
      source_fields.get("evidence_bundle_cid") is Some(String(cid)) else {
      fail("File Source fixture identity")
    }
    @host.admit_local_relation_check_environment(source_wire, cid).unwrap()
  } else {
    @host.admit_local_relation_check_environment(wire, selected).unwrap()
  }
  // Graph identity is not key-comparable. Carry the original string key
  // into the same uniqueness assertion, Model key and UPDATE as ordinary rows.
  let first = if graph_rows {
    (
      #|{"id":"input","inputs":{},"steps":[
      #|{"values":{"schema":{"seed_key":{"type":"string","nullable":false}},"rows":[{"seed_key":"a"}]},"as":"seeds"},
      #|{"graph":{"version":"actql-graph-constructor/0.1","nodes":[{"name":"N","from":"seeds","key":["seed_key"],"labels":[{"name":"Person","properties":{"mode":"no_properties"}}]}],"edges":[]},"as":"g"},
      #|{"from":"g","node_rows":true,"as":"nodes"},
      #|{"select":[{"id":"seed_key"}],"as":"items"}],"results":{"rows":{"from":"items","fields":["id"]}}}
    )
  } else if file_source_count > 0 {
    (
      #|{"id":"input","inputs":{"a":{"connector":"effect-input","resource":"first"},"b":{"connector":"effect-input","resource":"second"},"c":{"connector":"effect-input","resource":"third"}},"steps":[
      #|{"from":"a","as":"pairs","join":{"kind":"inner","with":"b","on":[{"left":"id","right":"id"}],"select":{"id":"left.id"}}},
      #|{"from":"pairs","as":"items","join":{"kind":"inner","with":"c","on":[{"left":"id","right":"id"}],"select":{"id":"left.id"}}}],
      #|"results":{"rows":{"from":"items","fields":["id"]}}}
    )
  } else {
    (
      #|{"id":"input","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false}},"rows":[{"id":"a"}]},"as":"items"}],"results":{"rows":{"from":"items","fields":["id"]}}}
    )
  }
  let stages = [first]
  let mut final_model = "input"
  for index in 0..<count {
    let stage = "model_" + index.to_string()
    let authored =
      $|{"id":"\{stage}","inputs":{"rows":{"result":{"stage":"input","result":"rows"}}},"steps":[{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"literal":"original"}}},"as":"assessment"}],"results":{"rows":{"from":"assessment","fields":["id","outcome","value"]}}}
    stages.push(authored)
    final_model = stage
  }
  let (later_input, final_projection) = if file_source_count == 4 {
    (
      (
        #|,"later":{"connector":"effect-input","resource":"later"}
      ),
      (
        #|{"from":"rows","as":"selected","join":{"kind":"inner","with":"later","on":[{"left":"id","right":"id"}],"select":{"id":"left.id"}}}
      ),
    )
  } else {
    (
      "",
      (
        #|{"select":["id"],"as":"selected"}
      ),
    )
  }
  let terminal =
    $|{"id":"save","inputs":{"rows":{"result":{"stage":"\{final_model}","result":"rows"}}\{later_input}},"steps":[\{final_projection}],"results":{"out":{"from":"selected","fields":["id"]}},"effects":{"save":{"update":{"from":{"result":"out"},"id":"id","set":{"Name":{"field":"id"}},"mapping":"mapping:crm.account.v1","target":"connector://crm/account"}}}}
  if kind == @local.Effect {
    stages.push(terminal)
  }
  let units = stages.join(",")
  let published = if kind == @local.Effect {
    ("save", "out")
  } else {
    (final_model, "rows")
  }
  let input =
    $|{"kind":"program","input":{"id":"native-effect-model-demand","stages":[\{units}],"results":{"published":{"from":{"stage":"\{published.0}","result":"\{published.1}"}}},"version":"actql/0.1"},"parameters":null}
  (environment, input)
}

///|
fn native_file_effect_model_demand_fixture(
  count : Int32,
  graph_rows~ : Bool = false,
  file_source_count~ : Int32 = 0,
) -> (NativeLocalEffectCompilation, Ref[Int32]) raise {
  let (environment, input) = file_model_program(
    count,
    @local.Effect,
    graph_rows~,
    file_source_count~,
  )
  let intent = @host.prepare_client_submitted_intent(input, 65536, 65536, 64).unwrap()
  let standard = @host.client_standard_effect_computation_limits()
  let checking = standard.program.checking
  // These bounds admit the test's authored Programs. The File demand and
  // finite resource checks below use their original limits.
  let limits = {
    ..standard,
    program: {
      ..standard.program,
      checking: {
        input: {
          max_stages: 132,
          source: { ..checking.input.source, max_nodes: 65536, },
          tree: { ..checking.input.tree, max_nodes: 65536, },
        },
        compilation: {
          ..checking.compilation,
          structure: { ..checking.compilation.structure, stages: 132, },
        },
      },
    },
  }
  let preparation = prepare_native_client_submitted_program(
    intent,
    environment,
    None,
    [],
    limits,
  ).unwrap()
  guard preparation.preparation is EffectComputation(prepared) else {
    fail("File Effect original compilation")
  }
  let occurrences = @host.prepared_client_effect_infer_occurrences(prepared).unwrap()
  assert_eq(occurrences.length(), count)
  let profile = @environment.install_model_mock_profile(
    @host.client_local_model_task_limits(),
  ).unwrap()
  let calls = Ref(0)
  let provider = @model.install_model_provider("models/fixture", _ => {
    calls.val += 1
    Err(Refusal)
  }).unwrap()
  let models = occurrences.map(occurrence => {
    let graph = file_effect_model_demand_plan(occurrence)
    {
      graph,
      provider: MockModel(profile, provider),
      _retained_limits: @infer.prepared_composed_bounds(occurrence, graph).unwrap(),
    }
  })
  let values = file_effect_model_demand_values()
  let result = compile_native_local_effect(
    preparation,
    before_body=(_, _, _, _) => true,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "file-effect-model-demand",
    "same-original",
    "2026-11-05T00:00:00.000Z",
    "2099-01-01T00:00:00.000Z",
    infers=models.map(model => model.graph),
    models~,
    writers=NoEffectWriters,
    values=Some(values),
  )
  (result.unwrap(), calls)
}

///|
fn file_effect_model_demand_plan(
  occurrence : @host.ClientInferOccurrence,
) -> @host.ClientInferPlanGraph {
  let execution =
    #|{"backoff_contract_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","default_publication":"outcomes","max_attempts_per_slot":2,"max_total_attempts":4,"max_total_cost_units":0,"max_total_duration_ms":1000,"max_total_token_reservation":128,"max_total_wire_bytes":2048,"media_input_contracts":{},"model_task_contract_cid":"sha256:cfb4c49389dd5ecbcd97d4b60276549dcf6fd2ce62584707b5c661d94dce4560","retry_classification_contract_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","self_cid":"sha256:564c77f8cde8da49fda0b61b072ddce8ee598116eada536c71d27457f1b478da","version":"actql-model-execution-contract/0.1"}
  let contract = @host.read_client_infer_occurrence_model_execution(
    occurrence,
    @utf8.encode(execution),
    "sha256:564c77f8cde8da49fda0b61b072ddce8ee598116eada536c71d27457f1b478da",
    { max_bytes: 10000, max_nodes: 1000, max_depth: 30, max_members: 1000, },
    100000,
  ).unwrap()
  @host.issue_installed_client_composed_infer_plan_graph(
    occurrence,
    contract,
    @host.client_standard_values_sequence_limits(),
    1000000,
    100000,
    100,
  ).unwrap()
}

///|
test "File Effect Result edges retain the checked Model owners of the whole producer Unit" {
  let (environment, input) = file_model_program(1, @local.Effect)
  for projected in [false, true] {
    let envelope = @json.parse(input)
    guard envelope is Object(intent) &&
      intent["input"] is Object(program) &&
      program["stages"] is Array([_, Object(model), Object(save)]) else {
      fail("Expected the original File Effect fixture")
    }
    let steps = [
      (
        #|{"assert_rows":{"unique_by":["id"]},"as":"unique"}
      ),
      (
        #|{"from":"unique","infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"literal":"original"}}},"as":"first"}
      ),
      (
        #|{"from":"unique","infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"literal":"second"}}},"as":"second"}
      ),
    ]
    if projected {
      steps.push(
        (
          #|{"from":"first","select":["id","outcome","value"],"as":"first_rows"}
        ),
      )
      steps.push(
        (
          #|{"from":"second","select":["id","outcome","value"],"as":"second_rows"}
        ),
      )
    }
    model["steps"] = @json.parse("[" + steps.join(",") + "]")
    let first = if projected { "first_rows" } else { "first" }
    let second = if projected { "second_rows" } else { "second" }
    model["results"] = @json.parse(
      (
        $|{"rows":{"from":"\{first}","fields":["id","outcome","value"]},"other":{"from":"\{second}","fields":["id","outcome","value"]}}
      ),
    )
    save["inputs"] = @json.parse(
      (
        #|{"rows":{"result":{"stage":"model_0","result":"rows"}},"other":{"result":{"stage":"model_0","result":"other"}}}
      ),
    )
    save["steps"] = @json.parse(
      (
        #|[{"from":"rows","as":"selected","join":{"kind":"inner","with":"other","on":[{"left":"id","right":"id"}],"select":{"id":"left.id"}}}]
      ),
    )
    let submitted = @host.prepare_client_submitted_intent(
      envelope.stringify(),
      65536,
      65536,
      64,
    ).unwrap()
    let preparation = prepare_native_client_submitted_program(
      submitted,
      environment,
      None,
      [],
      @host.client_standard_effect_computation_limits(),
    ).unwrap()
    guard preparation.preparation is EffectComputation(prepared) &&
      @host.prepared_client_effect_infer_occurrences(prepared)
      is Some([first, second]) else {
      fail("Expected both original Model occurrences")
    }
    let graph = @strategy.checked_effect_computation_graph(
      @host.prepared_client_effect_computation_graph(prepared),
    )
    let plans = [
      file_effect_model_demand_plan(first),
      file_effect_model_demand_plan(second),
    ]
    let owners = native_effect_model_owners(graph, plans).unwrap()
    let (first_task, unit, _) = @host.client_infer_occurrence_coordinates(first)
    let (second_task, second_unit, _) = @host.client_infer_occurrence_coordinates(
      second,
    )
    assert_eq(unit, second_unit)
    assert_not_eq(first_task, second_task)
    assert_eq(owners.tasks[first_task], Some(0))
    assert_eq(owners.tasks[second_task], Some(1))
    assert_eq(owners.first_in_unit[0], -1)
    assert_eq(owners.first_in_unit[unit], 0)
    assert_eq(owners.next_in_unit[0], 1)
    assert_eq(owners.next_in_unit[1], -1)
    assert_true(native_effect_model_owners(graph, [plans[0], plans[0]]) is None)
    let (offsets, edges) = native_task_result_input_edges(graph, _ => true).unwrap()
    let mut imports = 0
    let seen = @set.Set([])
    let results = @set.Set([])
    for index in edges {
      if index < 0 {
        continue
      }
      let edge = @strategy.graph_data_at(graph, index).unwrap()
      let producer = @strategy.data_edge_producer(edge)
      if @strategy.graph_task_unit_index(graph, producer) != Some(unit) {
        continue
      }
      let consumer = @strategy.data_edge_consumer(edge)
      let input = @strategy.data_edge_input(edge)
      assert_eq(edges[offsets[consumer] + input], index)
      assert_false(seen.contains((consumer, input)))
      seen.insert((consumer, input))
      let (interface, port) = @strategy_view.graph_result_input_binding(
          graph, index,
        )
        .unwrap()
        .unwrap()
      let original = @strategy_view.checked_unit_result_port(
        graph,
        unit,
        interface.result_name,
      ).unwrap()
      assert_true(physical_equal(port, original))
      results.insert(interface.result_name)
      if projected {
        assert_true(owners.tasks[producer] is None)
      }
      imports += 1
    }
    assert_eq(imports, 2)
    assert_true(results.contains("rows") && results.contains("other"))
  }
}

///|
fn file_effect_model_demand_values() -> @local.ClientLocalValuesInstallationData {
  let assets = @host.client_local_product_assets()
  let contracts = @local.prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  {
    _observed_registry_body: assets.registry,
    installed_contracts: contracts,
    values_body: assets.values,
    fragment_body: Some(assets.fragment),
    ordered_body: assets.ordered,
    values_max_rows: None,
    max_work: None,
    result_policy_cid: "sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563",
    result_policy_wire: assets.result_policy,
  }
}

///|
test "Whole Model predecessor quote follows checked Tasks across mixed Unit partitions" {
  let (environment, first) = file_model_program(1, @local.Pure)
  for projected in [false, true] {
    let envelope = @json.parse(first)
    guard envelope is Object(intent) &&
      intent["input"] is Object(program) &&
      program["stages"] is Array(stages) else {
      fail("Expected the original checked Model fixture")
    }
    let projection = if projected {
      (
        #|{"from":"original","select":["id","outcome","value"],"as":"selected"},
      )
    } else {
      ""
    }
    let source = if projected { "selected" } else { "original" }
    let second =
      $|{"id":"model_second","inputs":{"original":{"result":{"stage":"model_0","result":"rows"}}},"steps":[\{projection}{"from":"\{source}","infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"literal":"second"}}},"as":"next"}],"results":{"rows":{"from":"next","fields":["id","outcome","value"]}}}
    stages.push(@json.parse(second))
    program["results"] = @json.parse(
      (
        #|{"published":{"from":{"stage":"model_second","result":"rows"}}}
      ),
    )
    let submitted = @host.prepare_client_submitted_intent(
      envelope.stringify(),
      65536,
      65536,
      64,
    ).unwrap()
    let prepared = prepare_native_client_submitted_program(
      submitted,
      environment,
      None,
      [],
      @host.client_standard_effect_computation_limits(),
    ).unwrap()
    guard prepared.preparation is Computation(original) &&
      @host.prepared_client_composed_infer_occurrences(original)
      is Some([first, second]) else {
      fail("Expected the two checked Model occurrences")
    }
    let graph = @host.prepared_client_graph(original)
    let (first_task, _, _) = @host.client_infer_occurrence_coordinates(first)
    let (second_task, _, _) = @host.client_infer_occurrence_coordinates(second)
    assert_false(@strategy_view.graph_task_covers_unit(graph, first_task))
    assert_eq(
      @strategy_view.graph_task_covers_unit(graph, second_task),
      !projected,
    )
    let receivers = FixedArray::make(@strategy.graph_task_count(graph), None)
    receivers[first_task] = Some(0)
    receivers[second_task] = Some(1)
    let mut previous = -1
    let mut ordered = true
    for index in 0..<@strategy.graph_data_count(graph) {
      let consumer = @strategy.data_edge_consumer(
        @strategy.graph_data_at(graph, index).unwrap(),
      )
      ordered = ordered && previous <= consumer
      previous = consumer
    }
    if !projected {
      assert_false(ordered)
    }
    assert_eq(retain_native_model_predecessor_units(graph, receivers), Some(2L))
    assert_eq(receivers[first_task], Some(0))
    assert_eq(receivers[second_task], Some(1))
  }
}

///|
#cfg(target="js")
test "File Effect planning uses admitted capabilities and only the original Model and Graph providers" {
  let (parent, _, _) = product_staging_test_roots()
  let limits = @local.client_local_preparation_initial_limits(
    @local.client_local_resource_policy(),
  ).unwrap()
  let request_limits = {
    ..limits,
    retained_bytes: 32L * 1048576L,
    execution_bytes: 32L * 1048576L,
  }
  exercise_initial_recovery_open(
    parent + "/sdk-installation",
    parent,
    @node_filesystem.node_local_filesystem(),
    @local_journal.open_host_journal,
    (opened, capture, _, _) => {
      assert_true(opened is Ok(None))
      let capture = capture.unwrap()
      let values = file_effect_model_demand_values()
      let contracts = values.installed_contracts
      let values_only = { ..values, fragment_body: None, ordered_body: None, }
      let base = @execution.execution_capacity(1048576L, 1048576L).unwrap()
      let extent = @local.prepare_installed_effect_operation_extent(
        "fixture.update", base, 0L, false,
      ).unwrap()
      for (count, graph_rows) in [(0, false), (1, false), (1, true)] {
        let (original, sends) = native_file_effect_model_demand_fixture(
          count,
          graph_rows~,
        )
        let works = []
        let clock = () => "2026-11-05T00:00:00.000Z"
        original
        .prepare_mock_effect_model_works(
          capture, works, "fixture-caller", "fixture-store", clock,
        )
        .unwrap()
        let model = original.prepare_effect_model_plan(works)
        assert_eq(model.demand is Some(_), count > 0)
        if count > 0 {
          assert_eq(
            (model.provider_factory)(base).length(),
            if graph_rows {
              2
            } else {
              1
            },
          )
          let refused = Ok(original.prepare_effect_model_plan([])) catch {
            issue => Err(issue)
          }
          assert_true(
            refused is Err(NativeLocalFileEffectPlanIssue::ModelUnavailable),
          )
        }
        let inputs : NativeFileEffectPlanInputs = {
          sources: [],
          protocols: None,
          transfer_bytes: [],
          execution_bytes: [],
        }
        let operation = @local.prepare_installed_effect_operation_demand(
          original.materials.prepared,
          count + 1,
          "save",
          [extent],
          [extent],
        ).unwrap()
        let admitted = original.file_effect_plan_bodies(
          contracts,
          Some(values),
          inputs,
        )
        let plan = original.prepare_checked_file_effect_plan(
          inputs,
          contracts,
          admitted,
          [operation],
          model.demand,
          None,
          model.provider_factory,
        )
        assert_true(
          @local.prepared_installed_effect_source_occurrences(
            plan,
            original.materials.prepared,
            original.request,
          )
          is Ok(None),
        )
        assert_eq(
          original.file_effect_plan_bodies(contracts, Some(values_only), inputs),
          (values.values_body, None, None),
        )
        let missing = Ok(
          original.file_effect_plan_bodies(contracts, None, inputs),
        ) catch {
          issue => Err(issue)
        }
        assert_true(
          missing is Err(NativeLocalFileEffectPlanIssue::Managed(Unsupported)),
        )
        let request = capture.original_resources.unwrap().host.prepare_local_request_scope(
          (),
        )
        defer request.close().unwrap()
        let execution = request
          .acquire_nonmodel(
            request_limits.retained_bytes + request_limits.execution_bytes,
            request_limits,
            grow_in_process_window=false,
          )
          .unwrap()
        let (arena, _) = request.original_execution().unwrap()
        request.enter().unwrap()
        defer request.leave().unwrap()
        let ledger = arena
          .borrow_domain_retained_execution_ledger(execution)
          .unwrap()
        let baseline = @resources.ledger_usage(ledger)
        let work = NativeLocalFileEffectWork::new(
          original,
          original.materials.prepared,
          plan,
          [],
          NativeLocalFileRun::new().model_listing_origins(None),
        )
        let evidence_bytes = 4096L
        let evidence = reserve_file_effect_evidence_on_ledger(
          ledger,
          evidence_bytes,
          held => work.acquisition.source_evidence_prefix = Some(held),
        )
        let funded = @resources.ledger_usage(ledger)
        let peak = Int64::max(
          baseline.peak_retention_bytes,
          baseline.held_bytes +
          baseline.reserved_retention_bytes +
          evidence_bytes,
        )
        assert_eq(funded.live_reservations, baseline.live_reservations + 1)
        assert_eq(funded.peak_retention_bytes, peak)
        let returns = Ref(0)
        let evidence_live_at_return = Ref(true)
        work.acquisition.site_returns.push(() => {
          returns.val += 1
          evidence_live_at_return.val = evidence_live_at_return.val &&
            @resources.capacity_reservation_matches(
              ledger,
              evidence.capacity,
              evidence_bytes,
              evidence_bytes,
            )
          returns.val == 2
        })
        assert_false(
          work.close_request(None, works, arena~, execution~).unwrap(),
        )
        assert_eq(returns.val, 1)
        assert_true(
          work.owned_source_evidence() is Some(held) &&
          physical_equal(held, evidence),
        )
        assert_eq(@resources.ledger_usage(ledger), funded)
        assert_true(
          work.close_request(None, works, arena~, execution~).unwrap(),
        )
        assert_true(
          work.close_request(None, works, arena~, execution~).unwrap(),
        )
        assert_true(evidence_live_at_return.val)
        assert_eq(returns.val, 2)
        assert_true(work.owned_source_evidence() is None)
        assert_eq(@resources.ledger_usage(ledger), {
          ..baseline,
          peak_retention_bytes: peak,
        })
        assert_eq(sends.val, 0)
      }
    },
    request_preparation=request_limits,
  )
}

///|
test "File Effect quotes checked Result imports without external acquisitions" {
  let wire : @execution.RowWireLimits = {
    max_columns: 100,
    max_order_work: 10000,
    max_bytes: 16384,
    max_nodes: 1024,
    max_depth: 20,
  }
  let quotes = []
  for count in [1, 3] {
    let (environment, input) = file_model_program(count, @local.Effect)
    let intent = @host.prepare_client_submitted_intent(input, 65536, 65536, 64).unwrap()
    let original = prepare_native_client_submitted_program(
      intent,
      environment,
      None,
      [],
      @host.client_standard_effect_computation_limits(),
    ).unwrap()
    guard original.preparation is EffectComputation(prepared) else {
      fail("checked File Effect")
    }
    let sources = @host.select_client_effect_direct_acquisition_occurrences(
      prepared, 10000,
    ).unwrap()
    assert_eq(@host.client_direct_acquisition_occurrence_count(sources), 0)
    let (initial, maximum) = native_local_effect_import_construction(
      prepared,
      wire,
      @strategy.checked_effect_result_units(
        @host.prepared_client_effect_computation_graph(prepared),
        65536,
        64,
      ).unwrap(),
    )
    let retained = @execution.execution_capacity_retained_bytes(initial)
    let executing = @execution.execution_capacity_execution_bytes(initial)
    assert_true(retained > 0L)
    assert_true(executing >= retained)
    assert_true(
      @execution.execution_capacity_retained_bytes(maximum) > retained,
    )
    assert_true(
      @execution.execution_capacity_execution_bytes(maximum) > executing,
    )
    quotes.push((retained, executing))
  }
  assert_true(quotes[1].0 > quotes[0].0)
  assert_true(quotes[1].1 > quotes[0].1)
}

///|
test "File Effect keeps its target page and quotes the original Result wire" {
  let (plain, _) = native_file_effect_model_demand_fixture(0)
  let (modeled, sends) = native_file_effect_model_demand_fixture(1)
  let page = local_project_mock_file_limits().page
  let file_wire = plain.file_effect_capture_wire()
  let model_wire = modeled.file_effect_capture_wire()
  let original = modeled._retained_models[0]._retained_limits.identity.wire
  assert_true(physical_equal(original, model_wire))
  assert_eq(
    (file_wire.max_bytes, file_wire.max_nodes, file_wire.max_depth),
    (1048576, 4096, 32),
  )
  assert_eq(
    (model_wire.max_bytes, model_wire.max_nodes, model_wire.max_depth),
    (500000, 20000, 100),
  )

  // The same target allocation stays in both recipes. The Result row and
  // the canonical request built beside the target observation are different.
  let target = @execution.execution_capacity(11L, 17L).unwrap()
  let quote = (wire : @execution.RowWireLimits) => {
    let request = native_file_effect_request_bytes(
      wire,
      page.max_bytes,
      "fixture-binding",
      "fixture-mapping",
    ).unwrap()
    let recipe = native_file_effect_recipe_capacities(
      wire,
      page.max_bytes,
      request,
      target,
    ).unwrap()
    assert_true(physical_equal(recipe[3], target))
    let (_, imports) = native_local_effect_import_construction(
      modeled.materials.prepared,
      wire,
      @strategy.checked_effect_result_units(
        @host.prepared_client_effect_computation_graph(
          modeled.materials.prepared,
        ),
        65536,
        64,
      ).unwrap(),
    )
    (
      request,
      @execution.execution_capacity_execution_bytes(recipe[1]),
      @execution.execution_capacity_execution_bytes(imports),
    )
  }
  let (file_request, file_row, file_imports) = quote(file_wire)
  let (model_request, model_row, model_imports) = quote(model_wire)
  assert_eq(file_request - model_request, 1097152)
  assert_true(file_row != model_row)
  assert_true(file_imports != model_imports)

  // The byte and nesting limits are independent. Substitution in either
  // direction changes whether the original bounded writers accept a value.
  let mut nested : Json = Json::null()
  for _ in 0..<33 {
    nested = Json::array([nested])
  }
  let deep = @canonical.from_json(nested, 100, 100, 100)
  let wide = @canonical.from_json(
    Json::string("a".repeat(499999)),
    1,
    1,
    500001,
  )
  let encode = (
    value : @canonical.CanonicalValue,
    wire : @execution.RowWireLimits,
  ) => {
    Ok(
      @canonical.stringify_value(
        value,
        wire.max_bytes,
        wire.max_nodes,
        wire.max_depth,
      ),
    ) catch {
      issue => Err(issue)
    }
  }
  assert_true(encode(deep, model_wire) is Ok(_))
  assert_true(encode(deep, file_wire) is Err(@encode.OutputLimit))
  assert_eq(encode(wide, file_wire).unwrap().length(), 500001)
  assert_true(encode(wide, model_wire) is Err(@encode.OutputLimit))
  assert_eq(sends.val, 0)
}

///|
test "Each File Effect Model claims its own Read with a later Source excluded" {
  for file_source_count in [3, 4] {
    let (original, calls) = native_file_effect_model_demand_fixture(
      2,
      file_source_count~,
    )
    let compiled = original.model_compiled.unwrap()
    let models = original._retained_models
    let graphs = @host.client_compiled_run_infers(compiled)
    assert_eq(
      @host.client_effect_direct_acquisition_count(
        original.materials.prepared,
        @host.client_standard_effect_computation_limits().effects.max_work,
      ).unwrap(),
      file_source_count,
    )
    let controls = model_effect_read_controls(3).unwrap()
    let extents = models.mapi((index, model) => {
      let slots = @host.client_infer_required_direct_source_slots(
        model.graph.occurrence,
      ).unwrap()
      assert_eq(slots, [0, 1, 2])
      let limits = model._retained_limits
      let expected = (
        limits.mapping.logical.max_live_value_bytes + controls,
        limits.identity.wire.max_bytes.to_int64() + controls,
      )
      let component = original
        .prepare_file_model_component(
          compiled,
          model,
          include_suffix=index == 0,
        )
        .unwrap()
      assert_eq(@local.installed_effect_model_read_window(component), [
        expected.0,
        expected.1,
      ])
      expected
    })
    assert_eq(extents.length(), 2)
    let complete = @local.installed_effect_model_read_window(
      original.prepare_file_model_demand().unwrap(),
    )
    assert_eq(complete, [
      extents[0].0 + extents[1].0,
      extents[0].1 + extents[1].1,
    ])
    let ledger = @resources.create_ledger({
      planning_work: 10,
      attempts: 1,
      holdings: 1,
      transfer_bytes: 0L,
      retained_bytes: 3L + complete[0],
      execution_bytes: 2L + complete[1],
    }).unwrap()
    let bootstrap = @resources.reserve_capacity(ledger, 3L, 2L).unwrap()
    let identity = @resources.begin_original_ledger_inventory(
      ledger, bootstrap, 8, 1, 0,
    ).unwrap()
    let scopes = @host.bind_client_effect_model_read_scopes(
      original.allowed.compilation,
      compiled,
      original.definition,
      ledger,
      identity,
      extents.map(extent => extent.0),
      extents.map(extent => extent.1),
    ).unwrap()
    assert_eq(scopes.length(), 2)
    for index, scope in scopes {
      let (retained, execution) = extents[index]
      let (read, _) = @host.prepare_claimed_client_model_read(
        scope,
        compiled,
        original.definition,
        graphs[index],
        retained,
        execution,
        _ => (),
      ).unwrap()
      @host.settle_client_model_read(read, true).unwrap()
    }
    for index, scope in scopes {
      assert_eq(
        @host.finish_client_model_read_scope(
          scope,
          compiled,
          original.definition,
          graphs[index],
          true,
        ).unwrap(),
        index == scopes.length() - 1,
      )
    }
    let returned = @resources.ledger_usage(ledger)
    assert_eq(
      (
        returned.live_reservations,
        returned.reserved_retention_bytes,
        returned.reserved_execution_bytes,
      ),
      (0, 0L, 0L),
    )
    assert_eq(calls.val, 0)
  }
}

///|
#cfg(target="native")
test "Native File Effect funds 128 and 129 original Model reads within the same finite Ledger" {
  for count in [128, 129] {
    let (original, calls) = native_file_effect_model_demand_fixture(count)
    let compiled = original.model_compiled.unwrap()
    let graphs = @host.client_compiled_run_infers(compiled)
    assert_eq(graphs.length(), count)
    let components = original._retained_models.mapi((index, model) => {
      assert_true(physical_equal(model.graph, graphs[index]))
      original
      .prepare_file_model_component(compiled, model, include_suffix=index == 0)
      .unwrap()
    })
    let demand = original.prepare_file_model_demand().unwrap()
    if count == 129 {
      assert_true(
        @local.prepare_installed_effect_models_demand(
          components[:128].to_owned(),
        )
        is Err(ForeignOriginal),
      )
      let reordered = components.copy()
      reordered.swap(0, count - 1)
      assert_true(
        @local.prepare_installed_effect_models_demand(reordered)
        is Err(ForeignOriginal),
      )
    }
    let windows = components.map(@local.installed_effect_model_read_window)
    let retained = windows.map(window => window[0])
    let execution = windows.map(window => window[1])
    let complete = @local.installed_effect_model_read_window(demand)
    assert_eq(complete, [
      retained.fold(init=0L, (total, bytes) => total + bytes),
      execution.fold(init=0L, (total, bytes) => total + bytes),
    ])
    // The first Read reserves the complete original group beside its live
    // census. Exercise the exact finite boundary on the shared Ledger.
    for shortage in [1L, 0L] {
      let ledger = @resources.create_ledger({
        planning_work: 10,
        attempts: 1,
        holdings: 1,
        transfer_bytes: 0L,
        retained_bytes: 3L + complete[0] - shortage,
        execution_bytes: 2L + complete[1],
      }).unwrap()
      let bootstrap = @resources.reserve_capacity(ledger, 3L, 2L).unwrap()
      let identity = @resources.begin_original_ledger_inventory(
        ledger, bootstrap, 8, 1, 0,
      ).unwrap()
      let scopes = @host.bind_client_effect_model_read_scopes(
        original.allowed.compilation,
        compiled,
        original.definition,
        ledger,
        identity,
        retained,
        execution,
      ).unwrap()
      assert_eq(scopes.length(), count)
      for index, scope in scopes {
        let read = @host.prepare_client_model_read(
          scope,
          retained[index],
          execution[index],
        )
        if shortage == 0L {
          @host.settle_client_model_read(read.unwrap(), true).unwrap()
        } else {
          assert_true(
            read
            is Err(Resource(@resources.Resource(@resources.RetentionLimit))),
          )
          break
        }
      }
      for index, scope in scopes {
        assert_eq(
          @host.finish_client_model_read_scope(
            scope,
            compiled,
            original.definition,
            graphs[index],
            true,
          ).unwrap(),
          index == count - 1,
        )
      }
      let returned = @resources.ledger_usage(ledger)
      assert_eq(
        (
          returned.live_reservations,
          returned.reserved_retention_bytes,
          returned.reserved_execution_bytes,
          returned.held_bytes,
          returned.attempts,
        ),
        (0, 0L, 0L, 0L, 0),
      )
    }
    assert_eq(calls.val, 0)
  }
}

///|
test "Effect resume selects the full compilation and refuses equal occurrences of another Program owner" {
  for count in [1, 2, 3] {
    let (original, calls) = native_file_effect_model_demand_fixture(count)
    let (other, other_calls) = native_file_effect_model_demand_fixture(count)
    let compiled = original.model_compiled.unwrap()
    let foreign = other.model_compiled.unwrap()
    assert_true(effect_model_resume_inputs_match(original.materials, compiled))
    assert_true(effect_model_resume_inputs_match(other.materials, foreign))
    assert_false(effect_model_resume_inputs_match(original.materials, foreign))
    assert_false(effect_model_resume_inputs_match(other.materials, compiled))
    let models = @host.client_compiled_run_infers(compiled)
    assert_eq(models.length(), count)
    for index, graph in models {
      let task = @host.client_infer_occurrence_coordinates(graph.occurrence).0.to_int64()
      let barrier = @host.client_infer_plan_graph_barrier_cid(graph)
      let previous = model_predecessor_barriers(compiled, task, barrier).unwrap()
      assert_eq(previous.length(), index)
      assert_true(model_predecessor_barriers(compiled, task, "") is None)
      for earlier in 0..<index {
        let prior = models[earlier]
        let key = @host.client_infer_occurrence_coordinates(prior.occurrence).0.to_int64()
        assert_eq(
          previous.get(key),
          Some(@host.client_infer_plan_graph_barrier_cid(prior)),
        )
      }
      assert_true(physical_equal(graph, original._retained_models[index].graph))
      assert_false(physical_equal(graph, other._retained_models[index].graph))
    }
    assert_eq(calls.val, 0)
    assert_eq(other_calls.val, 0)
  }
}

///|
test "Graph rows feeding an Effect Model retain the same resume inventory as ordinary rows" {
  for graph_rows in [false, true] {
    let (first, calls) = native_file_effect_model_demand_fixture(1, graph_rows~)
    let compiled = first.model_compiled.unwrap()
    assert_eq(
      @host.prepared_client_uses_graph_carrier(compiled.owner) ||
      @host.prepared_client_has_graph_task_output(compiled.owner),
      graph_rows,
    )
    assert_true(effect_model_resume_inputs_match(first.materials, compiled))
    assert_eq(calls.val, 0)
  }
}

///|
#cfg(target="js")
test "File Effect completed observations use the receiving Model row bound" {
  let (parent, _, _) = product_staging_test_roots()
  exercise_initial_recovery_open(
    parent + "/sdk-installation",
    parent,
    @node_filesystem.node_local_filesystem(),
    @local_journal.open_host_journal,
    (opened, capture, _, _) => {
      assert_true(opened is Ok(None))
      let (original, sends) = native_file_effect_model_demand_fixture(2)
      let models = original._retained_models
      assert_eq(models.length(), 2)
      let bounded = models.mapi((index, model) => {
        ..model,
        _retained_limits: { ..model._retained_limits, output_rows: index + 1, },
      })
      let original = { ..original, _retained_models: bounded, }
      let works = []
      original
      .prepare_mock_effect_model_works(
        capture.unwrap(),
        works,
        "fixture-caller",
        "fixture-store",
        () => "2026-11-05T00:00:00.000Z",
      )
      .unwrap()
      assert_eq(works.length(), 2)
      let first = works[0]
      let later = works[1]
      assert_true(first.completed_observation_rows_fit(1))
      assert_false(first.completed_observation_rows_fit(2))
      assert_true(later.completed_observation_rows_fit(2))
      assert_false(later.completed_observation_rows_fit(3))
      assert_true(first.close().unwrap())
      assert_true(later.close().unwrap())
      assert_eq(sends.val, 0)
    },
  )
}

///|
#cfg(target="js")
test "File Effect and its Result receiver use one producer and return both aliases" {
  let (directory, _, _) = product_staging_test_roots()
  let policy = @local.client_local_resource_policy()
  let limits = @local.client_local_preparation_initial_limits(policy).unwrap()
  exercise_initial_recovery_open(
    directory + "/sdk-installation",
    directory,
    @node_filesystem.node_local_filesystem(),
    @local_journal.open_host_journal,
    (opened, capture, _, _) => {
      assert_true(opened is Ok(None))
      let resources = capture.unwrap().original_resources.unwrap()
      let (environment, input) = file_model_program(0, @local.Effect)
      let document = @json.parse(input)
      guard document is Object(envelope) &&
        envelope["input"] is Object(program) &&
        program["stages"] is Array(stages) &&
        program["results"] is Object(results) else {
        fail("expected the original File Effect")
      }
      // Publish the independent sibling before the terminal Effect. Appending
      // it after the Effect would implicitly require that Effect's success.
      let effect_stage = stages.length()
      stages.insert(
        effect_stage - 1,
        @json.parse(
          (
            #|{"id":"public_note","inputs":{"rows":{"result":{"stage":"input","result":"rows"}}},"from":"rows","steps":[{"select":["id"],"as":"selected"}],"results":{"note":{"from":"selected","fields":["id"]}}}
          ),
        ),
      )
      results["note"] = @json.parse(
        (
          #|{"from":{"stage":"public_note","result":"note"}}
        ),
      )
      let intent = @host.prepare_client_submitted_intent(
        document.stringify(),
        65536,
        8192,
        64,
      ).unwrap()
      let publication = @source_publication.prepare_published_query_environment(
        environment,
        "{\"environmentCid\":\"" +
        @checked.checking_environment_cid(environment) +
        "\",\"aliases\":[]}",
      ).unwrap()
      let values = file_effect_model_demand_values()
      for effect_first in [true, false] {
        let request = resources.host.prepare_local_request_scope(intent)
        defer ignore(request.close())
        let (_, initial) = request
          .acquire(limits.retained_bytes + limits.execution_bytes, limits, {
            bootstrap_retained: 1048576L,
            bootstrap_execution: 1048576L,
          })
          .unwrap()
        let (arena, execution) = request.original_execution().unwrap()
        request.enter().unwrap()
        let mut request_entered = true
        defer (if request_entered { ignore(request.leave()) })
        let parent = @local.begin_backed_request_preparation(
          initial, intent, policy,
        ).unwrap()
        let (submitted, body) = prepare_native_client_submitted_request(
          parent, intent, environment, publication,
        ).unwrap()
        guard body is Effect(body) else { fail("expected Effect body") }
        let original = compile_native_local_effect(
          submitted,
          "sha256:" + "a".repeat(64),
          "sha256:" + "b".repeat(64),
          "file-effect-shared-result",
          if effect_first {
            "effect-first"
          } else {
            "result-first"
          },
          "2026-11-05T00:00:00.000Z",
          "2099-01-01T00:00:00.000Z",
          before_body=(_, _, _, _) => true,
          writers=NoEffectWriters,
          values=Some(values),
        ).unwrap()
        assert_true(original.result_units.requires_public_result_evidence(0))
        assert_true(
          original.result_units.shares_effect_and_public_result_evidence(0),
        )
        let prepared = original.materials.prepared
        let extent = @local.prepare_installed_effect_operation_extent(
          "fixture.update",
          @execution.execution_capacity(1048576L, 1048576L).unwrap(),
          0L,
          false,
        ).unwrap()
        let operation = @local.prepare_installed_effect_operation_demand(
          prepared,
          effect_stage,
          "save",
          [extent],
          [extent],
        ).unwrap()
        let source : NativeFileEffectPlanInputs = {
          sources: [],
          protocols: None,
          transfer_bytes: [],
          execution_bytes: [],
        }
        let plan = original.prepare_checked_file_effect_plan(
          source,
          values.installed_contracts,
          original.file_effect_plan_bodies(
            values.installed_contracts,
            Some(values),
            source,
          ),
          [operation],
          None,
          None,
          _ => [],
        )
        let run = original
          .adopt_file_plan(parent, intent, body, plan, () => (), _ => ())
          .unwrap()
        let (host, captured, _) = @local.open_installed_effect_managed_host(
            run,
            original.bound,
            [],
          )
          .unwrap()
          .unwrap()
        let work = NativeLocalFileEffectWork::new(
          original,
          prepared,
          plan,
          [],
          NativeLocalFileRun::new().model_listing_origins(None),
        )
        work.effect_host = Some(host)
        work.effect_capture = Some(captured)
        let dag = @strategy.captured_effect_run_dag(captured)
        let ledger = @strategy.captured_dag_ledger(dag)
        let receiver_current = Ref(true)
        let receive = work
          .retain_task_result_inputs(run, captured, () => receiver_current.val)
          .unwrap()
        let matches = Ref(false)
        let callback_failure : Ref[Error?] = Ref(None)
        let tasks = @local.open_retained_effect_local_tasks_guarded(
          host,
          captured,
          256,
          100000,
          () => true,
          receive_input=(_, _, _, _) => Err(UnsupportedGraph),
          prepare_task=Some((task, selected) => {
            let inputs = work.result_inputs.unwrap()
            if !inputs.receives(task) {
              return receive(task, selected)
            }
            let check = fn() raise {
              let retained = @resources.ledger_usage(ledger)
              let previous_table = work.model_producers
              receiver_current.val = false
              assert_true(receive(task, selected) is Err(Fenced))
              receiver_current.val = true
              assert_true(physical_equal(work.model_producers, previous_table))
              assert_eq(@resources.ledger_usage(ledger), retained)
              let effect_pin = if effect_first {
                Some(
                  work.retain_effect_unit_producer(run, captured, 0, _ => ()),
                )
              } else {
                None
              }
              receive(task, selected).unwrap()
              let table = work.model_producers.unwrap()
              assert_true(
                physical_equal(inputs.model_producers.unwrap(), table),
              )
              assert_true(inputs.units.is_empty())
              let receiver_pin = table[0].unwrap()
              let before = @resources.ledger_usage(ledger)
              let actual = work.retain_effect_unit_producer(run, captured, 0, _ => {
                ()
              })
              assert_true(physical_equal(receiver_pin, actual))
              if effect_pin is Some(first) {
                assert_true(physical_equal(first, actual))
              }
              assert_eq(@resources.ledger_usage(ledger), before)
              // A receiver bound of one accepts the sole Result entry, but
              // cannot cover that entry and the completed producer Task.
              for cached in [None, Some(actual)] {
                assert_true(
                  retain_native_whole_model_producer(cached, dag, 0, 1, 1, _ => {
                    true
                  })
                  is Err(Driver(Execution(PreviewWorkLimit))),
                )
              }
              assert_true(
                @strategy.admit_pinned_completed_unit_results(
                  actual.pins,
                  dag,
                  1,
                  1,
                  65536,
                )
                is Err(ForeignCandidate),
              )
              matches.val = true
            }
            check() catch {
              issue => {
                callback_failure.val = Some(issue)
                return Err(Fenced)
              }
            }
            Ok(())
          }),
          cleanup_ready=Some(() => {
            work.effect_unit_loans_returned() &&
            work.return_task_result_inputs()
          }),
        ).unwrap()
        let task_execution = @local.drive_local_task_execution_scope(tasks)
        if callback_failure.val is Some(issue) {
          raise issue
        }
        work.suffix = Some(task_execution.unwrap())
        assert_true(matches.val)
        let table = work.model_producers.unwrap()
        let inputs = work.result_inputs.unwrap()
        let pin = table[0].unwrap()
        let borrowed = @local.borrow_installed_effect_model_unit_results(
          run,
          plan,
          original.request,
          captured,
          0,
          pin.pins,
          original.result_units,
        ).unwrap()
        assert_eq(
          @strategy.captured_effect_local_unit_result_count(borrowed),
          1,
        )
        assert_true(
          @strategy.release_captured_effect_local_unit_inputs(borrowed),
        )
        // Leave the existing DAG pin admission uncommitted to exercise the
        // real false return from the physical pin owner.
        let admission = @strategy.prepare_captured_effect_pin_admission(
          captured,
        )
        let census = @strategy.census_captured_effect_dependency_ports(
          captured,
          65536,
          64,
          _ => true,
        ).unwrap()
        let pending = @strategy.pin_censused_captured_effect_sources(
          census,
          None,
          admission,
        ).unwrap()
        work.read_lifetime.stop()
        assert_false(
          work.close_request(Some(run), [], arena~, execution~).unwrap(),
        )
        assert_true(physical_equal(work.model_producers.unwrap(), table))
        assert_true(physical_equal(inputs.model_producers.unwrap(), table))
        assert_true(
          @strategy.captured_completed_unit_results_match(pin.pins, dag, 0),
        )
        assert_true(
          @strategy.complete_captured_effect_pin_admission(admission, pending),
        )
        assert_true(@strategy.release_captured_effect_inputs(pending))
        assert_true(
          work.close_request(Some(run), [], arena~, execution~).unwrap(),
        )
        assert_true(
          work.model_producers is None && inputs.model_producers is None,
        )
        assert_true(
          work.close_request(Some(run), [], arena~, execution~).unwrap(),
        )
        assert_false(
          @strategy.captured_completed_unit_results_match(pin.pins, dag, 0),
        )
        let mut managed = Some(run)
        close_original_local_values_request_payload(managed, Some(parent), () => {
          managed = None
        }).unwrap()
        request.leave().unwrap()
        request_entered = false
        let file = NativeLocalFileRun::new()
        match file.close_request_scope(request, managed, () => managed = None) {
          Ok(_) => ()
          Err(Host(_)) => fail("Request scope close: Host")
          Err(Domain(_)) => fail("Request scope close: Domain")
          Err(Execution(Domain(_))) =>
            fail("Request scope close: Execution(Domain)")
          Err(Execution(Child(_))) =>
            fail("Request scope close: Execution(Child)")
          Err(Execution(Initialization(_))) =>
            fail("Request scope close: Execution(Initialization)")
        }
        assert_true(managed is None)
        let usage = @resources.ledger_usage(ledger)
        assert_eq((usage.holdings, usage.live_reservations), (0, 0))
        assert_eq(
          (
            usage.held_bytes,
            usage.reserved_retention_bytes,
            usage.reserved_execution_bytes,
          ),
          (0L, 0L, 0L),
        )
      }
    },
    request_preparation=limits,
  )
}
