///|
test "Effect run materials preserve original evidence and reject replaced identity" {
  let (document, environment, effect_limits) = client_composed_effect_base_fixture()
  let prepared = prepare_client_effect_computation(
    Unsubmitted,
    document,
    Json,
    environment,
    None,
    [],
    effect_limits,
  ).unwrap()
  let limits = run_materials_limits()
  let manifests = run_materials_manifests()
  let compilation = issue_prepared_client_effect_compilation(
    prepared,
    manifests,
    limits.sequence,
    limits.max_sequence_steps,
    limits.max_sequence_work,
    limits.max_evidence_bytes,
    limits.max_evidence_nodes,
    limits.max_evidence_depth,
    source_free_policy=None,
  ).unwrap()
  let allowed = issue_client_effect_allowed_run(
    compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2026-10-10T00:00:00.000Z",
  ).unwrap()
  let definition = issue_client_effect_run_definition(
    allowed, "original-scope", "original-effect-run", "2026-10-09T00:00:00.000Z",
    "2026-10-10T00:00:00.000Z",
  ).unwrap()
  let compiled = client_effect_allowed_component_run(allowed, None)
  check_client_compiled_run_definition(compiled, definition).unwrap()
  assert_eq(prepared_client_captured_prefix_count(compiled.owner), 0)
  assert_true(
    issue_client_compiled_local_values_invocation(
      compiled, definition, 65536, 8192, 64,
    )
    is Err(@publication.RunEvidenceReferenceMismatch("local_values_run")),
  )
  let request = prepare_client_effect_request_identity(
    prepared,
    "sha256:" + "c".repeat(64),
    "original-effect-caller",
    source_free_caller_input_intent_cid(),
  ).unwrap()
  let request_wire = client_request_identity_record_wire(request).unwrap()
  assert_eq(
    admit_client_request_identity_record_wire(request_wire).unwrap(),
    request,
  )
  let wire = issue_prepared_client_effect_run_materials(
    allowed,
    definition,
    request=Some(request),
    before_body=(_, _, _, _) => true,
  ).unwrap()
  // Selection is syntactic, before semantic admission by the chosen Owner.
  assert_true(
    inspect_client_run_materials_execution_family(
      wire,
      { text_time: false, veca: false, },
      { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
      limits.preparation,
    )
    is Ok(EffectComputation),
  )
  let definition_cid = @publication.publication_contract_identity(definition)
  let restored = admit_client_effect_run_materials(
    wire,
    definition_cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
    manifests,
    explicit_client_effect_material_limits(limits),
    effect_limits,
    graph=false,
    before_typed_environment=None,
    before_compilation=None,
  ).unwrap()
  assert_eq(restored.request, Some(request))
  let receipt_bindings = client_effect_run_receipt_bindings(
    restored, 65536, 4096, 64,
  ).unwrap()
  assert_eq(
    @publication.run_evidence_value_identity(receipt_bindings),
    "sha256:5400e202cc7c63c3b757399f3a694b413f7b717ce58aa887cc156c6a39aab67f",
  )
  assert_eq(
    @publication.run_evidence_value_json(receipt_bindings),
    "{\"bindings\":{},\"invocation_bindings_cid\":\"sha256:5400e202cc7c63c3b757399f3a694b413f7b717ce58aa887cc156c6a39aab67f\",\"version\":\"actql-invocation-bindings/0.1\"}",
  )
  // Equal serialized Program bytes do not replace the original checked Owner.
  assert_true(
    client_effect_run_receipt_bindings(
      { ..restored, prepared, },
      65536,
      4096,
      64,
    )
    is Err(ForeignMaterials),
  )
  assert_true(
    client_effect_run_receipt_bindings(restored, 0, 4096, 64)
    is Err(Bindings(Evidence(_))),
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
  for
    altered in [
      request_wire.replace(old="original-effect-caller", new="different-caller"),
      request_wire.replace(
        old="sha256:" + "c".repeat(64),
        new="sha256:" + "d".repeat(64),
      ),
      "{}",
      request_wire.unsafe_substring(start=0, end=request_wire.length() - 1) +
      ",\"extra\":true}",
    ] {
    assert_true(admit_client_request_identity_record_wire(altered) is Err(_))
  }
  assert_eq(
    @publication.publication_contract_json(restored.run_definition),
    @publication.publication_contract_json(definition),
  )
  assert_eq(
    @publication.run_evidence_value_json(
      client_effect_allowed_run_prepared(restored.allowed),
    ),
    @publication.run_evidence_value_json(
      client_effect_allowed_run_prepared(allowed),
    ),
  )
  assert_eq(
    @publication.run_evidence_value_json(
      client_effect_allowed_run_authorization(restored.allowed),
    ),
    @publication.run_evidence_value_json(
      client_effect_allowed_run_authorization(allowed),
    ),
  )
  assert_eq(
    prepared_client_effect_identity(restored.prepared),
    prepared_client_effect_identity(prepared),
  )
  assert_true(
    bind_client_effect_compiled_run(
      restored.prepared,
      restored.allowed,
      restored.run_definition,
    )
    is Ok(_),
  )
  // The receiving Owner is reconstructed, not the process-local sender handle.
  assert_false(physical_equal(restored.prepared, prepared))
  let changed = wire.replace(old="original-effect-run", new="other-effect-run")
  // Family selection does not turn a changed Run into an admitted Run.
  assert_true(
    inspect_client_run_materials_execution_family(
      changed,
      { text_time: false, veca: false, },
      { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
      limits.preparation,
    )
    is Ok(EffectComputation),
  )

  assert_true(
    admit_client_effect_run_materials(
      changed,
      definition_cid,
      { text_time: false, veca: false, },
      { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
      manifests,
      explicit_client_effect_material_limits(limits),
      effect_limits,
      graph=false,
      before_typed_environment=None,
      before_compilation=None,
    )
    is Err(RunMismatch),
  )
  let admit_original = candidate => {
    admit_client_effect_run_materials(
      candidate,
      definition_cid,
      { text_time: false, veca: false, },
      { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
      manifests,
      explicit_client_effect_material_limits(limits),
      effect_limits,
      graph=false,
      expected_request=Some(request),
      original_compilation=Some(compilation),
      before_typed_environment=None,
      before_compilation=None,
    )
  }
  assert_true(
    physical_equal(admit_original(wire).unwrap().compilation, compilation),
  )
  let changed_program = document.replace(old="\"save\":", new="\"other\":")
  guard @json.parse(wire) is Object(fields) else { fail("original materials") }
  fields["program"] = Json(changed_program)
  assert_true(
    admit_original(Json::object(fields).stringify()) is Err(RunMismatch),
  )
  assert_true(
    admit_client_effect_run_materials(
      "{}",
      definition_cid,
      { text_time: false, veca: false, },
      { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
      manifests,
      explicit_client_effect_material_limits(limits),
      effect_limits,
      graph=false,
      before_typed_environment=None,
      before_compilation=None,
    )
    is Err(Input(MaterialsMalformed)),
  )
}

///|
test "acquired Effect run materials retain the original two-task graph" {
  let document =
    #|{"version":"actql/0.1","id":"acquired-effect-materials","stages":[{"id":"source","inputs":{"table":{"connector":"crm/main","resource":"r"}},"steps":[{"filter":"id >= 0"},{"select":["id","amount"],"as":"selected"}],"results":{"rows":{"from":"selected","fields":["id","amount"]}}},{"id":"apply","inputs":{"input":{"result":{"stage":"source","result":"rows"}}},"steps":[{"derive":{"value":{"literal":1}},"as":"selected"}],"results":{"out":{"from":"selected","fields":["value"]}},"effects":{"save":{"create":{"target":"connector://crm/account","mapping":"mapping:crm.account.v1","from":{"result":"out"}}}}}],"results":{"answer":{"from":{"stage":"apply","result":"out"}}}}
  let environment = admit_client_check_environment(
    local_normalization_environment_wire,
    "sha256:1217d8beb5008e7f6ff144033d8747d78fc327c16553c48db9b3d7b047b64108",
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let (_, _, base_limits) = client_composed_effect_base_fixture()
  let effect_limits = {
    ..base_limits,
    program: client_standard_program_preparation_limits(),
  }
  let limits = run_materials_limits()
  let manifests = run_materials_manifests()
  let prepared = prepare_client_effect_computation(
    Unsubmitted,
    document,
    Json,
    environment,
    None,
    [],
    effect_limits,
  ).unwrap()
  let compilation = issue_prepared_client_effect_compilation(
    prepared,
    manifests,
    limits.sequence,
    limits.max_sequence_steps,
    limits.max_sequence_work,
    limits.max_evidence_bytes,
    limits.max_evidence_nodes,
    limits.max_evidence_depth,
    source_free_policy=None,
  ).unwrap()
  let allowed = issue_client_effect_allowed_run(
    compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2026-10-10T00:00:00.000Z",
  ).unwrap()
  let definition = issue_client_effect_run_definition(
    allowed, "original-scope", "original-acquired-effect-run", "2026-10-09T00:00:00.000Z",
    "2026-10-10T00:00:00.000Z",
  ).unwrap()
  let wire = issue_prepared_client_effect_run_materials(allowed, definition, before_body=(
    _,
    _,
    _,
    _,
  ) => true).unwrap()
  let restored = admit_client_effect_run_materials(
    wire,
    @publication.publication_contract_identity(definition),
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
    manifests,
    explicit_client_effect_material_limits(limits),
    effect_limits,
    graph=false,
    before_typed_environment=None,
    before_compilation=None,
  ).unwrap()
  assert_true(restored.request is None)
  let graph = @strategy.checked_effect_computation_graph(
    prepared_client_effect_computation_graph(restored.prepared),
  )
  assert_eq(@strategy.graph_task_count(graph), 2)
  assert_eq(@strategy.graph_captured_prefix(graph), 1)
  assert_eq(
    prepared_client_effect_identity(restored.prepared),
    prepared_client_effect_identity(prepared),
  )
}

///|
test "Local Effect compiles and cold restores the checked 200-row Values original" {
  let (base, environment, effect_limits) = client_composed_effect_base_fixture()
  let rows = Array::makei(200, index => "{\"value\":" + index.to_string() + "}")
  let document = base.replace(
    old="\"rows\":[{\"value\":1}]",
    new="\"rows\":[" + rows.join(",") + "]",
  )
  let prepared = prepare_client_effect_computation(
    Unsubmitted,
    document,
    Json,
    environment,
    None,
    [],
    effect_limits,
  ).unwrap()
  assert_eq(prepared_client_effect_sequence_limits(prepared).max_rows, 200)
  let manifests = run_materials_manifests()
  let normalization = issue_prepared_client_effect_selected_normalization(
    prepared,
    allow_source_completion=true,
  ).unwrap()
  let compiled = compile_selected_client_effect(
    prepared,
    manifests,
    normalization,
    [],
    source_free_policy=None,
  ).unwrap()
  let scope = "sha256:" + "a".repeat(64)
  let at = "2026-10-09T00:00:00.000Z"
  let until = "2026-10-10T00:00:00.000Z"
  let request = prepare_client_original_effect_request_identity(
    prepared, scope, "wide-effect",
  ).unwrap()
  let allowed = issue_client_effect_allowed_run(
    compiled,
    scope,
    "sha256:" + "b".repeat(64),
    until,
  ).unwrap()
  let (definition, _, issued) = issue_bound_client_effect_run_originals(
    allowed,
    "original-scope",
    "wide-effect",
    at,
    until,
    normalization,
    request,
    before_body=(_, _, _, _) => true,
  ).unwrap()
  let original = client_effect_issued_normalization_materials_wire(issued)
  let expected = @publication.publication_contract_identity(definition)
  let limits = run_materials_limits()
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
    admit_client_effect_run_materials(
      original,
      expected,
      expressions,
      operations,
      manifests,
      explicit_client_effect_material_limits(limits),
      effect_limits,
      expected_request=Some(request),
      graph=false,
      before_typed_environment=None,
      before_compilation=None,
    )
    is Err(
      Compilation(
        Graph(Fragment(Pipeline(Sequence(ValuesFailure(_, ValuesLimit))))),
      ),
    ),
  )
  let mut quote = None
  let mut construction = None
  let cold = admit_client_effect_run_materials(
    original,
    expected,
    expressions,
    operations,
    manifests,
    limits.with_sequence(CheckedValues),
    effect_limits,
    expected_request=Some(request),
    before_compilation=Some(input => {
      quote = Some((input.sequence.max_rows, input.selection.models().length()))
      let codec = {
        max_facts: limits.max_sequence_steps,
        max_witnesses: limits.max_sequence_work,
        max_wire_bytes: limits.max_evidence_bytes,
        max_executable_plan_bytes: limits.max_evidence_bytes,
        max_nodes: limits.max_evidence_nodes,
        max_depth: limits.max_evidence_depth,
      }
      prepared_client_effect_measurement_storage(input, codec)
      .bind(_ => {
        measure_prepared_client_effect_compilation_construction(
          input, manifests, codec,
        )
      })
      .map(measured => {
        construction = Some(measured)
        measured
      })
      .map_err(_ => Compilation(Encoding))
    }),
    graph=false,
    before_typed_environment=None,
  ).unwrap()
  assert_eq(quote, Some((200, 0)))
  assert_true(
    client_effect_compilation_construction_matches(
      construction.unwrap(),
      cold.prepared,
    ),
  )
  assert_eq(
    @publication.publication_contract_identity(cold.run_definition),
    expected,
  )
  assert_eq(cold.request, Some(request))
}
