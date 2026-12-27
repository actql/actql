///|
test "streamed REST Source reserves actual response bytes rather than its declared ceiling" {
  let limits = installed_json_source_reader_policy(0, 20).unwrap().limits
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
  let fixed_reader = installed_json_source_reader_capacity_for_limits(
    limits,
    3,
    128,
    installed_source_response_workspace,
    cursor_progress=true,
  ).unwrap()
  let fixed = @execution.add_execution_capacity(fixed_reader, request).unwrap()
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
  let without = installed_json_source_reader_policy(0, 20).unwrap()
  let selected = installed_json_source_reader_policy(3, 20).unwrap()
  let limits = selected.limits
  let pages = (rows + 99) / 100
  assert_eq(limits.response_bytes, 1000000)
  assert_eq(limits.total_response_bytes, client_local_joint_byte_ceiling())
  assert_eq(limits.response_nodes, 100000)
  assert_eq(limits.response_depth, 64)
  assert_eq(limits.page_rows, 100)
  assert_eq(limits.max_rows, rows)
  assert_eq(limits.quoted_responses, pages + 3)
  assert_eq(limits.page_size, 100)
  assert_eq(limits.cursor_bytes, 4000000L)
  assert_eq(limits.identity_bytes, 1000000)
  assert_eq(limits.target_bytes, 9180448)
  assert_eq(limits.value_nodes, 10000)
  assert_eq(limits.value_text_bytes, 1000000)
  assert_eq(limits.wire_bytes, 10000000)
  assert_eq(limits.wire_nodes, 100000)
  assert_eq(limits.wire_depth, 100)
  assert_eq(selected.columns, 100)
  assert_eq(selected.catalog_fields, 10000)
  assert_eq(selected.name_bytes, 10000)
  assert_eq(selected.members, 1024)
  assert_eq(selected.declaration_bytes, 10000000)
  assert_eq(selected.declaration_nodes, 100000)
  assert_eq(selected.secret_bytes, 65536)
  assert_eq(limits.total_response_bytes, without.limits.total_response_bytes)
  assert_eq(limits.page_rows, without.limits.page_rows)
  assert_eq(limits.max_rows, without.limits.max_rows)
  assert_eq(limits.quoted_responses, without.limits.quoted_responses + 3)
  assert_eq(
    installed_json_source_reader_policy(3, 21).unwrap().limits.target_bytes -
    limits.target_bytes,
    1,
  )
  let provider = installed_json_source_reader_capacity_for_limits(
    limits,
    3,
    selected.secret_bytes,
    installed_source_response_workspace,
  ).unwrap()
  assert_true(@execution.execution_capacity_retained_bytes(provider) > 0L)
  assert_true(
    @execution.execution_capacity_execution_bytes(provider) >
    @execution.execution_capacity_retained_bytes(provider),
  )
}

///|
test "standard Source profile refuses invalid counts and overflow without clipping" {
  assert_true(installed_json_source_reader_policy(-1, 20) is None)
  assert_true(installed_json_source_reader_policy(3, -1) is None)
  let without = installed_json_source_reader_policy(0, 20).unwrap().limits
  let selected = installed_json_source_reader_policy(10000, 20).unwrap().limits
  assert_eq(selected.quoted_responses, without.quoted_responses + 10000)
  assert_true(installed_json_source_reader_policy(2147483647, 20) is None)
  assert_true(installed_json_source_reader_policy(3, 2147483647) is None)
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
