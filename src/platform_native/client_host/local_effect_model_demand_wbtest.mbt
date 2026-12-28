///|
#cfg(target="native")
fn native_file_effect_model_demand_fixture(
  count : Int32,
) -> (NativeLocalEffectCompilation, Ref[Int32]) raise {
  let task =
    #|{"authored_model_selector":"fixture-risk-model","connector_id":"models/fixture","contract_cid":"sha256:cfb4c49389dd5ecbcd97d4b60276549dcf6fd2ce62584707b5c661d94dce4560","data_handling":{"accepted_classifications":["public","internal"],"allowed_regions":["fixture-region"],"contract_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","retention":"none","training_use":"forbidden"},"generation_config":{"max_output_tokens":32,"seed_requested":-7,"temperature":0,"top_p":1},"input_contract":{"additional_properties":false,"fields":{"text":{"nullable":true,"type":"string"}},"nullable":false,"type":"object"},"input_schema_cid":"sha256:57887e29c270383ae1e005ba3476a81c8b0012a8b566db860c75abba9c786dd7","max_items":2,"output_contract":{"additional_properties":false,"fields":{"reason":{"nullable":true,"type":"string"},"risk":{"nullable":false,"type":"string"}},"nullable":false,"type":"object"},"output_schema_cid":"sha256:d67003c78c0eb8b7ab0499bbed57bc8d5895c43ed0b3ce27755b656a65fd49f3","prompt_template_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","retrieval_policy":"none","schema":"actql.model_task/0.1","streaming":false,"task_id":"model-task:risk-score.v1","task_kind":"structured_generate","tool_policy":"none","version":"1"}
  let mapping =
    #|{"connector_manifest_cid":"sha256:b1b75d3b468de053f98c678ec9eedfb2f1fe7b6fcb76562b0f392121378ec7c1","conversions":[],"mapping_contract_cid":"sha256:b33be9bd0858236f6fb818543facbcbecc01d9c19a0e38db553cb8c0a651a9c8","mapping_ref":"mapping:crm.account.v1","permission_rules":[{"effect_kind":"update","permissions":["scope:update"],"selector_class":"id","write_fields":["Name"]}],"primary_identity":"Id","required_fields":[],"required_permissions":[],"resource_identity_cid":"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","row_mapping":{"Name":{"field":"id","null_behavior":"reject"}},"schema":"actql.mapping_contract/0.1","target_ref":"connector://crm/account","target_schema":{"additional_properties":false,"fields":{"Id":{"nullable":false,"type":"string"},"Name":{"nullable":true,"type":"string"}},"nullable":false,"type":"object"},"target_schema_identity":"sha256:bb7f22131b239944c4d7f01ddc3eaf675c34e38ca195527a90c6863668150e66","version":"salesforce-v1","writable_fields":["Name"]}
  // The check Environment selects this UPDATE Mapping and Model Task
  // alongside the existing Native Effect fixture's Catalog.
  let prior = "sha256:e6433204cceaa8b4fc712f099bb6da00dd1b280990f8064978c42a686f602f0e"
  let selected = "sha256:0d3208a010e5d667f2b5199abda44aa07bf5f179e477bdae9a8fe9e2411b0e7c"
  let wire = native_client_effect_fixture_environment_wire
    .replace(old=prior, new=selected)
    .replace(
      old=(
        #|{"connector_manifest_cid":"sha256:b1b75d3b468de053f98c678ec9eedfb2f1fe7b6fcb76562b0f392121378ec7c1","conversions":[],"mapping_contract_cid":"sha256:fb9ba256deb659155010fa77843ee9ea9324b57d77aaf59942eddf64a0559c3f","mapping_ref":"mapping:crm.account.v1","permission_rules":[{"effect_kind":"create","permissions":["scope:create"],"selector_class":"none","write_fields":["Name"]}],"primary_identity":"Id","required_fields":[],"required_permissions":[],"resource_identity_cid":"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","row_mapping":{"Name":{"field":"value","null_behavior":"reject"}},"schema":"actql.mapping_contract/0.1","target_ref":"connector://crm/account","target_schema":{"additional_properties":false,"fields":{"Id":{"nullable":false,"type":"string"},"Name":{"nullable":true,"type":"string"}},"nullable":false,"type":"object"},"target_schema_identity":"sha256:bb7f22131b239944c4d7f01ddc3eaf675c34e38ca195527a90c6863668150e66","version":"salesforce-v1","writable_fields":["Name"]}
      ),
      new=mapping,
    )
    .replace(
      old="\"model_task_contracts\":[]",
      new="\"model_task_contracts\":[" + task + "]",
    )
  let environment = @host.admit_local_relation_check_environment(wire, selected).native_request_stage(
    "File Effect check Environment",
  )
  let stages = [
    (
      #|{"id":"input","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false}},"rows":[{"id":"a"}]},"as":"items"}],"results":{"rows":{"from":"items","fields":["id"]}}}
    ),
  ]
  let published = []
  let mut final_model = ""
  for index in 0..<count {
    let stage = "model_" + index.to_string()
    let authored =
      $|{"id":"\{stage}","inputs":{"rows":{"result":{"stage":"input","result":"rows"}}},"steps":[{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"literal":"original"}}},"as":"assessment"}],"results":{"rows":{"from":"assessment","fields":["id","outcome","value"]}}}
    stages.push(authored)
    let result =
      $|"\{stage}":{"from":{"stage":"\{stage}","result":"rows"}}
    published.push(result)
    final_model = stage
  }
  let terminal =
    $|{"id":"save","inputs":{"rows":{"result":{"stage":"\{final_model}","result":"rows"}}},"steps":[{"select":["id"],"as":"selected"}],"results":{"out":{"from":"selected","fields":["id"]}},"effects":{"save":{"update":{"from":{"result":"out"},"id":"id","set":{"Name":{"field":"id"}},"mapping":"mapping:crm.account.v1","target":"connector://crm/account"}}}}
  stages.push(terminal)
  let units = stages.join(",")
  let results = published.join(",")
  let input =
    $|{"kind":"program","input":{"id":"native-effect-model-demand","stages":[\{units}],"results":{\{results},"published":{"from":{"stage":"save","result":"out"}}},"version":"actql/0.1"},"parameters":null}
  let intent = @host.prepare_client_submitted_intent(input, 65536, 65536, 64).native_request_stage(
    "File Effect submitted intent",
  )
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
  ).native_request_stage("File Effect checked preparation")
  guard preparation.preparation is EffectComputation(prepared) else {
    fail("File Effect original compilation")
  }
  let occurrences = @host.prepared_client_effect_infer_occurrences(prepared).native_request_stage(
    "File Effect original occurrences",
  )
  assert_eq(occurrences.length(), count)
  let execution =
    #|{"backoff_contract_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","default_publication":"outcomes","max_attempts_per_slot":2,"max_total_attempts":4,"max_total_cost_units":0,"max_total_duration_ms":1000,"max_total_token_reservation":128,"max_total_wire_bytes":2048,"media_input_contracts":{},"model_task_contract_cid":"sha256:cfb4c49389dd5ecbcd97d4b60276549dcf6fd2ce62584707b5c661d94dce4560","retry_classification_contract_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","self_cid":"sha256:564c77f8cde8da49fda0b61b072ddce8ee598116eada536c71d27457f1b478da","version":"actql-model-execution-contract/0.1"}
  let profile = @environment.install_model_mock_profile(
    @host.client_local_model_task_limits(),
  ).unwrap()
  let calls = Ref(0)
  let provider = @model.install_model_provider("models/fixture", _ => {
    calls.val += 1
    Err(Refusal)
  }).unwrap()
  let models = occurrences.map(occurrence => {
    let contract = @host.read_client_infer_occurrence_model_execution(
      occurrence,
      @utf8.encode(execution),
      "sha256:564c77f8cde8da49fda0b61b072ddce8ee598116eada536c71d27457f1b478da",
      { max_bytes: 10000, max_nodes: 1000, max_depth: 30, max_members: 1000, },
      100000,
    ).unwrap()
    let graph = @host.issue_installed_client_composed_infer_plan_graph(
      occurrence,
      contract,
      @host.client_standard_values_sequence_limits(),
      1000000,
      100000,
      100,
    ).unwrap()
    {
      graph,
      provider: MockModel(profile, provider),
      _retained_limits: @infer.prepared_composed_bounds(occurrence, graph).unwrap(),
    }
  })
  let assets = @host.client_local_product_assets()
  let contracts = @local.prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let values : @local.ClientLocalValuesInstallationData = {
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
  let result = compile_native_local_effect(
    preparation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "file-effect-model-demand",
    "same-original",
    "2026-11-05T00:00:00.000Z",
    "2099-01-01T00:00:00.000Z",
    infers=models.map(model => model.graph),
    models~,
    registered_mapping=true,
    values=Some(values),
  )
  let original = result.native_request_stage(
    "File Effect original managed compilation",
  )
  (original, calls)
}

///|
#cfg(target="native")
test "Native File Effect funds all 128 original Model reads and refuses a 129-member demand" {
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
    let selected = original.prepare_file_model_demand()
    if count == 129 {
      assert_true(
        @local.prepare_installed_effect_models_demand(components)
        is Err(ForeignOriginal),
      )
      assert_true(selected is Err(Managed))
      assert_eq(calls.val, 0)
      continue
    }
    let windows = components.map(@local.installed_effect_model_read_window)
    let retained = windows.map(window => window[0])
    let execution = windows.map(window => window[1])
    let demand = selected.unwrap()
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
