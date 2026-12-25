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
test "standard Source profile separates page width from whole-read budgets" {
  let rows = client_local_materialized_row_ceiling(
    client_local_resource_policy(),
  ).unwrap()
  let without = installed_json_source_reader_profile(0, 20).unwrap()
  let selected = installed_json_source_reader_profile(3, 20).unwrap()
  let pages = (rows + 99) / 100
  assert_eq(selected, [
    1000000,
    client_local_joint_byte_ceiling().to_int(),
    100000,
    64,
    100,
    rows,
    pages + 3,
    100,
    4000000,
    1000000,
    9180448,
    10000,
    1000000,
    10000000,
    100000,
    100,
    100,
    10000,
    10000,
    1024,
    10000000,
    100000,
    65536,
  ])
  assert_eq(selected[1], without[1])
  assert_eq(selected[4], without[4])
  assert_eq(selected[5], without[5])
  assert_eq(selected[6], without[6] + 3)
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
  let without = installed_json_source_reader_policy(0, 20).unwrap().limits
  let selected = installed_json_source_reader_policy(10000, 20).unwrap().limits
  assert_eq(selected.quoted_responses, without.quoted_responses + 10000)
  assert_true(installed_json_source_reader_profile(2147483647, 20) is None)
  assert_true(installed_json_source_reader_profile(3, 2147483647) is None)
}

///|
test "installed HTTP Source plans reject wide limits before conversion" {
  let policy = installed_json_source_reader_policy(3, 20).unwrap()
  assert_true(policy.limits.within(policy.limits))
  assert_false(
    { ..policy.limits, total_response_bytes: 4294967297L, }.within(
      policy.limits,
    ),
  )
  assert_false(
    { ..policy.limits, cursor_bytes: 4294967297L, }.within(policy.limits),
  )
}

///|
test "fixed reader quotes only the reachable part of the transfer ceiling" {
  let policy = installed_json_source_reader_policy(0, 0).unwrap()
  let limits = {
    ..policy.limits,
    max_rows: 2,
    page_rows: 1,
    page_size: 1,
    quoted_responses: 2,
  }
  let quote = limits => {
    installed_json_source_reader_capacity_for_limits(
      limits, 1, 0, installed_source_response_workspace,
    ).unwrap()
  }
  let original = quote(limits)
  let reachable = quote({
    ..limits,
    total_response_bytes: 2L * limits.response_bytes.to_int64(),
  })
  assert_eq(original.retained_bytes, reachable.retained_bytes)
  assert_eq(original.execution_bytes, reachable.execution_bytes)
}
