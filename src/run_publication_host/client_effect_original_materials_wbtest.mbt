///|
fn original_effect_materials_fixture(
  parameters~ : @decode.Cursor? = None,
  parameterized~ : Bool = false,
  alternate~ : Bool = false,
  normalized~ : Bool = false,
  selected_environment~ : @checked.CheckEnvironment? = None,
) -> (
  PreparedClientEffectComputation,
  ClientEffectAllowedRun,
  @publication.PublicationContract,
) {
  let (base, fixture_environment, limits) = client_composed_effect_base_fixture()
  let environment = selected_environment.unwrap_or(fixture_environment)
  let base = if alternate {
    base.replace(old="\"value\":1", new="\"value\":2")
  } else {
    base
  }
  let document = if parameterized {
    base
    .replace(
      old="\"stages\":[",
      new="\"params\":{\"note\":{\"type\":\"string\"}},\"stages\":[",
    )
    .replace(
      old="\"as\":\"selected\"}],",
      new="\"as\":\"selected\"},{\"filter\":{\"eq\":[{\"$param\":\"note\"},{\"$param\":\"note\"}]}}],",
    )
  } else {
    base
  }
  let prepared = prepare_client_effect_computation(
    Unsubmitted,
    document,
    Json,
    environment,
    parameters,
    [],
    limits,
  ).unwrap()
  let bounds = run_materials_limits()
  let normalization = if normalized {
    Some(issue_prepared_client_effect_normalization(prepared).unwrap())
  } else {
    None
  }
  let compilation = issue_prepared_client_effect_compilation(
    prepared,
    run_materials_manifests(),
    bounds.sequence,
    bounds.max_sequence_steps,
    bounds.max_sequence_work,
    bounds.max_evidence_bytes,
    bounds.max_evidence_nodes,
    bounds.max_evidence_depth,
    normalization~,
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
  (prepared, allowed, definition)
}

///|
fn retained_static_effect_fixture(
  document : String,
  environment : @checked.CheckEnvironment,
  supplied : @decode.Cursor?,
  limits : ClientEffectComputationLimits,
) -> @checked.EffectProgramStaticCandidate {
  let parsed = @syntax.parse(
    document,
    limits.program.checking.input,
    format=Json,
  ).unwrap()
  let computation = @checked.prepare_effect_computation_candidate(
    parsed,
    environment,
    supplied,
    [],
    limits.program.checking,
    limits.max_members,
    limits.max_header_work,
  ).unwrap()
  let mappings = @environment.check_mapping_contract_shapes(
    @checked.effect_computation_environment(computation),
    limits.mapping,
    limits.max_mapping_work,
  ).unwrap()
  @checked.close_effect_computation_static(
    computation,
    mappings,
    limits.effects,
  ).unwrap()
}

///|
test "retained static Effect compilation preserves original supplied input without rechecking" {
  let (base, environment, limits) = client_composed_effect_base_fixture()
  let document = base
    .replace(
      old="\"stages\":[",
      new="\"params\":{\"note\":{\"type\":\"string\"}},\"stages\":[",
    )
    .replace(
      old="\"as\":\"selected\"}],",
      new="\"as\":\"selected\"},{\"filter\":{\"eq\":[{\"$param\":\"note\"},{\"$param\":\"note\"}]}}],",
    )
  let source = @source.parse_json_bytes(
    @utf8.encode("{\"note\":\"e\\u0301\\r\\n\\n\\r\"}"),
    { max_input_bytes: 1024, max_nodes: 10, max_depth: 3, },
  ).unwrap()
  let supplied = @decode.admit(source, {
    max_nodes: 10,
    max_depth: 3,
    max_string_bytes: 1024,
    max_total_string_bytes: 1024,
  }).unwrap()
  let candidate = retained_static_effect_fixture(
    document,
    environment,
    Some(supplied),
    limits,
  )
  let (parsed, original_supplied) = @checked.effect_program_static_original_input(
    candidate,
  )
  assert_true(
    original_supplied is Some(original) && physical_equal(original, supplied),
  )
  // These unused checking bounds cannot parse or check this Program again.
  // The actual lowering and graph bounds are unchanged.
  let compilation_limits = {
    ..limits.program,
    checking: {
      input: {
        ..limits.program.checking.input,
        source: { ..limits.program.checking.input.source, max_input_bytes: 0, },
      },
      compilation: { ..limits.program.checking.compilation, work: 0, },
    },
  }
  let prepared = prepare_static_client_effect_computation(
    Unsubmitted,
    candidate,
    compilation_limits,
    limits.max_mapping_work,
  ).unwrap()
  assert_true(physical_equal(prepared.candidate, candidate))
  assert_true(physical_equal(prepared.source, parsed))
  assert_true(
    prepared.supplied is Some(original) && physical_equal(original, supplied),
  )
  assert_eq(
    prepared_client_effect_computation_environment_cid(prepared),
    @checked.checking_environment_cid(environment),
  )
  let (_, parameters, _) = client_effect_funded_original_input_wires(prepared, (
    _,
    _,
    _,
    _,
  ) => true).unwrap()
  let actual = decode_client_run_materials_parameters(parameters)
    .unwrap()
    .unwrap()
  let object = @decode.open_object(actual).unwrap()
  assert_eq(
    @decode.text(@decode.lookup(object, "note").unwrap()).unwrap(),
    "e\u0301\r\n\n\r",
  )
}

///|
test "retained static Effect compilation keeps actual task and graph bounds" {
  let (document, environment, limits) = client_composed_effect_base_fixture()
  let candidate = retained_static_effect_fixture(
    document,
    environment,
    None,
    limits,
  )
  assert_true(
    prepare_static_client_effect_computation(
      Unsubmitted,
      candidate,
      { ..limits.program, max_tasks: 0, },
      limits.max_mapping_work,
    )
    is Err(Graph(@strategy.GraphIssue::TaskLimit)),
  )
  assert_true(
    prepare_static_client_effect_computation(
      Unsubmitted,
      candidate,
      { ..limits.program, max_graph_work: 0, },
      limits.max_mapping_work,
    )
    is Err(Graph(@strategy.GraphIssue::WorkLimit)),
  )
}

///|
test "original Effect materials project original Program environment request and lifetime" {
  let (prepared, allowed, definition) = original_effect_materials_fixture()
  let normalization = issue_prepared_client_effect_normalization(prepared).unwrap()
  let request = prepare_client_effect_request_identity(
    prepared,
    "sha256:" + "c".repeat(64),
    "original-caller",
    source_free_caller_input_intent_cid(),
  ).unwrap()
  let wire = issue_prepared_client_effect_run_materials(
    allowed,
    definition,
    request=Some(request),
    before_body=(_, _, _, _) => true,
  ).unwrap()
  let body = read_client_run_materials_body(
    wire,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
    graph=false,
  ).unwrap()
  let writer = @encode.writer(65536, 8192, 64)
  @syntax.emit_program_source(prepared.source, writer)
  assert_eq(body.program, @encode.finish(writer))
  assert_eq(body.scope_id, "original-scope")
  assert_eq(body.run_id, "original-effect-run")
  assert_eq(body.created_at, "2026-10-09T00:00:00.000Z")
  assert_eq(body.valid_until, "2026-10-10T00:00:00.000Z")
  assert_eq(
    body.prepared_wire,
    @publication.run_evidence_value_json(
      @publication.run_publication_prepared(allowed.admission),
    ),
  )
  assert_eq(
    body.authorization_wire,
    @publication.run_evidence_value_json(
      @publication.run_publication_authorization(allowed.admission),
    ),
  )
  assert_true(
    physical_equal(
      normalization,
      issue_prepared_client_effect_normalization(prepared).unwrap(),
    ),
  )
  assert_eq(
    admit_client_request_identity_record_wire(body.request_wire.unwrap()).unwrap(),
    request,
  )
}

///|
test "original Effect materials preserve supplied Unicode and line ending values" {
  let values = "{\"note\":\"e\\u0301\\r\\n\\n\\r\"}"
  let source = @source.parse_json_bytes(@utf8.encode(values), {
    max_input_bytes: 1024,
    max_nodes: 10,
    max_depth: 3,
  }).unwrap()
  let parameters = @decode.admit(source, {
    max_nodes: 10,
    max_depth: 3,
    max_string_bytes: 1024,
    max_total_string_bytes: 1024,
  }).unwrap()
  let (_, allowed, definition) = original_effect_materials_fixture(
    parameters=Some(parameters),
    parameterized=true,
  )
  let wire = issue_prepared_client_effect_run_materials(allowed, definition, before_body=(
    _,
    _,
    _,
    _,
  ) => true).unwrap()
  let body = read_client_run_materials_body(
    wire,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
    graph=false,
  ).unwrap()
  let actual = body.parameters.unwrap()
  let object = @decode.open_object(actual).unwrap()
  assert_eq(
    @decode.text(@decode.lookup(object, "note").unwrap()).unwrap(),
    "e\u0301\r\n\n\r",
  )
}

///|
test "original Effect materials reject a foreign Run and request before encoding" {
  let (_, allowed, definition) = original_effect_materials_fixture()
  let (other, _, foreign) = original_effect_materials_fixture(alternate=true)
  // A definition for another checked Program does not bind this original Owner.
  assert_true(
    issue_prepared_client_effect_run_materials(allowed, foreign, before_body=(
      _,
      _,
      _,
      _,
    ) => true)
    is Err(Binding(_)),
  )
  let foreign_request = prepare_client_effect_request_identity(
    other,
    "sha256:" + "d".repeat(64),
    "foreign-caller",
    source_free_caller_input_intent_cid(),
  ).unwrap()
  // A request from another Program cannot replace the original request scope.
  let projection = issue_prepared_client_effect_run_materials(
    allowed,
    definition,
    request=Some(foreign_request),
    before_body=(_, _, _, _) => true,
  )
  assert_true(projection is Err(Request(_)))
}

///|
// The compiler is an explicit original here, not a Resource admission. The
// eventual Request caller must retain and fund it before entering this codec.
test "Effect material binding uses the supplied original compilation without rechecking its Program" {
  let (prepared, allowed, definition) = original_effect_materials_fixture()
  let request = prepare_client_effect_request_identity(
    prepared,
    "sha256:" + "c".repeat(64),
    "original-compiled-materials",
    source_free_caller_input_intent_cid(),
  ).unwrap()
  let wire = issue_prepared_client_effect_run_materials(
    allowed,
    definition,
    request=Some(request),
    before_body=(_, _, _, _) => true,
  ).unwrap()
  let (_, _, effect_limits) = client_composed_effect_base_fixture()
  let restored = admit_client_effect_run_materials(
    wire,
    @publication.publication_contract_identity(definition),
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
    run_materials_manifests(),
    explicit_client_effect_material_limits(run_materials_limits()),
    effect_limits,
    original_compilation=Some(allowed.compilation),
    expected_request=Some(request),
    graph=false,
    before_typed_environment=None,
    before_compilation=None,
  ).unwrap()
  assert_true(physical_equal(restored.prepared, prepared))
  assert_true(physical_equal(restored.compilation, allowed.compilation))
  assert_eq(restored.request, Some(request))
  assert_eq(
    @publication.publication_contract_identity(restored.run_definition),
    @publication.publication_contract_identity(definition),
  )
}

///|
test "Effect material binding rejects changed authored input without a second Program parser" {
  let (prepared, allowed, definition) = original_effect_materials_fixture()
  let request = prepare_client_effect_request_identity(
    prepared,
    "sha256:" + "c".repeat(64),
    "original-compiled-materials",
    source_free_caller_input_intent_cid(),
  ).unwrap()
  let wire = issue_prepared_client_effect_run_materials(
    allowed,
    definition,
    request=Some(request),
    before_body=(_, _, _, _) => true,
  ).unwrap()
  let body = parse_plan_identity_value(wire, 100000, 10000, 100).unwrap()
  let body = @canonical.object_without_field(body, "program").unwrap()
  let changed = @canonical.object_with_string_field(
    body, "program", "this is deliberately not a Program",
  ).unwrap()
  let changed = @canonical.stringify_value(changed, 100000, 10000, 100)
  let (_, _, effect_limits) = client_composed_effect_base_fixture()
  assert_true(
    admit_client_effect_run_materials(
      changed,
      @publication.publication_contract_identity(definition),
      { text_time: false, veca: false, },
      { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
      run_materials_manifests(),
      explicit_client_effect_material_limits(run_materials_limits()),
      effect_limits,
      original_compilation=Some(allowed.compilation),
      expected_request=Some(request),
      graph=false,
      before_typed_environment=None,
      before_compilation=None,
    )
    is Err(RunMismatch),
  )
}

///|
test "Effect material binding requires the independently selected original Request" {
  let (prepared, allowed, definition) = original_effect_materials_fixture()
  let request = prepare_client_effect_request_identity(
    prepared,
    "sha256:" + "c".repeat(64),
    "original-compiled-materials",
    source_free_caller_input_intent_cid(),
  ).unwrap()
  let foreign = prepare_client_effect_request_identity(
    prepared,
    "sha256:" + "c".repeat(64),
    "foreign-compiled-materials",
    source_free_caller_input_intent_cid(),
  ).unwrap()
  let wire = issue_prepared_client_effect_run_materials(
    allowed,
    definition,
    request=Some(request),
    before_body=(_, _, _, _) => true,
  ).unwrap()
  let (_, _, effect_limits) = client_composed_effect_base_fixture()
  for expected in [None, Some(foreign)] {
    assert_true(
      admit_client_effect_run_materials(
        wire,
        @publication.publication_contract_identity(definition),
        { text_time: false, veca: false, },
        {
          rela: true,
          sga: false,
          tea: false,
          calendar: false,
          text_rank: false,
        },
        run_materials_manifests(),
        explicit_client_effect_material_limits(run_materials_limits()),
        effect_limits,
        original_compilation=Some(allowed.compilation),
        expected_request=expected,
        graph=false,
        before_typed_environment=None,
        before_compilation=None,
      )
      is Err(Request(IdentityMismatch)),
    )
  }
}

///|
test "Effect material binding rejects a different original compiler without rebuilding it" {
  let (prepared, allowed, definition) = original_effect_materials_fixture()
  let (_, foreign, _) = original_effect_materials_fixture(alternate=true)
  let request = prepare_client_effect_request_identity(
    prepared,
    "sha256:" + "c".repeat(64),
    "original-compiled-materials",
    source_free_caller_input_intent_cid(),
  ).unwrap()
  let wire = issue_prepared_client_effect_run_materials(
    allowed,
    definition,
    request=Some(request),
    before_body=(_, _, _, _) => true,
  ).unwrap()
  let (_, _, effect_limits) = client_composed_effect_base_fixture()
  assert_true(
    admit_client_effect_run_materials(
      wire,
      @publication.publication_contract_identity(definition),
      { text_time: false, veca: false, },
      { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
      run_materials_manifests(),
      explicit_client_effect_material_limits(run_materials_limits()),
      effect_limits,
      original_compilation=Some(foreign.compilation),
      expected_request=Some(request),
      graph=false,
      before_typed_environment=None,
      before_compilation=None,
    )
    is Err(Binding(_)),
  )
}

///|
test "Effect material binding reuses live custody and never displaces it with another Request" {
  let (prepared, allowed, definition) = original_effect_materials_fixture(
    normalized=true,
  )
  let request = prepare_client_effect_request_identity(
    prepared,
    "sha256:" + "c".repeat(64),
    "bound-original",
    source_free_caller_input_intent_cid(),
  ).unwrap()
  let foreign = prepare_client_effect_request_identity(
    prepared,
    "sha256:" + "c".repeat(64),
    "other-original",
    source_free_caller_input_intent_cid(),
  ).unwrap()
  let normalization = issue_prepared_client_effect_normalization(prepared).unwrap()
  let issued = issue_prepared_client_effect_normalization_materials(
    allowed,
    definition,
    normalization,
    request=Some(request),
    before_body=(_, _, _, _) => true,
  ).unwrap()
  let bound = bind_prepared_client_effect_original_materials(
    allowed,
    definition,
    issued,
    request=Some(request),
  ).unwrap()
  let wire = client_effect_issued_normalization_materials_wire(issued)
  let (_, _, effect_limits) = client_composed_effect_base_fixture()
  let restored = admit_client_effect_run_materials(
    wire,
    @publication.publication_contract_identity(definition),
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
    run_materials_manifests(),
    explicit_client_effect_material_limits(run_materials_limits()),
    effect_limits,
    original_compilation=Some(allowed.compilation),
    original_materials=Some(issued),
    expected_request=Some(request),
    graph=false,
    before_typed_environment=None,
    before_compilation=None,
  ).unwrap()
  assert_true(
    physical_equal(
      restored.normalization.unwrap(),
      bound.normalization.unwrap(),
    ),
  )
  let foreign_wire = issue_prepared_client_effect_run_materials(
    allowed,
    definition,
    normalization=Some(normalization),
    request=Some(foreign),
    before_body=(_, _, _, _) => true,
  ).unwrap()
  assert_true(
    admit_client_effect_run_materials(
      foreign_wire,
      @publication.publication_contract_identity(definition),
      { text_time: false, veca: false, },
      { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
      run_materials_manifests(),
      explicit_client_effect_material_limits(run_materials_limits()),
      effect_limits,
      original_compilation=Some(allowed.compilation),
      expected_request=Some(foreign),
      graph=false,
      before_typed_environment=None,
      before_compilation=None,
    )
    is Err(Normalization(ForeignMaterials)),
  )
  assert_true(
    physical_equal(
      prepared.normalization_custody.unwrap(),
      bound.normalization.unwrap(),
    ),
  )
}

///|
test "saved authored Effect uses the authenticated Submission input and exact material Request" {
  let (document, environment, effect_limits) = client_composed_effect_base_fixture()
  let reference = saved_snapshot_reference()
  let input = "{\"input\":" +
    document +
    ",\"kind\":\"program\",\"parameters\":null"
  let intent = prepare_client_submitted_intent(
    input + ",\"stopBefore\":\"commit\"}",
    65536,
    8192,
    64,
  ).unwrap()
  let other_intent = prepare_client_submitted_intent(
    input + "}",
    65536,
    8192,
    64,
  ).unwrap()
  let parsed = @syntax.parse(
    document,
    effect_limits.program.checking.input,
    format=Json,
  ).unwrap()
  let candidate = @checked.prepare_effect_computation_candidate(
    parsed,
    environment,
    None,
    [],
    effect_limits.program.checking,
    effect_limits.max_members,
    effect_limits.max_header_work,
  ).unwrap()
  let (prepared, _) = observe_prepare_checked_client_effect_computation(
    RetainedSubmission(intent),
    candidate,
    effect_limits,
  )
  let prepared = prepared.unwrap()
  let limits = run_materials_limits()
  let manifests = run_materials_manifests()
  let normalization = issue_prepared_client_effect_normalization(prepared).unwrap()
  let compilation = issue_prepared_client_effect_compilation(
    prepared,
    manifests,
    limits.sequence,
    limits.max_sequence_steps,
    limits.max_sequence_work,
    limits.max_evidence_bytes,
    limits.max_evidence_nodes,
    limits.max_evidence_depth,
    normalization=Some(normalization),
    source_free_policy=None,
  ).unwrap()
  let scope = client_submission_epoch_token_authority_scope_cid(reference.epoch)
  let request = prepare_client_original_effect_request_identity(
    prepared,
    scope,
    reference.request_id,
    submitted_input_cid=Some(client_submitted_intent_cid(intent)),
  ).unwrap()
  let other_request = prepare_client_effect_request_identity(
    prepared,
    scope,
    reference.request_id,
    client_submitted_intent_cid(other_intent),
  ).unwrap()
  let allowed = issue_client_effect_allowed_run(
    compilation,
    scope,
    "sha256:" + "a".repeat(64),
    "2026-10-10T00:00:00.000Z",
  ).unwrap()
  let definition = issue_client_effect_run_definition(
    allowed, "original-scope", "original-effect-run", "2026-10-09T00:00:00.000Z",
    "2026-10-10T00:00:00.000Z",
  ).unwrap()
  let issued = issue_prepared_client_effect_normalization_materials(
    allowed,
    definition,
    normalization,
    request=Some(request),
    before_body=(_, _, _, _) => true,
  ).unwrap()
  let wire = client_effect_issued_normalization_materials_wire(issued)
  let run = @publication.publication_contract_identity(definition)
  let proof = prepare_client_effect_retained_submission_input(
    reference, intent, request, run,
  ).unwrap()
  let other_reference = prepare_client_submission_reference_record(
    reference.epoch,
    "foreign-request",
  ).unwrap()
  assert_true(
    prepare_client_effect_retained_submission_input(
      other_reference, intent, request, run,
    )
    is Err(IdentityMismatch),
  )
  assert_true(
    prepare_client_effect_retained_submission_input(
      reference, other_intent, request, run,
    )
    is Err(IdentityMismatch),
  )
  fn admit(wire, definition, expected, submitted_input) {
    admit_client_effect_run_materials(
      wire,
      definition,
      { text_time: false, veca: false, },
      { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
      manifests,
      explicit_client_effect_material_limits(limits),
      effect_limits,
      expected_request=Some(expected),
      retained_submission_input=submitted_input,
      graph=false,
      before_typed_environment=None,
      before_compilation=None,
    )
  }
  assert_true(admit(wire, run, request, None) is Err(Request(IdentityMismatch)))
  assert_true(
    admit(wire, "sha256:" + "b".repeat(64), request, Some(proof))
    is Err(Request(IdentityMismatch)),
  )
  assert_true(
    admit(wire, run, other_request, Some(proof))
    is Err(Request(IdentityMismatch)),
  )
  let changed = wire.replace(
    old=client_request_intent_cid(request),
    new=client_request_intent_cid(other_request),
  )
  assert_true(changed != wire)
  assert_true(admit(changed, run, request, Some(proof)) is Err(_))
  let changed_program = wire.replace(old="client-effect", new="foreign-effect")
  assert_true(changed_program != wire)
  assert_true(admit(changed_program, run, request, Some(proof)) is Err(_))
  let restored = admit(wire, run, request, Some(proof)).unwrap()
  assert_eq(restored.request, Some(request))
  assert_eq(
    client_effect_normalization_materials_cid(restored),
    Some("sha256:" + @sha.hex(@utf8.encode(wire))),
  )
  assert_eq(
    @publication.publication_contract_identity(restored.run_definition),
    run,
  )
}

///|
test "installed Effect measurement and issuance honor both original compiler profiles" {
  let (document, environment, limits) = client_composed_effect_base_fixture()
  let program = limits.program
  let checker = program.checking
  let original = checker.compilation
  let selection = {
    ..original,
    artifacts: { bytes: 140000, nodes: 12500, depth: 90, },
  }
  let candidate = retained_static_effect_fixture(document, environment, None, {
    ..limits,
    program: { ..program, checking: { ..checker, compilation: selection, }, },
  })
  let manifests = run_materials_manifests()
  for bytes in [120000, 1] {
    let compiler = {
      ..original,
      work: 148000,
      structure: { ..original.structure, steps: 1200, },
      artifacts: { bytes, nodes: 15000, depth: 80, },
    }
    let owner = prepare_static_client_effect_computation(
      Unsubmitted,
      candidate,
      { ..program, checking: { ..checker, compilation: compiler, }, },
      limits.max_mapping_work,
    ).unwrap()
    let bounds = prepared_client_effect_compilation_limits(owner)
    assert_eq(bounds, {
      max_facts: 1200,
      max_witnesses: 148000,
      max_wire_bytes: bytes,
      max_executable_plan_bytes: bytes,
      max_nodes: 12500,
      max_depth: 80,
    })
    let proof = issue_prepared_client_effect_selected_normalization(
      owner,
      allow_source_completion=true,
    )
    if bytes == 1 {
      assert_true(proof is Err(Evidence(@publication.RunEvidenceEncoding)))
      assert_true(owner.normalization is None)
    } else {
      let proof = proof.unwrap()
      let compiled = compile_selected_client_effect(
        owner,
        manifests,
        proof,
        [],
        source_free_policy=None,
      ).unwrap()
      assert_true(
        physical_equal(client_effect_compilation_owner(compiled), owner),
      )
    }
  }
}
