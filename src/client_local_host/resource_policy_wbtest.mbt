///|
test "Local materialized row default is a necessary bound from the original byte policy" {
  let policy = client_local_resource_policy()
  assert_true(physical_equal(policy, client_local_resource_policy()))
  let rows = client_local_materialized_row_ceiling(policy).unwrap()
  let unit = @execution.execution_capacity_node_bytes()
  assert_true(rows.to_int64() * unit <= policy.retained_bytes)
  assert_true((rows.to_int64() + 1L) * unit > policy.retained_bytes)
  assert_eq(rows, 2097152)
  assert_eq(client_local_joint_byte_ceiling(), 536870912L)
  // Equal current policy fields are still a foreign allocation, not authority.
  let foreign : ClientLocalResourcePolicy = {
    retained_bytes: policy.retained_bytes,
    execution_bytes: policy.execution_bytes,
    dispatch_planning_work: policy.dispatch_planning_work,
    graph_work: policy.graph_work,
    relation_wire_bytes: policy.relation_wire_bytes,
  }
  assert_false(physical_equal(policy, foreign))
  assert_true(client_local_materialized_row_ceiling(foreign) is None)
}

///|
test "source-free work selection preserves the default and finite typed bounds" {
  assert_eq(client_local_source_free_max_work(None), Some(2147483647))
  assert_eq(client_local_source_free_max_work(Some(30000000)), Some(30000000))
  assert_eq(
    client_local_source_free_max_work(Some(2147483647)),
    Some(2147483647),
  )
  assert_true(client_local_source_free_max_work(Some(0)) is None)
  assert_true(client_local_source_free_max_work(Some(-1)) is None)
}

///|
test "Whole Source and capture use the materialization counter's work ceiling" {
  let (values, _, _) = client_local_execution_limits()
  let input = installed_source_row_input_policy(2, 16, 32, 1024, 16, 16).unwrap()
  assert_eq(input.retention.max_work, values.max_work)
  assert_eq(source_capture_values().max_work, values.max_work)
  assert_eq(input.wire.max_bytes, 64)
}

///|
test "Request memory selection keeps nominal policy defaults counters and finite complete envelopes" {
  let policy = client_local_resource_policy()
  let original = client_local_preparation_initial_limits(policy).unwrap()
  let selected = client_local_preparation_initial_limits(
    policy,
    retained_bytes=Some(1073741824L),
    execution_bytes=Some(1073741824L),
  ).unwrap()
  assert_eq(selected, {
    ..original,
    retained_bytes: 1073741824L,
    execution_bytes: 1073741824L,
  })
  assert_true(physical_equal(policy, client_local_resource_policy()))
  assert_eq(client_local_preparation_initial_limits(policy), Some(original))
  for
    (retained, execution) in [
      (Some(1073741824L), None),
      (None, Some(1073741824L)),
      (Some(0L), Some(1073741824L)),
      (Some(1073741824L), Some(-1L)),
      (Some(-1L), Some(original.execution_bytes)),
    ] {
    assert_true(
      client_local_preparation_initial_limits(
        policy,
        retained_bytes=retained,
        execution_bytes=execution,
      )
      is None,
    )
  }
  let smaller = client_local_preparation_initial_limits(
    policy,
    retained_bytes=Some(67108864L),
    execution_bytes=Some(67108864L),
  ).unwrap()
  assert_eq(smaller.retained_bytes, 67108864L)
  assert_eq(smaller.execution_bytes, 67108864L)
}

///|
test "effective memory row ceiling validates the selected pair without conflating workspace and retention" {
  let policy = client_local_resource_policy()
  for
    (retained, execution, rows) in [
      (67108864L, 134217728L, 262144),
      (1073741824L, 67108864L, 4194304),
      (1073741824L, 2147483648L, 4194304),
      (2147483648L, 2147483648L, 8388608),
    ] {
    assert_eq(
      client_local_materialized_row_ceiling(
        policy,
        retained_bytes=Some(retained),
        execution_bytes=Some(execution),
      ),
      Some(rows),
    )
  }
  for
    (retained, execution) in [
      (Some(67108864L), None),
      (None, Some(67108864L)),
      (Some(0L), Some(67108864L)),
      (Some(67108864L), Some(-1L)),
      (Some(9223372036854775807L), Some(9223372036854775807L)),
    ] {
    assert_true(
      client_local_materialized_row_ceiling(
        policy,
        retained_bytes=retained,
        execution_bytes=execution,
      )
      is None,
    )
  }
  let foreign : ClientLocalResourcePolicy = { ..policy, }
  assert_true(
    client_local_materialized_row_ceiling(
      foreign,
      retained_bytes=Some(1073741824L),
      execution_bytes=Some(1073741824L),
    )
    is None,
  )
}

///|
test "saved requests use the same measured window without enlarging physical domains or smaller originals" {
  let ordinary = client_local_preparation_initial_limits(
    client_local_resource_policy(),
  ).unwrap()
  let large = {
    ..ordinary,
    retained_bytes: 2147483648L,
    execution_bytes: 2147483648L,
  }
  let small = { ..ordinary, retained_bytes: 32768L, execution_bytes: 65536L, }
  let ordinary_bytes = ordinary.retained_bytes + ordinary.execution_bytes
  assert_eq(
    client_local_request_window(ordinary),
    Some((ordinary_bytes, false)),
  )
  assert_eq(client_local_request_window(small), Some((98304L, false)))
  let growing = client_local_request_window(large)
  assert_eq(growing, client_local_request_window(ordinary, concurrent=true))
  assert_true(
    growing is Some((bytes, true)) && bytes > 0L && bytes < ordinary_bytes,
  )
  assert_eq(
    client_local_request_window(large, physical_domain_bytes=Some(33554432L)),
    Some((33554432L, false)),
  )
  assert_eq(
    client_local_request_window(large, physical_domain_bytes=Some(0L)),
    None,
  )
  assert_eq(
    client_local_request_window({
      ..large,
      retained_bytes: 9223372036854775807L,
    }),
    None,
  )
}

///|
test "confirmed analytic quota refusal joins the Local terminal capacity classification" {
  let scope = @execution.InputWireBytes
  assert_true(
    client_local_capacity_refusal(
      Configuration(
        @connector.Execution(@execution.Rows(7, AnalyticEnvelope(scope))),
      ),
    ),
  )
  assert_true(
    client_local_capacity_refusal(
      Execution(
        @strategy.Compute(
          @connector.Execution(@execution.Rows(7, AnalyticEnvelope(scope))),
        ),
      ),
    ),
  )
  assert_false(
    client_local_capacity_refusal(
      Configuration(
        @connector.Execution(@execution.Rows(7, AnalyticEnvelope(Measurement))),
      ),
    ),
  )
}
