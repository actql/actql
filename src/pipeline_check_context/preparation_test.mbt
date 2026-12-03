///|
fn preparation_limits() -> @pipeline_check_context.PreparationBudget {
  {
    work: 10000000,
    text_bytes: 10000000,
    source_value_nodes: 1000000,
    source_comparison_pairs: 1000000,
    policy_nodes: 1000000,
    local_input_nodes: 1000000,
    pattern_ast_bytes: 1000000,
    pattern_ast_nodes: 1000000,
  }
}

///|
fn preparation_sources_fixture(
  selected : @pipeline_check_context.SelectedPolicyContext,
) -> @pipeline_check_context.SourceProducerContext {
  let locations = match
    @pipeline_check_context.reconciled_sourceviews(
      @pipeline_check_context.policy_context(selected),
    ) {
    None => []
    Some(_) =>
      Array::makei(
        @stages.stage_count(
          @stages.operations_source(
            @stages.bound_operations(
              @pipeline_check_context.stage_operations(
                @pipeline_check_context.wired_stage_contexts(
                  @pipeline_check_context.reconciled_wiring(
                    @pipeline_check_context.policy_context(selected),
                  ),
                ),
              ),
            ),
          ),
        ),
        _ => [],
      )
  }
  // These fixtures have no keyed acquisition consumers. Other Programs must
  // select actual producer claims; acquisition preparation constructs bounds.
  @pipeline_check_context.prepare_program_source_acquisitions(
    selected,
    locations,
    {
      max_work: 10000000,
      max_pairs: 1000,
      values: { max_nodes: 10000, max_depth: 100, max_text_bytes: 100000, },
    },
    max_bindings=100,
    max_slots=1000,
  ).unwrap()
}

///|
test "preparation joins exact selected owners and counts each branch once" {
  let patterns = bound_fixture("regex_replace('abc', '(.)', '$1x')")
  let expressions = @pipeline_check_context.check_text_bounds(
    patterns,
    bound_limits(),
  ).unwrap()
  let selected = @pipeline_check_context.expression_validation_selected(
    @pipeline_check_context.pattern_context(patterns),
  )
  let profiles = @pipeline_check_context.check_expression_profiles(
    @pipeline_check_context.pattern_context(patterns),
    { text_time: true, veca: false, },
    10000000,
  ).unwrap()
  let sources = preparation_sources_fixture(selected)
  let combined = @pipeline_check_context.assemble_preparation(
    sources,
    expressions,
    profiles,
    preparation_limits(),
  ).unwrap()
  assert_true(
    physical_equal(
      @pipeline_check_context.preparation_sources(combined),
      sources,
    ),
  )
  assert_true(
    physical_equal(
      @pipeline_check_context.preparation_expressions(combined),
      expressions,
    ),
  )
  assert_true(
    physical_equal(
      @pipeline_check_context.preparation_profiles(combined),
      profiles,
    ),
  )
  let used = @pipeline_check_context.preparation_usage(combined)
  let declared : @pipeline_check_context.PureOperationProfiles = {
    rela: true,
    sga: false,
    tea: false,
    calendar: false,
    text_rank: false,
  }
  let operations = @pipeline_check_context.check_operation_profiles(
    combined, declared, 10000000,
  ).unwrap()
  assert_true(
    physical_equal(
      @pipeline_check_context.operation_profiles_preparation(operations),
      combined,
    ),
  )
  assert_eq(
    @pipeline_check_context.operation_profiles_declared(operations),
    declared,
  )
  assert_eq(@pipeline_check_context.operation_profiles_count(operations), 3)
  let operation_work = @pipeline_check_context.operation_profiles_work(
    operations,
  )
  let full_budget = { ..used, work: operation_work, }
  let prepared = @pipeline_check_context.prepare_program_checks(
    sources,
    { text_time: true, veca: false, },
    declared,
    full_budget,
    max_policy_depth=100,
    max_requirements=1000,
    max_regex_depth=100,
  ).unwrap()
  let owned = @pipeline_check_context.operation_profiles_preparation(prepared)
  assert_true(
    physical_equal(@pipeline_check_context.preparation_sources(owned), sources),
  )
  assert_true(
    physical_equal(
      @pipeline_check_context.expression_validation_selected(
        @pipeline_check_context.pattern_context(
          @pipeline_check_context.text_bounds_patterns(
            @pipeline_check_context.preparation_expressions(owned),
          ),
        ),
      ),
      selected,
    ),
  )
  assert_true(
    physical_equal(
      @pipeline_check_context.expression_profiles_context(
        @pipeline_check_context.preparation_profiles(owned),
      ),
      @pipeline_check_context.pattern_context(
        @pipeline_check_context.text_bounds_patterns(
          @pipeline_check_context.preparation_expressions(owned),
        ),
      ),
    ),
  )
  assert_eq(@pipeline_check_context.preparation_usage(owned), used)
  assert_eq(
    @pipeline_check_context.operation_profiles_work(prepared),
    operation_work,
  )
  assert_eq(
    @pipeline_check_context.operation_profiles_count(prepared),
    @pipeline_check_context.operation_profiles_count(operations),
  )
  for
    cap in [
      { ..full_budget, work: full_budget.work - 1, },
      { ..full_budget, text_bytes: full_budget.text_bytes - 1, },
      { ..full_budget, policy_nodes: full_budget.policy_nodes - 1, },
      { ..full_budget, local_input_nodes: full_budget.local_input_nodes - 1, },
      { ..full_budget, pattern_ast_bytes: full_budget.pattern_ast_bytes - 1, },
      { ..full_budget, pattern_ast_nodes: full_budget.pattern_ast_nodes - 1, },
    ] {
    assert_true(
      @pipeline_check_context.prepare_program_checks(
        sources,
        { text_time: true, veca: false, },
        declared,
        cap,
        max_policy_depth=100,
        max_requirements=1000,
        max_regex_depth=100,
      )
      is Err(_),
    )
  }
  assert_true(
    @pipeline_check_context.prepare_program_checks(
      sources,
      { text_time: false, veca: false, },
      declared,
      full_budget,
      max_policy_depth=100,
      max_requirements=1000,
      max_regex_depth=100,
    )
    is Err(ExpressionProfiles(UnsupportedProfile(_, "actql-text-time/0.1"))),
  )
  assert_true(
    @pipeline_check_context.prepare_program_checks(
      sources,
      { text_time: true, veca: false, },
      { ..declared, rela: false, },
      full_budget,
      max_policy_depth=100,
      max_requirements=1000,
      max_regex_depth=100,
    )
    is Err(OperationProfiles(UnsupportedProfile(0, 0, 0, @pipeline.RelA))),
  )
  // One constructor, two stages, three visits, three (step + profile) pairs.
  assert_eq(operation_work, used.work + 12)
  assert_true(
    @pipeline_check_context.check_operation_profiles(
      combined, declared, operation_work,
    )
    is Ok(_),
  )
  assert_true(
    @pipeline_check_context.check_operation_profiles(
      combined,
      declared,
      operation_work - 1,
    )
    is Err(BudgetExceeded),
  )
  assert_true(
    @pipeline_check_context.check_operation_profiles(combined, declared, -1)
    is Err(InvalidLimits),
  )
  assert_true(
    @pipeline_check_context.check_operation_profiles(
      combined,
      { ..declared, rela: false, },
      operation_work,
    )
    is Err(UnsupportedProfile(0, 0, 0, @pipeline.RelA)),
  )
  assert_eq(
    @pipeline_check_context.operation_profiles_diagnostic(
      UnsupportedProfile(0, 0, 0, @pipeline.RelA),
    ),
    Some("ACTQL_E_PROFILE_UNSUPPORTED"),
  )
  let bindings = @pipeline_check_context.collect_source_bindings(
    combined,
    used.work + 1,
    0,
  ).unwrap()
  assert_true(
    physical_equal(
      @pipeline_check_context.source_bindings_preparation(bindings),
      combined,
    ),
  )
  assert_eq(@pipeline_check_context.source_bindings_count(bindings), 0)
  assert_eq(
    @pipeline_check_context.source_bindings_work(bindings),
    used.work + 1,
  )
  assert_true(
    @pipeline_check_context.source_bindings_at(bindings, 0, 0) is None,
  )
  assert_true(
    @pipeline_check_context.collect_source_bindings(combined, used.work, 0)
    is Err(BudgetExceeded),
  )
  assert_true(
    @pipeline_check_context.collect_source_bindings(combined, -1, 0)
    is Err(InvalidLimits),
  )
  assert_true(
    @pipeline_check_context.collect_source_bindings(combined, used.work + 1, -1)
    is Err(InvalidLimits),
  )
  assert_eq(
    used.work,
    @pipeline_check_context.source_producer_work(sources) +
    @pipeline_check_context.text_bounds_usage(expressions).work -
    @pipeline_check_context.selected_policy_usage(selected).work +
    @pipeline_check_context.expression_profiles_work(profiles) -
    @pipeline_check_context.expression_validation_usage(
      @pipeline_check_context.pattern_context(patterns),
    ).work +
    1,
  )
  assert_eq(
    used.text_bytes,
    @pipeline_check_context.text_bounds_usage(expressions).text_bytes,
  )
  assert_eq(
    used.pattern_ast_bytes,
    @pipeline_check_context.pattern_usage(patterns).ast_bytes,
  )
  assert_eq(
    used.pattern_ast_nodes,
    @pipeline_check_context.pattern_usage(patterns).ast_nodes,
  )
  assert_true(used.pattern_ast_bytes > 0 && used.pattern_ast_nodes > 0)
  assert_true(
    @pipeline_check_context.assemble_preparation(
      sources, expressions, profiles, used,
    )
    is Ok(_),
  )
  for
    caps in [
      { ..used, work: used.work - 1, },
      { ..used, text_bytes: used.text_bytes - 1, },
      { ..used, policy_nodes: used.policy_nodes - 1, },
      { ..used, local_input_nodes: used.local_input_nodes - 1, },
      { ..used, pattern_ast_bytes: used.pattern_ast_bytes - 1, },
      { ..used, pattern_ast_nodes: used.pattern_ast_nodes - 1, },
    ] {
    assert_true(
      @pipeline_check_context.assemble_preparation(
        sources, expressions, profiles, caps,
      )
      is Err(BudgetExceeded),
    )
  }
  for
    caps in [
      { ..used, work: -1, },
      { ..used, text_bytes: -1, },
      { ..used, source_value_nodes: -1, },
      { ..used, source_comparison_pairs: -1, },
      { ..used, policy_nodes: -1, },
      { ..used, local_input_nodes: -1, },
      { ..used, pattern_ast_bytes: -1, },
      { ..used, pattern_ast_nodes: -1, },
    ] {
    assert_true(
      @pipeline_check_context.prepare_program_checks(
        sources,
        { text_time: true, veca: false, },
        declared,
        caps,
        max_policy_depth=100,
        max_requirements=1000,
        max_regex_depth=100,
      )
      is Err(InvalidLimits),
    )
    assert_true(
      @pipeline_check_context.assemble_preparation(
        sources, expressions, profiles, caps,
      )
      is Err(InvalidLimits),
    )
  }
  for
    (depth, requirements, regex_depth) in [
      (-1, 1000, 100),
      (100, -1, 100),
      (100, 1000, -1),
      (100, 1000, 1073741823),
    ] {
    assert_true(
      @pipeline_check_context.prepare_program_checks(
        sources,
        { text_time: true, veca: false, },
        declared,
        full_budget,
        max_policy_depth=depth,
        max_requirements=requirements,
        max_regex_depth=regex_depth,
      )
      is Err(InvalidLimits),
    )
  }
  // Equal Programs, values and policy identities are not a shared checked owner.
  let other = @pipeline_check_context.check_text_bounds(
    bound_fixture("regex_replace('abc', '(.)', '$1x')"),
    bound_limits(),
  ).unwrap()
  assert_true(
    @pipeline_check_context.assemble_preparation(
      sources,
      other,
      profiles,
      preparation_limits(),
    )
    is Err(ForeignExpressionProfiles),
  )
  let other_profiles = @pipeline_check_context.check_expression_profiles(
    @pipeline_check_context.pattern_context(
      @pipeline_check_context.text_bounds_patterns(other),
    ),
    { text_time: true, veca: false, },
    10000000,
  ).unwrap()
  assert_true(
    @pipeline_check_context.assemble_preparation(
      sources,
      other,
      other_profiles,
      preparation_limits(),
    )
    is Err(ForeignSelectedPolicy),
  )
  // Rechecking expressions using the very same selected owner is permitted.
  let repeated = @pipeline_check_context.check_text_bounds(
    patterns,
    bound_limits(),
  ).unwrap()
  assert_true(
    @pipeline_check_context.assemble_preparation(
      sources, repeated, profiles, used,
    )
    is Ok(_),
  )
}
