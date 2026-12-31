///|
fn number_group_capacity_owner(
  recursive : Bool,
  aggregate : String,
  additional~ : String = "",
  keyed~ : Bool = true,
) -> @lower.BoundPrepared {
  bound_pipeline(
    "[{\"values\":{\"schema\":{\"bucket\":{\"type\":\"string\",\"nullable\":false},\"n\":{\"type\":\"number\",\"nullable\":true}" +
    (if recursive {
      ",\"payload\":{\"type\":\"array\",\"nullable\":false,\"items\":{\"type\":\"number\",\"nullable\":false}}"
    } else {
      ""
    }) +
    "},\"rows\":[{\"bucket\":{\"literal\":\"a\"},\"n\":1" +
    (if recursive { ",\"payload\":{\"literal\":[1]}" } else { "" }) +
    "}]},\"as\":\"seed\"},{\"group\":{\"by\":" +
    (if keyed { "[\"bucket\"]" } else { "[]" }) +
    ",\"aggregates\":{\"total\":" +
    aggregate +
    additional +
    "}}}]",
  )
}

///|
fn number_group_capacity_fixture(
  recursive : Bool,
  aggregate : String,
  additional~ : String = "",
  keyed~ : Bool = true,
) -> GeneratedSequence raise {
  let owner = number_group_capacity_owner(
    recursive,
    aggregate,
    additional~,
    keyed~,
  )
  let generated = prepare_generated_sequence(
    registered_relation_contracts(),
    prepared_sequence(owner),
    [],
    [
      @lower.node_id(
        @lower.node_at(@lower.bound_preparation(owner), 1).unwrap(),
      ),
    ],
    10000,
    1000,
  ).unwrap()
  select_generated_sequence_step(generated, 1).unwrap()
}

///|
test "unkeyed direct Number extrema quote one nullable output cell" {
  let value_limits : ValueLimits = {
    max_nodes: 100,
    max_text_bytes: 100,
    max_depth: 10,
    max_work: 10000,
  }
  let limits : SequenceExecutionLimits = {
    rows: {
      max_rows: 3,
      retained_entries: 100,
      metadata_entries: 100,
      operation_entries: 1000,
      input_values: value_limits,
      output_values: value_limits,
    },
    max_work: 10000,
    max_frames: 100,
  }
  let measurement : FixedInputGuardMeasureLimits = {
    max_work: 10000,
    max_nodes: 100,
    max_bytes: 100,
    max_depth: 10,
  }
  let expanded = {
    ..limits,
    rows: {
      ..limits.rows,
      output_values: { ..value_limits, max_nodes: 101, max_text_bytes: 101, },
    },
  }
  for aggregate in ["min", "max"] {
    let field = "{\"fn\":\"" + aggregate + "\",\"field\":\"n\"}"
    for
      (keyed, recursive, fixed_output) in [
        (false, false, true),
        (true, false, false),
        (false, true, false),
      ] {
      let selected = number_group_capacity_fixture(recursive, field, keyed~)
      let original = generated_bounded_sequence_capacity(
        selected, limits, measurement,
      ).unwrap()
      let extra = generated_bounded_sequence_capacity(
        selected, expanded, measurement,
      ).unwrap()
      if fixed_output {
        assert_eq(extra.retained_bytes, original.retained_bytes)
        assert_eq(extra.execution_bytes, original.execution_bytes)
      } else {
        assert_true(extra.retained_bytes > original.retained_bytes)
        assert_true(extra.execution_bytes > original.execution_bytes)
      }
    }
  }
}

///|
test "direct Number group borrows only its existing scalar constructor input" {
  let values : ValueLimits = {
    max_nodes: 100,
    max_text_bytes: 100,
    max_depth: 10,
    max_work: 10000,
  }
  let limits : SequenceExecutionLimits = {
    rows: {
      max_rows: 3,
      retained_entries: 100,
      metadata_entries: 100,
      operation_entries: 1000,
      input_values: values,
      output_values: values,
    },
    max_work: 10000,
    max_frames: 100,
  }
  let measure : FixedInputGuardMeasureLimits = {
    max_work: 10000,
    max_nodes: 100,
    max_bytes: 100,
    max_depth: 10,
  }
  let large = { ..measure, max_nodes: 2830000, max_bytes: 10000000, }
  for
    (recursive, aggregate, number_borrowed, borrowed) in [
      (false, "{\"fn\":\"sum\",\"field\":\"n\"}", true, true),
      (false, "{\"fn\":\"avg\",\"field\":\"n\"}", true, true),
      (true, "{\"fn\":\"sum\",\"field\":\"n\"}", false, false),
      (
        false, "{\"fn\":\"array_agg\",\"field\":\"n\",\"max_items\":5,\"order_by\":[{\"n\":\"asc\"}]}",
        false, false,
      ),
      (false, "{\"fn\":\"sum\",\"field\":\"n\",\"distinct\":true}", false, true),
    ] {
    let selected = number_group_capacity_fixture(recursive, aggregate)
    guard generated_sequence_step_at(selected, 0)
      is Some(@lower.RowStep(kernel)) else {
      fail("original group kernel missing")
    }
    assert_eq(bounded_number_group_borrows_input(kernel), number_borrowed)
    assert_eq(
      bounded_group_staged_capacity(kernel, limits, None) is Some(_),
      borrowed,
    )
    let original = generated_bounded_sequence_capacity(
      selected, limits, measure,
    ).unwrap()
    let enlarged = generated_bounded_sequence_capacity(selected, limits, large).unwrap()
    if borrowed {
      assert_eq(
        (original.retained_bytes, original.execution_bytes),
        (enlarged.retained_bytes, enlarged.execution_bytes),
      )
      let workspace = generated_bounded_sequence_capacity(
        selected,
        { ..limits, rows: { ..limits.rows, operation_entries: 1001, }, },
        measure,
      ).unwrap()
      assert_eq(workspace.execution_bytes - original.execution_bytes, 256L)
      let output = generated_bounded_sequence_capacity(
        selected,
        {
          ..limits,
          rows: { ..limits.rows, output_values: { ..values, max_nodes: 101, }, },
        },
        measure,
      ).unwrap()
      assert_eq(output.retained_bytes - original.retained_bytes, 256L)
      assert_eq(output.execution_bytes - original.execution_bytes, 256L)
    } else {
      let full = generated_sequence_capacity(selected, limits, measure).unwrap()
      assert_eq(
        (original.retained_bytes, original.execution_bytes),
        (full.retained_bytes, full.execution_bytes),
      )
      assert_true(enlarged.execution_bytes > original.execution_bytes)
    }
  }
}

///|
test "mixed Number reductions borrow row COUNT without conflating field COUNT" {
  let values : ValueLimits = {
    max_nodes: 100,
    max_text_bytes: 100,
    max_depth: 10,
    max_work: 10000,
  }
  let limits : SequenceExecutionLimits = {
    rows: {
      max_rows: 3,
      retained_entries: 100,
      metadata_entries: 100,
      operation_entries: 1000,
      input_values: values,
      output_values: values,
    },
    max_work: 10000,
    max_frames: 100,
  }
  let measure : FixedInputGuardMeasureLimits = {
    max_work: 10000,
    max_nodes: 100,
    max_bytes: 100,
    max_depth: 10,
  }
  for
    (recursive, count, number_borrowed, borrowed) in [
      (false, "{\"fn\":\"count\"}", true, true),
      (false, "{\"fn\":\"count\",\"field\":\"n\"}", false, true),
      (
        false, "{\"fn\":\"count\",\"field\":\"n\",\"distinct\":true}", false, true,
      ),
      (true, "{\"fn\":\"count\"}", false, false),
    ] {
    let selected = number_group_capacity_fixture(
      recursive,
      "{\"fn\":\"sum\",\"field\":\"n\"}",
      additional=",\"rows\":" + count,
    )
    guard generated_sequence_step_at(selected, 0)
      is Some(@lower.RowStep(kernel)) else {
      fail("original mixed group kernel missing")
    }
    assert_eq(bounded_number_group_borrows_input(kernel), number_borrowed)
    assert_eq(
      bounded_group_staged_capacity(kernel, limits, None) is Some(_),
      borrowed,
    )
    let bounded = generated_bounded_sequence_capacity(selected, limits, measure).unwrap()
    let full = generated_sequence_capacity(selected, limits, measure).unwrap()
    if borrowed {
      let larger = generated_bounded_sequence_capacity(selected, limits, {
        ..measure,
        max_nodes: 2830000,
        max_bytes: 10000000,
      }).unwrap()
      assert_eq(bounded.execution_bytes, larger.execution_bytes)
      assert_true(bounded.execution_bytes < full.execution_bytes)
    } else {
      assert_eq(bounded.retained_bytes, full.retained_bytes)
      assert_eq(bounded.execution_bytes, full.execution_bytes)
    }
  }
  let filtered = number_group_capacity_owner(
    false,
    "{\"fn\":\"sum\",\"field\":\"n\"}",
    additional=",\"rows\":{\"fn\":\"count\",\"filter\":\"n > 0\"}",
  )
  assert_false(bounded_number_group_borrows_input(row_kernel(filtered, 1)))
}

///|
test "COUNT borrows required int64 cells even when the field is unused or null" {
  for by in ["[]", "[\"id\"]"] {
    let owner = bound_pipeline(
      "[{\"values\":{\"schema\":{\"id\":{\"type\":\"int64\",\"nullable\":true}}," +
      "\"rows\":[{\"id\":\"9007199254740993\"},{\"id\":null}]},\"as\":\"seed\"}," +
      "{\"group\":{\"by\":" +
      by +
      ",\"aggregates\":{\"n\":{\"fn\":\"count\"}}}}]",
    )
    let kernel = row_kernel(owner, 1)
    assert_true(bounded_number_group_borrows_input(kernel))
  }
}

///|
test "Decimal grouping prices coefficients and INT64 expressions use receiving rows" {
  let owner = bound_pipeline(
    (
      #|[{"values":{"schema":{"amount":{"type":"decimal","precision":18,"scale":2,"nullable":false},"id":{"type":"int64","nullable":false}},"rows":[{"amount":"1.25","id":"1"},{"amount":"-0.25","id":"2"}]},"as":"seed"},{"group":{"by":["amount"],"aggregates":{"amount_total":{"fn":"sum","field":"amount"},"integer_total":{"fn":"sum","expr":{"cast":{"value":{"field":"id"},"target":{"type":"int64"}}}}}}}]
    ),
  )
  let kernel = row_kernel(owner, 1)
  let limits = string_group_constructor_limits()
  let one_output = { ..limits, rows: { ..limits.rows, max_rows: 1, }, }
  let result = execution_capacity_inventory_bytes([
    { unit: ValueNodeSlots, count: 2L, copies: 1, },
    { unit: DecodedTextBytes, count: 39L, copies: 1, },
  ]).unwrap()
  let contributor = execution_capacity_inventory_bytes([
    { unit: ValueNodeSlots, count: 1L, copies: 1, },
  ]).unwrap()
  assert_eq(
    bounded_group_staged_capacity(kernel, one_output, Some(0)),
    Some(result),
  )
  assert_eq(
    bounded_group_staged_capacity(kernel, one_output, Some(2)),
    Some(result + 2L * contributor),
  )
  assert_eq(
    bounded_group_staged_capacity(
      kernel,
      {
        ..one_output,
        rows: {
          ..one_output.rows,
          operation_entries: aggregate_contributor_slots,
        },
      },
      Some(2),
    ),
    Some(result + contributor),
  )
}

///|
test "GROUP retains constructed INT64 extrema after releasing the contributors" {
  let owner = bound_pipeline(
    (
      #|[{"values":{"schema":{"amount":{"type":"int64","nullable":false}},"rows":[{"amount":"1"},{"amount":"2"}]},"as":"seed"},{"group":{"by":[],"aggregates":{"least":{"fn":"min","expr":{"cast":{"value":{"field":"amount"},"target":{"type":"int64"}}}},"most":{"fn":"max","expr":{"cast":{"value":{"field":"amount"},"target":{"type":"int64"}}}},"borrowed":{"fn":"max","field":"amount"}}}}]
    ),
  )
  let kernel = row_kernel(owner, 1)
  assert_eq(
    bounded_group_staged_capacity(
      kernel,
      string_group_constructor_limits(),
      Some(2),
    ),
    execution_capacity_inventory_bytes([
      // Two live contributors at the evaluation peak and two finished values.
      { unit: ValueNodeSlots, count: 4L, copies: 1, },
    ]),
  )
}
