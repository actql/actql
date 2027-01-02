///|
fn infer_run_materials_fixture() -> (
  PreparedClientProgram,
  ClientCompiledRun,
  @publication.PublicationContract,
  String,
) {
  let prepared = client_infer_prefix_test_program()
  let bounds = run_materials_limits()
  let occurrence = prepared_client_composed_infer_occurrence(prepared).unwrap()
  let graph = issue_installed_client_composed_infer_plan_graph(
    occurrence,
    client_infer_graph_test_execution(prepared, occurrence=Some(occurrence)),
    bounds.sequence,
    bounds.max_evidence_bytes,
    bounds.max_evidence_nodes,
    bounds.max_evidence_depth,
  ).unwrap()
  let compilation = issue_prepared_client_multi_infer_compilation(
    prepared,
    [graph],
    run_materials_manifests(),
    bounds.sequence,
    bounds.max_sequence_steps,
    bounds.max_sequence_work,
    bounds.max_evidence_bytes,
    bounds.max_evidence_nodes,
    bounds.max_evidence_depth,
    source_free_policy=None,
  ).unwrap()
  let compiled = issue_client_task_compiled_run(
    prepared,
    compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = issue_client_compiled_run_definition(
    compiled, "original-model-scope", "original-model-run", "2026-10-01T00:00:00.000Z",
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let materials = issue_infer_run_materials_fixture(compiled, definition)
  (prepared, compiled, definition, materials)
}

///|
fn infer_run_materials_fixture_request(
  prepared : PreparedClientProgram,
) -> ClientRequestIdentity {
  prepare_client_request_identity(
    prepared,
    "sha256:" + "b".repeat(64),
    "original-model-materials",
    "sha256:" + "d".repeat(64),
  ).unwrap()
}

///|
fn issue_infer_run_materials_fixture(
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
) -> String {
  let material = issue_original_client_captured_infer_run_materials(
    infer_run_materials_fixture_request(compiled.owner),
    compiled,
    definition,
    None,
    (_, _, _, _) => true,
  ).unwrap()
  client_captured_infer_run_materials_wire(material)
}

///|
fn infer_run_materials_admit(
  wire : String,
  definition : @publication.PublicationContract,
) -> Result[ClientTaskRunMaterials, ClientTaskRunMaterialsIssue] {
  admit_client_infer_run_materials(
    wire,
    @publication.publication_contract_identity(definition),
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
    run_materials_manifests(),
    run_materials_limits(),
    graph=false,
    before_typed_environment=None,
    before_measurement=_ => true,
    before_compilation=_ => true,
  )
}

///|
test "saved single Pure INFER retains its native Lookup component" {
  let (occurrence, _, profile) = client_keyed_plan_test_inputs(declared=true)
  let prepared = occurrence.owner
  let limits = run_materials_limits()
  let keyed = select_client_pure_model_keyed_acquisition(prepared, occurrence)
    .unwrap()
    .unwrap()
  let graph = issue_installed_client_composed_infer_plan_graph(
    occurrence,
    client_infer_graph_test_execution(prepared, occurrence=Some(occurrence)),
    limits.sequence,
    limits.max_evidence_bytes,
    limits.max_evidence_nodes,
    limits.max_evidence_depth,
    keyed_native_read=Some((keyed, profile)),
  ).unwrap()
  let compilation = issue_prepared_client_multi_infer_compilation(
    prepared,
    [graph],
    run_materials_manifests(),
    limits.sequence,
    limits.max_sequence_steps,
    limits.max_sequence_work,
    limits.max_evidence_bytes,
    limits.max_evidence_nodes,
    limits.max_evidence_depth,
    source_free_policy=None,
  ).unwrap()
  let compiled = issue_client_task_compiled_run(
    prepared,
    compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = issue_client_compiled_run_definition(
    compiled, "original-model-scope", "saved-lookup-model", "2026-10-01T00:00:00.000Z",
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let wire = issue_infer_run_materials_fixture(compiled, definition)
  let restored = infer_run_materials_admit(wire, definition).unwrap()
  let original = client_task_run_materials_compiled_original(restored).unwrap()
  guard client_compiled_run_infers(original) is [saved] else {
    fail("the original single Model")
  }
  assert_eq(saved.graph.wire, graph.graph.wire)
  assert_eq(
    client_infer_plan_lookup_task(saved),
    client_infer_plan_lookup_task(graph),
  )
  assert_eq(
    client_infer_plan_native_keyed_read_profile(saved).map(
      @publication.publication_contract_json,
    ),
    Some(@publication.publication_contract_json(profile)),
  )
  let body = parse_plan_identity_value(wire, 262144, 32, 2).unwrap()
  let without_profile = @canonical.object_without_field(
    body, "infer_native_read_profile_json",
  ).unwrap()
  assert_true(
    @canonical.object_field(body, "infer_native_read_profile_json") is Some(_),
  )
  assert_true(
    infer_run_materials_admit(
      @canonical.stringify_value(without_profile, 262144, 32, 2),
      definition,
    )
    is Err(_),
  )
}

///|
test "saved INFER material retains its original Common journal without changing legacy absence" {
  let (prepared, compiled, definition, legacy) = infer_run_materials_fixture()
  assert_true(prepared_client_local_normalization_original(prepared) is None)
  let original = issue_prepared_client_local_normalization(prepared).unwrap()
  assert_eq(
    @publication.run_evidence_value_json(
      prepared_client_local_normalization_evidence(prepared, original).unwrap(),
    ),
    common_local_empty_journal,
  )
  let wire = issue_infer_run_materials_fixture(compiled, definition)
  assert_true(wire != legacy)
  let restored = infer_run_materials_admit(wire, definition).unwrap()
  let restored_original = prepared_client_local_normalization_original(
    restored.prepared,
  ).unwrap()
  assert_false(physical_equal(restored.prepared, prepared))
  assert_eq(
    prepared_client_identity(restored.prepared),
    prepared_client_identity(prepared),
  )
  assert_eq(
    @publication.run_evidence_value_json(
      prepared_client_local_normalization_evidence(
        restored.prepared,
        restored_original,
      ).unwrap(),
    ),
    common_local_empty_journal,
  )
  assert_true(
    prepared_client_local_normalization_evidence(prepared, restored_original)
    is Err(ForeignPreparation),
  )
  assert_eq(
    @publication.publication_contract_json(restored.run_definition),
    @publication.publication_contract_json(definition),
  )
  // Legacy admission remains available. Absence is not a replacement journal
  // or proof that an unpublished legacy Run can perform new publication.
  let old = infer_run_materials_admit(legacy, definition).unwrap()
  assert_true(
    prepared_client_local_normalization_original(old.prepared) is None,
  )
}

///|
test "saved Common journal admission refuses changed integrity catalogue and occurrence inventory" {
  let prepared = client_infer_prefix_test_program()
  let (audit, _) = observe_prepare_client_local_normalization(prepared, {
    max_work: 10000,
    max_wire_bytes: 1024,
    max_nodes: 32,
    max_depth: 8,
  })
  let audit = audit.unwrap()
  let invalid = common_local_empty_journal.replace(
    old="e245b445e5014e5764dab4bf1b9ddc3b3abdf821ddf75950f9bee9df29007164",
    new="a".repeat(64),
  )
  assert_true(
    admit_prepared_client_local_normalization(audit, invalid)
    is Err(Evidence(@publication.RunEvidenceIdentityMismatch)),
  )
  assert_true(prepared_client_local_normalization_original(prepared) is None)
  // A valid self hash does not establish this preparation's audited catalogue
  // or occurrence pairs. These negative bodies are independently selected.
  let foreign_catalog = @publication.seal_run_evidence_value(
    "normalization_journal",
    "{\"entries\":[],\"rule_catalog_cid\":\"sha256:" +
    "a".repeat(64) +
    "\",\"version\":\"actql-normalization-journal/0.1\"}",
    1024,
    32,
    8,
  ).unwrap()
  assert_true(
    admit_prepared_client_local_normalization(
      audit,
      @publication.run_evidence_value_json(foreign_catalog),
    )
    is Err(SubstitutedJournal),
  )
  assert_true(prepared_client_local_normalization_original(prepared) is None)
  // The issued audit measures the exact journal before opening the incoming
  // wire. A longer journal with an unrequested occurrence is a substitution.
  let shape = measure_client_local_normalization_construction(audit).unwrap().complete
  assert_eq(@utf8.encode(common_local_empty_journal).length(), shape.bytes)
  assert_true(@utf8.encode(common_local_sort_journal).length() > shape.bytes)
  assert_true(
    admit_prepared_client_local_normalization(audit, common_local_sort_journal)
    is Err(SubstitutedJournal),
  )
  assert_true(prepared_client_local_normalization_original(prepared) is None)
}

///|
fn composed_infer_run_materials_fixture() -> (
  PreparedClientProgram,
  ClientCompiledRun,
  @publication.PublicationContract,
  String,
) raise {
  // This current admission fixture preserves both original Source members and
  // their reviewed dependency roles in canonical digest order. Historical
  // unsorted preimages remain independently tested in local_environment_order_history.
  let source = parse_plan_identity_value(
    client_composed_acquired_effect_environment, 65536, 4096, 64,
  ).unwrap()
  guard @canonical.object_field(source, "connector_capabilities")
    is Some(@canonical.Array(capabilities)) else {
    fail("original capability inventory")
  }
  let caps = @canonical.array_values(capabilities)
  assert_eq(caps.length(), 2)
  assert_true(
    @canonical.cid_value(caps[0], 65536, 4096, 64) <
    @canonical.cid_value(caps[1], 65536, 4096, 64),
  )
  let writer = @encode.writer(65536, 4096, 64)
  @encode.begin_object(writer)
  for (key, value) in @canonical.object_fields(source).unwrap() {
    if key == "evidence_bundle_cid" {
      continue
    }
    @encode.key(writer, key)
    if key == "connector_capabilities" {
      @encode.begin_array(writer)
      @canonical.emit_value(caps[0], writer)
      @canonical.emit_value(caps[1], writer)
      @encode.end_array(writer)
    } else {
      @canonical.emit_value(value, writer)
    }
  }
  @encode.end_object(writer)
  let unsigned = parse_plan_identity_value(
    @encode.finish(writer),
    65536,
    4096,
    64,
  ).unwrap()
  let cid = @canonical.cid_value(unsigned, 65536, 4096, 64)
  let original_environment = @canonical.stringify_value(
    @canonical.object_with_string_field(unsigned, "evidence_bundle_cid", cid).unwrap(),
    65536,
    4096,
    64,
  )
  let base = admit_client_check_environment(
    original_environment,
    cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let environment = client_composed_effect_test_environment(base)
  let document =
    #|{"version":"actql/0.1","id":"saved-two-source-infer","stages":[{"id":"left","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"steps":[{"filter":"id >= 0"},{"select":["id","amount"],"as":"captured"}],"results":{"rows":{"from":"captured","fields":["id","amount"]}}},{"id":"right","inputs":{"remote":{"connector":"crm/right","resource":"r"}},"steps":[{"filter":"id >= 0"},{"select":["id","amount"],"as":"captured"}],"results":{"rows":{"from":"captured","fields":["id","amount"]}}},{"id":"classify","inputs":{"left_rows":{"result":{"stage":"left","result":"rows"}},"right_rows":{"result":{"stage":"right","result":"rows"}}},"steps":[{"from":"left_rows","join":{"with":"right_rows","kind":"inner","on":[{"left":"id","right":"id"}],"max_output_rows":2,"select":{"id":"left.id","amount":"right.amount"}}},{"derive":{"text":{"literal":"original source input"}}},{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"captured"}],"results":{"rows":{"from":"captured","fields":["id","outcome","value"]}}}],"results":{"answer":{"from":{"stage":"classify","result":"rows"}}}}
  let prepared = prepare_effect_free_client_program(
    document,
    Json,
    environment,
    None,
    client_standard_program_preparation_limits(),
  ).unwrap()
  assert_eq(prepared_client_captured_prefix_count(prepared), 2)
  let occurrence = prepared_client_composed_infer_occurrence(prepared).unwrap()
  assert_eq(client_infer_occurrence_coordinates(occurrence), (3, 2, 3))
  let bounds = run_materials_limits()
  let graph = issue_installed_client_composed_infer_plan_graph(
    occurrence,
    client_infer_graph_test_execution(prepared, occurrence=Some(occurrence)),
    bounds.sequence,
    bounds.max_evidence_bytes,
    bounds.max_evidence_nodes,
    bounds.max_evidence_depth,
  ).unwrap()
  let compilation = issue_prepared_client_multi_infer_compilation(
    prepared,
    [graph],
    run_materials_manifests(),
    bounds.sequence,
    bounds.max_sequence_steps,
    bounds.max_sequence_work,
    bounds.max_evidence_bytes,
    bounds.max_evidence_nodes,
    bounds.max_evidence_depth,
    source_free_policy=None,
  ).unwrap()
  assert_true(compilation.infer is None)
  let compiled = issue_client_task_compiled_run(
    prepared,
    compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = issue_client_compiled_run_definition(
    compiled, "original-model-scope", "original-two-source-run", "2026-10-01T00:00:00.000Z",
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let wire = issue_infer_run_materials_fixture(compiled, definition)
  (prepared, compiled, definition, wire)
}

///|
test "saved composed INFER retains both original Sources same graph policy and complete Run" {
  let (prepared, compiled, definition, wire) = composed_infer_run_materials_fixture()
  let restored = infer_run_materials_admit(wire, definition).unwrap()
  let inverse = client_task_run_materials_compiled_original(restored).unwrap()
  assert_eq(prepared_client_captured_prefix_count(restored.prepared), 2)
  assert_eq(
    prepared_client_identity(restored.prepared),
    prepared_client_identity(prepared),
  )
  assert_false(physical_equal(restored.prepared, prepared))
  assert_eq(
    @publication.publication_contract_json(restored.run_definition),
    @publication.publication_contract_json(definition),
  )
  let original_graph = client_compiled_run_infers(compiled)[0]
  let inverse_graph = client_compiled_run_infers(inverse)[0]
  assert_eq(inverse_graph.graph.wire, original_graph.graph.wire)
  // Two captured Units precede the separate local JOIN and Model Tasks.
  // The persisted model must resolve the same actual receiving operation.
  let original_task = @strategy.graph_stage_operation_task(prepared.graph, 2, 3)
  assert_eq(original_task, Some(original_graph.task))
  assert_eq(
    @strategy.graph_stage_operation_task(restored.prepared.graph, 2, 3),
    original_task,
  )
  assert_eq(
    (inverse_graph.task, inverse_graph.stage, inverse_graph.source_ordinal),
    (original_graph.task, 2, 3),
  )
  assert_eq(
    @strategy.graph_task_target(restored.prepared.graph, inverse_graph.task),
    Some(@pipeline.Step(3)),
  )
  assert_true(physical_equal(inverse_graph.owner, restored.prepared))
  assert_false(physical_equal(inverse_graph.owner, prepared))
  assert_eq(
    @environment.model_execution_cid(inverse_graph.execution),
    @environment.model_execution_cid(original_graph.execution),
  )
  assert_true(client_compiled_run_evaluation_policy_body(compiled) is Some(_))
  assert_eq(
    client_compiled_run_evaluation_policy_body(inverse),
    client_compiled_run_evaluation_policy_body(compiled),
  )
  assert_true(
    client_compiled_run_source_free_result_policy_body(inverse) is None,
  )
}

///|
test "saved composed INFER refuses changed Run source contract Program and execution originals" {
  let (_, _, definition, wire) = composed_infer_run_materials_fixture()
  for
    changed in [
      wire.replace(old="original-two-source-run", new="another-run"),
      wire.replace(old="crm/right", new="crm/foreign"),
      wire.replace(old="original source input", new="replaced source input"),
      wire.replace(old="fixture-risk-model", new="new-current-model"),
    ] {
    assert_true(changed != wire)
    assert_true(infer_run_materials_admit(changed, definition) is Err(_))
  }
}

///|
fn plural_infer_run_materials_fixture() -> (
  PreparedClientProgram,
  ClientCompiledRun,
  @publication.PublicationContract,
  String,
) raise {
  let prepared = client_two_independent_infer_test_program()
  assert_true(prepared_client_composed_infer_occurrence(prepared) is None)
  let bounds = run_materials_limits()
  let components = prepared_client_composed_infer_occurrences(prepared)
    .unwrap()
    .map(occurrence => {
      issue_installed_client_composed_infer_plan_graph(
        occurrence,
        client_infer_graph_test_execution(prepared, occurrence=Some(occurrence)),
        bounds.sequence,
        bounds.max_evidence_bytes,
        bounds.max_evidence_nodes,
        bounds.max_evidence_depth,
      ).unwrap()
    })
  let compilation = issue_prepared_client_multi_infer_compilation(
    prepared,
    components,
    run_materials_manifests(),
    bounds.sequence,
    bounds.max_sequence_steps,
    bounds.max_sequence_work,
    bounds.max_evidence_bytes,
    bounds.max_evidence_nodes,
    bounds.max_evidence_depth,
    source_free_policy=None,
  ).unwrap()
  let compiled = issue_client_task_compiled_run(
    prepared,
    compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = issue_client_compiled_run_definition(
    compiled, "original-model-scope", "two-original-models", "2026-10-01T00:00:00.000Z",
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let wire = issue_infer_run_materials_fixture(compiled, definition)
  (prepared, compiled, definition, wire)
}

///|
fn plural_infer_run_materials_entries(
  wire : String,
  limits~ : ClientValuesRunMaterialsLimits = run_materials_limits(),
) -> Array[@canonical.CanonicalValue] raise {
  let body = parse_plan_identity_value(wire, 262144, 32, 2).unwrap()
  guard @canonical.object_field(body, "infer_execution_contracts_json")
    is Some(@canonical.String(inventory)) &&
    parse_plan_identity_value(
      inventory,
      limits.max_evidence_bytes,
      limits.max_evidence_nodes,
      limits.max_evidence_depth,
    )
    is Some(@canonical.Array(entries)) else {
    fail("original plural Model inventory")
  }
  @canonical.array_values(entries)
}

///|
fn plural_infer_run_materials_with_entries(
  wire : String,
  entries : Array[@canonical.CanonicalValue],
  limits~ : ClientValuesRunMaterialsLimits = run_materials_limits(),
) -> String raise {
  let writer = @encode.writer(
    limits.max_evidence_bytes,
    limits.max_evidence_nodes,
    limits.max_evidence_depth,
  )
  @encode.begin_array(writer)
  for entry in entries {
    @canonical.emit_value(entry, writer)
  }
  @encode.end_array(writer)
  let body = parse_plan_identity_value(wire, 262144, 32, 2).unwrap()
  @canonical.stringify_value(
    @canonical.object_with_string_field(
      @canonical.object_without_field(body, "infer_execution_contracts_json").unwrap(),
      "infer_execution_contracts_json",
      @encode.finish(writer),
    ).unwrap(),
    262144,
    32,
    2,
  )
}

///|
test "saved plural INFER retains every original occurrence and the complete Run without singular selection" {
  let (prepared, compiled, definition, wire) = plural_infer_run_materials_fixture()
  let restored = infer_run_materials_admit(wire, definition).unwrap()
  let inverse = client_task_run_materials_compiled_original(restored).unwrap()
  let graphs = client_compiled_run_infers(inverse)
  assert_eq(graphs.length(), 2)
  assert_true(
    prepared_client_composed_infer_occurrence(restored.prepared) is None,
  )
  assert_false(physical_equal(restored.prepared, prepared))
  for index in 0..<graphs.length() {
    let original = client_compiled_run_infers(compiled)[index]
    assert_eq(graphs[index].graph.wire, original.graph.wire)
    assert_eq(
      client_infer_occurrence_coordinates(graphs[index].occurrence),
      client_infer_occurrence_coordinates(original.occurrence),
    )
    assert_true(physical_equal(graphs[index].owner, restored.prepared))
    assert_true(
      client_infer_occurrence_matches_plan(
        graphs[index].occurrence,
        graphs[index],
      ),
    )
    assert_false(
      client_infer_occurrence_matches_plan(original.occurrence, graphs[index]),
    )
  }
  // Repeated Task/execution DATA is valid only for these distinct occurrences.
  assert_eq(
    @environment.model_execution_cid(graphs[0].execution),
    @environment.model_execution_cid(graphs[1].execution),
  )
  assert_eq(
    @publication.publication_contract_json(restored.run_definition),
    @publication.publication_contract_json(definition),
  )
  assert_eq(
    client_compiled_run_evaluation_policy_body(inverse),
    client_compiled_run_evaluation_policy_body(compiled),
  )
  assert_eq(
    client_compiled_run_source_free_result_policy_body(inverse).map(body => {
      @publication.captured_effect_dependency_body_json(body)
    }),
    client_compiled_run_source_free_result_policy_body(compiled).map(body => {
      @publication.captured_effect_dependency_body_json(body)
    }),
  )
  assert_true(wire.contains("infer_execution_contracts_json"))
  assert_false(wire.contains("\"infer_execution_contract_cid\""))
}

///|
test "saved plural INFER refuses omitted duplicate swapped foreign and corrupt inventory" {
  let (_, _, definition, wire) = plural_infer_run_materials_fixture()
  let entries = plural_infer_run_materials_entries(wire)
  let foreign = @canonical.object_with_replaced_fields(entries[0], [
    ("task", parse_plan_identity_value("99", 16, 2, 2).unwrap()),
  ]).unwrap()
  let missing = @canonical.object_without_field(
    entries[0],
    "execution_contract_json",
  ).unwrap()
  let corrupt = @canonical.object_with_string_field(
    @canonical.object_without_field(entries[0], "execution_contract_cid").unwrap(),
    "execution_contract_cid",
    "sha256:" + "0".repeat(64),
  ).unwrap()
  for
    changed in [
      [],
      [entries[0]],
      [entries[0], entries[0]],
      [entries[1], entries[0]],
      [foreign, entries[1]],
      [missing, entries[1]],
      [corrupt, entries[1]],
      [entries[0], entries[1], entries[1]],
    ] {
    assert_true(
      infer_run_materials_admit(
        plural_infer_run_materials_with_entries(wire, changed),
        definition,
      )
      is Err(_),
    )
  }
  for
    changed in [
      wire.replace(old="two-original-models", new="another-run"),
      wire.replace(old="fixture-risk-model", new="current-other-model"),
      wire.replace(
        old="infer_execution_contracts_json",
        new="foreign_contracts_json",
      ),
    ] {
    assert_true(changed != wire)
    assert_true(infer_run_materials_admit(changed, definition) is Err(_))
  }
  let body = parse_plan_identity_value(wire, 262144, 32, 2).unwrap()
  let first = entries[0]
  guard @canonical.object_field(first, "execution_contract_cid")
    is Some(@canonical.String(cid)) &&
    @canonical.object_field(first, "execution_contract_json")
    is Some(@canonical.String(contract)) else {
    fail("original execution contract")
  }
  let both = @canonical.object_with_string_field(
    @canonical.object_with_string_field(
      body, "infer_execution_contract_cid", cid,
    ).unwrap(),
    "infer_execution_contract_json",
    contract,
  ).unwrap()
  assert_true(
    infer_run_materials_admit(
      @canonical.stringify_value(both, 262144, 32, 2),
      definition,
    )
    is Err(Input(MaterialsMalformed)),
  )
  let wrong_shape = @canonical.object_with_replaced_fields(body, [
    (
      "infer_execution_contracts_json",
      parse_plan_identity_value("null", 16, 2, 2).unwrap(),
    ),
  ]).unwrap()
  assert_true(
    infer_run_materials_admit(
      @canonical.stringify_value(wrong_shape, 262144, 32, 2),
      definition,
    )
    is Err(Input(MaterialsMalformed)),
  )
}

///|
test "saved plural INFER remains bounded and refuses ordinary Task Source and Effect readers" {
  let (prepared, _, definition, wire) = plural_infer_run_materials_fixture()
  let body = parse_plan_identity_value(wire, 262144, 32, 2).unwrap()
  guard @canonical.object_field(body, "infer_execution_contracts_json")
    is Some(@canonical.String(inventory)) else {
    fail("original plural inventory")
  }
  assert_true(
    read_plural_client_infer_run_graphs(
      KeyedPure(prepared),
      inventory,
      run_materials_limits(),
    )
    is Ok(_),
  )
  assert_true(
    read_plural_client_infer_run_graphs(KeyedPure(prepared), inventory, {
      ..run_materials_limits(),
      max_evidence_bytes: @utf8.encode(inventory).length() - 1,
    })
    is Err(_),
  )
  assert_true(
    read_plural_client_infer_run_graphs(KeyedPure(prepared), inventory, {
      ..run_materials_limits(),
      max_evidence_nodes: 1,
    })
    is Err(_),
  )
  let cid = @publication.publication_contract_identity(definition)
  let expressions : @context.ExpressionProfiles = {
    text_time: false,
    veca: false,
  }
  let operations : @context.PureOperationProfiles = {
    rela: true,
    sga: false,
    tea: false,
    calendar: false,
    text_rank: false,
  }
  assert_true(
    admit_client_task_run_materials(
      wire,
      cid,
      expressions,
      operations,
      run_materials_manifests(),
      run_materials_limits(),
    )
    is Err(Input(MaterialsEvidence("infer_execution_contracts"))),
  )
  assert_true(
    admit_client_run_materials(
      wire,
      cid,
      expressions,
      operations,
      run_materials_manifests(),
      run_materials_limits(),
    )
    is Err(Input(MaterialsEvidence("infer_execution_contracts"))),
  )
  assert_true(
    admit_client_effect_run_materials(
      wire,
      cid,
      expressions,
      operations,
      run_materials_manifests(),
      explicit_client_effect_material_limits(run_materials_limits()),
      client_standard_effect_computation_limits(),
      graph=false,
      before_typed_environment=None,
      before_compilation=None,
    )
    is Err(Input(MaterialsEvidence("infer_execution_contracts"))),
  )
}

///|
test "saved INFER materials retain exact original Task settings and same Run" {
  let (prepared, original, definition, wire) = infer_run_materials_fixture()
  let restored = infer_run_materials_admit(wire, definition).unwrap()
  let compiled = client_task_run_materials_compiled_original(restored).unwrap()
  assert_eq(
    @publication.run_evidence_value_json(compiled.prepared),
    @publication.run_evidence_value_json(original.prepared),
  )
  assert_eq(
    @publication.publication_contract_json(restored.run_definition),
    @publication.publication_contract_json(definition),
  )
  assert_eq(
    prepared_client_identity(restored.prepared),
    prepared_client_identity(prepared),
  )
  assert_false(physical_equal(restored.prepared, prepared))
  let original_graph = client_compiled_run_infers(original)[0]
  let restored_graph = client_compiled_run_infers(compiled)[0]
  assert_true(
    client_infer_plan_graph_matches(
      restored_graph,
      restored.prepared,
      restored_graph.execution,
    ),
  )
  assert_false(
    client_infer_plan_graph_matches(
      restored_graph,
      prepared,
      original_graph.execution,
    ),
  )
  assert_eq(
    client_infer_plan_graph_wire(restored_graph),
    client_infer_plan_graph_wire(original_graph),
  )
  assert_eq(
    @environment.model_task_identity(
      @environment.model_execution_task(restored_graph.execution),
    ),
    @environment.model_task_identity(
      @environment.model_execution_task(original_graph.execution),
    ),
  )
  assert_eq(
    @environment.model_execution_cid(restored_graph.execution),
    @environment.model_execution_cid(original_graph.execution),
  )
  assert_eq(client_compiled_run_infer_observation_policy(compiled), None)
  assert_true(
    issue_client_compiled_source_free_task_invocation(
      compiled,
      restored.run_definition,
      "sha256:" + "c".repeat(64),
      100000,
      10000,
      100,
    )
    is Err(_),
  )
}

///|
test "saved INFER materials refuse another Run and replaced original contract" {
  let (_, _, definition, wire) = infer_run_materials_fixture()
  let changed_run = wire.replace(
    old="original-model-run",
    new="foreign-model-run",
  )
  assert_true(changed_run != wire)
  assert_true(infer_run_materials_admit(changed_run, definition) is Err(_))
  for
    changed in [
      wire.replace(
        old="564c77f8cde8da49fda0b61b072ddce8ee598116eada536c71d27457f1b478da",
        new="0".repeat(64),
      ),
      wire.replace(old="fixture-risk-model", new="current-other-model"),
      wire.replace(
        old="max_output_tokens\\\":32",
        new="max_output_tokens\\\":31",
      ),
      wire.replace(old="temperature\\\":0", new="temperature\\\":1"),
    ] {
    assert_true(changed != wire)
    assert_true(infer_run_materials_admit(changed, definition) is Err(_))
  }
}

///|
test "saved INFER materials do not enter ordinary Task readers" {
  let (_, _, definition, wire) = infer_run_materials_fixture()
  let cid = @publication.publication_contract_identity(definition)
  let expressions : @context.ExpressionProfiles = {
    text_time: false,
    veca: false,
  }
  let operations : @context.PureOperationProfiles = {
    rela: true,
    sga: false,
    tea: false,
    calendar: false,
    text_rank: false,
  }
  assert_true(
    admit_client_task_run_materials(
      wire,
      cid,
      expressions,
      operations,
      run_materials_manifests(),
      run_materials_limits(),
    )
    is Err(Input(MaterialsEvidence("infer_execution_contract"))),
  )
  let missing = wire.replace(
    old="infer_execution_contract_cid",
    new="foreign_execution_contract_cid",
  )
  assert_true(
    infer_run_materials_admit(missing, definition)
    is Err(Input(MaterialsMalformed)),
  )
}

///|
test "original INFER material refuses a foreign preparation and a replaced saved Environment" {
  let (prepared, compiled, definition, wire) = infer_run_materials_fixture()
  let foreign = client_infer_prefix_test_program()
  assert_true(
    issue_original_client_captured_infer_run_materials(
      infer_run_materials_fixture_request(prepared),
      { ..compiled, owner: foreign, },
      definition,
      None,
      (_, _, _, _) => true,
    )
    is Err(RunMismatch),
  )
  let (changed_wire, _) = client_infer_prefix_test_environment(host_items=999)
  let original = parse_plan_identity_value(wire, 262144, 32, 2).unwrap()
  let changed = @canonical.object_with_string_field(
    @canonical.object_without_field(original, "check_environment").unwrap(),
    "check_environment",
    changed_wire,
  ).unwrap()
  assert_true(
    infer_run_materials_admit(
      @canonical.stringify_value(changed, 262144, 32, 2),
      definition,
    )
    is Err(Input(MaterialsEnvironment)),
  )
}

///|
test "plural saved inventory uses original checked Model occurrences beyond128 and caller codec limits" {
  let stages = [
    (
      #|{"id":"input","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false}},"rows":[{"id":"a"}]},"as":"items"}],"results":{"rows":{"from":"items","fields":["id"]}}}
    ),
  ]
  for index in 0..<129 {
    let previous = if index == 0 {
      "input"
    } else {
      "model_" + (index - 1).to_string()
    }
    stages.push(
      "{\"id\":\"model_" +
      index.to_string() +
      "\",\"inputs\":{\"rows\":{\"result\":{\"stage\":\"" +
      previous +
      "\",\"result\":\"rows\"}}},\"steps\":[{\"select\":[\"id\"]},{\"derive\":{\"text\":{\"literal\":\"original\"}}},{\"assert_rows\":{\"unique_by\":[\"id\"]}},{\"infer\":{\"contract\":\"model-task:risk-score.v1\",\"key\":\"id\",\"input\":{\"text\":{\"field\":\"text\"}}},\"as\":\"assessment\"}],\"results\":{\"rows\":{\"from\":\"assessment\",\"fields\":[\"id\",\"outcome\",\"value\"]}}}",
    )
  }
  let authored = "{\"version\":\"actql/0.1\",\"id\":\"complete-model-inventory\",\"stages\":[" +
    stages.join(",") +
    "],\"results\":{\"answer\":{\"from\":{\"stage\":\"model_128\",\"result\":\"rows\"}}}}"
  let fixture = client_infer_prefix_test_program()
  let environment = @checked.checking_environment(
    @checked.checked_environment(@strategy.graph_program(fixture.graph)),
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
    model_tasks=@checked.checked_model_tasks(
      @strategy.graph_program(fixture.graph),
    ),
  )
  // Explicit finite caller profile; preserve one Model per Whole Unit.
  let preparation = client_standard_program_preparation_limits()
  let prepared = prepare_effect_free_client_program(
    authored,
    Json,
    environment,
    None,
    {
      ..preparation,
      checking: {
        input: { ..preparation.checking.input, max_stages: 130, },
        compilation: {
          ..preparation.checking.compilation,
          structure: {
            ..preparation.checking.compilation.structure,
            stages: 130,
          },
        },
      },
    },
  ).unwrap()
  let occurrences = prepared_client_composed_infer_occurrences(prepared).unwrap()
  assert_eq(occurrences.length(), 129)
  // Explicit finite codec bounds for this larger authored fixture. No normal
  // preparation/Run policy is increased, and no physical backing is asserted.
  let bounds = {
    ..run_materials_limits(),
    max_evidence_bytes: 1000000,
    max_evidence_nodes: 100000,
  }
  let graphs = occurrences.map(occurrence => {
    issue_installed_client_composed_infer_plan_graph(
      occurrence,
      client_infer_graph_test_execution(prepared, occurrence=Some(occurrence)),
      bounds.sequence,
      bounds.max_evidence_bytes,
      bounds.max_evidence_nodes,
      bounds.max_evidence_depth,
    ).unwrap()
  })
  let manifests = run_materials_manifests()
  let limits = {
    ..client_run_material_compilation_limits(bounds),
    max_facts: 4096,
    max_witnesses: 8192,
  }
  let construction = measure_prepared_client_model_compilation_construction(
    prepared,
    graphs,
    manifests,
    bounds.sequence,
    limits,
  ).unwrap()
  let compilation = issue_measured_client_multi_infer_compilation(
    prepared,
    graphs,
    manifests,
    bounds.sequence,
    construction,
    source_free_policy=None,
    nodes_out=None,
  ).unwrap()
  let compiled = issue_client_task_compiled_run(
    prepared,
    compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = issue_client_compiled_run_definition(
    compiled, "complete-model-reads", "same-original", "2026-11-04T00:00:00.000Z",
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let wire = issue_infer_run_materials_fixture(compiled, definition)
  let body = parse_plan_identity_value(wire, 262144, 32, 2).unwrap()
  guard @canonical.object_field(body, "infer_execution_contracts_json")
    is Some(@canonical.String(inventory)) else {
    fail("original issued Model inventory")
  }
  let inverse = read_plural_client_infer_run_graphs(
    KeyedPure(prepared),
    inventory,
    bounds,
  ).unwrap()
  assert_eq(inverse.length(), 129)
  for index in 0..<occurrences.length() {
    assert_true(
      client_infer_occurrence_matches_plan(occurrences[index], inverse[index]),
    )
    assert_eq(inverse[index].graph.wire, graphs[index].graph.wire)
  }
  assert_true(
    issue_original_client_captured_infer_run_materials(
      infer_run_materials_fixture_request(prepared),
      compiled,
      definition,
      None,
      (purpose, bytes, _, _) => purpose != "model_inventory" || bytes <= 64,
    )
    is Err(Input(MaterialsConstructionRefused("model_inventory"))),
  )
  let omitted = plural_infer_run_materials_with_entries(
    wire,
    plural_infer_run_materials_entries(wire, limits=bounds)[:128].to_owned(),
    limits=bounds,
  )
  assert_eq(
    plural_infer_run_materials_entries(omitted, limits=bounds).length(),
    128,
  )
  let omitted = parse_plan_identity_value(omitted, 262144, 32, 2).unwrap()
  guard @canonical.object_field(omitted, "infer_execution_contracts_json")
    is Some(@canonical.String(incomplete)) else {
    fail("incomplete saved Model inventory")
  }
  assert_true(
    read_plural_client_infer_run_graphs(KeyedPure(prepared), incomplete, bounds)
    is Err(Input(MaterialsEvidence("infer_execution_contracts"))),
  )
  let partition_bytes = Array::make(129, 1L)
  // The original census holds three bytes beside the 129 read partitions.
  for retained in [131L, 132L] {
    let ledger = @resources.create_ledger({
      planning_work: 10,
      attempts: 1,
      holdings: 1,
      transfer_bytes: 0L,
      retained_bytes: retained,
      execution_bytes: 256L,
    }).unwrap()
    let bootstrap = @resources.reserve_capacity(ledger, 3L, 2L).unwrap()
    let identity = @resources.begin_original_ledger_inventory(
      ledger, bootstrap, 8, 1, 0,
    ).unwrap()
    assert_true(
      bind_client_model_read_scopes(
        compiled, definition, inverse, ledger, identity, partition_bytes, partition_bytes,
      )
      is Err(ForeignRun),
    )
    let scopes = bind_client_model_read_scopes(
      compiled, definition, graphs, ledger, identity, partition_bytes, partition_bytes,
    ).unwrap()
    assert_eq(scopes.length(), 129)
    let last_read = prepare_client_model_read(scopes[128], 1L, 1L)
    if retained == 131L {
      assert_true(
        last_read
        is Err(Resource(@resources.Resource(@resources.RetentionLimit))),
      )
    } else {
      settle_client_model_read(last_read.unwrap(), true).unwrap()
      for index in 0..<128 {
        let read = prepare_client_model_read(scopes[index], 1L, 1L).unwrap()
        settle_client_model_read(read, true).unwrap()
      }
    }
    for index, scope in scopes {
      assert_eq(
        finish_client_model_read_scope(
          scope,
          compiled,
          definition,
          graphs[index],
          true,
        ).unwrap(),
        index == 128,
      )
    }
    let returned = @resources.ledger_usage(ledger)
    assert_eq(
      (returned.live_reservations, returned.held_bytes, returned.attempts),
      (0, 0L, 0),
    )
  }
}

///|
test "funded warm INFER projection counts the original journal before the outer writer" {
  let (prepared, compiled, definition, legacy) = infer_run_materials_fixture()
  let without_journal = Ref(0)
  let request = infer_run_materials_fixture_request(prepared)
  let legacy_funded = issue_original_client_captured_infer_run_materials(
    request,
    compiled,
    definition,
    None,
    (purpose, bytes, _nodes, _depth) => {
      if purpose == "run_materials" {
        without_journal.val = bytes
      }
      true
    },
  ).unwrap()
  assert_eq(client_captured_infer_run_materials_wire(legacy_funded), legacy)
  let original = issue_prepared_client_local_normalization(prepared).unwrap()
  let journal = @publication.run_evidence_value_json(
    prepared_client_local_normalization_evidence(prepared, original).unwrap(),
  )
  assert_eq(journal, common_local_empty_journal)
  let calls : Array[String] = []
  let with_journal = Ref(0)
  let material = issue_original_client_captured_infer_run_materials(
    request,
    compiled,
    definition,
    None,
    (purpose, bytes, nodes, depth) => {
      calls.push(purpose)
      if purpose == "run_materials" {
        with_journal.val = bytes
        assert_true(nodes > 0 && depth > 0) catch {
          _ => abort("invalid constructor geometry")
        }
      }
      true
    },
  ).unwrap()
  assert_eq(with_journal.val - without_journal.val, 6 * journal.length())
  assert_eq(calls, [
    "program", "environment", "model_execution", "run_definition_read", "run_materials",
  ])
  let wire = client_captured_infer_run_materials_wire(material)
  assert_true(
    @canonical.object_field(
      parse_plan_identity_value(wire, 262144, 32, 2).unwrap(),
      "normalization_journal_json",
    )
    is Some(@canonical.String(retained)) &&
    retained == journal,
  )
  assert_true(
    issue_original_client_captured_infer_run_materials(
      request,
      compiled,
      definition,
      None,
      (purpose, _, _, _) => purpose != "run_materials",
    )
    is Err(Input(MaterialsConstructionRefused("run_materials"))),
  )
  assert_true(
    physical_equal(
      prepared_client_local_normalization_original(prepared).unwrap(),
      original,
    ),
  )
}

///|
fn measured_model_inventory_program(
  models_per_stage : Int32,
  extended_stages : Int32,
) -> String {
  let input =
    #|{"id":"input","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false}},"rows":[{"id":"a"}]},"as":"items"}],"results":{"rows":{"from":"items","fields":["id"]}}}
  let stages = [input]
  let mut previous = "input"
  for index in 0..<31 {
    let name = "model_" + index.to_string()
    let models = models_per_stage +
      (if index < extended_stages { 1 } else { 0 })
    let steps = []
    let mut upstream = "rows"
    for model in 0..<models {
      let output = if model == 0 {
        "assessment"
      } else {
        "assessment_" + model.to_string()
      }
      let model_steps =
        $|{"from":"\{upstream}","select":["id"]},{"derive":{"text":{"literal":"original"}}},{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"\{output}"}
      steps.push(model_steps)
      upstream = output
    }
    let body = steps.join(",")
    let stage =
      $|{"id":"\{name}","inputs":{"rows":{"result":{"stage":"\{previous}","result":"rows"}}},"steps":[\{body}],"results":{"rows":{"from":"\{upstream}","fields":["id","outcome","value"]}}}
    stages.push(stage)
    previous = name
  }
  let body = stages.join(",")
  let document =
    $|{"version":"actql/0.1","id":"complete-model-inventory","stages":[\{body}],"results":{"answer":{"from":{"stage":"\{previous}","result":"rows"}}}}
  document
}

///|
test "measured Model Plan keeps original CID across cold material admission at the exact writer limit" {
  let limits = client_standard_pure_compilation_limits()
  let sequence = client_standard_values_sequence_limits()
  let preparation = client_standard_program_preparation_limits()
  let manifests = run_materials_manifests()
  for
    (per_stage, extended, models) in [
      (7, 15, 232),
      (7, 23, 240),
      (6, 18, 204),
      (6, 19, 205),
    ] {
    let authored = measured_model_inventory_program(per_stage, extended)
    assert_true(
      @utf8.encode(authored).length() <=
      preparation.checking.input.source.max_input_bytes,
    )
    let prepared = client_composed_infer_test_program(authored=Some(authored))
    assert_eq(@checked.unit_count(@strategy.graph_program(prepared.graph)), 32)
    let occurrences = prepared_client_composed_infer_occurrences(prepared).unwrap()
    assert_eq(occurrences.length(), models)
    let graphs = occurrences.map(occurrence => {
      issue_installed_client_composed_infer_plan_graph(
        occurrence,
        client_infer_graph_test_execution(prepared, occurrence=Some(occurrence)),
        sequence,
        limits.max_wire_bytes,
        limits.max_nodes,
        limits.max_depth,
      ).unwrap()
    })
    let measure = limits => {
      measure_prepared_client_model_compilation_construction(
        prepared, graphs, manifests, sequence, limits,
      ).unwrap()
    }
    let issue = quote => {
      issue_measured_client_multi_infer_compilation(
        prepared,
        graphs,
        manifests,
        sequence,
        quote,
        source_free_policy=None,
        nodes_out=None,
      )
    }
    let quote = measure(limits)
    let initial = issue(quote).unwrap()
    let bytes = @utf8.encode(initial.plan.plan.wire).length()
    assert_eq(bytes > limits.max_wire_bytes, models == 240)
    assert_true(quote.executable_plan.0 >= bytes)
    let exact = { ..limits, max_executable_plan_bytes: bytes, }
    let explicit = issue(measure(exact)).unwrap()
    assert_eq(explicit.plan.plan.cid, initial.plan.plan.cid)
    let short = { ..exact, max_executable_plan_bytes: bytes - 1, }
    assert_true(issue(measure(short)) is Err(Plan(Encoding)))
    // The larger programs exercise the Plan writer. Only material that can
    // enter the original first Write can proceed to Model execution.
    if models >= 232 {
      continue
    }
    let compiled = issue_client_task_compiled_run(
      prepared,
      initial,
      "sha256:" + "a".repeat(64),
      "sha256:" + "b".repeat(64),
      "2099-01-01T00:00:00.000Z",
    ).unwrap()
    let policy = source_free_policy_originals_fixture()
    let compiled = with_client_infer_result_policy(
      compiled,
      @publication.captured_effect_dependency_body_cid(policy),
      @publication.captured_effect_dependency_body_json(policy),
      65536,
      8192,
      64,
    ).unwrap()
    let definition = issue_client_compiled_run_definition(
      compiled, "complete-model-reads", "same-original", "2026-11-04T00:00:00.000Z",
      "2099-01-01T00:00:00.000Z",
    ).unwrap()
    let request = infer_run_materials_fixture_request(prepared)
    let original = issue_original_client_captured_infer_run_materials(
      request,
      compiled,
      definition,
      None,
      (_, _, _, _) => true,
    ).unwrap()
    let cap = @remote.REMOTE_RUN_MATERIALS_MAX_BYTES
    let bytes = @utf8.encode(original.wire).length()
    assert_eq(bytes <= cap, models == 204)
    let funding_calls = Ref(0)
    let first_write = prepare_client_local_node_infer_first_write_materials(
      original,
      (_, _) => {
        funding_calls.val += 1
        true
      },
      () => true,
    )
    if models == 205 {
      // This result is required to stage acceptance and hand off to the
      // installed Model driver. No resource construction or Write begins.
      assert_true(first_write is Err(CapacityExceeded))
      assert_eq(funding_calls.val, 0)
      continue
    }
    let (policy_originals, cid, rows) = first_write
      .unwrap()
      .journal_inputs(request, compiled, definition)
      .unwrap()
    assert_true(funding_calls.val > 0)
    assert_eq(policy_originals, source_free_policy_originals_wire)
    let key = client_request_scope_cid(request)
    check_client_first_task_material_slots(
      key,
      rows,
      (_, _) => Ok(true),
      "missing or foreign original material",
    ).unwrap()
    let original_observation = capture_client_run_observation_originals(
      compiled, definition,
    ).unwrap()
    let accepted = prepare_client_run_journal_initial_append(
      request,
      definition,
      (0, 0L),
      run_observation_originals=Some(original_observation.wire().unwrap()),
      task_materials_cid=Some(cid),
      publication_policy_originals=Some(policy_originals),
    ).unwrap()
    let (_, saved_run) = accepted.admission_writes()
    let (record, _, _) = decode_client_run_journal_row_with_retained_identity(
      saved_run.physical().body,
      request,
      definition,
      require_retained_identity=true,
    ).unwrap()
    assert_eq(record.task_materials_cid, Some(cid))
    let wire = read_client_task_material_original(
      key,
      record.task_materials_cid.unwrap(),
      (table, key) => {
        if table != "client_task_run_materials" {
          return Err("foreign material namespace")
        }
        Ok(
          rows
          .iter()
          .find_first(row => row.0 == key)
          .map(row => { key, body: row.1, revision: 0L, }),
        )
      },
      "missing or foreign original material",
    ).unwrap()
    assert_eq(wire, original.wire)
    let measurement = Ref(0)
    let funding = Ref(0)
    let restored = admit_client_infer_run_materials(
      wire,
      @publication.publication_contract_identity(definition),
      { text_time: false, veca: false, },
      { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
      manifests,
      {
        preparation,
        sequence,
        max_sequence_steps: limits.max_facts,
        max_sequence_work: limits.max_witnesses,
        max_evidence_bytes: limits.max_wire_bytes,
        max_evidence_nodes: limits.max_nodes,
        max_evidence_depth: limits.max_depth,
      },
      graph=false,
      before_typed_environment=None,
      before_measurement=storage => {
        measurement.val += 1
        @execution.preparation_representation_cost(storage) is Some(_)
      },
      before_compilation=restored_quote => {
        funding.val += 1
        restored_quote.executable_plan == quote.executable_plan
      },
    ).unwrap()
    assert_eq((measurement.val, funding.val), (1, 1))
    assert_eq(restored.compilation.plan.plan.cid, initial.plan.plan.cid)
    assert_eq(
      @publication.publication_contract_identity(restored.run_definition),
      @publication.publication_contract_identity(definition),
    )
    let restored_run = client_task_run_materials_compiled_original(restored).unwrap()
    assert_eq(
      issue_infer_run_materials_fixture(restored_run, restored.run_definition),
      wire,
    )
  }
}
