///|
test "window limits select the Carrier Host scope without discarding Program candidates" {
  for events in [false, true] {
    let index = join_resolution_fixture(
      host_first=true,
      window_events=events,
      temporal_rows=7,
      window_body=Some(
        (if events { "" } else { "\"time\":\"id\"," }) +
        "\"kind\":\"sliding\",\"size\":10,\"step\":3",
      ),
    )
    let linked = @pipeline_check_context.link_program_window_membership_limits(
      index, 10000000, 1, 2,
    ).unwrap()
    let mut found = 0
    for i in 0..<@pipeline_check_context.operation_resolution_count(linked) {
      guard @pipeline_check_context.operation_resolution_at(linked, i)
        is Some(Execution(WindowMembershipLimit(limit))) else {
        continue
      }
      found += 1
      assert_true(
        physical_equal(
          limit.site,
          @pipeline_check_context.operation_requirements_at(
            @pipeline_check_context.operation_resolution_requirements(index),
            i,
          ).unwrap(),
        ),
      )
      assert_true(
        physical_equal(
          @pipeline_check_context.window_membership_bound_owner(limit.bounds),
          index,
        ),
      )
      assert_eq(
        @pipeline_check_context.window_membership_bound_requirement(
          limit.bounds,
        ),
        i,
      )
      assert_eq(
        @policy.ceiling_field(limit.host.unwrap()),
        if events {
          "max_temporal_output_rows"
        } else {
          "max_relation_output_rows"
        },
      )
      assert_eq(
        @policy.ceiling_value(limit.host.unwrap()),
        if events {
          7L
        } else {
          1L
        },
      )
      assert_eq(limit.maximum.unwrap(), if events { 4L } else { 1L })
      assert_eq(
        @pipeline_check_context.window_membership_bound_maximum(limit.bounds),
        Some(4L),
      )
      assert_eq(
        @pipeline_check_context.window_membership_bound_candidate_count(
          limit.bounds,
        ),
        1,
      )
      assert_true(
        @pipeline_check_context.operation_resolution_at(index, i)
        is Some(Unresolved),
      )
      assert_eq(
        @pipeline_check_context.operation_execution_phase(
          WindowMembershipLimit(limit),
        ),
        BeforeOperationOutput,
      )
      assert_eq(
        @pipeline_check_context.operation_execution_failure(
          WindowMembershipLimit(limit),
        ),
        RejectOperationOutput,
      )
    }
    assert_eq(found, 1)
    assert_eq(
      @pipeline_check_context.operation_resolution_unresolved_count(linked),
      @pipeline_check_context.operation_resolution_unresolved_count(index) - 1,
    )
    let work = @pipeline_check_context.operation_resolution_work(linked)
    assert_true(
      @pipeline_check_context.link_program_window_membership_limits(
        index, work, 1, 2,
      )
      is Ok(_),
    )
    assert_true(
      @pipeline_check_context.link_program_window_membership_limits(
        index,
        work - 1,
        1,
        2,
      )
      is Err(BudgetExceeded),
    )
    assert_true(
      @pipeline_check_context.link_program_window_membership_limits(
        index, 10000000, 0, 2,
      )
      is Err(BudgetExceeded),
    )
    assert_true(
      @pipeline_check_context.link_program_window_membership_limits(
        index, 10000000, 1, 1,
      )
      is Err(BudgetExceeded),
    )
    assert_true(
      @pipeline_check_context.link_program_window_membership_limits(
        linked, 10000000, 1, 2,
      )
      is Err(ForeignEvidence),
    )
    assert_true(
      @pipeline_check_context.close_program_operations(linked, 10000000, 1000)
      is Err(IncompleteResolution(_)),
    )
  }
}

///|
test "window output Host enforcement does not invent an input bound" {
  let index = @pipeline_check_context.index_program_operation_resolutions(
    resolution_profiles(
      operation_order_fixture(
        scalar_steps(
          "{\"row_window\":{\"time\":\"id\",\"kind\":\"fixed\",\"size\":10}}",
        ),
        tea=true,
      ),
    ),
    10000000,
    1000,
  ).unwrap()
  let linked = @pipeline_check_context.link_program_window_membership_limits(
    index, 10000000, 3, 3,
  ).unwrap()
  let mut found = 0
  for i in 0..<@pipeline_check_context.operation_resolution_count(linked) {
    guard @pipeline_check_context.operation_resolution_at(linked, i)
      is Some(Execution(WindowMembershipLimit(limit))) else {
      continue
    }
    found += 1
    assert_eq(
      @pipeline_check_context.window_membership_bound_maximum(limit.bounds),
      None,
    )
    assert_eq(
      @pipeline_check_context.window_membership_bound_candidate_count(
        limit.bounds,
      ),
      0,
    )
    assert_eq(
      limit.maximum.unwrap(),
      @policy.ceiling_value(limit.host.unwrap()),
    )
  }
  assert_eq(found, 3)
}
