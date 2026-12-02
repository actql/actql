///|
test "checked group count runs through generated sequence without expression contexts" {
  let sequence = prepared_sequence(
    bound_pipeline(
      "[{\"values\":{\"schema\":{\"k\":{\"type\":\"number\",\"nullable\":true},\"v\":{\"type\":\"string\",\"nullable\":true}},\"rows\":[{\"k\":2,\"v\":null},{\"k\":null,\"v\":{\"literal\":\"x\"}},{\"k\":1,\"v\":null},{\"k\":2,\"v\":{\"literal\":\"x\"}},{\"k\":null,\"v\":null}]},\"as\":\"seed\"},{\"group\":{\"by\":[\"k\",\"k\"],\"aggregates\":{\"rows\":{\"fn\":\"count\"},\"present\":{\"fn\":\"count\",\"field\":\"v\"}}}}]",
    ),
  )
  let generated = prepare_generated_sequence(
    registered_relation_contracts(),
    sequence,
    [],
    ["group_1"],
    100000,
    10000,
  ).unwrap()
  let result = execute_generated_sequence(generated, [], {
    rows: run_limits(),
    max_work: 100000,
    max_frames: 100,
  }).unwrap()
  let table = test_row_output(completed_output(result, Step(1)).unwrap())
  assert_eq(table.names, ["k", "present", "rows"])
  assert_eq(table.rows.length(), 3)
  assert_true(table.rows[0][0] is Null)
  assert_true(table.rows[0][1] is Number(1))
  assert_true(table.rows[0][2] is Number(2))
  assert_true(table.rows[1][0] is Number(1))
  assert_true(table.rows[1][1] is Number(0))
  assert_true(table.rows[1][2] is Number(1))
  assert_true(table.rows[2][0] is Number(2))
  assert_true(table.rows[2][1] is Number(1))
  assert_true(table.rows[2][2] is Number(2))
}

///|
test "empty global count publishes zero and feeds an independently completed consumer" {
  let owner = bound_pipeline(
    "[{\"values\":{\"schema\":{\"k\":{\"type\":\"number\",\"nullable\":false}},\"rows\":[]},\"as\":\"seed\"},{\"group\":{\"by\":[],\"aggregates\":{\"a\":{\"fn\":\"count\"}}}}]",
  )
  let sequence = prepared_sequence(owner)
  let generated = prepare_generated_sequence(
    registered_relation_contracts(),
    sequence,
    [],
    ["group_1"],
    100000,
    10000,
  ).unwrap()
  let result = execute_generated_sequence(generated, [], {
    rows: run_limits(),
    max_work: 100000,
    max_frames: 100,
  }).unwrap()
  let output = completed_output(result, Step(1)).unwrap()
  let table = test_row_output(output)
  assert_eq(table.names, ["a"])
  assert_eq(table.rows.length(), 1)
  assert_true(table.rows[0][0] is Number(0))
  let receiver = producer_consumer(owner, Step(1))
  let live = Ref(true)
  let binding = bind_live_completed_input(receiver, 0, owner, output, fn() {
    live.val
  }).unwrap()
  let downstream = prepare_generated_sequence(
    registered_relation_contracts(),
    prepared_sequence(receiver),
    [],
    ["select_0"],
    100000,
    10000,
  ).unwrap()
  let completed = execute_generated_sequence(
    downstream,
    [],
    { rows: run_limits(), max_work: 100000, max_frames: 100, },
    produced=[binding],
  ).unwrap()
  live.val = false
  assert_true(
    test_row_output(completed_output(completed, Step(0)).unwrap()).rows[0][0]
    is Number(0),
  )
  assert_true(
    execute_generated_sequence(
      downstream,
      [],
      { rows: run_limits(), max_work: 100000, max_frames: 100, },
      produced=[binding],
    )
    is Err(_),
  )
  // Zero input rows do not waive the independently enforced output limit.
  assert_true(
    execute_generated_sequence(generated, [], {
      rows: { ..run_limits(), max_rows: 0, },
      max_work: 100000,
      max_frames: 100,
    })
    is Err(Rows(1, RowLimit)),
  )
}

///|
test "group count enforces its cumulative result ceiling" {
  let owner = bound_pipeline(
    "[{\"values\":{\"schema\":{\"k\":{\"type\":\"number\",\"nullable\":false}},\"rows\":[{\"k\":1},{\"k\":2}]},\"as\":\"seed\"},{\"group\":{\"by\":[\"k\"],\"aggregates\":{\"n\":{\"fn\":\"count\"}}}}]",
  )
  assert_true(
    evaluate_rows(
      row_kernel(owner, 1),
      row_capture(owner),
      1,
      { remaining: 100000, max_frames: 100, },
      row_output(),
    )
    is Err(RowLimit),
  )
}

///|
test "complete direct aggregates preserve group order and exact values" {
  let owner = bound_pipeline(
    (
      #|[{"values":{"schema":{"k":{"type":"number","nullable":true},"flag":{"type":"boolean","nullable":true},"amount":{"type":"decimal","precision":4,"scale":2,"nullable":true},"label":{"type":"string","nullable":true}},"rows":[{"k":2,"flag":true,"amount":"1.25","label":{"literal":"b"}},{"k":null,"flag":true,"amount":"-0.25","label":{"literal":"a"}},{"k":1,"flag":null,"amount":null,"label":null},{"k":2,"flag":false,"amount":"2.00","label":{"literal":"a"}},{"k":null,"flag":false,"amount":"0.50","label":{"literal":"c"}}]},"as":"seed"},{"group":{"by":["k"],"aggregates":{"distinct_labels":{"fn":"count","field":"label","distinct":true},"hits":{"fn":"count_if","field":"flag"},"highest":{"fn":"max","field":"label"},"lowest":{"fn":"min","field":"label"},"total":{"fn":"sum","field":"amount"}}}}]
    ),
  )
  let sequence = prepared_sequence(owner)
  let group = @lower.kernel_group(row_kernel(owner, 1)).unwrap()
  assert_true(group_execution_supported(group))
  let generated = prepare_generated_sequence(
    registered_relation_contracts(),
    sequence,
    [],
    ["group_1"],
    100000,
    10000,
  ).unwrap()
  let completed = execute_generated_sequence(generated, [], {
    rows: run_limits(),
    max_work: 100000,
    max_frames: 100,
  }).unwrap()
  let table = test_row_output(completed_output(completed, Step(1)).unwrap())
  assert_eq(table.names, [
    "distinct_labels", "highest", "hits", "k", "lowest", "total",
  ])
  assert_eq(table.rows.length(), 3)
  assert_true(table.rows[0][0] is Number(2))
  assert_true(table.rows[0][1] is Text("c"))
  assert_true(table.rows[0][2] is Number(1))
  assert_true(table.rows[0][3] is Null)
  assert_true(table.rows[0][4] is Text("a"))
  guard table.rows[0][5] is Captured(@admitted.Decimal(null_total)) else {
    fail("decimal total expected")
  }
  assert_eq(
    (null_total.coefficient, null_total.precision, null_total.scale),
    ("25", 38, 2),
  )
  assert_true(table.rows[1][0] is Number(0))
  assert_true(table.rows[1][1] is Null)
  assert_true(table.rows[1][2] is Number(0))
  assert_true(table.rows[1][3] is Number(1))
  assert_true(table.rows[1][4] is Null)
  assert_true(table.rows[1][5] is Null)
  assert_true(table.rows[2][0] is Number(2))
  assert_true(table.rows[2][1] is Text("b"))
  assert_true(table.rows[2][2] is Number(1))
  assert_true(table.rows[2][3] is Number(2))
  assert_true(table.rows[2][4] is Text("a"))
  guard table.rows[2][5] is Captured(@admitted.Decimal(two_total)) else {
    fail("decimal total expected")
  }
  assert_eq(
    (two_total.coefficient, two_total.precision, two_total.scale),
    ("325", 38, 2),
  )
}

///|
test "empty direct aggregates retain the global group laws" {
  let owner = bound_pipeline(
    (
      #|[{"values":{"schema":{"flag":{"type":"boolean","nullable":true},"amount":{"type":"decimal","precision":4,"scale":2,"nullable":true},"label":{"type":"string","nullable":true}},"rows":[]},"as":"seed"},{"group":{"by":[],"aggregates":{"hits":{"fn":"count_if","field":"flag"},"highest":{"fn":"max","field":"label"},"lowest":{"fn":"min","field":"label"},"total":{"fn":"sum","field":"amount"}}}}]
    ),
  )
  let generated = prepare_generated_sequence(
    registered_relation_contracts(),
    prepared_sequence(owner),
    [],
    ["group_1"],
    100000,
    10000,
  ).unwrap()
  let completed = execute_generated_sequence(generated, [], {
    rows: run_limits(),
    max_work: 100000,
    max_frames: 100,
  }).unwrap()
  let table = test_row_output(completed_output(completed, Step(1)).unwrap())
  assert_eq(table.names, ["highest", "hits", "lowest", "total"])
  assert_eq(table.rows.length(), 1)
  assert_true(table.rows[0][0] is Null)
  assert_true(table.rows[0][1] is Number(0))
  assert_true(table.rows[0][2] is Null)
  assert_true(table.rows[0][3] is Null)
}

///|
test "ordered first and last exclude null and keep independent orders" {
  let owner = bound_pipeline(
    (
      #|[{"values":{"schema":{"k":{"type":"number","nullable":false},"id":{"type":"number","nullable":false},"payload":{"type":"object","nullable":true,"fields":{"tag":{"type":"string","nullable":false}}}},"rows":[{"k":1,"id":1,"payload":null},{"k":1,"id":2,"payload":{"tag":"low"}},{"k":1,"id":3,"payload":{"tag":"high"}},{"k":2,"id":1,"payload":null}]} ,"as":"seed"},{"group":{"by":["k"],"aggregates":{"first_asc":{"fn":"first","field":"payload","order_by":[{"field":"id","dir":"asc","nulls":"last"}]},"first_desc":{"fn":"first","field":"payload","order_by":[{"field":"id","dir":"desc","nulls":"first"}]},"last_asc":{"fn":"last","field":"payload","order_by":[{"field":"id","dir":"asc","nulls":"last"}]},"last_desc":{"fn":"last","field":"payload","order_by":[{"field":"id","dir":"desc","nulls":"first"}]}}}}]
    ),
  )
  let generated = prepare_generated_sequence(
    registered_relation_contracts(),
    prepared_sequence(owner),
    [],
    ["group_1"],
    100000,
    10000,
  ).unwrap()
  let completed = execute_generated_sequence(generated, [], {
    rows: run_limits(),
    max_work: 100000,
    max_frames: 100,
  }).unwrap()
  let table = test_row_output(completed_output(completed, Step(1)).unwrap())
  assert_eq(table.names, [
    "first_asc", "first_desc", "k", "last_asc", "last_desc",
  ])
  assert_eq(table.rows.length(), 2)
  assert_true(table.rows[0][0] is Captured(@admitted.Object(_)))
  assert_true(table.rows[0][1] is Captured(@admitted.Object(_)))
  assert_true(table.rows[0][3] is Captured(@admitted.Object(_)))
  assert_true(table.rows[0][4] is Captured(@admitted.Object(_)))
  let labels = table.rows[0].map(value => {
    match value {
      Captured(@admitted.Object(fields)) => {
        guard @admitted.element_at(fields, 0) is Some(("tag", Text(label))) else {
          fail("ordered object expected")
        }
        label
      }
      Number(_) => "key"
      _ => fail("unexpected ordered result")
    }
  })
  assert_eq(labels, ["low", "high", "key", "high", "low"])
  assert_true(table.rows[1][0] is Null)
  assert_true(table.rows[1][1] is Null)
  assert_true(table.rows[1][2] is Number(2))
  assert_true(table.rows[1][3] is Null)
  assert_true(table.rows[1][4] is Null)
}

///|
test "direct decimal sum checks only its final public precision" {
  let maximum = "999999999999999999999999999999999999.99"
  let owner = bound_pipeline(
    "[{\"values\":{\"schema\":{\"amount\":{\"type\":\"decimal\",\"precision\":38,\"scale\":2,\"nullable\":false}},\"rows\":[{\"amount\":\"" +
    maximum +
    "\"},{\"amount\":\"0.01\"},{\"amount\":\"-0.01\"}]},\"as\":\"seed\"},{\"group\":{\"by\":[],\"aggregates\":{\"total\":{\"fn\":\"sum\",\"field\":\"amount\"}}}}]",
  )
  let generated = prepare_generated_sequence(
    registered_relation_contracts(),
    prepared_sequence(owner),
    [],
    ["group_1"],
    100000,
    10000,
  ).unwrap()
  let limits = { rows: run_limits(), max_work: 100000, max_frames: 100, }
  let completed = execute_generated_sequence(generated, [], limits).unwrap()
  let table = test_row_output(completed_output(completed, Step(1)).unwrap())
  guard table.rows[0][0] is Captured(@admitted.Decimal(total)) else {
    fail("decimal total expected")
  }
  assert_eq(total.coefficient, "99999999999999999999999999999999999999")
  let overflow = bound_pipeline(
    "[{\"values\":{\"schema\":{\"amount\":{\"type\":\"decimal\",\"precision\":38,\"scale\":2,\"nullable\":false}},\"rows\":[{\"amount\":\"" +
    maximum +
    "\"},{\"amount\":\"0.01\"}]},\"as\":\"seed\"},{\"group\":{\"by\":[],\"aggregates\":{\"total\":{\"fn\":\"sum\",\"field\":\"amount\"}}}}]",
  )
  let overflow_generated = prepare_generated_sequence(
    registered_relation_contracts(),
    prepared_sequence(overflow),
    [],
    ["group_1"],
    100000,
    10000,
  ).unwrap()
  assert_true(
    execute_generated_sequence(overflow_generated, [], limits)
    is Err(Rows(1, Aggregation(ArithmeticFailure))),
  )
}

///|
test "direct group capability separates numeric observations from expressions" {
  for
    aggregate in [
      "{\"n\":{\"fn\":\"sum\",\"field\":\"amount\"}}", "{\"n\":{\"fn\":\"avg\",\"field\":\"amount\"}}",
    ] {
    let owner = bound_pipeline(
      "[{\"values\":{\"schema\":{\"amount\":{\"type\":\"number\",\"nullable\":true},\"flag\":{\"type\":\"boolean\",\"nullable\":true}},\"rows\":[]},\"as\":\"seed\"},{\"group\":{\"by\":[],\"aggregates\":" +
      aggregate +
      "}}]",
    )
    let group = @lower.kernel_group(row_kernel(owner, 1)).unwrap()
    assert_false(group_execution_supported(group))
  }
  for
    aggregate in [
      "{\"n\":{\"fn\":\"count\",\"filter\":\"flag\"}}", "{\"n\":{\"fn\":\"max\",\"expr\":\"amount\"}}",
    ] {
    let owner = bound_pipeline(
      "[{\"values\":{\"schema\":{\"amount\":{\"type\":\"number\",\"nullable\":true},\"flag\":{\"type\":\"boolean\",\"nullable\":true}},\"rows\":[]},\"as\":\"seed\"},{\"group\":{\"by\":[],\"aggregates\":" +
      aggregate +
      "}}]",
    )
    let group = @lower.kernel_group(row_kernel(owner, 1)).unwrap()
    assert_true(group_execution_supported(group))
  }
}

///|
test "selected numeric reductions execute every group occurrence exactly once" {
  let owner = bound_pipeline(
    "[{\"values\":{\"schema\":{\"k\":{\"type\":\"number\",\"nullable\":true},\"n\":{\"type\":\"number\",\"nullable\":true}},\"rows\":[{\"k\":1,\"n\":10000000000000000},{\"k\":1,\"n\":1},{\"k\":1,\"n\":-10000000000000000},{\"k\":null,\"n\":null}]},\"as\":\"seed\"},{\"group\":{\"by\":[\"k\"],\"aggregates\":{\"mean\":{\"fn\":\"avg\",\"field\":\"n\"},\"total\":{\"fn\":\"sum\",\"field\":\"n\"}}}}]",
  )
  let generated = prepare_generated_sequence(
    registered_relation_contracts(),
    prepared_sequence(owner),
    [],
    ["group_1"],
    100000,
    10000,
  ).unwrap()
  assert_true(
    execute_generated_sequence(generated, [], {
      rows: run_limits(),
      max_work: 100000,
      max_frames: 100,
    })
    is Err(_),
  )
  let profile = @numeric.builtin_profile()
  let reduction = @numeric.select(
    profile,
    @numeric.member_cid_at(profile, 0).unwrap(),
  ).unwrap()
  let calls : Array[String] = []
  let valid = Ref(true)
  let numeric = numeric_aggregate_execution((
    step,
    name,
    occurrence,
    contributors,
    expected_count,
    max_work,
  ) => {
    if step != 1 ||
      (name != "mean" && name != "total") ||
      (occurrence != 0 && occurrence != 1) {
      valid.val = false
    }
    calls.push(name + ":" + occurrence.to_string())
    Some(
      @numeric.execute(
        reduction,
        if name == "mean" {
          @numeric.Average
        } else {
          @numeric.Sum
        },
        contributors,
        expected_count,
        max_work,
      ),
    )
  })
  let completed = execute_generated_sequence(
    bind_generated_numeric_execution(generated, numeric),
    [],
    { rows: run_limits(), max_work: 100000, max_frames: 100, },
  ).unwrap()
  let table = test_row_output(completed_output(completed, Step(1)).unwrap())
  assert_eq(table.names, ["k", "mean", "total"])
  assert_eq(table.rows.length(), 2)
  assert_true(table.rows[0][0] is Null)
  assert_true(table.rows[0][1] is Null)
  assert_true(table.rows[0][2] is Null)
  assert_true(table.rows[1][0] is Number(1.0))
  assert_true(table.rows[1][1] is Number(0.0))
  assert_true(table.rows[1][2] is Number(0.0))
  assert_true(valid.val)
  assert_eq(calls, ["mean:0", "total:0", "mean:1", "total:1"])
}

///|
fn numeric_group_workspace_attempt(
  limit : Int32,
) -> (Result[Table, RowIssue], Int32) {
  let owner = bound_pipeline(
    "[{\"values\":{\"schema\":{\"k\":{\"type\":\"number\"," +
    "\"nullable\":false},\"n\":{\"type\":\"number\"," +
    "\"nullable\":true}},\"rows\":[{\"k\":1,\"n\":1}," +
    "{\"k\":1,\"n\":2},{\"k\":2,\"n\":3}]},\"as\":\"seed\"}," +
    "{\"group\":{\"by\":[\"k\"],\"aggregates\":{" +
    "\"mean\":{\"fn\":\"avg\",\"field\":\"n\"}," +
    "\"total\":{\"fn\":\"sum\",\"field\":\"n\"}}}}]",
  )
  let profile = @numeric.builtin_profile()
  let reduction = @numeric.select(
    profile,
    @numeric.member_cid_at(profile, 0).unwrap(),
  ).unwrap()
  let numeric = numeric_aggregate_execution((
    _step,
    name,
    _occurrence,
    contributors,
    expected_count,
    max_work,
  ) => {
    Some(
      @numeric.execute(
        reduction,
        if name == "mean" {
          @numeric.Average
        } else {
          @numeric.Sum
        },
        contributors,
        expected_count,
        max_work,
      ),
    )
  })
  let workspace = { ..row_workspace(limit), live: 0, peak: 0, }
  let result = evaluate_rows_with_workspace(
    row_kernel(owner, 1),
    row_capture(owner),
    3,
    { remaining: 100000, max_frames: 100, },
    row_output(),
    workspace,
    numeric=Some(numeric),
  )
  (result, workspace.peak)
}

///|
test "numeric group temporary arrays respect the exact workspace boundary" {
  let (baseline, peak) = numeric_group_workspace_attempt(10000)
  assert_true(baseline is Ok(_))
  let (exact, exact_peak) = numeric_group_workspace_attempt(peak)
  assert_true(exact is Ok(_))
  assert_eq(exact_peak, peak)
  let (short, short_peak) = numeric_group_workspace_attempt(peak - 1)
  assert_true(short is Err(RowLimit))
  assert_true(short_peak <= peak - 1)
}

///|
test "aggregate filters gate expression demand before ordered distinct folds" {
  let owner = bound_pipeline(
    "[{\"values\":{\"schema\":{\"id\":{\"type\":\"number\",\"nullable\":false}},\"rows\":[{\"id\":0},{\"id\":1},{\"id\":2},{\"id\":2}]},\"as\":\"seed\"},{\"group\":{\"by\":[],\"aggregates\":{\"items\":{\"fn\":\"array_agg\",\"expr\":\"10 / id\",\"filter\":\"id > 0\",\"distinct\":true,\"order_by\":[{\"id\":\"desc\"}],\"max_items\":4}}}}]",
  )
  let sequence = prepared_sequence(owner)
  let generated = prepare_generated_sequence(
    registered_relation_contracts(),
    sequence,
    [sequence_fragment_context(sequence, 1, 4L)],
    ["group_1"],
    100000,
    10000,
  ).unwrap()
  let constrained = constrain_generated_aggregate_output(
    generated,
    1,
    "items",
    ArrayItems,
    2L,
  ).unwrap()
  let completed = execute_generated_sequence(constrained, [], {
    rows: run_limits(),
    max_work: 100000,
    max_frames: 100,
  }).unwrap()
  let table = test_row_output(completed_output(completed, Step(1)).unwrap())
  assert_eq(table.names, ["items"])
  guard table.rows[0][0] is Captured(@admitted.Array(items)) else {
    fail("array aggregate expected")
  }
  assert_eq(@admitted.element_count(items), 2)
  assert_true(@admitted.element_at(items, 0) is Some(@admitted.Number(5.0)))
  assert_true(@admitted.element_at(items, 1) is Some(@admitted.Number(10.0)))
}

///|
test "direct group accepts exact shared work and rejects one-short execution" {
  let owner = bound_pipeline(
    (
      #|[{"values":{"schema":{"id":{"type":"number","nullable":false},"k":{"type":"number","nullable":true},"amount":{"type":"decimal","precision":4,"scale":2,"nullable":true},"label":{"type":"string","nullable":true}},"rows":[{"id":1,"k":1,"amount":"1.25","label":{"literal":"a"}},{"id":2,"k":1,"amount":"2.00","label":{"literal":"b"}}]},"as":"seed"},{"group":{"by":["k"],"aggregates":{"first":{"fn":"first","field":"label","order_by":[{"id":"asc"}]},"labels":{"fn":"count","field":"label","distinct":true},"total":{"fn":"sum","field":"amount"}}}}]
    ),
  )
  let sequence = prepared_sequence(owner)
  let contracts = registered_relation_contracts()
  let generated = prepare_generated_sequence(
    contracts,
    sequence,
    [],
    ["group_1"],
    100000,
    10000,
  ).unwrap()
  let control = { remaining: 100000, max_frames: 100, }
  assert_true(
    evaluate_sequence_components(
      contracts,
      sequence,
      [],
      ["group_1"],
      run_limits(),
      control,
      fragments=Some([]),
    )
    is Ok(_),
  )
  // Fixed expectation for this authored input and operation, not a budget
  // obtained from the implementation under test.
  let used = 354
  assert_eq(control.remaining, 100000 - used)
  let exact : SequenceExecutionLimits = {
    rows: run_limits(),
    max_work: used,
    max_frames: 100,
  }
  let completed = execute_generated_sequence(generated, [], exact).unwrap()
  let table = test_row_output(completed_output(completed, Step(1)).unwrap())
  assert_eq(table.names, ["first", "k", "labels", "total"])
  assert_eq(table.rows.length(), 1)
  assert_true(table.rows[0][0] is Text("a"))
  assert_true(table.rows[0][2] is Number(2))
  assert_true(
    execute_generated_sequence(generated, [], { ..exact, max_work: used - 1, })
    is Err(_),
  )
  assert_true(execute_generated_sequence(generated, [], exact) is Ok(_))
}

///|
fn direct_group_scale_sample(count : Int32) -> (Int32, Int32) raise {
  let owner = bound_pipeline(
    (
      #|[{"values":{"schema":{"id":{"type":"number","nullable":false},"k":{"type":"number","nullable":false},"label":{"type":"string","nullable":false}},"rows":[{"id":0,"k":0,"label":{"literal":"v0"}}]},"as":"seed"},{"group":{"by":["k"],"aggregates":{"first":{"fn":"first","field":"label","order_by":[{"id":"asc"}]},"last":{"fn":"last","field":"label","order_by":[{"id":"asc"}]},"labels":{"fn":"count","field":"label","distinct":true},"lowest":{"fn":"min","field":"label"},"highest":{"fn":"max","field":"label"}}}}]
    ),
  )
  let template = row_capture(owner)
  let input = {
    ..template,
    rows: Array::makei(count, index => {
      [
        Number(index.to_double()),
        Number((index % 64).to_double()),
        Text("v" + (index % 32).to_string()),
      ]
    }),
  }
  let maximum = 100000000
  let control = { remaining: maximum, max_frames: 100, }
  let workspace = { ..row_workspace(count * 12 + 1000), live: 0, peak: 0, }
  let output = value_budget({
    max_nodes: maximum,
    max_text_bytes: maximum,
    max_depth: 10,
    max_work: maximum,
  }).unwrap()
  let table = evaluate_rows_with_workspace(
    row_kernel(owner, 1),
    input,
    count,
    control,
    output,
    workspace,
  ).unwrap()
  assert_eq(table.rows.length(), Int32::min(count, 64))
  (maximum - control.remaining, workspace.peak)
}

///|
test "direct group stays within indexed aggregation scaling floors" {
  for count in [128, 1024, 8192] {
    let (work, peak) = direct_group_scale_sample(count)
    let mut levels = 0
    let mut width = 1
    while width < count {
      width *= 2
      levels += 1
    }
    assert_true(work < count * (levels * 20 + 250))
    assert_true(peak < count * 12 + 1000)
  }
}

///|
test "Boolean logical aggregate folds ignore NULL and keep typed empty results" {
  for
    (rows, expected_and, expected_or) in [
      ("[{\"flag\":true},{\"flag\":null}]", Boolean(true), Boolean(true)),
      ("[{\"flag\":false},{\"flag\":null}]", Boolean(false), Boolean(false)),
      ("[{\"flag\":false},{\"flag\":true}]", Boolean(false), Boolean(true)),
      ("[{\"flag\":null}]", Null, Null),
      ("[]", Null, Null),
    ] {
    let owner = bound_pipeline(
      "[{\"values\":{\"schema\":{\"flag\":{\"type\":\"boolean\",\"nullable\":true}},\"rows\":" +
      rows +
      "},\"as\":\"seed\"},{\"group\":{\"by\":[],\"aggregates\":{\"all_true\":{\"fn\":\"min\",\"expr\":{\"and\":[{\"field\":\"flag\"}]}},\"any_true\":{\"fn\":\"max\",\"expr\":{\"or\":[{\"field\":\"flag\"}]}}}}}]",
    )
    let sequence = prepared_sequence(owner)
    let generated = prepare_generated_sequence(
      registered_relation_contracts(),
      sequence,
      [sequence_fragment_context(sequence, 1, 2L)],
      ["group_1"],
      100000,
      10000,
    ).unwrap()
    let completed = execute_generated_sequence(generated, [], {
      rows: run_limits(),
      max_work: 100000,
      max_frames: 100,
    }).unwrap()
    let table = test_row_output(completed_output(completed, Step(1)).unwrap())
    assert_eq(table.names, ["all_true", "any_true"])
    assert_eq(table.rows.length(), 1)
    assert_eq(
      object_result_wire(table.rows[0][0]),
      object_result_wire(expected_and),
    )
    assert_eq(
      object_result_wire(table.rows[0][1]),
      object_result_wire(expected_or),
    )
  }
}

///|
test "ANY_VALUE selects an original non-null value and preserves empty and filtered groups" {
  for
    (rows, expected) in [
      ("[{\"v\":null},{\"v\":11},{\"v\":17}]", Number(11)),
      ("[{\"v\":null}]", Null),
      ("[]", Null),
    ] {
    let owner = bound_pipeline(
      "[{\"values\":{\"schema\":{\"v\":{\"type\":\"number\",\"nullable\":true}},\"rows\":" +
      rows +
      "},\"as\":\"seed\"},{\"group\":{\"by\":[],\"aggregates\":{\"excluded\":{\"fn\":\"any_value\",\"field\":\"v\",\"filter\":{\"literal\":false}},\"selected\":{\"fn\":\"any_value\",\"field\":\"v\"}}}}]",
    )
    let sequence = prepared_sequence(owner)
    let generated = prepare_generated_sequence(
      registered_relation_contracts(),
      sequence,
      [sequence_fragment_context(sequence, 1, 3L)],
      ["group_1"],
      100000,
      10000,
    ).unwrap()
    let completed = execute_generated_sequence(generated, [], {
      rows: run_limits(),
      max_work: 100000,
      max_frames: 100,
    }).unwrap()
    let table = test_row_output(completed_output(completed, Step(1)).unwrap())
    assert_eq(table.names, ["excluded", "selected"])
    assert_eq(table.rows.length(), 1)
    assert_true(table.rows[0][0] is Null)
    assert_eq(
      object_result_wire(table.rows[0][1]),
      object_result_wire(expected),
    )
  }
}
