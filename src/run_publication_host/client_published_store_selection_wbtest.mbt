///|
// These original preimages are independently authored from the existing STORE
// and UPDATE corpora. Static test selection is not an installed physical grant.
fn published_selection_environment() -> @checked.CheckEnvironment raise {
  let wire =
    #|{"command_contracts":[{"atomicity":"single_target","command_id":"command:fixture.upload.v1","connector_id":"storage","contract_cid":"sha256:3768a016ccb69b496ebed661020966ce09ca6d836a89331937e131f891123853","idempotency":{"support":"unsupported"},"input_contract":{"additional_properties":false,"fields":{"id":{"nullable":false,"type":"string"},"value":{"nullable":false,"type":"string"}}},"input_schema":{"cid":"sha256:064d69d0cc1d5179f1349ec9d3c64c49fc620ab725bf3964c8a26a61578cd42b","id":"fixture.upload.command_input","version":"fixture-1"},"minimum_approval":"required","outcome":"synchronous","output_schema":{"cid":"sha256:7412c07a4deb13f8d3dbe75a93ae44e657f2c9728d99cff3c90c0f65555f52dc","id":"fixture.upload.command_output","version":"fixture-1"},"permissions":["scope:write"],"preview":{"strength":"exact"},"reversibility":"unknown","schema":"actql.command_contract/0.1","target":{"cardinality":"single","resource_kind":"file"},"version":"fixture-1"}],"connector_capabilities":[],"connector_catalogs":[{"catalog_cid":"sha256:b68e536b6a4324573fc3ac3d39904dcab677c9ec0f1c624f12994b920270a2dd","commands":[{"atomicity":"single_target","command_id":"command:fixture.upload.v1","connector_id":"storage","contract_cid":"sha256:3768a016ccb69b496ebed661020966ce09ca6d836a89331937e131f891123853","idempotency":{"support":"unsupported"},"input_contract":{"additional_properties":false,"fields":{"id":{"nullable":false,"type":"string"},"value":{"nullable":false,"type":"string"}}},"input_schema":{"cid":"sha256:064d69d0cc1d5179f1349ec9d3c64c49fc620ab725bf3964c8a26a61578cd42b","id":"fixture.upload.command_input","version":"fixture-1"},"minimum_approval":"required","outcome":"synchronous","output_schema":{"cid":"sha256:7412c07a4deb13f8d3dbe75a93ae44e657f2c9728d99cff3c90c0f65555f52dc","id":"fixture.upload.command_output","version":"fixture-1"},"permissions":["scope:write"],"preview":{"strength":"exact"},"reversibility":"unknown","schema":"actql.command_contract/0.1","target":{"cardinality":"single","resource_kind":"file"},"version":"fixture-1"}],"connector_id":"storage","connector_version":"fixture-1","contracts":[{"body":{"additional_properties":false,"fields":{"id":{"nullable":false,"type":"string"},"value":{"nullable":false,"type":"string"}},"nullable":false,"type":"object"},"cid":"sha256:064d69d0cc1d5179f1349ec9d3c64c49fc620ab725bf3964c8a26a61578cd42b","id":"fixture.upload.command_input","kind":"command_input","schema":"actql.contract/0.1","version":"fixture-1"},{"body":{"additional_properties":false,"fields":{},"nullable":false,"type":"object"},"cid":"sha256:7412c07a4deb13f8d3dbe75a93ae44e657f2c9728d99cff3c90c0f65555f52dc","id":"fixture.upload.command_output","kind":"command_output","schema":"actql.contract/0.1","version":"fixture-1"}],"schema":"actql.connector_catalog/0.1","source_views":[]}],"connector_manifest":{"connectors":[{"connector":"fixture","connector_id":"storage","connector_version":"fixture-1"}],"version":"actql-connectors/0.1"},"contract_registry":[{"body":{"additional_properties":false,"fields":{"id":{"nullable":false,"type":"string"},"value":{"nullable":false,"type":"string"}},"nullable":false,"type":"object"},"cid":"sha256:064d69d0cc1d5179f1349ec9d3c64c49fc620ab725bf3964c8a26a61578cd42b","id":"fixture.upload.command_input","kind":"command_input","schema":"actql.contract/0.1","version":"fixture-1"},{"body":{"additional_properties":false,"fields":{},"nullable":false,"type":"object"},"cid":"sha256:7412c07a4deb13f8d3dbe75a93ae44e657f2c9728d99cff3c90c0f65555f52dc","id":"fixture.upload.command_output","kind":"command_output","schema":"actql.contract/0.1","version":"fixture-1"}],"evidence_bundle_cid":"sha256:e37fcd7156e160b1bc76222165d3bc839b8cf49e39302cf735423c86aaa1488d","host_policy_profile":{"capacity":{"max_aggregate_array_items":1000,"max_analytic_frame_memberships":1000,"max_analytic_input_wire_bytes":1000,"max_analytic_output_wire_bytes":1000,"max_analytic_partition_wire_bytes":1000,"max_artifact_bytes":1000,"max_artifact_rows":1000,"max_effect_items":1000,"max_graph_input_edges":1000,"max_graph_input_nodes":1000,"max_graph_output_rows":1000,"max_graph_paths":1000,"max_infer_items":1000,"max_model_input_tokens_per_item":1000,"max_model_request_bytes_per_item":1000,"max_model_total_duration_ms":1000,"max_nested_value_bytes":1000,"max_nested_value_depth":1000,"max_relation_output_rows":1000,"max_temporal_matches_per_key":1000,"max_temporal_output_rows":1000,"version":"actql-capacity-host-policy/0.1"}},"mapping_contracts":[{"connector_manifest_cid":"sha256:6960590acec3fcbd045e40dbb94ec08f77c3a2d271943b019a8ada57283a3208","conversions":[],"mapping_contract_cid":"sha256:099095124044b1d8e07c947c97b7eae00a18b35df18573ba6b569441451aae7a","mapping_ref":"mapping:fixture.archive.v1","permission_rules":[{"effect_kind":"store","permissions":["scope:write"],"selector_class":"none","write_fields":["id","value"]},{"effect_kind":"update","permissions":["scope:write"],"selector_class":"id","write_fields":["value"]}],"primary_identity":"id","required_fields":["id","value"],"required_permissions":[],"resource_identity_cid":"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","row_mapping":{"id":{"field":"id","null_behavior":"reject"},"value":{"field":"value","null_behavior":"reject"}},"schema":"actql.mapping_contract/0.1","store_command":{"catalog_cid":"sha256:b68e536b6a4324573fc3ac3d39904dcab677c9ec0f1c624f12994b920270a2dd","command_contract_cid":"sha256:3768a016ccb69b496ebed661020966ce09ca6d836a89331937e131f891123853","command_ref":"command:fixture.upload.v1"},"target_ref":"connector://storage/archive","target_schema":{"additional_properties":false,"fields":{"id":{"nullable":false,"type":"string"},"value":{"nullable":false,"type":"string"}},"nullable":false,"type":"object"},"target_schema_identity":"sha256:bd89154b566792abefae13b781921bdb85725e117f241b99ce245d14d0efa37a","version":"fixture-1","writable_fields":["id","value"]}],"model_task_contracts":[],"schema_snapshots":[],"source_views":[],"version":"actql-check-environment/0.1"}
  let admitted = @environment.read(
    @utf8.encode(wire),
    "sha256:e37fcd7156e160b1bc76222165d3bc839b8cf49e39302cf735423c86aaa1488d",
    { max_bytes: 65536, max_nodes: 4096, max_depth: 64, max_members: 256, },
  )
  assert_eq(admitted.map(_ => ()), Ok(()))
  admit_client_check_environment(
    wire,
    "sha256:e37fcd7156e160b1bc76222165d3bc839b8cf49e39302cf735423c86aaa1488d",
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
}

///|
fn published_selection_store_targets(
  environment : @checked.CheckEnvironment,
  limits : ClientEffectComputationLimits,
) -> @update_targets.StoreTargetPublication {
  let wire = @checked.checking_environment_wire(environment)
  let mappings = @environment.check_mapping_contract_shapes(
    wire,
    limits.mapping,
    limits.max_mapping_work,
  ).unwrap()
  let registry = @environment.check_contract_registry(wire, limits.mapping).unwrap()
  let catalogs = @environment.check_catalog_contents(registry, limits.mapping).unwrap()
  @update_targets.bind_store_target_publication(
    mappings,
    catalogs,
    [
      {
        name: [{ value: "archive", quoted: false, }],
        target_ref: "connector://storage/archive",
        installation_binding_cid: "sha256:" + "8".repeat(64),
        installation_owner_cid: "sha256:83a8d70240b5ff70509fe61c30e141a5ab8caf859a48e1ae9605dc69df4763c7",
      },
    ],
    1000,
  ).unwrap()
}

///|
fn published_selection_prepare(
  mixed~ : Bool = false,
  selected~ : Bool = true,
  foreign_publication~ : Bool = false,
  member_limit~ : Int32 = 2,
  model_content~ : Bool = false,
  terminal_content~ : Bool = false,
) -> Result[PreparedClientEffectComputation, ClientEffectComputationIssue] raise {
  let base = published_selection_environment()
  let environment = if model_content {
    client_composed_effect_test_environment(base)
  } else {
    base
  }
  let publication_environment = if foreign_publication {
    published_selection_environment()
  } else {
    environment
  }
  let (_, _, limits) = local_update_normalization_fixture()
  // The original single-member fixture remains unchanged. A two-occurrence
  // test explicitly selects two static member slots; this is not a product
  // policy change or authority, and its one-slot counter still refuses.
  let limits = if model_content {
    client_standard_effect_computation_limits()
  } else if mixed {
    {
      ..limits,
      max_members: member_limit,
      effects: { ..limits.effects, max_members: member_limit, },
    }
  } else {
    limits
  }
  let store_targets = if selected {
    Some(published_selection_store_targets(publication_environment, limits))
  } else {
    None
  }
  let update_targets = if mixed && selected {
    let mappings = @environment.check_mapping_contract_shapes(
      @checked.checking_environment_wire(publication_environment),
      limits.mapping,
      limits.max_mapping_work,
    ).unwrap()
    Some(
      @update_targets.bind_update_target_publication(
        mappings,
        [
          {
            name: [{ value: "archive", quoted: false, }],
            target_ref: "connector://storage/archive",
            installation_binding_cid: "sha256:" + "6".repeat(64),
            installation_owner_cid: "sha256:9fb1b923109be7230392d96d2dd4f3e62dc6ba6a661a8c218148e7858142d506",
          },
        ],
        1000,
      ).unwrap(),
    )
  } else {
    None
  }
  let document =
    #|{"version":"actql/0.1","id":"published-store-selection","stages":[{"id":"source","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false},"value":{"type":"string","nullable":false}},"rows":[{"id":"one","value":"original"}]},"as":"selected"}],"results":{"out":{"from":"selected","fields":["id","value"]}},"effects":{"save":{"command":{"contract":"command:fixture.upload.v1","from":{"result":"out"},"input":{"id":{"field":"id"},"value":{"field":"value"}},"target":{"published_store":{"mapping_ref":"mapping:fixture.archive.v1","target_ref":"connector://storage/archive"}}}}}}],"results":{"published":{"from":{"stage":"source","result":"out"}}}}
  let document = if terminal_content {
    document
    .replace(
      old="\"as\":\"selected\"}],",
      new="\"as\":\"seed\"},{\"serialize\":{\"format\":\"jsonl\",\"fields\":[\"id\",\"value\"],\"name\":\"one.jsonl\",\"preserve_order\":true,\"bounds\":{\"max_rows\":1,\"max_bytes\":128}},\"as\":\"selected\"}],",
    )
    .replace(
      old="\"fields\":[\"id\",\"value\"]}},\"effects\"",
      new="\"fields\":[\"name\"]}},\"effects\"",
    )
    .replace(old="{\"field\":\"id\"}", new="{\"field\":\"name\"}")
    .replace(old="{\"field\":\"value\"}", new="{\"field\":\"name\"}")
  } else if model_content {
    let old_steps =
      #|}],"results":{"out"
    let content_steps =
      #|},{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"value"}}},"as":"classified"},{"select":["id","outcome"]},{"serialize":{"format":"jsonl","fields":["id","outcome"],"order_by":[{"id":"asc"}],"name":"out.jsonl"}},{"derive":{"id":{"field":"name"},"value":{"field":"name"}}},{"select":["id","value"],"as":"content_output"}],"results":{"out"
    let old_result =
      #|"from":"selected"
    let content_result =
      #|"from":"content_output"
    document
    .replace(old=old_steps, new=content_steps)
    .replace(old=old_result, new=content_result)
  } else {
    document
  }
  let document = if mixed {
    document.replace(
      old="\"effects\":{\"save\":",
      new="\"effects\":{\"update\":{\"update\":{\"target\":\"connector://storage/archive\",\"mapping\":\"mapping:fixture.archive.v1\",\"from\":{\"result\":\"out\"},\"id\":\"id\",\"set\":{\"value\":{\"field\":\"value\"}}}},\"save\":",
    )
  } else {
    document
  }
  prepare_client_effect_computation(
    Unsubmitted,
    document,
    Json,
    environment,
    None,
    [],
    limits,
    update_targets~,
    store_targets~,
  )
}

///|
test "published STORE journals a completed candidate-key Sort and Drop with or without CASE" {
  let environment = published_selection_environment()
  let limits = client_standard_effect_computation_limits()
  let store_targets = Some(
    published_selection_store_targets(environment, limits),
  )
  let prefix =
    #|{"version":"actql/0.1","id":"store-normalization","stages":[{"id":"source","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false},"value":{"type":"string","nullable":false},"spare":{"type":"string","nullable":false}},"rows":[{"id":"one","value":"original","spare":"discarded"}]},"as":"seed"},
  let suffix =
    #|{"drop":["spare"]},{"assert_rows":{"unique_by":["id"]}},{"sort":[{"dir":"asc","field":"value","nulls":"last"}],"as":"sorted"}],"results":{"out":{"from":"sorted","fields":["id","value"]}},"effects":{"save":{"command":{"contract":"command:fixture.upload.v1","from":{"result":"out"},"input":{"id":{"field":"id"},"value":{"field":"value"}},"target":{"published_store":{"mapping_ref":"mapping:fixture.archive.v1","target_ref":"connector://storage/archive"}}}}}}],"results":{"answer":{"from":{"stage":"source","result":"out"}}}}
  let mut prior = None
  for with_case in [false, true] {
    let case_step =
      #|{"derive":{"checked_value":"CASE WHEN TRUE THEN value END"}},
    let document = prefix + (if with_case { case_step } else { "" }) + suffix
    let prepare = () => {
      prepare_client_effect_computation(
        Unsubmitted,
        document,
        Json,
        environment,
        None,
        [],
        limits,
        store_targets~,
      ).unwrap()
    }
    let owner = prepare()
    let measured = Ref(None)
    let result = issue_prepared_client_effect_normalization_in_material_frame(
      owner,
      (purpose, bytes, nodes, depth) => {
        assert_eq(purpose, "normalization") catch {
          _ => abort("journal purpose")
        }
        measured.val = Some((bytes, nodes, depth))
        true
      },
      allow_source_completion=true,
      allow_file_mutation=false,
      allow_registered_command=true,
    ).unwrap()
    let wire = @publication.run_evidence_value_json(result.journal)
    assert_true(wire.contains("relation.drop_projection"))
    assert_true(wire.contains("sort.candidate_key_completion"))
    assert_eq(wire.contains("expression.case_implicit_else"), with_case)
    assert_eq(
      measured.val,
      @publication.run_evidence_value_wire_usage(result.journal),
    )
    let cold = checked_client_effect_normalization_inventory(
      prepare(),
      allow_registered_command=true,
    ).unwrap()
    let read = Ref(None)
    assert_true(
      admit_effect_normalization_material_journal(
        wire,
        cold,
        Some((_, bytes, nodes, depth) => {
          read.val = Some((bytes, nodes, depth))
          true
        }),
      )
      is Ok(_),
    )
    assert_eq(read.val, measured.val)
    if prior is Some(other) {
      assert_true(
        admit_effect_normalization_material_journal(other, cold, None) is Err(_),
      )
    }
    prior = Some(wire)
  }
}

///|
test "published Result retains its private checked import chain beside a sibling STORE" {
  let environment = published_selection_environment()
  let limits = client_standard_effect_computation_limits()
  let store_targets = Some(
    published_selection_store_targets(environment, limits),
  )
  for shared in [false, true] {
    let (store_inputs, step_prefix, store_from) = if shared {
      let inputs =
        #|{"prior":{"result":{"stage":"private","result":"rows"}}}
      (inputs, "", "prior")
    } else {
      let values =
        #|{"values":{"schema":{"id":{"type":"string","nullable":false}},"rows":[{"id":"store-row"}]},"as":"seed"},
      ("{}", values, "seed")
    }
    let document =
      $|{"version":"actql/0.1","id":"private-public-result-dependency","stages":[
      $|{"id":"seed","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false}},"rows":[{"id":"public-row"}]},"as":"seed"}],"results":{"rows":{"from":"seed","fields":["id"]}}},
      $|{"id":"private","inputs":{"prior":{"result":{"stage":"seed","result":"rows"}}},"steps":[{"from":"prior","select":["id"],"as":"private_rows"}],"results":{"rows":{"from":"private_rows","fields":["id"]}}},
      $|{"id":"visible","inputs":{"prior":{"result":{"stage":"private","result":"rows"}}},"steps":[{"from":"prior","select":["id"],"as":"visible_rows"}],"results":{"rows":{"from":"visible_rows","fields":["id"]}}},
      $|{"id":"store","inputs":\{store_inputs},"steps":[\{step_prefix}{"from":"\{store_from}","serialize":{"format":"jsonl","fields":["id"],"name":"one.jsonl","preserve_order":true,"bounds":{"max_rows":1,"max_bytes":32}},"as":"attachment"}],"results":{"content":{"from":"attachment","fields":["name","content","media_type","size_bytes","row_count"]}},"effects":{"save":{"command":{"contract":"command:fixture.upload.v1","from":{"result":"content"},"input":{"id":{"field":"name"},"value":{"field":"name"}},"target":{"published_store":{"mapping_ref":"mapping:fixture.archive.v1","target_ref":"connector://storage/archive"}}}}}}
      $|],"results":{"answer":{"from":{"stage":"visible","result":"rows"}}}}
    let prepared = prepare_client_effect_computation(
      Unsubmitted,
      document,
      Json,
      environment,
      None,
      [],
      limits,
      store_targets~,
    ).unwrap()
    assert_true(prepared_client_effect_published_store_selected(prepared))
    let original = prepared_client_effect_computation_graph(prepared)
    let graph = @strategy.checked_effect_computation_graph(original)
    let store_receives_private = graph
      .data_iter()
      .any(edge => {
        @strategy.graph_task_unit_index(
          graph,
          @strategy.data_edge_producer(edge),
        ) ==
        Some(1) &&
        @strategy.graph_task_unit_index(
          graph,
          @strategy.data_edge_consumer(edge),
        ) ==
        Some(3)
      })
    assert_eq(store_receives_private, shared)
    assert_eq(@strategy.graph_result_count(graph), 1)
    let public_task = @strategy.graph_result_task(graph, 0).unwrap()
    assert_eq(@strategy.graph_task_unit_index(graph, public_task), Some(2))
    let result_units = @strategy.checked_effect_result_units(original, 65536, 2).unwrap()
    for unit in [0, 1, 2] {
      assert_true(result_units.requires_results(unit))
      assert_true(result_units.requires_public_result_evidence(unit))
      assert_eq(
        result_units.shares_effect_and_public_result_evidence(unit),
        shared && unit < 2,
      )
    }
    assert_true(result_units.requires_results(3))
    assert_false(result_units.requires_public_result_evidence(3))
    assert_true(
      @strategy.checked_effect_result_units(original, 65536, 1)
      is Err(PreviewWorkLimit),
    )
  }
}

///|
test "published STORE binds a prior Result to the original Content operand" {
  let document =
    #|{"version":"actql/0.1","id":"store-prior-result","stages":[{"id":"seed","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false}},"rows":[]},"as":"seed"}],"results":{"rows":{"from":"seed","fields":["id"]}}},{"id":"source","inputs":{"prior":{"result":{"stage":"seed","result":"rows"}}},"steps":[{"from":"prior","serialize":{"format":"jsonl","fields":["id"],"name":"one.jsonl","preserve_order":true,"bounds":{"max_rows":1,"max_bytes":32}},"as":"attachment"}],"results":{"content":{"from":"attachment","fields":["name","content","media_type","size_bytes","row_count"]}},"effects":{"save":{"command":{"contract":"command:fixture.upload.v1","from":{"result":"content"},"input":{"id":{"field":"name"},"value":{"field":"name"}},"target":{"published_store":{"mapping_ref":"mapping:fixture.archive.v1","target_ref":"connector://storage/archive"}}}}}}],"results":{"answer":{"from":{"stage":"source","result":"content"}}}}
  let env = published_selection_environment()
  let limits = client_standard_effect_computation_limits()
  let store_targets = Some(published_selection_store_targets(env, limits))
  let prepare = document => {
    prepare_client_effect_computation(
      Unsubmitted,
      document,
      Json,
      env,
      None,
      [],
      limits,
      store_targets~,
    ).unwrap()
  }
  let owner = prepare(document)
  let result_units = @strategy.checked_effect_result_units(
    prepared_client_effect_computation_graph(owner),
    65536,
    64,
  ).unwrap()
  assert_true(result_units.requires_results(1))
  assert_false(result_units.requires_public_result_evidence(1))
  let policy = Some(serialization_plan_test_policy())
  let selection = select_client_effect_compiler(owner, None, [], policy).unwrap()
  let manifests = run_materials_manifests()
  let codec = client_standard_pure_compilation_limits()
  let sequence = run_materials_limits().sequence
  let compile = selection => {
    let measured = measure_prepared_client_effect_compilation_construction(
      { selection, normalization: None, sequence, },
      manifests,
      codec,
    ).unwrap()
    let geometry = client_effect_compilation_construction_geometry(measured)
    let compiled = issue_selected_client_effect_compilation(
      selection,
      manifests,
      sequence,
      codec.max_facts,
      codec.max_witnesses,
      codec.max_wire_bytes,
      codec.max_nodes,
      codec.max_depth,
      None,
      geometry.executable_plan,
    ).unwrap()
    (compiled, geometry)
  }
  let (compiled, geometry) = compile(selection)
  let plan = parse_plan_identity_value(
    compiled.compiled.plan.plan.wire,
    codec.max_wire_bytes,
    codec.max_nodes,
    codec.max_depth,
  ).unwrap()
  let edges = @canonical.object_field(plan, "data_edges").unwrap()
  assert_compilation_geometry_covers(geometry.edges, edges)
  let roots = @canonical.object_field(plan, "root_refs").unwrap()
  assert_compilation_geometry_covers(geometry.roots, roots)
  let content = compiled.compiled.serialization.unwrap()
  let receiver = content.result_receiver.unwrap()
  let graph = selection.program.graph
  assert_eq(@strategy.graph_data_count(graph), 1)
  let input = select_client_task_plan_input(graph, 0, Some(receiver)).unwrap()
  assert_eq((input.declaration, input.destination_port), ("prior", "input_0"))
  assert_true(
    select_client_task_plan_input(
      client_effect_program_view(prepare(document)).graph,
      0,
      Some(receiver),
    )
    is Err(InvalidEdge),
  )
  let node = content.output.node_id
  let port = content.output.output_port
  let edges = @canonical.stringify_value(
    edges,
    codec.max_wire_bytes,
    codec.max_nodes,
    codec.max_depth,
  )
  assert_true(
    edges.contains("\"to\":{\"node_id\":\"" + node + "\",\"port\":\"input_0\"}"),
  )
  assert_false(edges.contains("\"port\":\"prior\""))
  let roots = @canonical.stringify_value(
    roots,
    codec.max_wire_bytes,
    codec.max_nodes,
    codec.max_depth,
  )
  assert_true(
    roots.contains(
      "\"name\":\"save\",\"ref\":{\"node_id\":\"" +
      node +
      "\",\"port\":\"" +
      port +
      "\"},\"role\":\"effect_result\"",
    ),
  )
  let ordered = prepare(
    document.replace(
      old="\"preserve_order\":true",
      new="\"order_by\":[{\"field\":\"id\",\"dir\":\"asc\",\"nulls\":\"last\"}]",
    ),
  )
  let ordered = select_client_effect_compiler(ordered, None, [], policy).unwrap()
  let (ordered_compiled, ordered_geometry) = compile(ordered)
  let content = ordered_compiled.compiled.serialization.unwrap()
  let receiver = content.result_receiver.unwrap()
  assert_eq(content.step, 0)
  assert_eq(receiver.slot, 0)
  assert_true(content.input.wire.contains("REL.orderByStable"))
  assert_false(content.input.wire.contains("REL.values"))
  assert_false(content.input.wire.contains("Content.serialize"))
  let plan = parse_plan_identity_value(
    ordered_compiled.compiled.plan.plan.wire,
    codec.max_wire_bytes,
    codec.max_nodes,
    codec.max_depth,
  ).unwrap()
  let edges = @canonical.object_field(plan, "data_edges").unwrap()
  assert_compilation_geometry_covers(ordered_geometry.edges, edges)
  let edges = @canonical.stringify_value(
    edges,
    codec.max_wire_bytes,
    codec.max_nodes,
    codec.max_depth,
  )
  assert_true(
    edges.contains(
      "\"to\":{\"node_id\":\"" +
      content.input.node_id +
      "\",\"port\":\"input_0\"}",
    ),
  )
  assert_true(
    edges.contains(
      "\"to\":{\"node_id\":\"" +
      content.output.node_id +
      "\",\"port\":\"input_0\"}",
    ),
  )
  assert_true(
    select_client_task_plan_input(
      client_effect_program_view(prepare(document)).graph,
      0,
      Some(receiver),
    )
    is Err(InvalidEdge),
  )
}

///|
test "saved published STORE measures the original terminal Content compiler without Model" {
  let owner = published_selection_prepare(terminal_content=true).unwrap()
  let defaults = run_materials_limits()
  let manifests = run_materials_manifests()
  let limits : ClientPureCompilationLimits = {
    max_facts: defaults.max_sequence_steps,
    max_witnesses: defaults.max_sequence_work,
    max_wire_bytes: defaults.max_evidence_bytes,
    max_executable_plan_bytes: defaults.preparation.checking.compilation.artifacts.bytes,
    max_nodes: defaults.max_evidence_nodes,
    max_depth: defaults.max_evidence_depth,
  }
  let selection = select_client_effect_compiler(
    owner,
    None,
    [],
    Some(serialization_plan_test_policy()),
  ).unwrap()
  let input : ClientEffectCompilationConstructionInput = {
    selection,
    normalization: None,
    sequence: defaults.sequence,
  }
  assert_true(prepared_client_effect_published_store_selected(owner))
  assert_true(
    prepared_client_effect_measurement_storage(input, limits) is Ok(_),
  )
  let measured = measure_prepared_client_effect_compilation_construction(
    input, manifests, limits,
  ).unwrap()
  assert_true(client_effect_compilation_construction_matches(measured, owner))
  let geometry = client_effect_compilation_construction_geometry(measured)
  let (content_geometry, _) = geometry.terminal_content.unwrap()
  assert_true(content_geometry.prefix is None)
  assert_true(content_geometry.input_edge is None)
  assert_eq(content_geometry.nodes, [content_geometry.node])
  assert_true(content_geometry.edges.is_empty())
  let compiled = issue_selected_client_effect_compilation(
    selection,
    manifests,
    defaults.sequence,
    limits.max_facts,
    limits.max_witnesses,
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
    None,
    geometry.executable_plan,
  ).unwrap()
  let graph = @strategy.checked_effect_computation_graph(owner.graph)
  let content = compiled.compiled.serialization.unwrap()
  assert_true(physical_equal(content.owner.graph, graph))
  let receiver = content.result_receiver.unwrap()
  assert_true(physical_equal(receiver.graph, graph))
  assert_eq(receiver.task, content.task)
  assert_eq(
    @strategy_view.graph_task_operation_receiving_slot(
      graph,
      content.task,
      @lower.serialization_owner(content.barrier),
      content.step,
      0,
    ),
    Some(receiver.slot),
  )
  let (producer, source_step) = client_serialization_relation_producer(
    graph,
    content.task,
    content.barrier,
  ).unwrap()
  let input = assert_composed_infer_input(
    graph,
    producer,
    @pipeline.Step(source_step),
    content.task,
    @execution.OperationOperand(content.step, 0),
  )
  let values = issue_prepared_client_task_fragment(
    content.owner,
    producer,
    defaults.sequence,
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  ).unwrap()
  let plan = parse_plan_identity_value(
    compiled.compiled.plan.plan.wire,
    limits.max_executable_plan_bytes,
    limits.max_nodes,
    limits.max_depth,
  ).unwrap()
  assert_composed_infer_plan_input(plan, graph, input, values, content.input)

  let account_scope = "sha256:" + "a".repeat(64)
  let expires_at = "2026-10-10T00:00:00.000Z"
  let allowed = issue_client_effect_allowed_run(
    compiled,
    account_scope,
    "sha256:" + "b".repeat(64),
    expires_at,
  ).unwrap()
  let definition = issue_client_effect_run_definition(
    allowed, "store-selection-scope", "store-selection-run", "2026-10-09T00:00:00.000Z",
    expires_at,
  ).unwrap()
  let request = prepare_client_original_effect_request_identity(
    owner, account_scope, "store-selection-caller",
  ).unwrap()
  let saved = issue_prepared_client_effect_run_materials(
    allowed,
    definition,
    request=Some(request),
    before_body=(_, _, _, _) => true,
  ).unwrap()

  let mut restored_construction = None
  let original_run = @publication.publication_contract_identity(definition)
  let (_, _, effect_limits) = local_update_normalization_fixture()
  let restore = (
    run_limits : ClientValuesRunMaterialsLimits,
    before_compilation,
  ) => {
    admit_client_effect_run_materials(
      saved,
      original_run,
      { text_time: false, veca: false, },
      { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
      manifests,
      run_limits.with_sequence(CheckedValues),
      effect_limits,
      expected_request=Some(request),
      graph=false,
      before_typed_environment=None,
      before_compilation~,
    )
  }
  let bytes = @utf8.encode(compiled.compiled.plan.plan.wire).length()
  let wire_only = restore(defaults, None).unwrap()
  assert_eq(
    wire_only.compilation.compiled.plan.plan.wire,
    compiled.compiled.plan.plan.wire,
  )
  assert_eq(
    @publication.publication_contract_identity(wire_only.run_definition),
    original_run,
  )
  let cap = bytes => {
    let preparation = defaults.preparation
    let checking = preparation.checking
    let compilation = checking.compilation
    {
      ..defaults,
      preparation: {
        ..preparation,
        checking: {
          ..checking,
          compilation: {
            ..compilation,
            artifacts: { ..compilation.artifacts, bytes, },
          },
        },
      },
    }
  }
  let exact_wire_only = restore(cap(bytes), None).unwrap()
  assert_eq(
    exact_wire_only.compilation.compiled.plan.plan.wire,
    compiled.compiled.plan.plan.wire,
  )
  assert_true(restore(cap(bytes - 1), None) is Err(Compilation(Plan(Encoding))))
  let restored = restore(
    defaults,
    Some(input => {
      measure_prepared_client_effect_compilation_construction(
        input,
        manifests,
        { ..limits, max_executable_plan_bytes: bytes, },
      )
      .map(construction => {
        restored_construction = Some(construction)
        construction
      })
      .map_err(_ => Compilation(Encoding))
    }),
  ).unwrap()
  assert_true(
    restore(
      defaults,
      Some(input => {
        measure_prepared_client_effect_compilation_construction(
          input,
          manifests,
          { ..limits, max_executable_plan_bytes: bytes - 1, },
        ).map_err(_ => Compilation(Encoding))
      }),
    )
    is Err(Compilation(Plan(Encoding))),
  )
  assert_true(
    restore(defaults, Some(_ => Ok(restored_construction.unwrap())))
    is Err(Binding(ForeignCompilation)),
  )
  assert_eq(
    restored.compilation.compiled.plan.plan.cid,
    compiled.compiled.plan.plan.cid,
  )
  assert_eq(
    @publication.publication_contract_identity(restored.run_definition),
    original_run,
  )
  assert_eq(restored.request, Some(request))
  assert_eq(
    prepared_client_effect_target_selections(restored.prepared),
    prepared_client_effect_target_selections(owner),
  )
  assert_true(
    client_effect_compilation_construction_matches(
      restored_construction.unwrap(),
      restored.prepared,
    ),
  )
  assert_true(
    restored.compilation.compiled.serialization is Some(content) &&
    physical_equal(
      content.owner.graph,
      @strategy.checked_effect_computation_graph(restored.prepared.graph),
    ),
  )
}

///|
test "source-free published STORE selects the same checked Model to Content edge" {
  let prepared = published_selection_prepare(model_content=true).unwrap()
  let graph = @strategy.checked_effect_computation_graph(prepared.graph)
  assert_true(@strategy.graph_source_free_inputs_complete(graph))
  assert_true(prepared_client_effect_published_store_selected(prepared))
  let occurrence = prepared_client_effect_infer_occurrence(prepared).unwrap()
  let (task, step) = client_terminal_model_content_coordinates(occurrence).unwrap()
  assert_eq(prepared_client_effect_serialization_occurrences(prepared), [
    (task, step),
  ])
  let barrier = prepare_client_effect_serialization(
    prepared,
    task,
    step,
    max_work=10000,
  ).unwrap()
  let producer = client_serialization_relation_producer(graph, task, barrier)
  let (producer_task, producer_step) = producer.unwrap()
  let (model_task, stage, model_step) = client_infer_occurrence_coordinates(
    occurrence,
  )
  let model_output = client_infer_occurrence_output_step(occurrence).unwrap()
  let target = @pipeline.serialization_order_input(
    @lower.serialization_order(barrier),
  )
  assert_eq(target, @pipeline.Step(producer_step))
  assert_true(model_task != producer_task)
  assert_composed_infer_input(
    graph,
    model_task,
    @pipeline.Step(model_output),
    producer_task,
    @execution.OperationOperand(producer_step, 0),
  )
  |> ignore
  assert_composed_infer_input(
    graph,
    producer_task,
    target,
    task,
    @execution.OperationOperand(step, 0),
  )
  |> ignore
  assert_eq(
    Some(producer_task),
    @strategy.graph_stage_operation_task(graph, stage, producer_step),
  )
  assert_true(
    client_serialization_relation_producer(graph, producer_task, barrier)
    is None,
  )
  let sequence = @lower.prepare_serialization_input_sequence(
    barrier,
    run_materials_limits().sequence,
    producer=Some(producer_step),
  ).unwrap()
  assert_true(@lower.sequence_matches_serialization_sort(sequence, barrier))
  assert_true(producer_task != task)
  assert_true(
    @lower.sequence_step(sequence, model_step)
    is Some(@lower.CompletedProducerBoundary(_)),
  )
  assert_true(
    @lower.sequence_step(sequence, producer_step)
    is Some(@lower.CompletedProducerBoundary(selected)) &&
    selected == producer_step,
  )
}

///|
fn published_selection_run(
  prepared : PreparedClientEffectComputation,
) -> (
  ClientEffectAllowedRun,
  @publication.PublicationContract,
  ClientRequestIdentity,
) {
  let bounds = run_materials_limits()
  let compilation = issue_prepared_client_effect_compilation(
    prepared,
    run_materials_manifests(),
    bounds.sequence,
    bounds.max_sequence_steps,
    bounds.max_sequence_work,
    bounds.max_evidence_bytes,
    bounds.max_evidence_nodes,
    bounds.max_evidence_depth,
    source_free_policy=None,
  ).unwrap()
  let allowed = issue_client_effect_allowed_run(
    compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2026-10-10T00:00:00.000Z",
  ).unwrap()
  let definition = issue_client_effect_run_definition(
    allowed, "store-selection-scope", "store-selection-run", "2026-10-09T00:00:00.000Z",
    "2026-10-10T00:00:00.000Z",
  ).unwrap()
  let request = prepare_client_effect_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "store-selection-caller",
    source_free_caller_input_intent_cid(),
  ).unwrap()
  (allowed, definition, request)
}

///|
fn published_selection_mixed_materials_admit(
  wire : String,
  run_cid : String,
  request : ClientRequestIdentity,
) -> Result[ClientEffectRunMaterials, ClientEffectRunMaterialsIssue] {
  let (_, _, original_limits) = local_update_normalization_fixture()
  let limits = {
    ..original_limits,
    max_members: 2,
    effects: { ..original_limits.effects, max_members: 2, },
  }
  admit_client_effect_run_materials(
    wire,
    run_cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
    run_materials_manifests(),
    explicit_client_effect_material_limits(run_materials_limits()),
    limits,
    expected_request=Some(request),
    graph=false,
    before_typed_environment=None,
    before_compilation=None,
  )
}

///|
test "published STORE selection preserves independent eight-field bytes and Plan Run projection" {
  let prepared = published_selection_prepare().unwrap()
  let expected =
    #|[{"check_environment_cid":"sha256:e37fcd7156e160b1bc76222165d3bc839b8cf49e39302cf735423c86aaa1488d","effect_id":"save","installation_binding_cid":"sha256:8888888888888888888888888888888888888888888888888888888888888888","installation_owner_cid":"sha256:83a8d70240b5ff70509fe61c30e141a5ab8caf859a48e1ae9605dc69df4763c7","mapping_cid":"sha256:099095124044b1d8e07c947c97b7eae00a18b35df18573ba6b569441451aae7a","mapping_ref":"mapping:fixture.archive.v1","stage_index":0,"target_ref":"connector://storage/archive"}]
  assert_eq(prepared_client_effect_target_selections(prepared), Some(expected))
  let original = client_effect_target_selection_original(prepared)[0]
  assert_eq(
    client_effect_target_selection_cid(original),
    "sha256:f690abf364c1b44ffd6788c49ec6c2befd0d0529ad509a1ac9903f876fbbd932",
  )
  let (allowed, definition, request) = published_selection_run(prepared)
  assert_eq(
    @publication.publication_contract_effect_target_selections_cid(definition),
    Some(
      "sha256:f690abf364c1b44ffd6788c49ec6c2befd0d0529ad509a1ac9903f876fbbd932",
    ),
  )
  assert_true(
    client_effect_target_selection_matches_run(original, prepared, definition),
  )
  let material = issue_prepared_client_effect_run_materials(
    allowed,
    definition,
    request=Some(request),
    before_body=(_, _, _, _) => true,
  ).unwrap()
  let restored = target_selection_materials_admit(
    material,
    @publication.publication_contract_identity(definition),
    Some(request),
  ).unwrap()
  assert_eq(
    restore_client_effect_run_target_selections(restored).unwrap(),
    Some(expected),
  )
  assert_eq(
    issue_prepared_client_effect_run_materials(
      restored.allowed,
      restored.run_definition,
      request=restored.request,
      before_body=(_, _, _, _) => true,
    ).unwrap(),
    material,
  )
  assert_false(
    client_effect_target_selection_matches_prepared(original, restored.prepared),
  )
}

///|
test "valid mixed UPDATE and published STORE keep ordered separate original occurrences" {
  let admitted = published_selection_prepare(mixed=true)
  assert_eq(
    admitted
    .map(_ => ())
    .map_err(issue => {
      match issue {
        Syntax(_) => "syntax"
        Candidate(_) => "candidate"
        RequestValuePolicies(_) => "request_value_policies"
        RequestValuePolicyConstruction => "request_value_policy_construction"
        ReadOnlyEffect => "read_only_effect"
        Mapping(_) => "mapping"
        Static(_) => "static"
        Stage(_) => "stage"
        Graph(_) => "graph"
        TargetSelection(_) => "selection"
      }
    }),
    Ok(()),
  )
  let prepared = admitted.unwrap()
  assert_false(prepared_client_effect_published_store_selected(prepared))
  let expected =
    #|[{"check_environment_cid":"sha256:e37fcd7156e160b1bc76222165d3bc839b8cf49e39302cf735423c86aaa1488d","effect_id":"save","installation_binding_cid":"sha256:8888888888888888888888888888888888888888888888888888888888888888","installation_owner_cid":"sha256:83a8d70240b5ff70509fe61c30e141a5ab8caf859a48e1ae9605dc69df4763c7","mapping_cid":"sha256:099095124044b1d8e07c947c97b7eae00a18b35df18573ba6b569441451aae7a","mapping_ref":"mapping:fixture.archive.v1","stage_index":0,"target_ref":"connector://storage/archive"},{"check_environment_cid":"sha256:e37fcd7156e160b1bc76222165d3bc839b8cf49e39302cf735423c86aaa1488d","effect_id":"update","installation_binding_cid":"sha256:6666666666666666666666666666666666666666666666666666666666666666","installation_owner_cid":"sha256:9fb1b923109be7230392d96d2dd4f3e62dc6ba6a661a8c218148e7858142d506","mapping_cid":"sha256:099095124044b1d8e07c947c97b7eae00a18b35df18573ba6b569441451aae7a","mapping_ref":"mapping:fixture.archive.v1","stage_index":0,"target_ref":"connector://storage/archive"}]
  assert_eq(prepared_client_effect_target_selections(prepared), Some(expected))
  let original = client_effect_target_selection_original(prepared)[0]
  assert_eq(
    client_effect_target_selection_cid(original),
    "sha256:af012aae1b4820a4cd5059656e93b71842e0c041579ed4e8417cc46ff8f5ff68",
  )
  assert_eq(
    admit_client_effect_target_selections(prepared.candidate, expected).unwrap().wire,
    expected,
  )
  let (allowed, definition, request) = published_selection_run(prepared)
  let material = issue_prepared_client_effect_run_materials(
    allowed,
    definition,
    request=Some(request),
    before_body=(_, _, _, _) => true,
  ).unwrap()
  let restored = published_selection_mixed_materials_admit(
    material,
    @publication.publication_contract_identity(definition),
    request,
  ).unwrap()
  assert_eq(
    restore_client_effect_run_target_selections(restored).unwrap(),
    Some(expected),
  )
}

///|
test "mixed selection retains the explicit static member ceiling" {
  let bounded = published_selection_prepare(mixed=true, member_limit=1)
  assert_true(bounded is Err(Candidate(Headers(_))))
}

///|
test "published STORE refuses equivalent foreign Environment publication and missing original context" {
  assert_true(
    published_selection_prepare(foreign_publication=true)
    is Err(TargetSelection(ForeignEnvironment)),
  )
  let absent = published_selection_prepare(selected=false).unwrap()
  assert_eq(prepared_client_effect_target_selections(absent), None)
  let present = published_selection_prepare().unwrap()
  assert_false(prepared_client_effect_published_store_selected(absent))
  assert_true(prepared_client_effect_published_store_selected(present))
  assert_true(
    issue_prepared_client_effect_selected_normalization(
      absent,
      allow_registered_command=true,
    )
    is Err(Inventory(ProfileNotInstalled)),
  )
  assert_true(
    issue_prepared_client_effect_selected_normalization(
      present,
      allow_registered_command=true,
    )
    is Ok(_),
  )
  guard prepared_client_effect_target_member(present, 0, "save")
    is Some(selected) &&
    client_effect_member_descriptor(present, 0, "save", 100)
    is Ok((_, _, _, kind, _, command, _, _, _)) else {
    fail("missing original published STORE or checked Command")
  }
  assert_eq(selected.target_ref, "connector://storage/archive")
  assert_eq(kind, "file")
  assert_not_eq(selected.mapping_cid, command)
  assert_true(prepared_client_effect_target_member(absent, 0, "save") is None)
  let original = client_effect_target_selection_original(present)[0]
  assert_false(
    client_effect_target_selection_matches_prepared(original, absent),
  )
}

///|
test "published STORE restore rejects substituted occurrence Mapping environment and original Run" {
  let prepared = published_selection_prepare().unwrap()
  let selection = prepared_client_effect_target_selections(prepared).unwrap()
  for
    replacement in [
      selection.replace(
        old="\"effect_id\":\"save\"",
        new="\"effect_id\":\"other\"",
      ),
      selection.replace(old="\"stage_index\":0", new="\"stage_index\":1"),
      selection.replace(
        old="connector://storage/archive",
        new="connector://storage/other",
      ),
      selection.replace(
        old="mapping:fixture.archive.v1",
        new="mapping:fixture.other.v1",
      ),
      selection.replace(
        old="sha256:099095124044b1d8e07c947c97b7eae00a18b35df18573ba6b569441451aae7a",
        new="sha256:" + "f".repeat(64),
      ),
      selection.replace(
        old="sha256:e37fcd7156e160b1bc76222165d3bc839b8cf49e39302cf735423c86aaa1488d",
        new="sha256:" + "f".repeat(64),
      ),
    ] {
    assert_true(
      admit_client_effect_target_selections(prepared.candidate, replacement)
      is Err(_),
    )
  }
  let (allowed, definition, request) = published_selection_run(prepared)
  let material = issue_prepared_client_effect_run_materials(
    allowed,
    definition,
    request=Some(request),
    before_body=(_, _, _, _) => true,
  ).unwrap()
  for
    replacement in [
      None,
      Some("[]"),
      Some(
        selection.replace(
          old="sha256:83a8d70240b5ff70509fe61c30e141a5ab8caf859a48e1ae9605dc69df4763c7",
          new="sha256:" + "f".repeat(64),
        ),
      ),
      Some(
        selection.replace(
          old="sha256:" + "8".repeat(64),
          new="sha256:" + "f".repeat(64),
        ),
      ),
    ] {
    let changed = target_selection_replace_field(
      material, "effect_target_selections_json", replacement,
    )
    assert_true(
      target_selection_materials_admit(
        changed,
        @publication.publication_contract_identity(definition),
        Some(request),
      )
      is Err(_),
    )
  }
  assert_true(
    target_selection_materials_admit(
      material,
      "sha256:" + "f".repeat(64),
      Some(request),
    )
    is Err(RunMismatch),
  )
}

///|
test "published STORE saved preparation retains original selection without current alias resolution" {
  let prepared = published_selection_prepare().unwrap()
  let (allowed, definition, request) = published_selection_run(prepared)
  let wire = issue_prepared_client_effect_run_materials(
    allowed,
    definition,
    request=Some(request),
    before_body=(_, _, _, _) => true,
  ).unwrap()
  let restored = target_selection_materials_admit(
    wire,
    @publication.publication_contract_identity(definition),
    Some(request),
  ).unwrap()
  assert_eq(
    restore_client_effect_run_target_selections(restored).unwrap(),
    prepared_client_effect_target_selections(prepared),
  )
  assert_eq(
    issue_prepared_client_effect_run_materials(
      restored.allowed,
      restored.run_definition,
      request=restored.request,
      before_body=(_, _, _, _) => true,
    ).unwrap(),
    wire,
  )
}

///|
test "published STORE current facts refuse UPDATE purpose foreign original and changed generation" {
  let prepared = published_selection_prepare().unwrap()
  let original = client_effect_target_selection_original(prepared)[0]
  let current =
    #|[{"installation":{"cid":"sha256:83a8d70240b5ff70509fe61c30e141a5ab8caf859a48e1ae9605dc69df4763c7","wire":"{\"binding_cid\":\"sha256:8888888888888888888888888888888888888888888888888888888888888888\",\"connection\":\"fixture\",\"connector_registration\":\"store_target_fixture\",\"connector_revision\":\"store_target_fixture/0.1\",\"continuation_binding\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"profile\":{\"continuation\":\"actql-installed-row-effect-continuation/0.1\",\"continuationBinding\":\"binding_cid\",\"dispatch\":\"actql-installed-row-effect-dispatch/0.1\",\"recovery\":\"actql-installed-row-effect-recovery/0.1\",\"source\":\"actql-installed-row-effect-source/0.1\",\"targetCheck\":\"actql-installed-row-effect-check/0.1\",\"unit\":\"actql-installed-row-effect-unit/0.1\"},\"runtime_bundle_cid\":\"sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd\"}"},"store":true,"mappings":[{"target":"connector://storage/archive","mappingRef":"mapping:fixture.archive.v1","mappingCid":"sha256:099095124044b1d8e07c947c97b7eae00a18b35df18573ba6b569441451aae7a","store":true}]}]
  assert_true(
    client_effect_target_selection_current(original, prepared, current),
  )
  assert_false(
    client_effect_target_selection_current(
      original,
      prepared,
      current.replace(old="\"store\":true", new="\"update\":true"),
    ),
  )
  let foreign = published_selection_prepare().unwrap()
  assert_false(
    client_effect_target_selection_current(original, foreign, current),
  )
  assert_false(
    client_effect_target_selection_current(
      original,
      prepared,
      current.replace(
        old="sha256:83a8d70240b5ff70509fe61c30e141a5ab8caf859a48e1ae9605dc69df4763c7",
        new="sha256:" + "f".repeat(64),
      ),
    ),
  )
  assert_false(
    client_effect_target_selection_current(
      original,
      prepared,
      current.replace(
        old="store_target_fixture/0.1",
        new="store_target_fixture/other",
      ),
    ),
  )
  assert_false(client_effect_target_selection_current(original, prepared, "[]"))
}

///|
test "mixed current selection checks each original purpose without UPDATE spoofing" {
  let prepared = published_selection_prepare(mixed=true).unwrap()
  let original = client_effect_target_selection_original(prepared)[0]
  let current =
    #|[{"installation":{"cid":"sha256:83a8d70240b5ff70509fe61c30e141a5ab8caf859a48e1ae9605dc69df4763c7","wire":"{\"binding_cid\":\"sha256:8888888888888888888888888888888888888888888888888888888888888888\",\"connection\":\"fixture\",\"connector_registration\":\"store_target_fixture\",\"connector_revision\":\"store_target_fixture/0.1\",\"continuation_binding\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"profile\":{\"continuation\":\"actql-installed-row-effect-continuation/0.1\",\"continuationBinding\":\"binding_cid\",\"dispatch\":\"actql-installed-row-effect-dispatch/0.1\",\"recovery\":\"actql-installed-row-effect-recovery/0.1\",\"source\":\"actql-installed-row-effect-source/0.1\",\"targetCheck\":\"actql-installed-row-effect-check/0.1\",\"unit\":\"actql-installed-row-effect-unit/0.1\"},\"runtime_bundle_cid\":\"sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd\"}"},"store":true,"mappings":[{"target":"connector://storage/archive","mappingRef":"mapping:fixture.archive.v1","mappingCid":"sha256:099095124044b1d8e07c947c97b7eae00a18b35df18573ba6b569441451aae7a","store":true}]},{"installation":{"cid":"sha256:9fb1b923109be7230392d96d2dd4f3e62dc6ba6a661a8c218148e7858142d506","wire":"{\"binding_cid\":\"sha256:6666666666666666666666666666666666666666666666666666666666666666\",\"connection\":\"fixture\",\"connector_registration\":\"update_target_fixture\",\"connector_revision\":\"update_target_fixture/0.1\",\"continuation_binding\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"profile\":{\"continuation\":\"actql-installed-row-effect-continuation/0.1\",\"continuationBinding\":\"binding_cid\",\"dispatch\":\"actql-installed-row-effect-dispatch/0.1\",\"recovery\":\"actql-installed-row-effect-recovery/0.1\",\"source\":\"actql-installed-row-effect-source/0.1\",\"targetCheck\":\"actql-installed-row-effect-check/0.1\",\"unit\":\"actql-installed-row-effect-unit/0.1\"},\"runtime_bundle_cid\":\"sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd\"}"},"update":true,"mappings":[{"target":"connector://storage/archive","mappingRef":"mapping:fixture.archive.v1","mappingCid":"sha256:099095124044b1d8e07c947c97b7eae00a18b35df18573ba6b569441451aae7a","update":true}]}]
  let only_store =
    #|[{"installation":{"cid":"sha256:83a8d70240b5ff70509fe61c30e141a5ab8caf859a48e1ae9605dc69df4763c7","wire":"{\"binding_cid\":\"sha256:8888888888888888888888888888888888888888888888888888888888888888\",\"connection\":\"fixture\",\"connector_registration\":\"store_target_fixture\",\"connector_revision\":\"store_target_fixture/0.1\",\"continuation_binding\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"profile\":{\"continuation\":\"actql-installed-row-effect-continuation/0.1\",\"continuationBinding\":\"binding_cid\",\"dispatch\":\"actql-installed-row-effect-dispatch/0.1\",\"recovery\":\"actql-installed-row-effect-recovery/0.1\",\"source\":\"actql-installed-row-effect-source/0.1\",\"targetCheck\":\"actql-installed-row-effect-check/0.1\",\"unit\":\"actql-installed-row-effect-unit/0.1\"},\"runtime_bundle_cid\":\"sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd\"}"},"store":true,"mappings":[{"target":"connector://storage/archive","mappingRef":"mapping:fixture.archive.v1","mappingCid":"sha256:099095124044b1d8e07c947c97b7eae00a18b35df18573ba6b569441451aae7a","store":true}]}]
  assert_true(
    client_effect_target_selection_current(original, prepared, current),
  )
  assert_false(
    client_effect_target_selection_current(original, prepared, only_store),
  )
  assert_false(
    client_effect_target_selection_current(
      original,
      prepared,
      current.replace(old="\"store\":true", new="\"update\":true"),
    ),
  )
}
