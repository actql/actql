///|
fn metered_managed_scratch_stream(
  output : AdmittedOutput,
  growth : WorkspaceGrowth,
  count : Int32,
) -> ManagedOutputValues {
  let stream = prepare_managed_output_values(
    output.owner,
    output.target,
    count,
    {
      max_nodes: 10000,
      max_text_bytes: 10000,
      max_depth: 10,
      max_work: 100000,
    },
    100,
    { max_work: 100000, max_bytes: 100000, max_nodes: 100000, max_depth: 10, },
  ).unwrap()
  prepare_test_managed_scratch(stream, growth)
  stream
}

///|
fn prepare_test_managed_scratch(
  stream : ManagedOutputValues,
  growth : WorkspaceGrowth,
) -> Unit {
  stream.buffer.budget.retention = Some(growth)
  stream.reference_admission = prepare_managed_output_scratch(
    stream.buffer.budget,
    stream.buffer.schema,
  ).unwrap()
}

///|
fn fund_test_reference_free_stream(stream : ManagedOutputValues) -> Unit {
  prepare_test_managed_scratch(stream, {
    ..working_growth_fixture(_ => Ok(())),
    live_ceiling: 1048576L,
    retained_outputs: Some(0L),
  })
  guard stream.reference_admission is OmitReferenceRows else {
    abort("the test output schema must be reference free")
  }
}

///|
fn exact_receipt_test_rows(
  receipt : ManagedOutputValueReceipt,
) -> Array[Array[Array[@admitted.ReferenceValue]]] {
  match receipt.references {
    ExactRows(rows) => rows
    ReferenceFree =>
      abort("expected the receipt to carry original reference rows")
  }
}

///|
test "managed row scratch preserves original payload and cumulative work without historical payload copies" {
  let growth = {
    ..working_growth_fixture(_ => Ok(())),
    live_ceiling: 1048576L,
    retained_outputs: Some(0L),
  }
  let original = funded_row_output(growth)
  let cell = funded_row_number(original, 1.0)
  append_admitted_output(original, [cell]).unwrap()
  assert_eq(growth.retained_outputs, Some(funded_numeric_row_bytes()))
  let stream = metered_managed_scratch_stream(original, growth, 1000)
  // Existing representation tariffs: fixed column/finish/row controls3528
  // plus original-projection/bridge controls360,
  // schema traversal192 execution bytes, and the two largest live rows.
  assert_eq(
    growth.retained_outputs,
    Some(funded_numeric_row_bytes() + 3528L + 360L),
  )
  for _ in 0..<1000 {
    append_managed_output_values(stream, 1, _ => Some(cell)).unwrap()
  }
  assert_eq(
    growth.retained_outputs,
    Some(
      funded_numeric_row_bytes() +
      3528L +
      360L +
      2L * funded_numeric_row_bytes(),
    ),
  )
  assert_eq(stream.buffer.budget.nodes, 2000)
  assert_eq(stream.buffer.budget.text, 2000)
  assert_eq(stream.buffer.budget.work, 4000)
  let receipt = finish_managed_output_values(stream).unwrap()
  assert_eq(receipt.rows, 1000)
  assert_eq(receipt.usage, { nodes: 2000, text_bytes: 2000, work: 4000, })
  assert_true(receipt.references is ReferenceFree)
  assert_eq(receipt.column_usage.length(), 1)
  let funded = growth.retained_outputs
  request_managed_output_values_disposal(stream)
  while !advance_managed_output_values_reclamation(stream, 1) {

  }
  assert_true(managed_output_values_scratch_released(stream))
  // No premature release credit, including Native stale backing. The same
  // original Task still owns original payload plus scratch/metadata funding.
  assert_eq(growth.retained_outputs, funded)
  assert_eq(original.buffer.rows.length(), 1)
}

///|
test "managed row scratch funds packed facts and refuses a truly occupied original budget" {
  for occupied in [false, true] {
    let growth = {
      ..working_growth_fixture(_ => Ok(())),
      live_ceiling: 1048576L,
      retained_outputs: Some(0L),
      reserve_retained: Some((_, retained) => {
        if occupied && retained > 3528L + 360L + 2L * funded_numeric_row_bytes() {
          Err(WorkspaceBudgetUnavailable)
        } else {
          Ok(())
        }
      }),
    }
    let original = funded_row_output(growth)
    let cell = funded_row_number(original, 1.0)
    append_admitted_output(original, [cell]).unwrap()
    let stream = metered_managed_scratch_stream(original, growth, 2)
    if occupied {
      append_managed_output_values(stream, 1, _ => Some(cell)).unwrap()
      assert_true(
        append_managed_output_values(stream, 1, _ => Some(cell))
        is Err(Admission(CaptureLimit)),
      )
      assert_true(finish_managed_output_values(stream) is Err(Closed))
      assert_eq(
        growth.retained_outputs,
        Some(
          3528L + funded_numeric_row_bytes() + 360L + funded_numeric_row_bytes(),
        ),
      )
      assert_eq(original.buffer.rows.length(), 1)
    } else {
      enable_managed_row_measurements(stream, 2).unwrap()
      assert_eq(
        growth.retained_outputs,
        Some(3528L + funded_numeric_row_bytes() + 360L + 530L),
      )
      append_managed_output_values(stream, 1, _ => Some(cell)).unwrap()
      append_managed_output_values(stream, 1, _ => Some(cell)).unwrap()
      let receipt = finish_managed_output_values(stream).unwrap()
      assert_eq(managed_output_measurement_index_cells(receipt), Some(2))
      assert_eq(
        growth.retained_outputs,
        Some(
          3528L +
          funded_numeric_row_bytes() +
          360L +
          530L +
          2L * funded_numeric_row_bytes(),
        ),
      )
    }
    request_managed_output_values_disposal(stream)
    while !advance_managed_output_values_reclamation(stream, 1) {

    }
    assert_true(managed_output_values_scratch_released(stream))
  }
}

///|
test "managed packed scratch facts refuse capacity before allocation and retain original payload" {
  let growth = {
    ..working_growth_fixture(_ => Ok(())),
    live_ceiling: 1048576L,
    retained_outputs: Some(0L),
    reserve_retained: Some((_, retained) => {
      if retained > 5111L {
        Err(WorkspaceBudgetUnavailable)
      } else {
        Ok(())
      }
    }),
  }
  let original = funded_row_output(growth)
  append_admitted_output(original, [funded_row_number(original, 1.0)]).unwrap()
  let stream = metered_managed_scratch_stream(original, growth, 1000)
  assert_true(
    enable_managed_row_measurements(stream, 1000)
    is Err(Admission(CaptureLimit)),
  )
  assert_true(stream.row_measurements is None)
  assert_eq(
    growth.retained_outputs,
    Some(3528L + funded_numeric_row_bytes() + 360L),
  )
  assert_eq(original.buffer.rows.length(), 1)
  request_managed_output_values_disposal(stream)
  while !advance_managed_output_values_reclamation(stream, 1) {

  }
  assert_true(managed_output_values_scratch_released(stream))
}

///|
test "nested schema scratch keeps one actual reservation and mandatory first refusal" {
  let owner = managed_nested_reference_owner()
  let output = prepare_admitted_output(owner, Step(0), 1, stream_value_limits()).unwrap()
  let pending_extents : Array[Int32] = []
  assert_eq(
    managed_schema_reference_free(
      output.buffer.schema,
      100,
      reserve=Some(count => {
        pending_extents.push(count)
        true
      }),
    ),
    Some(false),
  )
  // The existing object/array/reference fixture visits three contracts while
  // the actual pending stack's extent remains one throughout.
  assert_eq(pending_extents, [1, 1, 1])
  for refuse in [false, true] {
    let calls = Ref(0)
    let growth = {
      ..working_growth_fixture(_ => {
        calls.val += 1
        if refuse {
          Err(WorkspaceUnavailable)
        } else {
          Ok(())
        }
      }),
      live_ceiling: 1048576L,
      retained_outputs: Some(0L),
    }
    let budget = value_budget(stream_value_limits()).unwrap()
    budget.retention = Some(growth)
    assert_true(
      if refuse {
        prepare_managed_output_scratch(budget, output.buffer.schema) is None
      } else {
        prepare_managed_output_scratch(budget, output.buffer.schema)
        is Some(CollectReferenceRows)
      },
    )
    // One existing funded page covers the fixed controls and schema workspace.
    // Refusal of that first reservation must leave both quantities unchanged.
    assert_eq(calls.val, 1)
    assert_eq(growth.retained_outputs, Some(if refuse { 0L } else { 360L }))
    assert_eq(growth.text, if refuse { 0L } else { 192L })
    // The nested reference still requires the complete original path. Neither
    // a funded proof stack nor its reuse establishes reference availability.
    assert_true(budget.row_scratch_start is None)
    assert_eq((budget.nodes, budget.text, budget.work), (0, 0, 0))
  }
}
