///|
// This exercises only semantic projection over explicit whitebox Scope DATA.
// The real compiler/checked owner and an actual completed Values output are
// used; bypassing the private Scope factory here is not Model/Source execution
// or evidence of its physical construction/backing. The normal caller instead
// enters through client_infer_host's original OutputUse/complete-issuer wrapper.
fn model_local_invocation_fixture() -> (
  ClientCompiledRun,
  ClientInferCallScope,
  @publication.CapturedEffectDependencyBody,
) raise {
  let (_, allowed, _, _) = selected_infer_original_fixture()
  let compiled = client_effect_allowed_component_run(allowed, None)
  let (plan, occurrence) = client_effect_compilation_infer_original(
    allowed.compilation,
  ).unwrap()
  model_local_invocation_for(compiled, plan, occurrence)
}

///|
fn model_local_invocation_for(
  compiled : ClientCompiledRun,
  plan : ClientInferPlanGraph,
  occurrence : ClientInferOccurrence,
) -> (
  ClientCompiledRun,
  ClientInferCallScope,
  @publication.CapturedEffectDependencyBody,
) raise {
  guard compiled.compilation is Effects(allowed) else {
    fail("Effect compiler")
  }
  let input = local_distinct_execute(
    local_explicit_cast_original(text="SELECT ABS(-1) AS id"),
  )
  let cid = "sha256:" + "a".repeat(64)
  let unit = @checked.unit_definition_cid(
    @checked.effect_program_static_checked_computation(
      allowed.compilation.owner.candidate,
    ),
    occurrence.stage,
  ).unwrap()
  let artifact = @publication.seal_run_evidence_value(
    "model_input_artifact",
    "{\"version\":\"actql-model-input-artifact/0.1\",\"program_definition_cid\":\"" +
    cid +
    "\",\"unit_definition_cid\":\"" +
    unit +
    "\",\"source_ordinal\":" +
    occurrence.step.to_string() +
    ",\"effective_inputs_cid\":\"" +
    cid +
    "\",\"input_fragment_cid\":\"" +
    cid +
    "\",\"logical_relation_cid\":\"" +
    cid +
    "\",\"relation_schema_cid\":\"" +
    cid +
    "\",\"ordered_rows_cid\":\"" +
    cid +
    "\",\"completeness\":\"complete\"}",
    10000,
    1000,
    20,
  ).unwrap()
  let preimage = "{\"input_logical_relation_cid\":\"" +
    cid +
    "\",\"input_relation_schema_cid\":\"" +
    cid +
    "\",\"outcome_logical_relation_cid\":\"" +
    cid +
    "\",\"outcome_relation_schema_cid\":\"" +
    cid +
    "\",\"source_ordinal\":" +
    occurrence.step.to_string() +
    ",\"unit_definition_cid\":\"" +
    unit +
    "\",\"version\":\"actql-local-model-observation/0.1\"}"
  let hash = "sha256:" + @sha.hex(@utf8.encode(preimage))
  let wire = preimage.replace(
    old=",\"source_ordinal\":",
    new=",\"self_cid\":\"" + hash + "\",\"source_ordinal\":",
  )
  let body = @publication.admit_local_effect_dependency_body(
    "local_model_observation", wire, 10000, 1000, 20,
  ).unwrap()
  let scope : ClientInferCallScope = {
    owner: compiled.owner,
    plan,
    input,
    artifact,
    effective: artifact,
    source: None,
    sources: [],
    result_inputs: [],
    original_result_inputs: [],
    saved_origin: None,
    custody: OrdinaryInput,
    whole_terminal: Unclaimed,
    named_sources: [],
    generation: None,
    unit_definition_cid: unit,
    source_ordinal: occurrence.step,
  }
  (compiled, scope, body)
}

///|
test "single Model local Invocation retains exact checked owner and Model input" {
  let (compiled, scope, body) = model_local_invocation_fixture()
  let original = prepare_client_effect_model_unit_observations(
    compiled,
    scope,
    [(scope, body)],
    1000,
  ).unwrap()
  let invocation = original.unit
    .issue([], original.models(), 10000, 1000, 20, None)
    .unwrap()
  guard compiled.compilation is Effects(allowed) else {
    fail("Effect compiler")
  }
  assert_true(
    client_effect_local_invocation_matches(
      invocation,
      allowed.compilation.owner,
      0,
    ),
  )
  assert_true(
    client_effect_local_invocation_json(invocation).contains(
      @publication.captured_effect_dependency_body_cid(body),
    ),
  )
  assert_true(
    @publication.local_model_observation_matches_input(
      body,
      scope.unit_definition_cid,
      scope.source_ordinal,
      scope.artifact,
    ),
  )
  assert_false(
    @publication.local_model_observation_matches_input(
      body,
      "sha256:" + "b".repeat(64),
      scope.source_ordinal,
      scope.artifact,
    ),
  )
  assert_false(
    @publication.local_model_observation_matches_input(
      body,
      scope.unit_definition_cid,
      scope.source_ordinal + 1,
      scope.artifact,
    ),
  )
  let (foreign, _, _) = model_local_invocation_fixture()
  assert_true(
    prepare_client_effect_model_unit_observations(
      foreign,
      scope,
      [(scope, body)],
      1000,
    )
    is Err(ForeignCapturedInput),
  )
}

///|
test "single Model local Invocation refuses a substituted input or codec refusal" {
  let (compiled, scope, body) = model_local_invocation_fixture()
  let substituted = { ..scope, artifact: compiled.template, }
  assert_true(
    prepare_client_effect_model_unit_observations(
      compiled,
      substituted,
      [(substituted, body)],
      1000,
    )
    is Err(ForeignSourceObservation),
  )
  let original = prepare_client_effect_model_unit_observations(
    compiled,
    scope,
    [(scope, body)],
    1000,
  ).unwrap()
  assert_true(
    original.unit.issue([], original.models(), 1, 1000, 20, None)
    is Err(Encoding),
  )
}

///|
// The real two-component compiler chooses each original scope. The explicit
// whitebox observation/input setup above remains semantic component evidence,
// not two physical Model executions or their Store/Host completion.
test "each original Model scope issues its own Invocation in a plural Effect compilation" {
  let (owner, allowed, _, _) = plural_effect_infer_fixture(inline_models=true)
  let compiled = client_effect_allowed_component_run(allowed, None)
  let originals = client_effect_compilation_infer_originals(allowed.compilation).unwrap()
  assert_eq(originals.length(), 2)
  for (plan, occurrence) in originals {
    let program = @checked.effect_program_static_checked_computation(
      owner.candidate,
    )
    assert_eq(
      @checked.unit_result_import_count(program, occurrence.stage),
      Some(0),
    )
    let (_, scope, body) = model_local_invocation_for(
      compiled, plan, occurrence,
    )
    let original = prepare_client_effect_model_unit_observations(
      compiled,
      scope,
      [(scope, body)],
      1000,
    ).unwrap()
    let invocation = original.unit
      .issue([], original.models(), 10000, 1000, 20, None)
      .unwrap()
    assert_true(
      client_effect_local_invocation_matches(
        invocation,
        owner,
        occurrence.stage,
      ),
    )
    let (foreign, _, _) = model_local_invocation_fixture()
    assert_true(
      prepare_client_effect_model_unit_observations(
        foreign,
        scope,
        [(scope, body)],
        1000,
      )
      is Err(ForeignCapturedInput),
    )
  }
}

///|
test "plural Model scope selection never substitutes for required original imports" {
  let (_, allowed, _, _) = plural_effect_infer_fixture()
  let policy = serialization_plan_test_policy()
  let compiled = client_effect_allowed_infer_run_with_policy_body(
    allowed,
    Some(@publication.captured_effect_dependency_body_cid(policy)),
    Some(@publication.captured_effect_dependency_body_json(policy)),
    10000,
    1000,
    20,
  ).unwrap()
  let originals = client_effect_compilation_infer_originals(allowed.compilation).unwrap()
  assert_eq(originals.length(), 2)
  for (plan, occurrence) in originals {
    let (_, scope, body) = model_local_invocation_for(
      compiled, plan, occurrence,
    )
    let original = prepare_client_effect_model_unit_observations(
      compiled,
      scope,
      [(scope, body)],
      1000,
    ).unwrap()
    assert_false(
      occurrence.input.provenance.result_import_ordinals().is_empty(),
    )
    assert_true(
      issue_effect_model_unit_acquisition(
        original,
        [{ scope, sources: None, inputs: Captured(None), }],
        compiled.plan,
        10000,
        1000,
        20,
        None,
      )
      is Err(Invocation(IncompleteResultImports)),
    )
  }
}

///|
fn assert_same_unit_effect_model_invocation(
  allowed : ClientEffectAllowedRun,
  policy : @publication.CapturedEffectDependencyBody,
) -> Unit raise {
  let compiled = client_effect_allowed_infer_run_with_policy_body(
    allowed,
    Some(@publication.captured_effect_dependency_body_cid(policy)),
    Some(@publication.captured_effect_dependency_body_json(policy)),
    10000,
    1000,
    20,
  ).unwrap()
  let originals = client_effect_compilation_infer_originals(allowed.compilation).unwrap()
  assert_eq(originals.length(), 2)
  assert_eq(originals[0].1.stage, originals[1].1.stage)
  assert_true(originals[0].1.task != originals[1].1.task)
  let (_, first, first_body) = model_local_invocation_for(
    compiled,
    originals[0].0,
    originals[0].1,
  )
  let (_, second, second_body) = model_local_invocation_for(
    compiled,
    originals[1].0,
    originals[1].1,
  )
  let observations = [(first, first_body), (second, second_body)]
  let prepared = prepare_client_effect_model_unit_observations(
    compiled, second, observations, 1000,
  ).unwrap()
  let group = issue_effect_model_unit_acquisition(
    prepared,
    [
      { scope: first, sources: None, inputs: Captured(None), },
      { scope: second, sources: None, inputs: Captured(None), },
    ],
    product_expiry_original_retention(product_test_originals()),
    10000,
    1000,
    20,
    None,
  ).unwrap()
  let first_evidence = group.for_scope(first).unwrap()
  let second_evidence = group.for_scope(second).unwrap()
  assert_true(physical_equal(first_evidence.unit, second_evidence.unit))
  assert_true(physical_equal(first_evidence.call_scope, first))
  assert_true(physical_equal(second_evidence.call_scope, second))
  let invocation = client_effect_model_acquired_invocation(second_evidence)
  for body in [first_body, second_body] {
    assert_true(
      client_effect_local_invocation_json(invocation).contains(
        @publication.captured_effect_dependency_body_cid(body),
      ),
    )
  }
  assert_true(
    prepare_client_effect_model_unit_observations(
      compiled,
      second,
      [(first, first_body)],
      1000,
    )
    is Err(ForeignCapturedInput),
  )
  assert_true(
    prepare_client_effect_model_unit_observations(
      compiled,
      second,
      [(first, first_body), (second, first_body)],
      1000,
    )
    is Err(ForeignSourceObservation),
  )
  let (foreign, _, _) = model_local_invocation_fixture()
  assert_true(
    prepare_client_effect_model_unit_observations(
      foreign, second, observations, 1000,
    )
    is Err(ForeignCapturedInput),
  )
}
