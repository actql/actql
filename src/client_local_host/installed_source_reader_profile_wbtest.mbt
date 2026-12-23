///|
test "streamed REST Source reserves actual response bytes rather than its declared ceiling" {
  let limits = installed_json_source_reader_profile(0, 20).unwrap()[:16].to_owned()
  let request = @execution.execution_capacity(0L, 0L).unwrap()
  let initial = installed_streamed_json_source_reader_capacity(
    limits, 3, 128, request, 0L, 0, 0,
  ).unwrap()
  let one_body = installed_streamed_json_source_reader_capacity(
    limits, 3, 128, request, 64L, 0, 64,
  ).unwrap()
  let two_bodies = installed_streamed_json_source_reader_capacity(
    limits, 3, 128, request, 96L, 1, 64,
  ).unwrap()
  let fixed = installed_json_cursor_source_reader_capacity_with_request(
    limits,
    3,
    128,
    Some(request),
  ).unwrap()
  let retained = @execution.execution_capacity_retained_bytes
  assert_true(retained(initial) < retained(one_body))
  assert_true(retained(one_body) < retained(two_bodies))
  assert_true(retained(two_bodies) < retained(fixed))
  assert_true(
    installed_streamed_json_source_reader_capacity(
      limits, 3, 128, request, 1000001L, 0, 1000001,
    )
    is None,
  )
}

///|
test "standard Source profile uses original codec policies and distinct metadata response count" {
  assert_eq(installed_json_source_reader_profile(3, 20).unwrap(), [
    1000000, 103000000, 100000, 64, 100, 100, 103, 100, 4000000, 1000000, 9180448,
    10000, 1000000, 10000000, 100000, 100, 100, 10000, 10000, 1024, 10000000, 100000,
    65536,
  ])
  let without = installed_json_source_reader_profile(0, 20).unwrap()
  let selected = installed_json_source_reader_profile(3, 20).unwrap()
  assert_eq(selected[6] - without[6], 3)
  assert_eq(selected[1] - without[1], 3000000)
  assert_eq(selected[4], without[4])
  assert_eq(selected[5], without[5])
  assert_eq(
    installed_json_source_reader_profile(3, 21).unwrap()[10] - selected[10],
    1,
  )
  let provider = installed_json_source_reader_capacity(
    selected[:16].to_owned(),
    3,
    selected[22],
  ).unwrap()
  assert_true(@execution.execution_capacity_retained_bytes(provider) > 0L)
  assert_true(
    @execution.execution_capacity_execution_bytes(provider) >
    @execution.execution_capacity_retained_bytes(provider),
  )
}

///|
test "standard Source profile refuses invalid counts and overflow without clipping" {
  assert_true(installed_json_source_reader_profile(-1, 20) is None)
  assert_true(installed_json_source_reader_profile(3, -1) is None)
  assert_true(installed_json_source_reader_profile(10000, 20) is None)
  assert_true(installed_json_source_reader_profile(2147483647, 20) is None)
  assert_true(installed_json_source_reader_profile(3, 2147483647) is None)
  assert_true(installed_json_source_reader_profile(3000, 20) is None)
}

///|
test "installed HTTP Source plans preserve legacy sizing and reject wide limits before conversion" {
  let policy = installed_json_source_reader_policy(3, 20).unwrap()
  let sizing : InstalledHttpSourceReaderSizing = {
    limits: { ..policy.limits, page_rows: 1, },
    columns: 3,
    declaration_bytes: 4096,
    declaration_nodes: 1000,
    secret_bytes: 128,
    max_pages: 2,
    max_responses: 5,
    followups: Some({ max_children_per_page: 2, max_body_bytes: 0, }),
  }
  let result = policy.plan(sizing).unwrap()
  let legacy = installed_json_source_reader_profile(3, 20).unwrap()[:16].to_owned()
  legacy[4] = 1
  let expected = installed_json_followup_source_reader_capacity(
    legacy, 3, 128, 2, 0,
  ).unwrap()
  assert_eq(
    @execution.execution_capacity_retained_bytes(result.capacity),
    @execution.execution_capacity_retained_bytes(expected),
  )
  assert_eq(
    @execution.execution_capacity_execution_bytes(result.capacity),
    @execution.execution_capacity_execution_bytes(expected),
  )
  assert_eq(result.bounds.max_pages, 2)
  assert_eq(result.bounds.max_responses, 5)
  assert_true(
    policy.plan({
      ..sizing,
      limits: { ..sizing.limits, total_response_bytes: 4294967297L, },
    })
    is Err(Limits),
  )
  assert_true(
    policy.plan({
      ..sizing,
      limits: { ..sizing.limits, cursor_bytes: 4294967297L, },
    })
    is Err(Limits),
  )
}
