///|
fn completion_measurement_test_stream(
  output : CompletedOutput,
  work : Int32,
  growth : WorkspaceGrowth,
) -> ManagedOutputValues raise {
  let stream = prepare_managed_output_values(
    @lower.sequence_owner(output.completion.sequence),
    output.target,
    completed_row_count(output),
    stream_value_limits(),
    4096,
    { ..managed_test_measure_limits(), max_work: work, },
    completed_projection=Some(output),
  ).unwrap()
  stream.buffer.budget.retention = Some(growth)
  assert_true(
    prepare_managed_output_scratch(stream.buffer.budget, stream.buffer.schema),
  )
  stream
}

///|
fn completion_measurement_fixture(
  live : Ref[Bool],
  work : Int32,
) -> (CompletedOutput, ManagedOutputValueReceipt) raise {
  let owner = row_owner("")
  let preparation = prepare_completion(
    registered_relation_contracts(),
    prepared_sequence(owner),
    ["values_0"],
    10000,
    1000,
  ).unwrap()
  let admitted = prepare_admitted_output(
    owner,
    Step(0),
    2,
    stream_value_limits(),
  ).unwrap()
  for wire in ["{\"a\":1,\"b\":0}", "{\"a\":0,\"b\":1}"] {
    append_admitted_output_wire(admitted, wire, retained_row_test_limits()).unwrap()
  }
  let rows = finish_admitted_output(admitted).unwrap()
  let held = Ref(rows)
  let port = prepare_trusted_output_port(preparation, Step(0), 1000, 10000, (
    _ : Unit,
  ) => if live.val { Some(held.val) } else { None }).unwrap()
  let original = complete_trusted_output(port, ()).unwrap()
  let growth = {
    ..working_growth_fixture(_ => Ok(())),
    live_ceiling: 1048576L,
    retained_outputs: Some(0L),
  }
  let source = completion_measurement_test_stream(original, work, growth)
  for row in 0..<2 {
    append_completed_projection_managed_values(source, original, row).unwrap()
  }
  let receipt = finish_managed_output_values(source).unwrap()
  held.val = {
    ..rows,
    projection_measure: Some(projection_storage_measure(rows, None)),
  }
  (complete_trusted_output(port, ()).unwrap(), receipt)
}

///|
test "exact completed projection accounting is reused only within funded scratch" {
  let (output, source) = completion_measurement_fixture(Ref(true), 6)
  let for_stream = () => {
    ..working_growth_fixture(_ => Ok(())),
    live_ceiling: 1048576L,
    retained_outputs: Some(0L),
  }
  let ordered_growth = for_stream()
  let ordered = completion_measurement_test_stream(output, 6, ordered_growth)
  for row in 0..<2 {
    append_completed_projection_managed_values(ordered, output, row).unwrap()
  }
  let expected = finish_managed_output_values(ordered).unwrap()
  let covered = for_stream()
  let reused = completion_measurement_test_stream(output, 6, covered)
  assert_true(
    reuse_verified_projection_measurement(reused, output, source).unwrap(),
  )
  assert_true(reused.buffer.rows.is_empty())
  let actual = finish_managed_output_values(reused).unwrap()
  assert_eq(actual.rows, expected.rows)
  assert_eq(actual.usage, expected.usage)
  assert_eq(actual.measured, expected.measured)
  assert_eq(actual.storage_bytes, expected.storage_bytes)
  assert_eq(actual.row_scratch_bytes, expected.row_scratch_bytes)
  assert_eq(actual.column_usage, expected.column_usage)
  assert_eq(actual.column_maxima, expected.column_maxima)
  assert_eq(actual.column_nulls, expected.column_nulls)
  assert_eq(covered.retained_outputs, ordered_growth.retained_outputs)

  let short = completion_measurement_test_stream(output, 5, for_stream())
  assert_false(
    reuse_verified_projection_measurement(short, output, source).unwrap(),
  )
  assert_eq(short.rows, 0)
  for row in 0..<2 {
    append_completed_projection_managed_values(short, output, row).unwrap()
  }
  assert_true(
    finish_managed_output_values(short) is Err(Guard(MeasurementWork)),
  )
  let unfunded = for_stream()
  let pending = completion_measurement_test_stream(output, 6, unfunded)
  unfunded.funded = current_workspace_requirement(unfunded)
  assert_false(
    reuse_verified_projection_measurement(pending, output, source).unwrap(),
  )
  assert_eq(pending.rows, 0)
  assert_eq(pending.buffer.budget.retention_funded, 0L)
}

///|
test "revoked completed projection cannot apply its measured totals" {
  let live = Ref(true)
  let (output, source) = completion_measurement_fixture(live, 6)
  let growth = {
    ..working_growth_fixture(_ => Ok(())),
    live_ceiling: 1048576L,
    retained_outputs: Some(0L),
  }
  let receiving = completion_measurement_test_stream(output, 6, growth)
  let before = growth.retained_outputs
  live.val = false
  assert_true(
    reuse_verified_projection_measurement(receiving, output, source)
    is Err(Closed),
  )
  assert_eq(growth.retained_outputs, before)
  assert_eq(receiving.rows, 0)
}
