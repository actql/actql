///|
test "source identity orchestration preserves existing identities and exact aggregate limits" {
  let (identity, _, _) = prepared_identity_fixture()
  let operations = @pipeline_check_context.program_sources_operations(
    @pipeline_check_context.program_identity_sources(identity),
  )
  let original = source_preparation_limits()
  let (work, bytes, nodes) = @pipeline_check_context.program_identity_usage(
    identity,
  )
  let limits : @pipeline_check_context.SourcePreparationLimits = {
    ..original,
    identity: {
      ..original.identity,
      max_work: work,
      max_stages: 2,
      max_hash_bytes: bytes,
      max_hash_nodes: nodes,
    },
  }
  let result = @pipeline_check_context.prepare_program_source_identity(
    operations, limits,
  ).unwrap()
  assert_eq(
    @pipeline_check_context.program_identity_usage(result),
    (work, bytes, nodes),
  )
  assert_eq(
    @pipeline_check_context.program_identity_definition_cid(result),
    @pipeline_check_context.program_identity_definition_cid(identity),
  )
  assert_eq(
    @pipeline_check_context.program_identity_parameter_values_cid(result),
    @pipeline_check_context.program_identity_parameter_values_cid(identity),
  )
  assert_true(
    physical_equal(
      @pipeline_check_context.program_sources_operations(
        @pipeline_check_context.program_identity_sources(result),
      ),
      operations,
    ),
  )
  assert_false(physical_equal(result, identity))
  for
    cap in [
      { ..limits.identity, max_work: work - 1, },
      { ..limits.identity, max_stages: 1, },
      { ..limits.identity, max_hash_bytes: bytes - 1, },
      { ..limits.identity, max_hash_nodes: nodes - 1, },
      { ..limits.identity, max_depth: 0, },
    ] {
    assert_true(
      @pipeline_check_context.prepare_program_source_identity(operations, {
        ..limits,
        identity: cap,
      })
      is Err(_),
    )
  }
  assert_true(
    @pipeline_check_context.prepare_program_source_identity(operations, {
      ..limits,
      max_bindings: -1,
    })
    is Err(InvalidLimits),
  )
  assert_true(
    @pipeline_check_context.prepare_program_source_identity(operations, {
      ..limits,
      identity: { ..limits.identity, max_work: -1, },
    })
    is Err(InvalidLimits),
  )
  assert_true(
    @pipeline_check_context.prepare_program_source_identity(operations, {
      ..limits,
      identity: { ..limits.identity, max_work: 0, },
    })
    is Err(BudgetExceeded),
  )
  // Independent composition uses the same original owners, not the new result.
  let references = prepared_reference_branch(operations, 10000000).unwrap()
  let preparation = @pipeline_check_context.operation_profiles_preparation(
    operations,
  )
  let bindings = @pipeline_check_context.collect_source_bindings(
    preparation, 10000000, 100,
  ).unwrap()
  let sources = @pipeline_check_context.bind_program_sources(
    operations, references, bindings, 10000000,
  ).unwrap()
  let baseline = @pipeline_check_context.identify_program_sources(
    sources,
    original.identity,
  ).unwrap()
  assert_eq(
    @pipeline_check_context.program_identity_usage(baseline),
    @pipeline_check_context.program_identity_usage(result),
  )
  assert_eq(
    @pipeline_check_context.program_identity_definition_cid(baseline),
    @pipeline_check_context.program_identity_definition_cid(result),
  )
}
