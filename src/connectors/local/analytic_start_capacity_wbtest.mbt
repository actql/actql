///|
test "borrowed analytic chain keeps metered retention and all staged Text within the original physical recipe" {
  let (sequence, _, _) = chain_lifetime_fixture(
    (
      #|[{"from":"source","analytic":{"partition_by":[],"order_by":[{"id":"asc"}],"frame":{"start":{"preceding":1},"end":"current_row"},"functions":{"aql_order_window_0":{"fn":"string_agg","expr":{"literal":"x"},"delimiter":"|","max_bytes":65536}}}},{"sort":[{"aql_order_window_0":"desc"},{"id":"desc"}]},{"select":["id"]}]
    ),
  )
  let values : @execution.ValueLimits = {
    max_nodes: 1400,
    max_text_bytes: 20000000,
    max_depth: 100,
    max_work: 20000000,
  }
  let limits : @execution.SequenceExecutionLimits = {
    rows: {
      max_rows: 100,
      metadata_entries: 10000,
      retained_entries: 10000,
      operation_entries: 10000,
      input_values: values,
      output_values: values,
    },
    max_work: 20000000,
    max_frames: 100,
  }
  let measurement : @execution.FixedInputGuardMeasureLimits = {
    max_work: 20000000,
    max_bytes: 120040633,
    max_nodes: 2800,
    max_depth: 100,
  }
  let registry = @connector.prepare_capability_registry(
    [{ name: "local", acquisition: false, fixed_compute: true, effect: false, }],
    1,
    100,
  ).unwrap()
  let installed = prepare_local_compute_module(
    registry,
    @connector.capability_registration_at(registry, 0).unwrap(),
    [sequence],
    limits,
    measurement,
    100000,
    1,
  ).unwrap()
  let full = local_module_capacity(installed, 0).unwrap()
  let startup = local_module_metered_output_start_capacity(
    installed, 0, sequence,
  ).unwrap()
  assert_true(startup.retained_bytes < full.retained_bytes)
  assert_true(startup.execution_bytes < full.execution_bytes)
  // This is the original alongside-retained materializer convention, not an
  // E==R assumption or a completed-output retention discount.
  assert_true(
    startup.retained_bytes + startup.execution_bytes < 512L * 1024L * 1024L,
  )
  println(
    "analytic-original-policy-quote R=" +
    startup.retained_bytes.to_string() +
    " E=" +
    startup.execution_bytes.to_string() +
    " alongside=" +
    (startup.retained_bytes + startup.execution_bytes).to_string(),
  )
  @connector.close_capability_registry(registry)
}

///|
test "borrowed analytic chain admits the received-row startup quote" {
  let (sequence, read, _) = chain_lifetime_fixture(
    (
      #|[{"from":"source","analytic":{"partition_by":[],"order_by":[{"id":"asc"}],"functions":{"n":{"fn":"row_number"}}},"as":"numbered"},{"from":"numbered","select":["id","n"]},{"sort":[{"id":"asc"}]}]
    ),
    seed=[2, 1, 3],
  )
  let limits = chain_lifetime_limits()
  let measurement = chain_lifetime_measurement()
  let registry = @connector.prepare_capability_registry(
    [{ name: "local", acquisition: false, fixed_compute: true, effect: false, }],
    1,
    100,
  ).unwrap()
  let installed = prepare_local_compute_module(
    registry,
    @connector.capability_registration_at(registry, 0).unwrap(),
    [sequence],
    limits,
    measurement,
    100000,
    1,
  ).unwrap()
  let inputs = [@execution.ordinary_relation_input_binding(read)]
  assert_eq(local_received_row_bound(sequence, inputs).unwrap().0, 3)
  let ceiling = local_module_capacity_for_sequence(installed, 0, sequence).unwrap()
  let startup = local_module_managed_start_capacity(
    installed,
    0,
    sequence,
    inputs~,
  ).unwrap()
  assert_true(
    startup.prepaid_output_nodes.unwrap() < limits.rows.output_values.max_nodes,
  )
  assert_true(startup.capacity.retained_bytes <= ceiling.retained_bytes)
  assert_true(startup.capacity.execution_bytes < ceiling.execution_bytes)
  assert_eq(startup.operation_entries, limits.rows.operation_entries)
  assert_eq(
    local_module_execution_limits(installed).rows.max_rows,
    limits.rows.max_rows,
  )

  let step = @execution.generated_sequence_step_index_at(sequence, 0).unwrap()
  let analytic = @execution.select_generated_sequence_step(sequence, step).unwrap()
  // The accepted child keeps two output columns, one input root and the
  // output DATA allowance. Its staged matrix lives in the execution quote.
  let retained = @execution.execution_capacity_inventory_bytes([
    { unit: @execution.CursorRootSlots, count: 3L, copies: 1, },
    {
      unit: @execution.ValueNodeSlots,
      count: limits.rows.output_values.max_nodes.to_int64(),
      copies: 1,
    },
    {
      unit: @execution.DecodedTextBytes,
      count: limits.rows.output_values.max_text_bytes.to_int64(),
      copies: 1,
    },
  ]).unwrap()
  assert_eq(
    @execution.generated_bounded_sequence_capacity_for_input(
      analytic,
      limits,
      measurement,
      Some(3),
    ).unwrap().retained_bytes,
    retained,
  )
  @connector.close_capability_registry(registry)
}

///|
test "Local row constructors meter output independently of their bounded quote" {
  let (analytic, _, _) = chain_lifetime_fixture(
    (
      #|[{"from":"source","analytic":{"partition_by":[],"order_by":[{"id":"asc"}],"functions":{"n":{"fn":"row_number"}}},"as":"numbered"},{"from":"numbered","select":["id","n"]},{"sort":[{"id":"asc"}]}]
    ),
  )
  let (group_count, _, _) = chain_lifetime_fixture(
    (
      #|[{"from":"source","group":{"by":["id"],"aggregates":{"n":{"fn":"count"}}},"as":"grouped"},{"from":"grouped","sort":[{"id":"asc"}]}]
    ),
  )
  let (group_sum_int64, _, _) = chain_lifetime_fixture(
    (
      #|[{"from":"source","group":{"by":["id"],"aggregates":{"total":{"fn":"sum","field":"amount"}}},"as":"grouped"},{"from":"grouped","sort":[{"id":"asc"}]}]
    ),
    source_steps=(
      #|[{"values":{"schema":{"id":{"type":"number","nullable":false},"amount":{"type":"int64","nullable":false}},"rows":[{"id":1,"amount":"9007199254740993"},{"id":2,"amount":"6"},{"id":3,"amount":"9"}]},"as":"seed"}]
    ),
  )
  let (distinct, _, _) = chain_lifetime_fixture(
    (
      #|[{"from":"source","distinct":["id"],"as":"unique"},{"from":"unique","sort":[{"id":"asc"}]}]
    ),
  )
  let (join, _, _) = borrowed_join_fixture(2, true)
  let registry = @connector.prepare_capability_registry(
    [{ name: "local", acquisition: false, fixed_compute: true, effect: false, }],
    1,
    100,
  ).unwrap()
  let registration = @connector.capability_registration_at(registry, 0).unwrap()
  let limits = chain_lifetime_limits()
  let measurement = chain_lifetime_measurement()
  let sequences = [analytic, group_count, group_sum_int64, distinct, join]
  let installed = prepare_local_compute_module(
    registry,
    registration,
    sequences,
    limits,
    measurement,
    100000,
    sequences.length(),
  ).unwrap()
  let external_capacity = @execution.execution_capacity(10000L, 20000L).unwrap()
  let external = managed_provider_with_priced_relation_inputs(
    _ => true,
    _ => Some(external_capacity),
    (_, _, _, _, _) => Err(@connector.InvalidLimits),
    (_, _, _, _) => @execution.execution_capacity(100L, 200L),
  )
  let injected = prepare_local_compute_module(
    registry,
    registration,
    sequences,
    limits,
    measurement,
    100000,
    sequences.length(),
    managed_providers=[external],
  ).unwrap()
  for slot, sequence in sequences {
    let full = local_module_capacity_for_sequence(installed, slot, sequence).unwrap()
    let startup = local_module_managed_start_capacity(installed, slot, sequence).unwrap().capacity
    assert_true(startup.retained_bytes < full.retained_bytes)
    assert_true(startup.execution_bytes <= full.execution_bytes)
    assert_true(
      local_module_managed_start_capacity(injected, slot, sequence) is None,
    )
    assert_eq(
      local_module_capacity_for_sequence(injected, slot, sequence).unwrap().retained_bytes,
      external_capacity.retained_bytes,
    )
  }
  @connector.close_capability_registry(registry)
}
