///|
test "Local continuation retains the same Source and members through ordered original steps" {
  let source = two_stage_source()
  let (environment, _) = environment_for([
    snapshot_in_stage("t", "b", schema_fields()),
    snapshot_in_stage("s", "b", schema_fields()),
  ])
  let read = @stage_local_inputs.begin_local_environment_preparation(
    source,
    environment,
    caps(),
  ).unwrap()
  assert_eq(
    @stage_local_inputs.local_environment_preparation_phase(read),
    @stage_local_inputs.LocalEnvironmentPhase::LocalEnvironmentIndex,
  )
  assert_true(
    @stage_local_inputs.local_environment_preparation_usage(read) is None,
  )
  assert_true(
    @stage_local_inputs.take_local_environment_preparation_result(read) is None,
  )
  for
    expected in [
      @stage_local_inputs.LocalEnvironmentPhase::LocalEnvironmentGroups,
      @stage_local_inputs.LocalEnvironmentPhase::LocalEnvironmentSnapshot,
      @stage_local_inputs.LocalEnvironmentPhase::LocalEnvironmentSnapshot,
      @stage_local_inputs.LocalEnvironmentPhase::LocalEnvironmentDeclaration,
      @stage_local_inputs.LocalEnvironmentPhase::LocalEnvironmentReconciliation,
      @stage_local_inputs.LocalEnvironmentPhase::LocalEnvironmentDeclaration,
      @stage_local_inputs.LocalEnvironmentPhase::LocalEnvironmentReconciliation,
      @stage_local_inputs.LocalEnvironmentPhase::LocalEnvironmentAssembly,
      @stage_local_inputs.LocalEnvironmentPhase::LocalEnvironmentComplete,
    ] {
    assert_eq(
      @stage_local_inputs.advance_local_environment_preparation(read),
      expected,
    )
  }
  assert_true(
    @stage_local_inputs.local_environment_preparation_failure_phase(read)
    is None,
  )
  let recorded = @stage_local_inputs.local_environment_preparation_usage(read).unwrap()
  assert_true(
    recorded.work > 0 && recorded.nodes > 0 && recorded.text_bytes > 0,
  )
  assert_eq(
    @stage_local_inputs.advance_local_environment_preparation(read),
    @stage_local_inputs.LocalEnvironmentPhase::LocalEnvironmentComplete,
  )
  let result = @stage_local_inputs.take_local_environment_preparation_result(
      read,
    )
    .unwrap()
    .unwrap()
  assert_true(
    physical_equal(@stage_local_inputs.environment_program(result), source),
  )
  assert_true(
    physical_equal(@stage_local_inputs.program_environment(result), environment),
  )
  assert_eq(@stage_local_inputs.program_environment_usage(result), recorded)
  for i in 0..<2 {
    let stage = @stage_local_inputs.program_environment_stage(result, i).unwrap()
    assert_true(
      physical_equal(@stage_local_inputs.input_environment(stage), environment),
    )
    assert_eq(
      @stage_local_inputs.snapshot_count(
        @stage_local_inputs.environment_assertions(stage),
      ),
      1,
    )
  }
  assert_eq(
    @stage_local_inputs.local_environment_preparation_phase(read),
    @stage_local_inputs.LocalEnvironmentPhase::LocalEnvironmentTransferred,
  )
  assert_true(
    @stage_local_inputs.local_environment_preparation_usage(read) is None,
  )
  assert_true(
    @stage_local_inputs.take_local_environment_preparation_result(read) is None,
  )
  @stage_local_inputs.clear_local_environment_preparation(read)
  @stage_local_inputs.clear_local_environment_preparation(read)
  assert_eq(
    @stage_local_inputs.advance_local_environment_preparation(read),
    @stage_local_inputs.LocalEnvironmentPhase::LocalEnvironmentTransferred,
  )
  assert_eq(
    @stage_local_inputs.local_environment_preparation_initial_construction_extent(),
    { record_headers: 5L, reference_slots: 21L, scalar_words: 11L, },
  )
}

///|
test "Local continuation preserves typed snapshot failure without a zero usage observation" {
  let source = two_stage_source()
  let (environment, _) = environment_for([
    snapshot_in_stage("missing", "b", schema_fields()),
  ])
  let read = @stage_local_inputs.begin_local_environment_preparation(
    source,
    environment,
    caps(),
  ).unwrap()
  assert_eq(
    @stage_local_inputs.advance_local_environment_preparation(read),
    @stage_local_inputs.LocalEnvironmentPhase::LocalEnvironmentGroups,
  )
  assert_eq(
    @stage_local_inputs.advance_local_environment_preparation(read),
    @stage_local_inputs.LocalEnvironmentPhase::LocalEnvironmentSnapshot,
  )
  assert_eq(
    @stage_local_inputs.advance_local_environment_preparation(read),
    @stage_local_inputs.LocalEnvironmentPhase::LocalEnvironmentFailed,
  )
  assert_eq(
    @stage_local_inputs.local_environment_preparation_failure_phase(read),
    Some(@stage_local_inputs.LocalEnvironmentPhase::LocalEnvironmentSnapshot),
  )
  assert_true(
    @stage_local_inputs.local_environment_preparation_usage(read) is None,
  )
  assert_eq(
    @stage_local_inputs.advance_local_environment_preparation(read),
    @stage_local_inputs.LocalEnvironmentPhase::LocalEnvironmentFailed,
  )
  assert_true(
    @stage_local_inputs.take_local_environment_preparation_result(read)
    is Some(Err(UnknownStage(0, "missing"))),
  )
  assert_eq(
    @stage_local_inputs.local_environment_preparation_failure_phase(read),
    Some(@stage_local_inputs.LocalEnvironmentPhase::LocalEnvironmentSnapshot),
  )
  @stage_local_inputs.clear_local_environment_preparation(read)
  assert_eq(
    @stage_local_inputs.local_environment_preparation_phase(read),
    @stage_local_inputs.LocalEnvironmentPhase::LocalEnvironmentTransferred,
  )
  assert_true(
    @stage_local_inputs.take_local_environment_preparation_result(read) is None,
  )
}

///|
test "Local continuation keeps earlier stages when original later reconciliation refuses" {
  let source = two_stage_source()
  let (environment, _) = environment_for([
    snapshot_in_stage("s", "b", schema_fields()),
    snapshot_in_stage("t", "missing", schema_fields()),
  ])
  let read = @stage_local_inputs.begin_local_environment_preparation(
    source,
    environment,
    caps(),
  ).unwrap()
  for
    expected in [
      @stage_local_inputs.LocalEnvironmentPhase::LocalEnvironmentGroups,
      @stage_local_inputs.LocalEnvironmentPhase::LocalEnvironmentSnapshot,
      @stage_local_inputs.LocalEnvironmentPhase::LocalEnvironmentSnapshot,
      @stage_local_inputs.LocalEnvironmentPhase::LocalEnvironmentDeclaration,
      @stage_local_inputs.LocalEnvironmentPhase::LocalEnvironmentReconciliation,
      @stage_local_inputs.LocalEnvironmentPhase::LocalEnvironmentDeclaration,
      @stage_local_inputs.LocalEnvironmentPhase::LocalEnvironmentReconciliation,
      @stage_local_inputs.LocalEnvironmentPhase::LocalEnvironmentFailed,
    ] {
    assert_eq(
      @stage_local_inputs.advance_local_environment_preparation(read),
      expected,
    )
  }
  assert_eq(
    @stage_local_inputs.local_environment_preparation_failure_phase(read),
    Some(
      @stage_local_inputs.LocalEnvironmentPhase::LocalEnvironmentReconciliation,
    ),
  )
  assert_true(
    @stage_local_inputs.local_environment_preparation_usage(read) is None,
  )
  assert_eq(
    @stage_local_inputs.advance_local_environment_preparation(read),
    @stage_local_inputs.LocalEnvironmentPhase::LocalEnvironmentFailed,
  )
  assert_true(
    @stage_local_inputs.take_local_environment_preparation_result(read)
    is Some(Err(Environment(1, _))),
  )
  assert_true(
    @stage_local_inputs.take_local_environment_preparation_result(read) is None,
  )
  @stage_local_inputs.clear_local_environment_preparation(read)
  assert_eq(
    @stage_local_inputs.local_environment_preparation_phase(read),
    @stage_local_inputs.LocalEnvironmentPhase::LocalEnvironmentTransferred,
  )
}

///|
test "Local continuation clear retires only untaken original aliases at real phase boundaries" {
  let source = two_stage_source()
  let (environment, _) = environment_for([
    snapshot_in_stage("t", "b", schema_fields()),
    snapshot_in_stage("s", "b", schema_fields()),
  ])
  // Before index, after one original snapshot and with pending Prepared.
  for steps in [0, 3, 5] {
    let read = @stage_local_inputs.begin_local_environment_preparation(
      source,
      environment,
      caps(),
    ).unwrap()
    for _ in 0..<steps {
      let _ = @stage_local_inputs.advance_local_environment_preparation(read)
    }
    assert_true(
      @stage_local_inputs.local_environment_preparation_usage(read) is None,
    )
    @stage_local_inputs.clear_local_environment_preparation(read)
    @stage_local_inputs.clear_local_environment_preparation(read)
    assert_eq(
      @stage_local_inputs.local_environment_preparation_phase(read),
      @stage_local_inputs.LocalEnvironmentPhase::LocalEnvironmentRetired,
    )
    assert_eq(
      @stage_local_inputs.advance_local_environment_preparation(read),
      @stage_local_inputs.LocalEnvironmentPhase::LocalEnvironmentRetired,
    )
    assert_true(
      @stage_local_inputs.take_local_environment_preparation_result(read)
      is None,
    )
  }
}
