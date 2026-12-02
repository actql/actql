///|
fn source_policy_fixture(
  context : @pipeline_check_context.ReconciledContexts,
) -> @pipeline_check_context.SourceRowContexts {
  let source = @stages.operations_source(
    @stages.bound_operations(
      @pipeline_check_context.stage_operations(
        @pipeline_check_context.wired_stage_contexts(
          @pipeline_check_context.reconciled_wiring(context),
        ),
      ),
    ),
  )
  let declarations = @binding_declarations.prepare(@stages.program(source), {
    max_bindings: 100,
    max_work: 100000,
  }).unwrap()
  let slots = @request_slots.collect(source, declarations, {
    max_work: 1000000,
    max_slots: 1000,
  }).unwrap()
  let requests = @pipeline_check_context.check_source_requests(context, slots, {
    max_work: 1000000,
    max_pairs: 1000,
    values: { max_nodes: 10000, max_depth: 100, max_text_bytes: 100000, },
  }).unwrap()
  let rows : Array[Array[@program.TargetRows]] = match
    @pipeline_check_context.reconciled_sourceviews(context) {
    None => []
    Some(_) => Array::makei(@stages.stage_count(source), _ => [])
  }
  @pipeline_check_context.check_source_row_bounds(requests, rows, 1000000).unwrap()
}

///|
test "source policy joins exact owners and counts common preparation once" {
  let (context, capacity) = selected_fixture(false)
  let rows = source_policy_fixture(context)
  let policy = @pipeline_check_context.bind_capacity_policy(
    context,
    capacity,
    max_work=1000000,
    max_text_bytes=1000000,
    max_policy_nodes=100,
  ).unwrap()
  let result = @pipeline_check_context.bind_source_policy(rows, policy, 1000000).unwrap()
  assert_true(
    physical_equal(@pipeline_check_context.source_policy_rows(result), rows),
  )
  assert_true(
    physical_equal(
      @pipeline_check_context.source_policy_selected(result),
      policy,
    ),
  )
  assert_true(
    @environment.lookup_execution_policy(
      @pipeline_check_context.selected_lookup_execution(policy),
    )
    is None,
  )
  let used = @pipeline_check_context.source_rows_work(rows) +
    @pipeline_check_context.selected_policy_usage(policy).work -
    @pipeline_check_context.reconciled_usage(context).work +
    1
  assert_eq(@pipeline_check_context.source_policy_work(result), used)
  let capacity_context = @pipeline_check_context.check_source_capacity(
    result, used,
  ).unwrap()
  assert_true(
    physical_equal(
      @pipeline_check_context.source_capacity_context(capacity_context),
      result,
    ),
  )
  assert_eq(
    @pipeline_check_context.source_capacity_work(capacity_context),
    used,
  )
  assert_true(
    @pipeline_check_context.source_capacity_stage(capacity_context, 0) is None,
  )
  let producers = @pipeline_check_context.bind_source_producers(
    capacity_context,
    [],
    used,
  ).unwrap()
  let source_caps : @sourceviews.RequestLimits = {
    max_work: used,
    max_pairs: 1000,
    values: { max_nodes: 10000, max_depth: 100, max_text_bytes: 100000, },
  }
  let prepared = @pipeline_check_context.prepare_program_sources(
    policy,
    [],
    [],
    source_caps,
    max_bindings=100,
    max_slots=1000,
  ).unwrap()
  assert_eq(@pipeline_check_context.source_producer_work(prepared), used)
  let prepared_policy = @pipeline_check_context.source_capacity_context(
    @pipeline_check_context.source_producer_capacity(prepared),
  )
  assert_true(
    physical_equal(
      @pipeline_check_context.source_policy_selected(prepared_policy),
      policy,
    ),
  )
  let prepared_requests = @pipeline_check_context.source_rows_requests(
    @pipeline_check_context.source_policy_rows(prepared_policy),
  )
  assert_true(
    physical_equal(
      @pipeline_check_context.source_request_inputs(prepared_requests),
      context,
    ),
  )
  assert_true(
    @pipeline_check_context.prepare_program_sources(
      policy,
      [],
      [],
      { ..source_caps, max_work: used - 1, },
      max_bindings=100,
      max_slots=1000,
    )
    is Err(_),
  )
  assert_true(
    @pipeline_check_context.prepare_program_sources(
      policy,
      [[]],
      [],
      source_caps,
      max_bindings=100,
      max_slots=1000,
    )
    is Err(Rows(StageCountMismatch)),
  )
  assert_true(
    @pipeline_check_context.prepare_program_sources(
      policy,
      [],
      [[]],
      source_caps,
      max_bindings=100,
      max_slots=1000,
    )
    is Err(Producers(StageCountMismatch)),
  )
  for
    caps in [
      { ..source_caps, max_work: -1, },
      { ..source_caps, max_pairs: -1, },
      { ..source_caps, values: { ..source_caps.values, max_nodes: -1, }, },
      { ..source_caps, values: { ..source_caps.values, max_depth: -1, }, },
      { ..source_caps, values: { ..source_caps.values, max_text_bytes: -1, }, },
    ] {
    assert_true(
      @pipeline_check_context.prepare_program_sources(
        policy,
        [],
        [],
        caps,
        max_bindings=100,
        max_slots=1000,
      )
      is Err(InvalidLimits),
    )
  }
  assert_true(
    @pipeline_check_context.prepare_program_sources(
      policy,
      [],
      [],
      source_caps,
      max_bindings=-1,
      max_slots=1000,
    )
    is Err(InvalidLimits),
  )
  assert_true(
    @pipeline_check_context.prepare_program_sources(
      policy,
      [],
      [],
      source_caps,
      max_bindings=100,
      max_slots=-1,
    )
    is Err(InvalidLimits),
  )
  assert_true(
    physical_equal(
      @pipeline_check_context.source_producer_capacity(producers),
      capacity_context,
    ),
  )
  assert_eq(@pipeline_check_context.source_producer_work(producers), used)
  assert_true(
    @pipeline_check_context.source_producer_at(producers, 0, 0) is None,
  )
  assert_true(
    @pipeline_check_context.bind_source_producers(
      capacity_context,
      [],
      used - 1,
    )
    is Err(BudgetExceeded),
  )
  assert_true(
    @pipeline_check_context.bind_source_producers(capacity_context, [], -1)
    is Err(InvalidLimits),
  )
  assert_true(
    @pipeline_check_context.bind_source_producers(capacity_context, [[]], used)
    is Err(StageCountMismatch),
  )
  assert_true(
    @pipeline_check_context.check_source_capacity(result, used - 1)
    is Err(BudgetExceeded),
  )
  assert_true(
    @pipeline_check_context.check_source_capacity(result, -1)
    is Err(InvalidLimits),
  )
  assert_true(
    @pipeline_check_context.bind_source_policy(rows, policy, used) is Ok(_),
  )
  assert_true(
    @pipeline_check_context.bind_source_policy(rows, policy, used - 1)
    is Err(BudgetExceeded),
  )
  assert_true(
    @pipeline_check_context.bind_source_policy(rows, policy, -1)
    is Err(InvalidLimits),
  )
  let (foreign, other_capacity) = selected_fixture(false)
  let other = @pipeline_check_context.bind_capacity_policy(
    foreign,
    other_capacity,
    max_work=1000000,
    max_text_bytes=1000000,
    max_policy_nodes=100,
  ).unwrap()
  assert_eq(
    @policy.cid(@environment.capacity_policy(capacity)),
    @policy.cid(@environment.capacity_policy(other_capacity)),
  )
  assert_true(
    @pipeline_check_context.bind_source_policy(rows, other, 1000000)
    is Err(ForeignContext),
  )
  let locals = []
  let mut index = 0
  while @pipeline_check_context.reconciled_local_at(context, index)
        is Some(item) {
    locals.push(item)
    index += 1
  }
  let reconstructed = @pipeline_check_context.attach_reconciled_inputs(
    @pipeline_check_context.reconciled_wiring(context),
    @pipeline_check_context.reconciled_snapshots(context),
    locals,
    max_work=1000000,
    max_text_bytes=1000000,
    max_local_input_nodes=100000,
  ).unwrap()
  let same_environment = @pipeline_check_context.bind_capacity_policy(
    reconstructed,
    capacity,
    max_work=1000000,
    max_text_bytes=1000000,
    max_policy_nodes=100,
  ).unwrap()
  assert_true(
    physical_equal(
      @environment.lookup_execution_environment(
        @pipeline_check_context.selected_lookup_execution(same_environment),
      ),
      @environment.lookup_execution_environment(
        @pipeline_check_context.selected_lookup_execution(policy),
      ),
    ),
  )
  assert_true(
    @pipeline_check_context.bind_source_policy(rows, same_environment, 1000000)
    is Err(ForeignContext),
  )
  // Repeating a check on the same owner is allowed; equality of another owner is not.
  let again = @pipeline_check_context.bind_capacity_policy(
    context,
    capacity,
    max_work=1000000,
    max_text_bytes=1000000,
    max_policy_nodes=100,
  ).unwrap()
  assert_true(
    @pipeline_check_context.bind_source_policy(rows, again, used) is Ok(_),
  )
}
