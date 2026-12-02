///|
fn staged_closure_fixture(
  first_by_order~ : Bool = false,
) -> @pipeline_check_context.ProgramIncomingLinks {
  let (identity, _, _) = prepared_identity_fixture(first_by_order~)
  let resolved = @pipeline_check_context.resolve_program_operations(identity, {
    max_work: 10000000,
    max_requirements: 100,
    max_resolutions: 100,
  }).unwrap()
  let limits : @pipeline_check_context.IncomingLimits = {
    max_work: 10000000,
    max_name_units: 10000,
    max_requirements: 100,
  }
  @pipeline_check_context.link_resolved_program_incoming(
    resolved,
    @pipeline_check_context.collect_program_incoming(identity, limits).unwrap(),
    limits,
  ).unwrap()
}

///|
test "staged requirement closure shares owners work and disposition limits" {
  let owner = staged_closure_fixture()
  let limits : @pipeline_check_context.StageRequirementLimits = {
    max_work: 10000000,
    max_requirements: 100,
    max_local_inputs: 1,
  }
  let closed = @pipeline_check_context.close_stage_requirements(owner, limits).unwrap()
  assert_true(
    physical_equal(
      @pipeline_check_context.stage_requirement_owner(closed),
      owner,
    ),
  )
  let operations = @pipeline_check_context.stage_requirement_operations(closed)
  let inputs = @pipeline_check_context.stage_requirement_inputs(closed)
  let incoming = @pipeline_check_context.stage_requirement_incoming(closed)
  let publications = @pipeline_check_context.stage_requirement_publications(
    closed,
  )
  assert_true(
    physical_equal(
      @pipeline_check_context.operation_closure_index(operations),
      @pipeline_check_context.incoming_links_resolutions(owner),
    ),
  )
  assert_true(
    physical_equal(
      @pipeline_check_context.local_input_closure_owner(inputs),
      owner,
    ),
  )
  assert_true(
    physical_equal(
      @pipeline_check_context.incoming_closure_owner(incoming),
      owner,
    ),
  )
  assert_true(
    physical_equal(
      @pipeline_check_context.publication_closure_owner(publications),
      owner,
    ),
  )
  let (work, count) = @pipeline_check_context.stage_requirement_usage(closed)
  assert_eq(count, 8) // three Local checks, three activation checks, two Results
  let prefix = @pipeline_check_context.incoming_links_work(owner)
  assert_eq(
    work,
    prefix +
    1 +
    (
      @pipeline_check_context.operation_closure_work(operations) -
      @pipeline_check_context.operation_resolution_work(
        @pipeline_check_context.incoming_links_resolutions(owner),
      )
    ) +
    (@pipeline_check_context.local_input_closure_work(inputs) - prefix) +
    (@pipeline_check_context.incoming_closure_work(incoming) - prefix) +
    (@pipeline_check_context.publication_closure_work(publications) - prefix) +
    (
      @pipeline_check_context.source_mode_closure_work(
        @pipeline_check_context.stage_requirement_source_modes(closed),
      ) -
      prefix
    ),
  )
  let exact = { ..limits, max_work: work, max_requirements: count, }
  assert_true(
    @pipeline_check_context.close_stage_requirements(owner, exact) is Ok(_),
  )
  assert_true(
    @pipeline_check_context.close_stage_requirements(owner, {
      ..exact,
      max_work: work - 1,
    })
    is Err(_),
  )
  assert_true(
    @pipeline_check_context.close_stage_requirements(owner, {
      ..exact,
      max_requirements: count - 1,
    })
    is Err(Publications(BudgetExceeded)),
  )
  assert_true(
    @pipeline_check_context.close_stage_requirements(owner, {
      ..exact,
      max_local_inputs: 0,
    })
    is Err(LocalInputs(BudgetExceeded)),
  )
  for
    invalid in [
      { ..exact, max_work: -1, },
      { ..exact, max_requirements: -1, },
      { ..exact, max_local_inputs: -1, },
    ] {
    assert_true(
      @pipeline_check_context.close_stage_requirements(owner, invalid)
      is Err(InvalidLimits),
    )
  }
}

///|
test "staged closure cannot hide unresolved Local admission behind resolved operations" {
  let owner = staged_closure_fixture(first_by_order=true)
  assert_eq(
    @pipeline_check_context.operation_resolution_unresolved_count(
      @pipeline_check_context.incoming_links_resolutions(owner),
    ),
    0,
  )
  assert_true(
    @pipeline_check_context.close_stage_requirements(owner, {
      max_work: 10000000,
      max_requirements: 100,
      max_local_inputs: 1,
    })
    is Err(LocalInputs(UnresolvedInput(0))),
  )
}
