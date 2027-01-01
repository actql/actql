///|
test "unique assertion borrows original Text cells without a second input codec" {
  let (source_owner, source) = bounded_binding_rows_source(
    "[{\"id\":2,\"tag\":\"é😀\"},{\"id\":1,\"tag\":\"other\"}]",
    distinct=true,
  )
  let receiver = bounded_binding_rows_receiver(
    source_owner,
    assert_unique=true,
    unique_text=true,
  )
  let prepared = prepared_sequence(receiver)
  let first = @lower.node_at(@lower.bound_preparation(receiver), 0).unwrap()
  let generated = prepare_generated_sequence(
    registered_relation_contracts(),
    prepared,
    [],
    [@lower.node_id(first)],
    100000,
    10000,
  ).unwrap()
  let generated = select_generated_sequence_step(generated, 0).unwrap()
  guard generated_sequence_step_at(generated, 0) is Some(@lower.RowStep(kernel)) &&
    @lower.kernel_body(kernel) is @lower.AssertUnique(_) else {
    fail("original unique assertion constructor")
  }
  let limits = compute_test_limits()
  let measurement : FixedInputGuardMeasureLimits = {
    max_work: 10000,
    max_bytes: 10000,
    max_nodes: 10000,
    max_depth: 100,
  }
  let before = generated_bounded_sequence_capacity(
    generated, limits, measurement,
  ).unwrap()
  let after = generated_bounded_sequence_capacity(
    generated,
    {
      ..limits,
      rows: {
        ..limits.rows,
        input_values: {
          ..limits.rows.input_values,
          max_nodes: 1000000,
          max_text_bytes: 20000000,
        },
      },
    },
    { ..measurement, max_nodes: 1000000, max_bytes: 20000000, },
  ).unwrap()
  assert_eq(before.retained_bytes, after.retained_bytes)
  assert_eq(before.execution_bytes, after.execution_bytes)
  let input = prepare_producer_read(
    receiver,
    bind_completed_input(receiver, 0, source_owner, source).unwrap(),
    100,
    10000,
  ).unwrap()
  let active = start_bounded_binding_rows(
    @bounded.control(),
    generated,
    trusted_output_relation_input(input),
    100,
    limits.rows.input_values,
    limits.rows.output_values,
    100000,
    100,
    10000,
    10000,
  ).unwrap()
  let mut output : CompletedOutput? = None
  for _ in 0..<10000 {
    if output is Some(_) {
      break
    }
    match advance_bounded_binding_rows(active, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsComplete(value, ..) => output = Some(value)
      _ => fail("original Text unique assertion did not complete")
    }
  }
  let output = output.unwrap()
  assert_eq(completed_row_count(output), 2)
  assert_true(completed_cell(output, 0, 0) is Some(Number(2.0)))
  assert_true(completed_cell(output, 0, 1) is Some(Text("é😀")))
  assert_true(completed_cell(output, 1, 0) is Some(Number(1.0)))
  assert_true(completed_cell(output, 1, 1) is Some(Text("other")))
  assert_true(cleanup_bounded_binding_rows(active).unwrap())
  assert_true(producer_read_available(input))
  assert_true(completed_output_available(source))
}

///|
test "selected sequence capacity charges only reachable fragment contexts" {
  let sequence = prepared_sequence(
    row_owner(
      ",{\"derive\":[{\"old\":\"a\"},{\"a\":\"old + 1\"},{\"total\":\"old + a\"}]},{\"filter\":\"total > 1\"},{\"select\":[\"total\",\"a\"]}",
    ),
  )
  let generated = prepare_generated_sequence(
    registered_relation_contracts(),
    sequence,
    [
      ordered_sequence_fragment_context(sequence, 84L),
      sequence_fragment_context(sequence, 2, 2L),
    ],
    ["select_3"],
    100000,
    10000,
  ).unwrap()
  let limits : SequenceExecutionLimits = {
    rows: {
      max_rows: 2,
      retained_entries: 1,
      metadata_entries: 2,
      operation_entries: 3,
      input_values: {
        max_nodes: 4,
        max_text_bytes: 5,
        max_depth: 1,
        max_work: 100,
      },
      output_values: {
        max_nodes: 6,
        max_text_bytes: 7,
        max_depth: 1,
        max_work: 100,
      },
    },
    max_work: 100,
    max_frames: 8,
  }
  let measurement : FixedInputGuardMeasureLimits = {
    max_work: 100,
    max_bytes: 11,
    max_nodes: 9,
    max_depth: 10,
  }
  // Fixed scratch: 42 node slots and 23 text bytes. A fragment adds its
  // own logical live-value allowance and the shared physical traversal cap.
  let scratch = 42L * 256L + 23L * 8L
  let traversal = 10100L * 256L + 100000L * 8L
  let retained = 9L * 256L + 7L * 8L
  let capacity = fn(value : GeneratedSequence) {
    generated_sequence_capacity(value, limits, measurement).unwrap()
  }
  assert_eq(capacity(generated).retained_bytes, retained)
  assert_eq(
    capacity(generated).execution_bytes,
    scratch + traversal + 10000L * 264L,
  )
  assert_eq(
    capacity(select_generated_sequence_step(generated, 0).unwrap()).execution_bytes,
    scratch,
  )
  assert_eq(
    capacity(select_generated_sequence_step(generated, 1).unwrap()).execution_bytes,
    scratch + traversal + 78L * 264L,
  )
  assert_eq(
    capacity(select_generated_sequence_step(generated, 2).unwrap()).execution_bytes,
    scratch + traversal + 10000L * 264L,
  )
  assert_eq(
    capacity(select_generated_sequence_step(generated, 3).unwrap()).execution_bytes,
    scratch,
  )
  assert_eq(
    capacity(select_generated_sequence_prefix(generated, 1).unwrap()).execution_bytes,
    scratch + traversal + 78L * 264L,
  )
  assert_eq(
    capacity(select_generated_sequence_range(generated, 2, 3).unwrap()).execution_bytes,
    scratch + traversal + 10000L * 264L,
  )
}

///|
test "bounded selected capacity funds exact completion metadata and preserves operation workspace" {
  let sequence = prepared_sequence(row_owner(",{\"select\":[\"a\"]}"))
  let generated = prepare_generated_sequence(
    registered_relation_contracts(),
    sequence,
    [],
    ["select_1"],
    100000,
    10000,
  ).unwrap()
  let selected = select_generated_sequence_step(generated, 1).unwrap()
  let values : ValueLimits = {
    max_nodes: 100,
    max_text_bytes: 100,
    max_depth: 10,
    max_work: 10000,
  }
  let limits : SequenceExecutionLimits = {
    rows: {
      max_rows: 3,
      retained_entries: 10000,
      metadata_entries: 10000,
      operation_entries: 10000,
      input_values: values,
      output_values: values,
    },
    max_work: 10000,
    max_frames: 100,
  }
  let measurement : FixedInputGuardMeasureLimits = {
    max_work: 10000,
    max_bytes: 100,
    max_nodes: 100,
    max_depth: 10,
  }
  let ordinary = generated_sequence_capacity(selected, limits, measurement).unwrap()
  let bounded = generated_bounded_sequence_capacity(
    selected, limits, measurement,
  ).unwrap()
  // One output field and one input identity, not a legacy whole-owner table.
  assert_eq(ordinary.retained_bytes - bounded.retained_bytes, 19998L * 256L)
  // The original immediate input cells are borrowed: no second 100-node,
  // 100-byte-text forest. Measurement uses the same operation cursor slots,
  // without a second value forest or canonical body; depth stays prepaid.
  assert_eq(
    ordinary.execution_bytes - bounded.execution_bytes,
    9998L * 256L + 2L * (100L * 256L + 100L * 8L),
  )
  let unused_measurement = {
    ..measurement,
    max_nodes: 2830000,
    max_bytes: 10000000,
  }
  let same = generated_bounded_sequence_capacity(
    selected, limits, unused_measurement,
  ).unwrap()
  assert_eq(same.execution_bytes, bounded.execution_bytes)
  assert_eq(same.retained_bytes, bounded.retained_bytes)
  assert_true(
    generated_sequence_capacity(selected, limits, unused_measurement).unwrap().execution_bytes >
    ordinary.execution_bytes,
  )
  assert_true(
    generated_bounded_sequence_capacity(selected, limits, {
      ..measurement,
      max_nodes: -1,
    })
    is None,
  )
  assert_true(
    generated_bounded_sequence_capacity(selected, limits, {
      ..measurement,
      max_bytes: -1,
    })
    is None,
  )
  for input in [{ ..values, max_nodes: -1, }, { ..values, max_text_bytes: -1, }] {
    assert_true(
      generated_bounded_sequence_capacity(
        selected,
        { ..limits, rows: { ..limits.rows, input_values: input, }, },
        measurement,
      )
      is None,
    )
  }
  let more = { ..limits, rows: { ..limits.rows, operation_entries: 10001, }, }
  let larger = generated_bounded_sequence_capacity(selected, more, measurement).unwrap()
  assert_eq(larger.execution_bytes - bounded.execution_bytes, 256L)
  let fallback = generated_bounded_sequence_capacity(
    generated, limits, measurement,
  ).unwrap()
  let original = generated_sequence_capacity(generated, limits, measurement).unwrap()
  assert_eq(fallback.retained_bytes, original.retained_bytes)
  assert_eq(fallback.execution_bytes, original.execution_bytes)
}

///|
test "one original primitive Values constructor keeps logical budgets without phantom input copies" {
  let generated = prepare_generated_sequence(
    registered_relation_contracts(),
    prepared_sequence(
      bound_pipeline(
        "[{\"values\":{\"schema\":{\"n\":{\"type\":\"number\",\"nullable\":true},\"b\":{\"type\":\"boolean\",\"nullable\":false}},\"rows\":[{\"n\":1,\"b\":true},{\"n\":null,\"b\":false}]},\"as\":\"out\"}]",
      ),
    ),
    [],
    ["values_0"],
    100000,
    10000,
  ).unwrap()
  let values : ValueLimits = {
    max_nodes: 100,
    max_text_bytes: 100,
    max_depth: 10,
    max_work: 10000,
  }
  let limits : SequenceExecutionLimits = {
    rows: {
      max_rows: 2,
      retained_entries: 100,
      metadata_entries: 100,
      operation_entries: 100,
      input_values: values,
      output_values: values,
    },
    max_work: 10000,
    max_frames: 16,
  }
  let measure : FixedInputGuardMeasureLimits = {
    max_work: 10000,
    max_bytes: 100,
    max_nodes: 100,
    max_depth: 10,
  }
  let selected = select_generated_sequence_step(generated, 0).unwrap()
  let whole = generated_bounded_sequence_capacity(generated, limits, measure).unwrap()
  let one = generated_bounded_sequence_capacity(selected, limits, measure).unwrap()
  assert_eq(whole.retained_bytes, one.retained_bytes)
  assert_eq(whole.execution_bytes, one.execution_bytes)
  let unused_workspace = generated_bounded_sequence_capacity(
    generated,
    { ..limits, rows: { ..limits.rows, operation_entries: 100000, }, },
    measure,
  ).unwrap()
  assert_eq(unused_workspace.retained_bytes, whole.retained_bytes)
  assert_eq(unused_workspace.execution_bytes, whole.execution_bytes)
  // The runtime still receives the original configured cap. A larger unused
  // allowance grants no extra constructor backing, while a smaller actual
  // row limit continues to refuse before the first cell is constructed.
  assert_true(
    start_bounded_values(
      @bounded.control(),
      generated,
      2,
      values,
      values,
      10000,
      16,
      3,
      100,
    )
    is Err(InputLimit),
  )
  for entries in [6, 100000] {
    let active = start_bounded_values(
      @bounded.control(),
      generated,
      2,
      values,
      values,
      10000,
      16,
      entries,
      100,
    ).unwrap()
    let mut finished = false
    for _ in 0..<10000 {
      match advance_bounded_values(active, 1).unwrap() {
        BoundedValuesContinue(_) => ()
        BoundedValuesComplete(output, ..) => {
          assert_eq(completed_row_count(output), 2)
          assert_true(completed_cell(output, 0, 0) is Some(Boolean(true)))
          assert_true(completed_cell(output, 0, 1) is Some(Number(1.0)))
          assert_true(completed_cell(output, 1, 0) is Some(Boolean(false)))
          assert_true(completed_cell(output, 1, 1) is Some(Null))
          finished = true
          break
        }
        _ => fail("primitive Values changed with unused workspace policy")
      }
    }
    assert_true(finished)
    assert_true(cleanup_bounded_values(active).unwrap())
    assert_false(bounded_values_cleanup_pending(active))
  }
  let unused_measurement = {
    ..measure,
    max_nodes: 1000000,
    max_bytes: 1000000,
  }
  let larger = generated_bounded_sequence_capacity(
    generated, limits, unused_measurement,
  ).unwrap()
  assert_eq(larger.execution_bytes, whole.execution_bytes)
  let output = generated_bounded_sequence_capacity(
    generated,
    {
      ..limits,
      rows: { ..limits.rows, output_values: { ..values, max_nodes: 200, }, },
    },
    measure,
  ).unwrap()
  // Unused output ceilings do not allocate another forest of borrowed cells.
  assert_eq(output.retained_bytes, whole.retained_bytes)
  assert_eq(output.execution_bytes, whole.execution_bytes)
  let more_rows = prepare_generated_sequence(
    registered_relation_contracts(),
    prepared_sequence(
      bound_pipeline(
        "[{\"values\":{\"schema\":{\"n\":{\"type\":\"number\",\"nullable\":true},\"b\":{\"type\":\"boolean\",\"nullable\":false}},\"rows\":[" +
        Array::make(4, "{\"n\":1,\"b\":true}").join(",") +
        "]},\"as\":\"out\"}]",
      ),
    ),
    [],
    ["values_0"],
    100000,
    10000,
  ).unwrap()
  let rows_limits = { ..limits, rows: { ..limits.rows, max_rows: 4, }, }
  let before_rows = generated_bounded_sequence_capacity(
    generated, rows_limits, measure,
  ).unwrap()
  let after_rows = generated_bounded_sequence_capacity(
    more_rows, rows_limits, measure,
  ).unwrap()
  assert_true(after_rows.retained_bytes > before_rows.retained_bytes)
  assert_eq(
    after_rows.execution_bytes - before_rows.execution_bytes,
    after_rows.retained_bytes - before_rows.retained_bytes,
  )
  // The constructed output remains live during its cursor workspace. A
  // provider quote must round-trip through the existing canonical capacity
  // constructor even when output retention exceeds the small cursor frame.
  assert_true(
    execution_capacity(output.retained_bytes, output.execution_bytes) is Some(_),
  )
  assert_eq(
    output.execution_bytes - whole.execution_bytes,
    output.retained_bytes - whole.retained_bytes,
  )
  let tight = { ..values, max_nodes: 1, }
  assert_true(
    start_bounded_values(
      @bounded.control(),
      generated,
      2,
      tight,
      values,
      10000,
      16,
      100,
      100,
    )
    is Err(InputLimit),
  )
  let ordinary = generated_sequence_capacity(generated, limits, measure).unwrap()
  assert_true(ordinary.execution_bytes > whole.execution_bytes)
  // Required Text cells use the same original frozen Values and resumable
  // measurement cursors. No canonical input body or measurement forest is
  // constructed, while the complete output/row workspace stays funded.
  let text = prepare_generated_sequence(
    registered_relation_contracts(),
    prepared_sequence(
      bound_pipeline(
        "[{\"values\":{\"schema\":{\"t\":{\"type\":\"string\",\"nullable\":false}},\"rows\":[{\"t\":\"x\"}]},\"as\":\"out\"}]",
      ),
    ),
    [],
    ["values_0"],
    100000,
    10000,
  ).unwrap()
  let text_small = generated_bounded_sequence_capacity(text, limits, measure).unwrap()
  let text_large = generated_bounded_sequence_capacity(
    text, limits, unused_measurement,
  ).unwrap()
  assert_eq(text_large.execution_bytes, text_small.execution_bytes)
  assert_eq(text_large.retained_bytes, text_small.retained_bytes)
  let text_output = generated_bounded_sequence_capacity(
    text,
    {
      ..limits,
      rows: {
        ..limits.rows,
        output_values: { ..values, max_text_bytes: 200, },
      },
    },
    measure,
  ).unwrap()
  // The SAME frozen literal is the physical DATA bound. Increasing an unused
  // logical ceiling neither creates a Text copy nor changes that original.
  assert_eq(text_output.retained_bytes, text_small.retained_bytes)
  assert_eq(text_output.execution_bytes, text_small.execution_bytes)
  assert_true(
    generated_sequence_capacity(text, limits, unused_measurement).unwrap().execution_bytes >
    text_large.execution_bytes,
  )
}

///|
test "bounded projection borrows immediate and recursive input while generic retains full allowance" {
  for
    (extra_schema, extra_row, _immediate) in [
      ("", "", true),
      (
        ",\"payload\":{\"type\":\"string\",\"nullable\":false}", ",\"payload\":\"x\"",
        false,
      ),
      (
        ",\"payload\":{\"type\":\"array\",\"nullable\":false,\"items\":{\"type\":\"number\",\"nullable\":false}}",
        ",\"payload\":[1]", false,
      ),
    ] {
    let owner = bound_pipeline(
      "[{\"values\":{\"schema\":{\"id\":{\"type\":\"number\",\"nullable\":false},\"flag\":{\"type\":\"boolean\",\"nullable\":false}" +
      extra_schema +
      "},\"rows\":[{\"id\":1,\"flag\":true" +
      extra_row +
      "}]},\"as\":\"seed\"},{\"from\":\"seed\",\"select\":[\"id\",\"flag\"]}]",
    )
    let sequence = prepared_sequence(owner)
    let generated = prepare_generated_sequence(
      registered_relation_contracts(),
      sequence,
      [],
      ["select_1"],
      100000,
      10000,
    ).unwrap()
    let selected = select_generated_sequence_step(generated, 1).unwrap()
    let limits = compute_test_limits()
    let measure = managed_test_measure_limits()
    let more = {
      ..limits,
      rows: {
        ..limits.rows,
        input_values: {
          ..limits.rows.input_values,
          max_nodes: limits.rows.input_values.max_nodes + 1,
          max_text_bytes: limits.rows.input_values.max_text_bytes + 1,
        },
      },
    }
    let before = generated_bounded_sequence_capacity(selected, limits, measure).unwrap()
    let after = generated_bounded_sequence_capacity(selected, more, measure).unwrap()
    assert_eq(after.execution_bytes - before.execution_bytes, 0L)
    assert_eq(after.retained_bytes, before.retained_bytes)
    let old = generated_sequence_capacity(selected, limits, measure).unwrap()
    let old_more = generated_sequence_capacity(selected, more, measure).unwrap()
    assert_eq(old_more.execution_bytes - old.execution_bytes, 264L)
    let full = generated_bounded_sequence_capacity(generated, limits, measure).unwrap()
    let generic = generated_sequence_capacity(generated, limits, measure).unwrap()
    assert_eq(
      (full.retained_bytes, full.execution_bytes),
      (generic.retained_bytes, generic.execution_bytes),
    )
    let output_more = generated_bounded_sequence_capacity(
      selected,
      {
        ..limits,
        rows: {
          ..limits.rows,
          output_values: {
            ..limits.rows.output_values,
            max_nodes: limits.rows.output_values.max_nodes + 1,
          },
        },
      },
      measure,
    ).unwrap()
    assert_eq(output_more.retained_bytes - before.retained_bytes, 256L)
    assert_eq(output_more.execution_bytes - before.execution_bytes, 256L)
  }
}

///|
test "bounded scalar grouped count keeps full output and falls back for copied inputs" {
  for
    (extra_schema, extra_row, count_field, borrowed) in [
      ("", "", "", true),
      (
        ",\"payload\":{\"type\":\"string\",\"nullable\":false}", ",\"payload\":\"x\"",
        // Direct COUNT's stepped cursor also borrows required Text cells.
        // Recursive input retains the full constructor in the next case.
         "", true,
      ),
      (
        ",\"payload\":{\"type\":\"array\",\"nullable\":false,\"items\":{\"type\":\"number\",\"nullable\":false}}",
        ",\"payload\":[1]", "", false,
      ),
      ("", "", ",\"field\":\"id\"", true),
    ] {
    let owner = bound_pipeline(
      "[{\"values\":{\"schema\":{\"id\":{\"type\":\"number\",\"nullable\":true}" +
      extra_schema +
      "},\"rows\":[{\"id\":null" +
      extra_row +
      "}]},\"as\":\"seed\"},{\"from\":\"seed\",\"group\":{\"by\":[\"id\"],\"aggregates\":{\"n\":{\"fn\":\"count\"" +
      count_field +
      "}}}}]",
    )
    let generated = prepare_generated_sequence(
      registered_relation_contracts(),
      prepared_sequence(owner),
      [],
      ["group_1"],
      100000,
      10000,
    ).unwrap()
    let selected = select_generated_sequence_step(generated, 1).unwrap()
    let limits = compute_test_limits()
    let measure = managed_test_measure_limits()
    let full = generated_sequence_capacity(selected, limits, measure).unwrap()
    let capacity = generated_bounded_sequence_capacity(
      selected, limits, measure,
    ).unwrap()
    let input_more = {
      ..limits,
      rows: {
        ..limits.rows,
        input_values: {
          ..limits.rows.input_values,
          max_nodes: limits.rows.input_values.max_nodes + 1,
          max_text_bytes: limits.rows.input_values.max_text_bytes + 1,
        },
      },
    }
    let larger = generated_bounded_sequence_capacity(
      selected, input_more, measure,
    ).unwrap()
    if borrowed {
      assert_true(capacity.execution_bytes < full.execution_bytes)
      assert_eq(larger.execution_bytes, capacity.execution_bytes)
      // Output is prepaid in BOTH dimensions; no output-growth hook is assumed.
      let output_more = {
        ..limits,
        rows: {
          ..limits.rows,
          output_values: {
            ..limits.rows.output_values,
            max_nodes: limits.rows.output_values.max_nodes + 1,
          },
        },
      }
      let output = generated_bounded_sequence_capacity(
        selected, output_more, measure,
      ).unwrap()
      assert_eq(output.retained_bytes - capacity.retained_bytes, 256L)
      assert_eq(output.execution_bytes - capacity.execution_bytes, 256L)
      let operation = generated_bounded_sequence_capacity(
        selected,
        {
          ..limits,
          rows: {
            ..limits.rows,
            operation_entries: limits.rows.operation_entries + 1,
          },
        },
        measure,
      ).unwrap()
      assert_eq(operation.execution_bytes - capacity.execution_bytes, 256L)
    } else {
      assert_eq(
        (capacity.retained_bytes, capacity.execution_bytes),
        (full.retained_bytes, full.execution_bytes),
      )
      assert_eq(larger.execution_bytes - capacity.execution_bytes, 264L)
    }
    let whole = generated_bounded_sequence_capacity(generated, limits, measure).unwrap()
    let generic = generated_sequence_capacity(generated, limits, measure).unwrap()
    assert_eq(
      (whole.retained_bytes, whole.execution_bytes),
      (generic.retained_bytes, generic.execution_bytes),
    )
  }
}

///|
test "nullable direct count-if quote borrows cells and retains complete output workspace" {
  let owner = bound_pipeline(
    "[{\"values\":{\"schema\":{\"flag\":{\"type\":\"boolean\",\"nullable\":true}},\"rows\":[{\"flag\":null},{\"flag\":true},{\"flag\":false}]},\"as\":\"seed\"},{\"from\":\"seed\",\"group\":{\"by\":[\"flag\"],\"aggregates\":{\"hits\":{\"fn\":\"count_if\",\"field\":\"flag\"},\"present\":{\"fn\":\"count\",\"field\":\"flag\"}}}}]",
  )
  let generated = prepare_generated_sequence(
    registered_relation_contracts(),
    prepared_sequence(owner),
    [],
    ["group_1"],
    100000,
    10000,
  ).unwrap()
  let selected = select_generated_sequence_step(generated, 1).unwrap()
  let limits = compute_test_limits()
  let measure = managed_test_measure_limits()
  let capacity = generated_bounded_sequence_capacity(selected, limits, measure).unwrap()
  let generic = generated_sequence_capacity(selected, limits, measure).unwrap()
  assert_true(capacity.execution_bytes < generic.execution_bytes)
  let input = generated_bounded_sequence_capacity(
    selected,
    {
      ..limits,
      rows: {
        ..limits.rows,
        input_values: {
          ..limits.rows.input_values,
          max_nodes: limits.rows.input_values.max_nodes + 1,
          max_text_bytes: limits.rows.input_values.max_text_bytes + 1,
        },
      },
    },
    measure,
  ).unwrap()
  assert_eq(input.execution_bytes, capacity.execution_bytes)
  let output = generated_bounded_sequence_capacity(
    selected,
    {
      ..limits,
      rows: {
        ..limits.rows,
        output_values: {
          ..limits.rows.output_values,
          max_nodes: limits.rows.output_values.max_nodes + 1,
        },
      },
    },
    measure,
  ).unwrap()
  assert_eq(output.retained_bytes - capacity.retained_bytes, 256L)
  assert_eq(output.execution_bytes - capacity.execution_bytes, 256L)
  let operation = generated_bounded_sequence_capacity(
    selected,
    {
      ..limits,
      rows: {
        ..limits.rows,
        operation_entries: limits.rows.operation_entries + 1,
      },
    },
    measure,
  ).unwrap()
  assert_eq(operation.execution_bytes - capacity.execution_bytes, 256L)
}

///|
test "bounded unpivot quotes real cursor geometry without copied input or measurement forests" {
  let captured : Ref[GeneratedSequence?] = Ref(None)
  let (control, active, source) = bounded_unpivot_fixture(
    "[{\"id\":1,\"jan\":10,\"feb\":20,\"payload\":[1,2,3]}]",
    carried_contract=Some(
      "{\"type\":\"array\",\"nullable\":false,\"items\":{\"type\":\"number\",\"nullable\":false}}",
    ),
    constrain=generated => {
      captured.val = Some(generated)
      generated
    },
  )
  let generated = captured.val.unwrap()
  let selected = select_generated_sequence_step(
    generated,
    generated_sequence_step_index_at(generated, 0).unwrap(),
  ).unwrap()
  let limits = compute_test_limits()
  let measurement : FixedInputGuardMeasureLimits = {
    max_work: 100000,
    max_bytes: 10000,
    max_nodes: 10000,
    max_depth: 100,
  }
  let base = generated_bounded_sequence_capacity(selected, limits, measurement).unwrap()
  let more_input = {
    ..limits,
    rows: {
      ..limits.rows,
      input_values: {
        ..limits.rows.input_values,
        max_nodes: limits.rows.input_values.max_nodes + 1000,
        max_text_bytes: limits.rows.input_values.max_text_bytes + 1000,
      },
    },
  }
  let input = generated_bounded_sequence_capacity(
    selected, more_input, measurement,
  ).unwrap()
  assert_eq(
    (input.retained_bytes, input.execution_bytes),
    (base.retained_bytes, base.execution_bytes),
  )
  let measured = generated_bounded_sequence_capacity(selected, limits, {
    ..measurement,
    max_nodes: measurement.max_nodes + 1000,
    max_bytes: measurement.max_bytes + 1000,
  }).unwrap()
  assert_eq(
    (measured.retained_bytes, measured.execution_bytes),
    (base.retained_bytes, base.execution_bytes),
  )
  let output = generated_bounded_sequence_capacity(
    selected,
    {
      ..limits,
      rows: {
        ..limits.rows,
        output_values: {
          ..limits.rows.output_values,
          max_nodes: limits.rows.output_values.max_nodes + 1000,
        },
      },
    },
    measurement,
  ).unwrap()
  assert_true(
    output.retained_bytes > base.retained_bytes &&
    output.execution_bytes > base.execution_bytes,
  )
  let deeper = generated_bounded_sequence_capacity(selected, limits, {
    ..measurement,
    max_depth: measurement.max_depth + 100,
  }).unwrap()
  assert_true(deeper.execution_bytes > base.execution_bytes)
  let framed = generated_bounded_sequence_capacity(
    selected,
    { ..limits, max_frames: limits.max_frames + 100, },
    measurement,
  ).unwrap()
  assert_true(framed.execution_bytes > base.execution_bytes)
  let slots = generated_bounded_sequence_capacity(
    selected,
    {
      ..limits,
      rows: {
        ..limits.rows,
        operation_entries: limits.rows.operation_entries + 100,
      },
    },
    measurement,
  ).unwrap()
  assert_true(slots.execution_bytes > base.execution_bytes)
  assert_true(@bounded.request_cancel(control))
  assert_true(
    advance_bounded_unpivot(active, 1).unwrap() is BoundedUnpivotStopped(_, ..),
  )
  assert_true(cleanup_bounded_unpivot(active).unwrap())
  assert_true(completed_output_available(source))
}

///|
test "a whole PIVOT COUNT task quotes the same capacity as its selected step" {
  let owner = pivot_sequence_owner(
    (
      #|{"index":["id"],"column":"status","values":["open","won"],"value":"amount","aggregate":"count"}
    ),
  )
  let whole = pivot_generated(owner)
  assert_eq(generated_sequence_step_count(whole), 1)
  assert_true(whole.selected_steps is None && whole.selected_prefix_end is None)
  let selected = select_generated_sequence_step(whole, 0).unwrap()
  let limits = compute_test_limits()
  let measurement : FixedInputGuardMeasureLimits = {
    max_work: 100000,
    max_bytes: 10000,
    max_nodes: 10000,
    max_depth: 100,
  }
  let whole = generated_bounded_sequence_capacity(whole, limits, measurement).unwrap()
  let bounded = generated_bounded_sequence_capacity(
    selected, limits, measurement,
  ).unwrap()
  let generic = generated_sequence_capacity(selected, limits, measurement).unwrap()
  assert_eq(whole.retained_bytes, bounded.retained_bytes)
  assert_eq(whole.execution_bytes, bounded.execution_bytes)
  assert_true(bounded.execution_bytes < generic.execution_bytes)
}

///|
test "bounded numeric pivot quotes real aggregate cursor geometry without copied forests" {
  let captured : Ref[GeneratedSequence?] = Ref(None)
  let (control, active, source) = bounded_relation_start(
    bounded_pivot_schema,
    "[{\"id\":1,\"status\":\"open\",\"amount\":5}]",
    bounded_pivot_max,
    "pivot_0",
    false,
    constrain=generated => {
      captured.val = Some(generated)
      generated
    },
  )
  let active = active.unwrap()
  let generated = captured.val.unwrap()
  let selected = select_generated_sequence_step(
    generated,
    generated_sequence_step_index_at(generated, 0).unwrap(),
  ).unwrap()
  let limits = compute_test_limits()
  let measurement : FixedInputGuardMeasureLimits = {
    max_work: 100000,
    max_bytes: 10000,
    max_nodes: 10000,
    max_depth: 100,
  }
  let base = generated_bounded_sequence_capacity(selected, limits, measurement).unwrap()
  let more_input = {
    ..limits,
    rows: {
      ..limits.rows,
      input_values: {
        ..limits.rows.input_values,
        max_nodes: limits.rows.input_values.max_nodes + 1000,
        max_text_bytes: limits.rows.input_values.max_text_bytes + 1000,
      },
    },
  }
  let input = generated_bounded_sequence_capacity(
    selected, more_input, measurement,
  ).unwrap()
  assert_eq(
    (input.retained_bytes, input.execution_bytes),
    (base.retained_bytes, base.execution_bytes),
  )
  let measured = generated_bounded_sequence_capacity(selected, limits, {
    ..measurement,
    max_nodes: measurement.max_nodes + 1000,
    max_bytes: measurement.max_bytes + 1000,
  }).unwrap()
  assert_eq(
    (measured.retained_bytes, measured.execution_bytes),
    (base.retained_bytes, base.execution_bytes),
  )
  let output = generated_bounded_sequence_capacity(
    selected,
    {
      ..limits,
      rows: {
        ..limits.rows,
        output_values: {
          ..limits.rows.output_values,
          max_nodes: limits.rows.output_values.max_nodes + 1000,
        },
      },
    },
    measurement,
  ).unwrap()
  assert_true(
    output.retained_bytes > base.retained_bytes &&
    output.execution_bytes > base.execution_bytes,
  )
  let deeper = generated_bounded_sequence_capacity(selected, limits, {
    ..measurement,
    max_depth: measurement.max_depth + 100,
  }).unwrap()
  assert_true(deeper.execution_bytes > base.execution_bytes)
  let framed = generated_bounded_sequence_capacity(
    selected,
    { ..limits, max_frames: limits.max_frames + 100, },
    measurement,
  ).unwrap()
  assert_true(framed.execution_bytes > base.execution_bytes)
  let slots = generated_bounded_sequence_capacity(
    selected,
    {
      ..limits,
      rows: {
        ..limits.rows,
        operation_entries: limits.rows.operation_entries + 100,
      },
    },
    measurement,
  ).unwrap()
  assert_true(slots.execution_bytes > base.execution_bytes)
  assert_true(@bounded.request_cancel(control))
  assert_true(
    advance_bounded_group_execution(active, 1).unwrap()
    is BoundedGroupStopped(_, ..),
  )
  assert_true(cleanup_bounded_group_execution(active).unwrap())
  assert_true(completed_output_available(source))
}

///|
test "bounded Interval quotes full output with actual workspace and borrowed flat inputs" {
  let captured : Ref[GeneratedSequence?] = Ref(None)
  let (control, active, _) = bounded_interval_fixture(text_key=true, capture=generated => {
    captured.val = Some(generated)
  })
  let generated = captured.val.unwrap()
  let limits = compute_test_limits()
  let measure : FixedInputGuardMeasureLimits = {
    max_work: 100000,
    max_bytes: 10000,
    max_nodes: 10000,
    max_depth: 100,
  }
  let old = generated_sequence_capacity(generated, limits, measure).unwrap()
  let bounded = generated_bounded_interval_capacity(
    generated, limits, measure, 10000,
  ).unwrap()
  assert_eq(bounded.retained_bytes, old.retained_bytes)
  assert_true(bounded.execution_bytes >= bounded.retained_bytes)
  assert_true(bounded.execution_bytes < old.execution_bytes)
  let more_input = {
    ..limits,
    rows: {
      ..limits.rows,
      input_values: {
        ..limits.rows.input_values,
        max_nodes: 1000000,
        max_text_bytes: 20000000,
      },
    },
  }
  let borrowed = generated_bounded_interval_capacity(
    generated,
    more_input,
    { ..measure, max_nodes: 1000000, max_bytes: 20000000, },
    10000,
  ).unwrap()
  assert_eq(
    (borrowed.retained_bytes, borrowed.execution_bytes),
    (bounded.retained_bytes, bounded.execution_bytes),
  )
  let output = generated_bounded_interval_capacity(
    generated,
    {
      ..limits,
      rows: {
        ..limits.rows,
        output_values: {
          ..limits.rows.output_values,
          max_nodes: limits.rows.output_values.max_nodes + 1,
        },
      },
    },
    measure,
    10000,
  ).unwrap()
  assert_eq(output.retained_bytes - bounded.retained_bytes, 256L)
  assert_eq(output.execution_bytes - bounded.execution_bytes, 256L)
  assert_true(@bounded.request_cancel(control))
  assert_true(
    advance_bounded_interval_join(active, 1)
    is Ok(BoundedIntervalJoinStopped(_, ..)),
  )
  assert_true(cleanup_bounded_interval_join(active).unwrap())
  assert_false(bounded_interval_join_cleanup_pending(active))
}

///|
test "bounded Interval capacity refuses one-short workspace before allocation" {
  let captured : Ref[GeneratedSequence?] = Ref(None)
  let (control, active, _) = bounded_interval_fixture(capture=generated => {
    captured.val = Some(generated)
  })
  let generated = captured.val.unwrap()
  let limits = compute_test_limits()
  let measure : FixedInputGuardMeasureLimits = {
    max_work: 100000,
    max_bytes: 10000,
    max_nodes: 10000,
    max_depth: 100,
  }
  assert_true(
    generated_bounded_interval_capacity(
      generated,
      { ..limits, rows: { ..limits.rows, operation_entries: 9999, }, },
      measure,
      10000,
    )
    is None,
  )
  let exact = generated_bounded_interval_capacity(
    generated, limits, measure, 10000,
  ).unwrap()
  let extra = generated_bounded_interval_capacity(
    generated,
    { ..limits, rows: { ..limits.rows, operation_entries: 10001, }, },
    measure,
    10000,
  ).unwrap()
  assert_eq(extra.retained_bytes, exact.retained_bytes)
  assert_eq(extra.execution_bytes - exact.execution_bytes, 256L)
  assert_true(@bounded.request_cancel(control))
  assert_true(
    advance_bounded_interval_join(active, 1)
    is Ok(BoundedIntervalJoinStopped(_, ..)),
  )
  assert_true(cleanup_bounded_interval_join(active).unwrap())
}

///|
fn interval_capacity_shape(payload : String) -> GeneratedSequence raise {
  let schema = "{\"at\":{\"type\":\"number\",\"nullable\":false}," +
    "\"start\":{\"type\":\"number\",\"nullable\":false}," +
    "\"end\":{\"type\":\"number\",\"nullable\":false},\"payload\":" +
    payload +
    "}"
  let owner = bound_pipeline(
    "[{\"values\":{\"schema\":" +
    schema +
    ",\"rows\":[]},\"as\":\"l\"}," +
    "{\"values\":{\"schema\":" +
    schema +
    ",\"rows\":[]},\"as\":\"r\"}," +
    "{\"from\":\"l\",\"interval_join\":{\"with\":\"r\",\"kind\":\"left\"," +
    "\"mode\":\"point_in_interval\",\"on\":[],\"left\":{\"time\":\"at\"}," +
    "\"right\":{\"start\":\"start\",\"end\":\"end\"}," +
    "\"select\":{\"payload\":\"left.payload\"}},\"as\":\"joined\"}]",
  )
  let node = @lower.node_at(@lower.bound_preparation(owner), 2).unwrap()
  let generated = prepare_generated_sequence(
    registered_relation_contracts(),
    prepared_sequence(owner),
    [],
    [@lower.node_id(node)],
    100000,
    10000,
  ).unwrap()
  select_generated_sequence_step(generated, 2).unwrap()
}

///|
test "bounded Interval capacity declines recursive DATA without changing the old recipe" {
  let generated = interval_capacity_shape(
    "{\"type\":\"array\",\"nullable\":false,\"items\":{\"type\":\"number\",\"nullable\":false}}",
  )
  let measure : FixedInputGuardMeasureLimits = {
    max_work: 100000,
    max_bytes: 10000,
    max_nodes: 10000,
    max_depth: 100,
  }
  let limits = compute_test_limits()
  assert_true(
    generated_sequence_capacity(generated, limits, measure) is Some(_),
  )
  assert_true(
    generated_bounded_interval_capacity(generated, limits, measure, 10000)
    is None,
  )
  let scalar = interval_capacity_shape(
    "{\"type\":\"number\",\"nullable\":true}",
  )
  assert_true(
    generated_bounded_interval_capacity(scalar, limits, measure, 10000)
    is Some(_),
  )
}
