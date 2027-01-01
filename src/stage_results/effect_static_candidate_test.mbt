///|
fn effect_static_candidate_limits(
  members~ : Int32 = 4,
  work~ : Int32 = 1000,
) -> @stage_results.EffectStaticCandidateLimits {
  {
    max_members: members,
    max_work: work,
    max_admission_nodes: 20,
    max_admission_depth: 10,
    max_admission_text_bytes: 100,
  }
}

///|
fn effect_static_candidate_environment_limits() -> @environment.Limits {
  { max_bytes: 20000, max_nodes: 2000, max_depth: 100, max_members: 100, }
}

///|
fn effect_static_candidate_catalogs(
  mappings : @environment.MappingContractShapes,
) -> @environment.CatalogReferences {
  let registry = @environment.check_contract_registry(
    @environment.mapping_shape_environment(mappings),
    effect_static_candidate_environment_limits(),
  ).unwrap()
  let catalogs = @environment.check_catalog_contents(
    registry,
    effect_static_candidate_environment_limits(),
  ).unwrap()
  @environment.check_catalog_references(catalogs, {
    max_work: 1000,
    max_references: 100,
  }).unwrap()
}

///|
test "collection-only Mapping reaches the checked static Effect owner" {
  let mappings = effect_mapping_shape_fixture_with_body(
    "[{\"effect_kind\":\"create\",\"permissions\":[\"scope:create\"],\"selector_class\":\"none\",\"write_fields\":[\"Name\"]}]",
    "[]",
    "amount",
    primary_identity="null",
  )
  let effects = "{\"create\":{\"create\":{\"target\":\"connector://crm/account\",\"mapping\":\"mapping:crm.account.v1\",\"payload\":{\"Name\":7}}}}"
  let (checked, headers) = effect_binding_inputs(effects)
  let candidate = @stage_results.prepare_effect_static_candidate(
    headers,
    checked,
    @environment.mapping_shape_environment(mappings),
    mappings,
    effect_static_candidate_catalogs(mappings),
    effect_static_candidate_limits(),
  ).unwrap()
  assert_eq(
    @stage_results.effect_mapping_rule_count(
      @stage_results.effect_static_candidate_mapping_rules(candidate),
    ),
    2,
  )
  assert_eq(
    @stage_results.effect_mapping_literal_count(
      @stage_results.effect_static_candidate_mapping_literals(candidate),
    ),
    2,
  )
  assert_eq(
    @environment.mapping_shape_primary_identity(
      @environment.mapping_shape_at(mappings, 0).unwrap(),
    ),
    None,
  )
}

///|
test "Effect-only static candidate validates Mapping without a public Result" {
  let effects = ",\"effects\":{\"create\":{\"create\":{\"target\":\"connector://crm/account\",\"mapping\":\"mapping:crm.account.v1\",\"payload\":{\"Name\":7}}}}"
  let input_operations = prepared("unused", effects~, effect_only=true)
  let checked = @stage_results.check(input_operations, limits()).unwrap()
  let program = @parameters.program(
    @parameters.operations_source(input_operations),
  )
  assert_eq(@syntax.export_count(program), 0)
  for i in 0..<2 {
    assert_eq(@results.count(@stage_results.stage_at(checked, i).unwrap()), 0)
  }
  let headers = @syntax.collect_effect_headers(program, 2, 32).unwrap()
  let mappings = effect_mapping_shape_fixture()
  let candidate = @stage_results.prepare_effect_static_candidate(
    headers,
    checked,
    @environment.mapping_shape_environment(mappings),
    mappings,
    effect_static_candidate_catalogs(mappings),
    effect_static_candidate_limits(),
  ).unwrap()
  assert_eq(
    @stage_results.effect_result_binding_count(
      @stage_results.effect_static_candidate_results(candidate),
    ),
    2,
  )
  assert_eq(
    @stage_results.effect_mapping_rule_count(
      @stage_results.effect_static_candidate_mapping_rules(candidate),
    ),
    2,
  )
  for i in 0..<2 {
    let binding = @stage_results.effect_result_binding_at(
      @stage_results.effect_static_candidate_results(candidate),
      i,
    ).unwrap()
    assert_true(@stage_results.effect_result_binding_result(binding) is None)
  }
  let invalid = @stage_results.check(
    prepared(
      "unused",
      effects=effects.replace(old="Name", new="Undeclared"),
      effect_only=true,
    ),
    limits(),
  ).unwrap()
  let invalid_program = @parameters.program(
    @parameters.operations_source(@stage_results.operations(invalid)),
  )
  let invalid_headers = @syntax.collect_effect_headers(invalid_program, 2, 32).unwrap()
  assert_true(
    @stage_results.prepare_effect_static_candidate(
      invalid_headers,
      invalid,
      @environment.mapping_shape_environment(mappings),
      mappings,
      effect_static_candidate_catalogs(mappings),
      effect_static_candidate_limits(),
    )
    is Err(_),
  )
}

///|
test "static Effect candidate closes one Mapping inventory and shared work" {
  let effects = "{\"create\":{\"create\":{\"target\":\"connector://crm/account\",\"mapping\":\"mapping:crm.account.v1\",\"payload\":{\"Name\":7}}}}"
  let (checked, headers) = effect_binding_inputs(effects)
  let mappings = effect_mapping_shape_fixture()
  let catalogs = effect_static_candidate_catalogs(mappings)
  let candidate = @stage_results.prepare_effect_static_candidate(
    headers,
    checked,
    @environment.mapping_shape_environment(mappings),
    mappings,
    catalogs,
    effect_static_candidate_limits(),
  ).unwrap()
  assert_eq(
    @stage_results.effect_result_binding_count(
      @stage_results.effect_static_candidate_results(candidate),
    ),
    2,
  )
  assert_eq(
    @stage_results.effect_mapping_rule_count(
      @stage_results.effect_static_candidate_mapping_rules(candidate),
    ),
    2,
  )
  assert_eq(
    @stage_results.effect_mapping_literal_count(
      @stage_results.effect_static_candidate_mapping_literals(candidate),
    ),
    2,
  )
  assert_eq(
    @stage_results.effect_command_target_count(
      @stage_results.effect_static_candidate_command_targets(candidate),
    ),
    0,
  )
  assert_eq(
    @stage_results.effect_command_input_count(
      @stage_results.effect_static_candidate_command_inputs(candidate),
    ),
    0,
  )
  let used = @stage_results.effect_static_candidate_work(candidate)
  assert_true(used > 0)
  assert_true(
    @stage_results.prepare_effect_static_candidate(
      headers,
      checked,
      @environment.mapping_shape_environment(mappings),
      mappings,
      catalogs,
      effect_static_candidate_limits(work=used),
    )
    is Ok(_),
  )
  assert_true(
    @stage_results.prepare_effect_static_candidate(
      headers,
      checked,
      @environment.mapping_shape_environment(mappings),
      mappings,
      catalogs,
      effect_static_candidate_limits(work=used - 1),
    )
    is Err(_),
  )
  assert_true(
    @stage_results.prepare_effect_static_candidate(
      headers,
      checked,
      @environment.mapping_shape_environment(mappings),
      mappings,
      catalogs,
      effect_static_candidate_limits(members=1),
    )
    is Err(MemberLimit),
  )
}

///|
test "static Effect candidate rejects foreign Environment and Program" {
  let effects = "{\"create\":{\"create\":{\"target\":\"connector://crm/account\",\"mapping\":\"mapping:crm.account.v1\",\"from\":{\"result\":\"r\"}}}}"
  let (checked, headers) = effect_binding_inputs(effects)
  let mappings = effect_mapping_shape_fixture()
  let catalogs = effect_static_candidate_catalogs(mappings)
  let foreign_environment = @environment.contract_registry_environment(
    @environment.catalog_registry(
      @environment.reference_contents(command_target_catalog("crm/account")),
    ),
  )
  assert_true(
    @stage_results.prepare_effect_static_candidate(
      headers,
      checked,
      foreign_environment,
      mappings,
      catalogs,
      effect_static_candidate_limits(),
    )
    is Err(ForeignEnvironment),
  )
  assert_true(
    @stage_results.prepare_effect_static_candidate(
      headers,
      checked,
      @environment.mapping_shape_environment(mappings),
      mappings,
      command_target_catalog("crm/account"),
      effect_static_candidate_limits(),
    )
    is Err(ForeignEnvironment),
  )
  let (foreign_checked, _) = effect_binding_inputs(effects)
  let issue = @stage_results.prepare_effect_static_candidate(
    headers,
    foreign_checked,
    @environment.mapping_shape_environment(mappings),
    mappings,
    catalogs,
    effect_static_candidate_limits(),
  ).unwrap_err()
  match issue {
    Results(inner) =>
      assert_eq(
        @stage_results.effect_result_binding_issue_kind(inner),
        ForeignProgram,
      )
    _ => assert_true(false)
  }
}

///|
test "static Effect candidate covers Command without Mapping members" {
  let effects = "{\"command\":{\"command\":{\"target\":{\"field\":\"ref\"},\"contract\":\"command:crm.invoke.v1\",\"from\":{\"result\":\"r\"},\"input\":{}}}}"
  let (checked, headers) = effect_binding_inputs(
    effects,
    reference_nullable=Some(false),
  )
  let catalogs = command_target_catalog("crm/account")
  let mappings = @environment.check_mapping_contract_shapes(
    @environment.contract_registry_environment(
      @environment.catalog_registry(@environment.reference_contents(catalogs)),
    ),
    effect_static_candidate_environment_limits(),
    100,
  ).unwrap()
  let candidate = @stage_results.prepare_effect_static_candidate(
    headers,
    checked,
    @environment.mapping_shape_environment(mappings),
    mappings,
    catalogs,
    effect_static_candidate_limits(),
  ).unwrap()
  assert_eq(
    @stage_results.effect_mapping_rule_count(
      @stage_results.effect_static_candidate_mapping_rules(candidate),
    ),
    0,
  )
  assert_eq(
    @stage_results.effect_command_target_count(
      @stage_results.effect_static_candidate_command_targets(candidate),
    ),
    2,
  )
  assert_eq(
    @stage_results.effect_command_input_count(
      @stage_results.effect_static_candidate_command_inputs(candidate),
    ),
    2,
  )
}

///|
test "static Effect candidate includes Command input admission" {
  let effects = "{\"command\":{\"command\":{\"target\":{\"field\":\"ref\"},\"contract\":\"command:crm.invoke.v1\",\"from\":{\"result\":\"r\"},\"input\":{\"value\":{\"field\":\"amount\"}}}}}"
  let (checked, headers) = effect_binding_inputs(
    effects,
    reference_nullable=Some(false),
  )
  let catalogs = command_target_catalog(
    "crm/account",
    input_fields="{\"value\":{\"nullable\":false,\"type\":\"number\"}}",
  )
  let mappings = @environment.check_mapping_contract_shapes(
    @environment.contract_registry_environment(
      @environment.catalog_registry(@environment.reference_contents(catalogs)),
    ),
    effect_static_candidate_environment_limits(),
    100,
  ).unwrap()
  let candidate = @stage_results.prepare_effect_static_candidate(
    headers,
    checked,
    @environment.mapping_shape_environment(mappings),
    mappings,
    catalogs,
    effect_static_candidate_limits(),
  ).unwrap()
  assert_eq(
    @stage_results.effect_command_input_count(
      @stage_results.effect_static_candidate_command_inputs(candidate),
    ),
    2,
  )
  let invalid = effects.replace(old="\"amount\"", new="\"ref\"")
  let (checked, headers) = effect_binding_inputs(
    invalid,
    reference_nullable=Some(false),
  )
  let issue = @stage_results.prepare_effect_static_candidate(
    headers,
    checked,
    @environment.mapping_shape_environment(mappings),
    mappings,
    catalogs,
    effect_static_candidate_limits(),
  ).unwrap_err()
  match issue {
    CommandInputs(inner) =>
      assert_eq(
        @stage_results.effect_command_input_issue_kind(inner),
        IncompatibleField("value"),
      )
    _ => assert_true(false)
  }
}

///|
test "only confirmed Command input mismatches become authored static refusals" {
  let command = command_input_effects("{}")
  for
    (before, after) in [
      ("\"field\":\"ref\"", "\"field\":\"other\""),
      ("\"field\":\"ref\"", "\"field\":\"amount\""),
    ] {
    let (checked, headers) = effect_binding_inputs(
      command.replace(old=before, new=after),
      reference_nullable=Some(false),
    )
    let cause = @stage_results.bind_effect_results(headers, checked, 12).unwrap_err()
    assert_eq(
      @stage_results.effect_static_check_disposition(Results(cause)),
      InvalidProgram,
    )
  }
  let (checked, headers) = effect_binding_inputs(
    command.replace(old="command:crm.invoke.v1", new="command:crm.other.v1"),
    reference_nullable=Some(false),
  )
  let results = @stage_results.bind_effect_results(headers, checked, 12).unwrap()
  let references = command_target_catalog("crm/account")
  let absent = @stage_results.bind_effect_command_targets(
    results, references, 100,
  ).unwrap_err()
  assert_eq(
    @stage_results.effect_static_check_disposition(CommandTargets(absent)),
    InvalidProgram,
  )
  let short = @stage_results.bind_effect_command_targets(results, references, 0).unwrap_err()
  assert_eq(
    @stage_results.effect_static_check_disposition(CommandTargets(short)),
    Unclassified,
  )
  let targets = command_input_targets(
    "{\"value\":{\"field\":\"amount\"}}", "{\"value\":{\"nullable\":false,\"type\":\"string\"}}",
  )
  let incompatible = @stage_results.bind_effect_command_inputs(
    targets,
    command_input_limits(),
  ).unwrap_err()
  assert_eq(
    @stage_results.effect_static_check_disposition(CommandInputs(incompatible)),
    InvalidProgram,
  )
  let exhausted = @stage_results.bind_effect_command_inputs(
    targets,
    command_input_limits(work=0),
  ).unwrap_err()
  assert_eq(
    @stage_results.effect_static_check_disposition(CommandInputs(exhausted)),
    AnalysisBudget,
  )
}
