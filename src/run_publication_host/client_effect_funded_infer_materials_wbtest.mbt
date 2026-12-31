///|
test "funded single Model materials preserve original bytes and stop before execution projection" {
  let (_, allowed, definition, request) = selected_infer_original_fixture()
  let ordinary = issue_prepared_client_effect_run_materials(
    allowed,
    definition,
    request=Some(request),
    before_body=(_, _, _, _) => true,
  ).unwrap()
  let seen : Array[String] = []
  let funded = issue_prepared_client_effect_run_materials(
    allowed,
    definition,
    request=Some(request),
    before_body=fn(purpose, _, _, _) {
      seen.push(purpose)
      true
    },
  ).unwrap()
  assert_eq(funded, ordinary)
  assert_eq(seen.filter(value => value == "model_execution"), [
    "model_execution",
  ])
  seen.clear()
  assert_true(
    issue_prepared_client_effect_run_materials(
      allowed,
      definition,
      request=Some(request),
      before_body=fn(purpose, _, _, _) {
        seen.push(purpose)
        purpose != "model_execution"
      },
    )
    is Err(Input(MaterialsConstructionRefused("model_execution"))),
  )
  assert_eq(seen.last(), Some("model_execution"))
  assert_false(seen.contains("run_materials"))
}

///|
test "funded plural Model materials keep complete original inventory without graph reissuance" {
  let (_, allowed, definition, request) = plural_effect_infer_fixture()
  let compilation = allowed.compilation
  let limits = run_materials_limits()
  let seen : Array[String] = []
  let materials = issue_prepared_client_effect_run_materials(
    allowed,
    definition,
    request=Some(request),
    before_body=fn(purpose, _, _, _) {
      seen.push(purpose)
      true
    },
  ).unwrap()
  assert_eq(
    seen.filter(value => {
      value == "model_inventory" || value == "model_execution"
    }),
    ["model_inventory", "model_execution", "model_execution"],
  )
  guard @json.parse(materials) is Object(fields) &&
    fields.get("infer_execution_contracts_json") is Some(String(inventory)) else {
    fail("issued Effect Model inventory")
  }
  let restored = read_plural_client_infer_run_graphs(
    KeyedEffect(compilation.owner),
    inventory,
    limits,
  ).unwrap()
  assert_eq(restored.length(), compilation.compiled.infers.length())
  for index, original in compilation.compiled.infers {
    assert_eq(restored[index].graph.wire, original.graph.wire)
  }
  seen.clear()
  assert_true(
    client_effect_original_infer_inputs(compilation, before_body=fn(
      purpose,
      _,
      _,
      _,
    ) {
      seen.push(purpose)
      false
    })
    is Err(Input(MaterialsConstructionRefused("model_inventory"))),
  )
  assert_eq(seen, ["model_inventory"])
  seen.clear()
  assert_true(
    client_effect_original_infer_inputs(compilation, before_body=fn(
      purpose,
      _,
      _,
      _,
    ) {
      seen.push(purpose)
      purpose != "model_execution"
    })
    is Err(Input(MaterialsConstructionRefused("model_execution"))),
  )
  assert_eq(seen, ["model_inventory", "model_execution"])
  let first = compilation.compiled.infers[0]
  let substituted = { ..first, graph: { ..first.graph, }, }
  let copied = {
    ..compilation,
    compiled: {
      ..compilation.compiled,
      infers: [substituted, compilation.compiled.infers[1]],
    },
  }
  assert_true(
    client_effect_original_infer_inputs(copied, before_body=(_, _, _, _) => true)
    is Err(Compilation(ForeignInferOwner)),
  )
}

///|
test "funded source-free policy admission keeps the same complete policy and refuses first" {
  let (base, environment, limits) = client_composed_effect_base_fixture()
  let document = base.replace(
    old="\"as\":\"selected\"}],",
    new="\"as\":\"seed\"},{\"serialize\":{\"format\":\"jsonl\",\"fields\":[\"value\"],\"name\":\"out.jsonl\",\"preserve_order\":true,\"bounds\":{\"max_rows\":2,\"max_bytes\":128}},\"as\":\"attachment\"},{\"derive\":{\"value\":{\"literal\":1}},\"as\":\"selected\"}],",
  )
  let prepared = prepare_client_effect_computation(
    Unsubmitted,
    document,
    Json,
    environment,
    None,
    [],
    // Values, SERIALIZE, and its following computation are three Tasks.
    { ..limits, program: { ..limits.program, max_tasks: 3, }, },
  ).unwrap()
  let bounds = run_materials_limits()
  let policy = serialization_plan_test_policy()
  let compilation = issue_prepared_client_effect_compilation(
    prepared,
    run_materials_manifests(),
    bounds.sequence,
    1000,
    10000,
    1000000,
    100000,
    100,
    source_free_policy=Some(policy),
  ).unwrap()
  let expected = client_effect_original_source_free_policy_input(compilation)
    .unwrap()
    .unwrap()
  let seen : Array[String] = []
  assert_eq(
    client_effect_original_source_free_policy_input(
      compilation,
      before_body=Some(fn(purpose, _, _, _) {
        seen.push(purpose)
        true
      }),
    ).unwrap(),
    Some(expected),
  )
  assert_eq(seen, ["source_free_policy_read"])
  assert_eq(
    expected.0,
    @publication.captured_effect_dependency_body_cid(policy),
  )
  assert_eq(
    expected.1,
    @publication.captured_effect_dependency_body_json(policy),
  )
  seen.clear()
  assert_true(
    client_effect_original_source_free_policy_input(
      compilation,
      before_body=Some(fn(purpose, _, _, _) {
        seen.push(purpose)
        false
      }),
    )
    is Err(Input(MaterialsConstructionRefused("source_free_policy_read"))),
  )
  assert_eq(seen, ["source_free_policy_read"])
}

///|
test "funded Model inventory rejects replaced execution against its sealed original barrier" {
  let (_, allowed, _, _) = plural_effect_infer_fixture()
  let compilation = allowed.compilation
  let original = compilation.compiled.infers[0]
  let execution = original.execution
  let usage = @environment.model_execution_usage(execution)
  let out = @encode.writer(usage.0, usage.1, 64)
  @syntax.emit_admitted_source_value(
    @environment.model_execution_source(execution),
    out,
  )
  guard @json.parse(@encode.finish(out)) is Object(fields) else {
    fail("execution fixture")
  }
  fields.remove("self_cid")
  fields["max_total_wire_bytes"] = 1024
  let (_, cid) = source_extent_json(Json::object(fields))
  fields["self_cid"] = Json(cid)
  let (wire, _) = source_extent_json(Json::object(fields))
  let foreign = @environment.read_model_execution_contract(
    @environment.model_execution_task(execution),
    @utf8.encode(wire),
    cid,
    { max_bytes: 10000, max_nodes: 1000, max_depth: 64, max_members: 100, },
    100000,
  ).unwrap()
  assert_true(
    @environment.model_execution_cid(foreign) !=
    @environment.model_execution_cid(execution),
  )
  let changed = { ..original, execution: foreign, }
  assert_true(physical_equal(changed.graph, original.original_graph))
  assert_false(
    client_funded_graph_original_bindings(compilation.compiled, 0, changed),
  )
  let copied = {
    ..compilation,
    compiled: {
      ..compilation.compiled,
      infers: [changed, compilation.compiled.infers[1]],
    },
  }
  let seen : Array[String] = []
  assert_true(
    client_effect_original_infer_inputs(copied, before_body=fn(
      purpose,
      _,
      _,
      _,
    ) {
      seen.push(purpose)
      true
    })
    is Err(Compilation(ForeignInferOwner)),
  )
  assert_eq(seen, ["model_inventory"])
}

///|
test "funded independent Effect Models retain their shared compiled Lookup original" {
  let (pure, profile) = shared_lookup_model_program(declared=true)
  let prepared = keyed_effect_original_prepared_fixture(
    prepared_client_composed_infer_occurrences(pure).unwrap()[0],
    2,
  )
  let occurrences = prepared_client_effect_infer_occurrences(prepared).unwrap()
  assert_eq(occurrences.length(), 2)
  let limits = run_materials_limits()
  let graphs = occurrences.map(occurrence => {
    let acquisition = select_client_effect_model_keyed_acquisition(
        prepared, occurrence,
      )
      .unwrap()
      .unwrap()
    issue_installed_client_composed_infer_plan_graph(
      occurrence,
      client_infer_graph_test_execution(
        occurrence.owner,
        occurrence=Some(occurrence),
      ),
      limits.sequence,
      limits.max_evidence_bytes,
      limits.max_evidence_nodes,
      limits.max_evidence_depth,
      keyed_native_read=Some((acquisition, profile)),
    ).unwrap()
  })
  let compile = infers => {
    issue_prepared_client_effect_compilation(
      prepared,
      run_materials_manifests(),
      limits.sequence,
      limits.max_sequence_steps,
      limits.max_sequence_work,
      limits.max_evidence_bytes,
      limits.max_evidence_nodes,
      limits.max_evidence_depth,
      infers~,
      source_free_policy=None,
    )
  }
  let compilation = compile(graphs).unwrap()
  let first = graphs[0].keyed.unwrap().component
  let second = graphs[1].keyed.unwrap().component
  assert_true(
    physical_equal(
      first.original.fragments.acquisition.check,
      second.original.fragments.acquisition.check,
    ),
  )
  assert_eq(first.barrier.logical_cid, second.barrier.logical_cid)
  let funded = client_effect_original_infer_inputs(compilation, before_body=(
      _,
      _,
      _,
      _,
    ) => true)
    .unwrap()
    .unwrap()
  let restored = read_plural_client_infer_run_graphs(
    KeyedEffect(prepared),
    funded,
    limits,
  ).unwrap()
  let foreign_prepared = keyed_effect_original_prepared_fixture(
    prepared_client_composed_infer_occurrences(pure).unwrap()[0],
    2,
  )
  let opened = client_infer_plan_native_keyed_acquisition(restored[0]).unwrap()
  let sibling = restored[1]
  assert_false(physical_equal(restored[0], sibling))
  assert_false(
    client_infer_occurrence_matches_plan(sibling.occurrence, restored[0]),
  )
  // The already restored Lookup belongs to one checked acquisition. The
  // second Model has its own restored occurrence, even with one imported Result.
  assert_eq(client_infer_occurrence_result_import_bound(sibling.occurrence), 1)
  let program = @strategy.graph_program(sibling.owner.graph)
  assert_eq(
    client_unit_result_import_at(program, sibling.stage, 0),
    Some((0, "rows")),
  )
  assert_true(model_effect_lookup_receiver_matches(restored[0], opened))
  assert_true(model_effect_lookup_receiver_matches(sibling, opened))
  let foreign_occurrence = prepared_client_effect_infer_occurrences(
      foreign_prepared,
    ).unwrap()[0]
  let foreign = select_client_effect_model_keyed_acquisition(
      foreign_prepared, foreign_occurrence,
    )
    .unwrap()
    .unwrap()
  assert_eq(
    client_keyed_acquisition_coordinates(foreign),
    client_keyed_acquisition_coordinates(opened),
  )
  assert_false(model_effect_lookup_receiver_matches(sibling, foreign))
  for index, graph in restored {
    assert_eq(graph.graph.wire, graphs[index].graph.wire)
    assert_eq(
      graph.keyed.unwrap().component.barrier.logical_cid,
      first.barrier.logical_cid,
    )
    let expected = graphs[index].keyed.unwrap().component.original.fragments.acquisition
    guard select_client_effect_composed_model_keyed_acquisition(prepared, graph)
      is Ok(Some(keyed)) else {
      fail("restored Lookup must retain the checked Effect owner")
    }
    assert_true(physical_equal(keyed.check, expected.check))
    assert_true(
      select_client_effect_composed_model_keyed_acquisition(
        foreign_prepared, graph,
      )
      is Err(ForeignPipeline),
    )
  }
  let original = first.original
  let foreign_cid = graphs[0].barrier_cid
  for
    changed in [
      { ..first, barrier: { ..first.barrier, logical_cid: foreign_cid, }, },
      {
        ..first,
        original: {
          ..original,
          fragments: { ..original.fragments, program: pure, },
        },
      },
      { ..first, original: { ..original, lookup_execution_cid: foreign_cid, }, },
    ] {
    // Both Models refer to the same Lookup, so the Plan still has one node.
    // The compiler must compare that node's issued body with the original.
    let substituted = graphs.map(graph => {
      let lookup = graph.keyed.unwrap()
      { ..graph, keyed: Some({ ..lookup, component: changed, }), }
    })
    assert_true(compile(substituted) is Err(Compilation(ForeignInferOwner)))
  }
}
