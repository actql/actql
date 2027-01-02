///|
test "Source-free Effect Result accepts only the canonical empty acquisition scope" {
  let empty = @publication.seal_publication_contract(
    "acquisition_scope", source_free_effect_result_scope_body, 4096, 64, 8,
  ).unwrap()
  let nonempty = @publication.issue_single_source_acquisition_scope(
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    4096,
    64,
    8,
  ).unwrap()
  assert_true(source_free_effect_result_scope_matches(empty))
  assert_false(source_free_effect_result_scope_matches(nonempty))
}

///|
test "source-free Graph preconsumer borrows the original Run Result policy only" {
  let (_, base, limits) = client_composed_effect_base_fixture()
  let environment = client_composed_effect_test_environment(base)
  let environment_wire = @checked.checking_environment_wire(environment)
  let writer = @encode.writer(100000, 10000, 64)
  @environment.emit(environment_wire, writer)
  let body = @encode.finish(writer)
    .replace(
      old="\"evidence_bundle_cid\":\"" +
        @environment.cid(environment_wire) +
        "\",",
      new="",
    )
    .replace(
      old="\"max_graph_input_edges\":",
      new="\"max_graph_construction_edges\":1000,\"max_graph_construction_input_rows\":1000," +
        "\"max_graph_construction_nodes\":1000,\"max_graph_input_edges\":",
    )
  let unsigned = parse_plan_identity_value(body, 100000, 10000, 64).unwrap()
  let cid = @canonical.cid_value(unsigned, 100000, 10000, 64)
  let wire = @canonical.stringify_value(
    @canonical.object_with_string_field(unsigned, "evidence_bundle_cid", cid).unwrap(),
    100000,
    10000,
    64,
  )
  let environment = admit_client_check_environment(
    wire,
    cid,
    { text_time: false, veca: false, },
    { rela: true, sga: true, tea: false, calendar: false, text_rank: false, },
    graph=true,
  ).unwrap()
  let document =
    #|{"version":"actql/0.1","id":"graph-effect-policy","stages":[{
    #|  "id":"graph_rows","inputs":{},"steps":[
    #|    {"values":{"schema":{"source_id":{"type":"string","nullable":false},"text":{"type":"string","nullable":false},"amount":{"type":"number","nullable":false}},"rows":[{"source_id":"a","text":"original","amount":1}]},"as":"seed"},
    #|    {"graph":{"version":"actql-graph-constructor/0.1","nodes":[{"name":"Record","from":"seed","key":["source_id"],"labels":[{"name":"Record","properties":{"mode":"columns","columns":[{"from":"text","to":"text"},{"from":"amount","to":"amount"}]}}]}],"edges":[]},"as":"graph"},
    #|    {"from":"graph","node_rows":{"definition":"Record"}},
    #|    {"select":[{"id":"source_id"},"text","amount"],"as":"selected"}],
    #|  "results":{"rows":{"from":"selected","fields":["id","text","amount"]}}
    #|},{"id":"values_rows","inputs":{},"steps":[
    #|    {"values":{"schema":{"id":{"type":"string","nullable":false},"text":{"type":"string","nullable":false}},"rows":[{"id":"a","text":"joined"}]},"as":"seed"}],
    #|  "results":{"ids":{"from":"seed","fields":["id"]},"text_rows":{"from":"seed","fields":["id","text"]}}
    #|},{"id":"classify","inputs":{"rows":{"result":{"stage":"graph_rows","result":"rows"}},"ids":{"result":{"stage":"values_rows","result":"ids"}},"text_rows":{"result":{"stage":"values_rows","result":"text_rows"}}},"steps":[
    #|    {"from":"rows","join":{"with":"ids","kind":"inner","cardinality":"one_to_one","on":[{"left":"id","right":"id"}],"select":{"id":"left.id","amount":"left.amount"}},"as":"filtered"},
    #|    {"from":"filtered","join":{"with":"text_rows","kind":"inner","cardinality":"one_to_one","on":[{"left":"id","right":"id"}],"select":{"id":"left.id","amount":"left.amount","text":"right.text"}},"as":"input"},
    #|    {"assert_rows":{"unique_by":["id"]},"as":"checked"},
    #|    {"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"inferred"},
    #|    {"join":{"with":"checked","kind":"inner","cardinality":"one_to_one","on":[{"left":"id","right":"id"}],"select":{"value":"right.amount"}},"as":"effect_rows"}],
    #|  "results":{"rows":{"from":"effect_rows","fields":["value"]}},
    #|  "effects":{"save":{"create":{"target":"connector://crm/account","mapping":"mapping:crm.account.v1","from":{"result":"rows"}}}}
    #|}],"results":{"published":{"from":{"stage":"classify","result":"rows"}}}}
  let prepared = prepare_client_effect_computation(
    Unsubmitted,
    document,
    Json,
    environment,
    None,
    [],
    { ..limits, program: client_standard_program_preparation_limits(), },
  ).unwrap()
  assert_true(
    prepared_client_effect_publication_data_policy_cid(prepared) is None,
  )
  let occurrence = prepared_client_effect_infer_occurrence(prepared).unwrap()
  assert_true(prepared_client_has_graph_task_output(occurrence.owner))
  let bounds = run_materials_limits()
  let receiver = issue_installed_client_composed_infer_plan_graph(
    occurrence,
    client_infer_graph_test_execution(
      occurrence.owner,
      occurrence=Some(occurrence),
    ),
    bounds.sequence,
    bounds.max_evidence_bytes,
    bounds.max_evidence_nodes,
    bounds.max_evidence_depth,
  ).unwrap()
  let compilation = issue_prepared_client_effect_compilation(
    prepared,
    run_materials_manifests(),
    bounds.sequence,
    bounds.max_sequence_steps,
    bounds.max_sequence_work,
    bounds.max_evidence_bytes,
    bounds.max_evidence_nodes,
    bounds.max_evidence_depth,
    infer=Some(receiver),
    source_free_policy=None,
  ).unwrap()
  let allowed = issue_client_effect_allowed_run(
    compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2026-10-16T00:00:00.000Z",
  ).unwrap()
  let definition = issue_client_effect_run_definition(
    allowed, "graph-policy-scope", "graph-policy-run", "2026-10-15T00:00:00.000Z",
    "2026-10-16T00:00:00.000Z",
  ).unwrap()
  // A retained Program cannot select Graph support for its next Host.
  let saved = issue_prepared_client_effect_run_materials(allowed, definition, before_body=(
    _,
    _,
    _,
    _,
  ) => true).unwrap()
  let restore = graph => {
    admit_client_effect_run_materials(
      saved,
      @publication.publication_contract_identity(definition),
      { text_time: false, veca: false, },
      { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
      run_materials_manifests(),
      bounds.with_sequence(CheckedValues),
      { ..limits, program: client_standard_program_preparation_limits(), },
      graph~,
      before_typed_environment=None,
      before_compilation=None,
    )
  }
  assert_true(restore(false) is Err(Program(_)))
  let restored = restore(true).unwrap()
  assert_eq(
    @publication.publication_contract_identity(restored.run_definition),
    @publication.publication_contract_identity(definition),
  )
  clear_prepared_client_effect_custody_after_cleanup(restored.prepared)
  let expected = serialization_plan_test_policy()
  let policy_cid = @publication.captured_effect_dependency_body_cid(expected)
  let policy_wire = @publication.captured_effect_dependency_body_json(expected)
  let compiled = client_effect_allowed_infer_run_with_policy_body(
    allowed,
    Some(policy_cid),
    Some(policy_wire),
    10000,
    1000,
    20,
  ).unwrap()
  let original = compiled.source_free_result_policy.unwrap()
  assert_true(
    client_compiled_run_publication_policy(compiled)
    is Some(CapturedPolicy(policy)) &&
    physical_equal(policy, original),
  )
  let available = Some(@publication.publication_contract_identity(definition))
  let retention = @publication.issue_result_retention_for_data_policy(
    product_expiry_original_retention(product_test_originals()),
    policy_cid,
    10000,
    1000,
    20,
  ).unwrap()
  let borrow = (candidate, selected, captured, unit, ports) => {
    checked_effect_computed_unit_policy(
      candidate,
      ModelInput(selected),
      definition,
      captured,
      unit,
      ports,
      None,
    ).bind(policy => {
      match policy {
        CapturedPolicy(original) => Ok(original)
        AdoptedPolicy(_) =>
          fail("source-free result must borrow its original policy body")
      }
    })
  }
  // Absence of external Sources does not make the checked Result optional.
  let (_, missing, model) = model_local_invocation_for(
    compiled, receiver, occurrence,
  )
  assert_eq(client_infer_occurrence_result_import_bound(occurrence), 3)
  assert_true(
    issue_source_free_model_client_effect_evidence(
      compiled, missing, model, retention, 10000, 1000, 20,
    )
    is Err(Invocation(IncompleteResultImports)),
  )
  let policy = borrow(compiled, receiver, available, 0, ["rows"]).unwrap()
  assert_true(physical_equal(policy, original))
  assert_eq(
    @publication.captured_effect_dependency_body_cid(policy),
    policy_cid,
  )
  assert_eq(
    @publication.captured_effect_dependency_body_json(policy),
    policy_wire,
  )
  // Both independent Values Result ports are checked at the later Unit.
  for name in ["ids", "text_rows"] {
    assert_true(
      physical_equal(
        borrow(compiled, receiver, available, 1, [name]).unwrap(),
        original,
      ),
    )
  }
  assert_true(
    physical_equal(
      borrow(compiled, receiver, available, 1, ["ids", "text_rows"]).unwrap(),
      original,
    ),
  )
  assert_true(
    borrow(compiled, receiver, available, 1, ["rows"]) is Err(ForeignDefinition),
  )
  assert_true(
    borrow(compiled, receiver, available, 2, ["ids"]) is Err(ForeignDefinition),
  )
  assert_true(
    borrow(compiled, receiver, available, 0, ["another"])
    is Err(ForeignDefinition),
  )
  assert_true(
    borrow(compiled, { ..receiver, }, available, 0, ["rows"]) is Err(ForeignRun),
  )
  assert_true(borrow(compiled, receiver, None, 0, ["rows"]) is Err(ForeignRun))
  assert_true(
    borrow(compiled, receiver, Some("sha256:" + "c".repeat(64)), 0, ["rows"])
    is Err(ForeignRun),
  )
  assert_true(
    borrow(
      { ..compiled, source_free_result_policy: None, },
      receiver,
      available,
      0,
      ["rows"],
    )
    is Err(ForeignRun),
  )
  let other_retention = @publication.issue_result_retention_for_data_policy(
    retention,
    "sha256:" + "d".repeat(64),
    10000,
    1000,
    20,
  ).unwrap()
  let original_geometry = @publication.result_retention_policy_construction_geometry(
    retention, policy_cid, 10000, 1000, 20,
  ).unwrap()
  assert_true(original_geometry is None)
  let changed_policy = borrow(compiled, receiver, available, 0, ["rows"]).unwrap()
  let changed_cid = @publication.captured_effect_dependency_body_cid(
    changed_policy,
  )
  assert_true(
    @publication.result_retention_policy_construction_geometry(
      other_retention, changed_cid, 10000, 1000, 20,
    )
    is Ok(Some(_)),
  )
  let rebound = @publication.issue_result_retention_for_data_policy(
    other_retention, changed_cid, 10000, 1000, 20,
  ).unwrap()
  assert_eq(
    @publication.publication_contract_identity(rebound),
    @publication.publication_contract_identity(retention),
  )
}
