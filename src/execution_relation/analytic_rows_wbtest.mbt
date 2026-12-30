///|
fn analytic_execution_owner(body : String) -> @lower.BoundPrepared {
  let schema = @schema.from_fields(
    [
      (
        @schema.Unqualified("group"),
        @contract.primitive(StringType, nullable=true),
      ),
      (
        @schema.Unqualified("id"),
        @contract.primitive(NumberType, nullable=false),
      ),
      (
        @schema.Unqualified("amount"),
        @contract.primitive(NumberType, nullable=true),
      ),
    ],
    max_fields=3,
    max_name_bytes=13,
  ).unwrap()
  let carrier = @carrier.relation(@carrier.typed_rows(schema))
  let key = @evidence.declare_primary_key(input_cursor("[\"id\"]"), carrier, {
    max_fields: 1,
    max_name_bytes: 2,
  }).unwrap()
  let checked = @pipeline.check_with_evidence(
    input_cursor("[{" + body + "}]"),
    [("rows", @pipeline.KeyedInput(key))],
    None,
    Some(input_cursor("\"rows\"")),
    {
      max_steps: 10,
      max_work: 10000,
      max_text_bytes: 10000,
      max_nodes: 1000,
      max_tokens: 1000,
      max_depth: 100,
    },
  ).unwrap()
  @lower.bind_parameters(
    @lower.prepare(checked, {
      max_nodes: 100,
      max_references: 100,
      max_work: 1000,
      max_identifier_bytes: 1000,
    }).unwrap(),
    None,
    max_parameters=0,
    max_name_bytes=64,
  ).unwrap()
}

///|
fn analytic_execution_rows() -> Array[@decode.Cursor] {
  [
    input_cursor("{\"group\":\"a\",\"id\":3,\"amount\":30}"),
    input_cursor("{\"group\":null,\"id\":2,\"amount\":20}"),
    input_cursor("{\"group\":\"a\",\"id\":1,\"amount\":10}"),
    input_cursor("{\"group\":null,\"id\":4,\"amount\":null}"),
    input_cursor("{\"group\":\"a\",\"id\":5,\"amount\":30}"),
  ]
}

///|
fn analytic_execution_input(owner : @lower.BoundPrepared) -> Table {
  let rows = analytic_execution_rows()
  table_from_capture(
    capture_input(
      owner,
      0,
      rows,
      max_rows=rows.length(),
      run_limits().input_values,
    ).unwrap(),
  )
}

///|
fn analytic_wire_bytes(value : String) -> Int64 {
  @scalar.admit_utf8_length64(value, 100000L).unwrap()
}

///|
fn analytic_test_envelope(
  input_wire_bytes : Int64,
  output_wire_bytes : Int64,
  partition_wire_bytes : Int64,
  frame_memberships : Int64,
  output_rows : Int64,
) -> SelectedAnalyticEnvelope {
  {
    step: 0,
    input_wire_bytes,
    output_wire_bytes,
    partition_wire_bytes,
    frame_memberships,
    output_rows: Some(output_rows),
  }
}

///|
test "analytic envelope enforces exact typed wire scopes" {
  let owner = analytic_execution_owner(
    "\"analytic\":{\"partition_by\":[\"group\"]," +
    "\"order_by\":[{\"id\":\"asc\"}],\"functions\":{" +
    "\"position\":{\"fn\":\"row_number\"}}}",
  )
  let input = "[{\"amount\":30,\"group\":\"a\",\"id\":3}," +
    "{\"amount\":20,\"group\":null,\"id\":2}," +
    "{\"amount\":10,\"group\":\"a\",\"id\":1}," +
    "{\"amount\":null,\"group\":null,\"id\":4}," +
    "{\"amount\":30,\"group\":\"a\",\"id\":5}]"
  let output = "[{\"amount\":30,\"group\":\"a\",\"id\":3,\"position\":2}," +
    "{\"amount\":20,\"group\":null,\"id\":2,\"position\":1}," +
    "{\"amount\":10,\"group\":\"a\",\"id\":1,\"position\":1}," +
    "{\"amount\":null,\"group\":null,\"id\":4,\"position\":2}," +
    "{\"amount\":30,\"group\":\"a\",\"id\":5,\"position\":3}]"
  let null_partition = "[{\"amount\":20,\"group\":null,\"id\":2}," +
    "{\"amount\":null,\"group\":null,\"id\":4}]"
  let text_partition = "[{\"amount\":10,\"group\":\"a\",\"id\":1}," +
    "{\"amount\":30,\"group\":\"a\",\"id\":3}," +
    "{\"amount\":30,\"group\":\"a\",\"id\":5}]"
  let input_bytes = analytic_wire_bytes(input)
  let output_bytes = analytic_wire_bytes(output)
  let partition_bytes = Int64::max(
    analytic_wire_bytes(null_partition),
    analytic_wire_bytes(text_partition),
  )
  let exact = analytic_test_envelope(
    input_bytes, output_bytes, partition_bytes, 0L, 5L,
  )
  for envelope in [exact, { ..exact, output_rows: None, }] {
    assert_true(
      evaluate_rows(
        row_kernel(owner, 0),
        analytic_execution_input(owner),
        5,
        { remaining: 100000, max_frames: 100, },
        row_output(),
        analytic_envelope=Some(envelope),
      )
      is Ok(_),
    )
  }
  for
    (limited, expected) in [
      ({ ..exact, input_wire_bytes: input_bytes - 1L, }, InputWireBytes),
      ({ ..exact, output_wire_bytes: output_bytes - 1L, }, OutputWireBytes),
      (
        { ..exact, output_rows: None, output_wire_bytes: output_bytes - 1L, },
        OutputWireBytes,
      ),
      (
        { ..exact, partition_wire_bytes: partition_bytes - 1L, },
        PartitionWireBytes,
      ),
      ({ ..exact, output_rows: Some(4L), }, OutputRows),
    ] {
    assert_true(
      evaluate_rows(
        row_kernel(owner, 0),
        analytic_execution_input(owner),
        5,
        { remaining: 100000, max_frames: 100, },
        row_output(),
        analytic_envelope=Some(limited),
      )
      is Err(AnalyticEnvelope(scope)) &&
      scope == expected,
    )
  }
}

///|
test "analytic envelope counts navigation memberships" {
  let owner = analytic_execution_owner(
    "\"analytic\":{\"partition_by\":[\"group\"]," +
    "\"order_by\":[{\"id\":\"asc\"}],\"functions\":{" +
    "\"previous\":{\"fn\":\"lag\",\"expr\":\"amount\"}}}",
  )
  let generous = analytic_test_envelope(10000L, 10000L, 10000L, 3L, 5L)
  assert_true(
    evaluate_rows(
      row_kernel(owner, 0),
      analytic_execution_input(owner),
      5,
      { remaining: 100000, max_frames: 100, },
      row_output(),
      analytic_envelope=Some(generous),
    )
    is Ok(_),
  )
  assert_true(
    evaluate_rows(
      row_kernel(owner, 0),
      analytic_execution_input(owner),
      5,
      { remaining: 100000, max_frames: 100, },
      row_output(),
      analytic_envelope=Some({ ..generous, frame_memberships: 2L, }),
    )
    is Err(AnalyticEnvelope(FrameMemberships)),
  )
}

///|
test "analytic envelope counts every aggregate frame membership" {
  let owner = analytic_execution_owner(
    "\"analytic\":{\"partition_by\":[\"group\"]," +
    "\"order_by\":[{\"id\":\"asc\"}],\"frame\":{" +
    "\"start\":\"unbounded_preceding\",\"end\":\"current_row\"}," +
    "\"functions\":{\"n\":{\"fn\":\"count\"," +
    "\"field\":\"amount\"}}}",
  )
  let generous = analytic_test_envelope(10000L, 10000L, 10000L, 9L, 5L)
  assert_true(
    evaluate_rows(
      row_kernel(owner, 0),
      analytic_execution_input(owner),
      5,
      { remaining: 100000, max_frames: 100, },
      row_output(),
      analytic_envelope=Some(generous),
    )
    is Ok(_),
  )
  assert_true(
    evaluate_rows(
      row_kernel(owner, 0),
      analytic_execution_input(owner),
      5,
      { remaining: 100000, max_frames: 100, },
      row_output(),
      analytic_envelope=Some({ ..generous, frame_memberships: 8L, }),
    )
    is Err(AnalyticEnvelope(FrameMemberships)),
  )
}

///|
test "analytic ranking navigation and frame values retain source order" {
  let owner = analytic_execution_owner(
    "\"analytic\":{\"partition_by\":[\"group\",\"group\"]," +
    "\"order_by\":[{\"field\":\"amount\",\"dir\":\"desc\"," +
    "\"nulls\":\"first\"}],\"frame\":{\"start\":{" +
    "\"preceding\":1},\"end\":{\"following\":1}},\"functions\":{" +
    "\"dense\":{\"fn\":\"dense_rank\"}," +
    "\"first\":{\"fn\":\"first_value\",\"expr\":\"amount\"}," +
    "\"last\":{\"fn\":\"last_value\",\"expr\":\"amount\"}," +
    "\"next\":{\"fn\":\"lead\",\"expr\":\"amount\"}," +
    "\"peer\":{\"fn\":\"rank\"}," +
    "\"position\":{\"fn\":\"row_number\"}," +
    "\"previous\":{\"fn\":\"lag\",\"expr\":\"amount\"}}}",
  )
  let analytic = @lower.kernel_analytic(row_kernel(owner, 0)).unwrap()
  assert_true(analytic_execution_supported(analytic))
  let table = evaluate_rows(
    row_kernel(owner, 0),
    analytic_execution_input(owner),
    5,
    { remaining: 100000, max_frames: 100, },
    row_output(),
  ).unwrap()
  assert_eq(table.names, [
    "amount", "dense", "first", "group", "id", "last", "next", "peer", "position",
    "previous",
  ])
  assert_eq(table.rows.length(), 5)
  // The first source occurrence is first in its partition and peers with id 5.
  assert_true(table.rows[0][4] is Number(3))
  assert_true(table.rows[0][1] is Number(1))
  assert_true(table.rows[0][7] is Number(1))
  assert_true(table.rows[0][8] is Number(1))
  assert_true(table.rows[0][9] is Null)
  assert_true(table.rows[0][6] is Number(30))
  assert_true(table.rows[0][2] is Number(30))
  assert_true(table.rows[0][5] is Number(30))
  // NULL is a peer value and first_value preserves it.
  assert_true(table.rows[3][4] is Number(4))
  assert_true(table.rows[3][8] is Number(1))
  assert_true(table.rows[3][2] is Null)
  assert_true(table.rows[3][5] is Number(20))
  // Output occurrences remain in their original source order.
  assert_true(table.rows[1][4] is Number(2))
  assert_true(table.rows[2][4] is Number(1))
  assert_true(table.rows[4][4] is Number(5))
  assert_true(table.rows[4][8] is Number(2))
  assert_true(table.rows[2][8] is Number(3))
}

///|
test "analytic does not clamp an out of partition frame start" {
  let owner = analytic_execution_owner(
    "\"analytic\":{\"partition_by\":[\"group\"]," +
    "\"order_by\":[{\"id\":\"asc\"}],\"frame\":{\"start\":{" +
    "\"following\":2},\"end\":{\"following\":3}},\"functions\":{" +
    "\"first\":{\"fn\":\"first_value\",\"expr\":\"amount\"}," +
    "\"last\":{\"fn\":\"last_value\",\"expr\":\"amount\"}}}",
  )
  let table = evaluate_rows(
    row_kernel(owner, 0),
    analytic_execution_input(owner),
    5,
    { remaining: 100000, max_frames: 100, },
    row_output(),
  ).unwrap()
  assert_eq(table.names, ["amount", "first", "group", "id", "last"])
  // id 5 is last in group a; following frames are empty, not id 5 again.
  assert_true(table.rows[4][3] is Number(5))
  assert_true(table.rows[4][1] is Null)
  assert_true(table.rows[4][4] is Null)
}

///|
test "analytic navigation evaluates only referenced source rows" {
  let owner = analytic_execution_owner(
    "\"analytic\":{\"partition_by\":[]," +
    "\"order_by\":[{\"id\":\"asc\"}],\"functions\":{" +
    "\"previous\":{\"fn\":\"lag\",\"expr\":\"1 / (5 - id)\"}}}",
  )
  // id 5 is never referenced by lag, so its failing argument is not demanded.
  let table = evaluate_rows(
    row_kernel(owner, 0),
    analytic_execution_input(owner),
    5,
    { remaining: 100000, max_frames: 100, },
    row_output(),
  ).unwrap()
  assert_eq(table.rows.length(), 5)
  assert_true(table.rows[4][3] is Number(1))
}

///|
test "analytic expression failure follows partition source and call order" {
  let owner = analytic_execution_owner(
    "\"analytic\":{\"partition_by\":[\"group\"]," +
    "\"order_by\":[{\"id\":\"asc\"}],\"functions\":{" +
    "\"z\":{\"fn\":\"lag\",\"expr\":\"1 / 0\",\"offset\":0}," +
    "\"a\":{\"fn\":\"lag\",\"expr\":\"1 / 0\",\"offset\":0}}}",
  )
  guard evaluate_rows(
      row_kernel(owner, 0),
      analytic_execution_input(owner),
      5,
      { remaining: 100000, max_frames: 100, },
      row_output(),
    )
    is Err(Evaluation(row, call, _)) else {
    fail("analytic expression failure expected")
  }
  // NULL is the first canonical partition. Source occurrence 1 is its first
  // row, and output name "a" is the first canonical call.
  assert_eq((row, call), (1, 0))
}

///|
test "analytic frame arguments fail in source then call order" {
  let owner = analytic_execution_owner(
    "\"analytic\":{\"partition_by\":[]," +
    "\"order_by\":[{\"id\":\"asc\"}],\"frame\":{" +
    "\"start\":\"unbounded_preceding\"," +
    "\"end\":\"unbounded_following\"},\"functions\":{" +
    "\"a\":{\"fn\":\"min\",\"expr\":\"1 / amount\"}," +
    "\"b\":{\"fn\":\"min\",\"expr\":\"1 / (id - 1)\"}}}",
  )
  let template = analytic_execution_input(owner)
  let input : Table = {
    ..template,
    rows: [
      template.names.map(name => {
        match name {
          "amount" | "id" => Number(1)
          "group" => Text("g")
          _ => abort("unexpected analytic failure field")
        }
      }),
      template.names.map(name => {
        match name {
          "amount" => Number(0)
          "id" => Number(2)
          "group" => Text("g")
          _ => abort("unexpected analytic failure field")
        }
      }),
    ],
  }
  guard evaluate_rows(
      row_kernel(owner, 0),
      input,
      2,
      { remaining: 100000, max_frames: 100, },
      row_output(),
    )
    is Err(Evaluation(row, call, _)) else {
    fail("analytic frame expression failure expected")
  }
  // Source 0 / call b fails before source 1 / call a even though both full
  // frames consume both rows.
  assert_eq((row, call), (0, 1))
}

///|
test "analytic execution has an exact control work boundary" {
  let owner = analytic_execution_owner(
    "\"analytic\":{\"partition_by\":[\"group\"]," +
    "\"order_by\":[{\"id\":\"asc\"}],\"functions\":{" +
    "\"position\":{\"fn\":\"row_number\"}}}",
  )
  let control = { remaining: 100000, max_frames: 100, }
  ignore(
    evaluate_rows(
      row_kernel(owner, 0),
      analytic_execution_input(owner),
      5,
      control,
      row_output(),
    ).unwrap(),
  )
  let used = 100000 - control.remaining
  assert_true(
    evaluate_rows(
      row_kernel(owner, 0),
      analytic_execution_input(owner),
      5,
      { remaining: used, max_frames: 100, },
      row_output(),
    )
    is Ok(_),
  )
  assert_true(
    evaluate_rows(
      row_kernel(owner, 0),
      analytic_execution_input(owner),
      5,
      { remaining: used - 1, max_frames: 100, },
      row_output(),
    )
    is Err(RowLimit),
  )
}

///|
test "empty analytic ranking has an independently bounded resource path" {
  let owner = analytic_execution_owner(
    "\"analytic\":{\"partition_by\":[\"group\"]," +
    "\"order_by\":[{\"id\":\"asc\"}],\"functions\":{" +
    "\"position\":{\"fn\":\"row_number\"}}}",
  )
  let source = analytic_execution_input(owner)
  let input = { ..source, rows: [], }
  let kernel = row_kernel(owner, 0)
  let run = (work_limit, workspace_limit) => {
    let control = { remaining: work_limit, max_frames: 100, }
    let workspace = row_workspace(workspace_limit)
    let result = evaluate_rows_with_workspace(
      kernel,
      input,
      0,
      control,
      value_budget(run_limits().output_values).unwrap(),
      workspace,
    )
    (result, workspace.peak, work_limit - control.remaining)
  }
  // The empty partition still admits the checked partition and sort terms,
  // one row-number call, its output name, and the retained schema shape.
  let expected_work = 56
  let expected_peak = 25
  let (result, peak, used) = run(expected_work, expected_peak)
  assert_true(result is Ok(_))
  assert_eq((peak, used), (expected_peak, expected_work))
  assert_true(run(expected_work - 1, expected_peak).0 is Err(RowLimit))
  assert_true(run(expected_work, expected_peak - 1).0 is Err(RowLimit))
}

///|
test "analytic aggregates requiring numeric observation stay unsupported" {
  let owner = analytic_execution_owner(
    "\"analytic\":{\"partition_by\":[]," +
    "\"order_by\":[{\"id\":\"asc\"}],\"frame\":{\"start\":" +
    "\"unbounded_preceding\",\"end\":\"current_row\"}," +
    "\"functions\":{\"total\":{\"fn\":\"sum\"," +
    "\"field\":\"amount\"}}}",
  )
  let analytic = @lower.kernel_analytic(row_kernel(owner, 0)).unwrap()
  assert_false(analytic_execution_supported(analytic))
  assert_true(analytic_execution_supported_with_numeric(analytic))
}

///|
test "analytic aggregate capability accepts lowered filter and expression demand" {
  for
    functions in [
      "{\"v\":{\"fn\":\"min\",\"expr\":\"amount\"}}",
      "{\"v\":{\"fn\":\"min\",\"field\":\"amount\"," +
      "\"filter\":\"amount > 0\"}}",
    ] {
    let owner = analytic_execution_owner(
      "\"analytic\":{\"partition_by\":[]," +
      "\"order_by\":[{\"id\":\"asc\"}],\"frame\":{\"start\":" +
      "\"unbounded_preceding\",\"end\":\"current_row\"}," +
      "\"functions\":" +
      functions +
      "}",
    )
    let analytic = @lower.kernel_analytic(row_kernel(owner, 0)).unwrap()
    assert_true(analytic_execution_supported(analytic))
  }
}

///|
test "analytic aggregate filters gate frame expression demand" {
  let owner = bound_pipeline(
    "[{\"values\":{\"schema\":{\"amount\":{\"type\":\"number\",\"nullable\":true},\"group\":{\"type\":\"string\",\"nullable\":true},\"id\":{\"type\":\"number\",\"nullable\":false}},\"rows\":[{\"amount\":30,\"group\":\"a\",\"id\":3},{\"amount\":20,\"group\":null,\"id\":2},{\"amount\":10,\"group\":\"a\",\"id\":1},{\"amount\":null,\"group\":null,\"id\":4},{\"amount\":30,\"group\":\"a\",\"id\":5}]},\"as\":\"seed\"},{\"analytic\":{\"partition_by\":[\"group\"],\"order_by\":[{\"id\":\"asc\"}],\"frame\":{\"start\":\"unbounded_preceding\",\"end\":\"current_row\"},\"functions\":{\"lowest\":{\"fn\":\"min\",\"expr\":\"amount + 1\",\"filter\":\"amount >= 20\"}}}}]",
  )
  let sequence = prepared_sequence(owner)
  let generated = prepare_generated_sequence(
    registered_relation_contracts(),
    sequence,
    [sequence_fragment_context(sequence, 1, 5L)],
    ["analytic_1"],
    100000,
    10000,
  ).unwrap()
  let completed = execute_generated_sequence(generated, [], {
    rows: run_limits(),
    max_work: 100000,
    max_frames: 100,
  }).unwrap()
  let table = test_row_output(completed_output(completed, Step(1)).unwrap())
  assert_eq(table.names, ["amount", "group", "id", "lowest"])
  assert_true(table.rows[0][3] is Number(31))
  assert_true(table.rows[1][3] is Number(21))
  assert_true(table.rows[2][3] is Null)
  assert_true(table.rows[3][3] is Number(21))
  assert_true(table.rows[4][3] is Number(31))
}

///|
test "analytic direct aggregates use each row frame and retain source order" {
  let owner = analytic_execution_owner(
    "\"analytic\":{\"partition_by\":[\"group\"]," +
    "\"order_by\":[{\"id\":\"asc\"}],\"frame\":{\"start\":" +
    "\"unbounded_preceding\",\"end\":\"current_row\"}," +
    "\"functions\":{\"first\":{\"fn\":\"first\"," +
    "\"field\":\"amount\"},\"items\":{\"fn\":\"array_agg\"," +
    "\"field\":\"amount\",\"distinct\":true,\"max_items\":3}," +
    "\"last\":{" +
    "\"fn\":\"last\",\"field\":\"amount\"},\"lowest\":{" +
    "\"fn\":\"min\",\"field\":\"amount\"},\"n\":{" +
    "\"fn\":\"count\",\"field\":\"amount\",\"distinct\":true}," +
    "\"text\":{" +
    "\"fn\":\"string_agg\",\"field\":\"group\"," +
    "\"delimiter\":\",\",\"max_bytes\":5}}}",
  )
  let analytic = @lower.kernel_analytic(row_kernel(owner, 0)).unwrap()
  assert_true(analytic_execution_supported(analytic))
  let table = evaluate_rows(
    row_kernel(owner, 0),
    analytic_execution_input(owner),
    5,
    { remaining: 100000, max_frames: 100, },
    row_output(),
  ).unwrap()
  assert_eq(table.names, [
    "amount", "first", "group", "id", "items", "last", "lowest", "n", "text",
  ])
  assert_eq(table.rows.length(), 5)
  assert_true(table.rows[0][1] is Number(10))
  assert_true(table.rows[0][5] is Number(30))
  assert_true(table.rows[0][6] is Number(10))
  assert_true(table.rows[0][7] is Number(2))
  assert_true(table.rows[0][8] is Text("a,a"))
  guard table.rows[0][4] is Captured(@admitted.Array(items)) else {
    fail("array aggregate expected")
  }
  assert_eq(@admitted.element_count(items), 2)
  assert_true(@admitted.element_at(items, 0) is Some(@admitted.Number(10)))
  assert_true(@admitted.element_at(items, 1) is Some(@admitted.Number(30)))
  guard table.rows[4][4] is Captured(@admitted.Array(full_items)) else {
    fail("distinct array aggregate expected")
  }
  assert_eq(@admitted.element_count(full_items), 2)
  assert_true(table.rows[4][7] is Number(2))
  assert_true(table.rows[4][8] is Text("a,a,a"))
  assert_true(table.rows[1][8] is Null)
}

///|
test "analytic direct aggregates preserve empty frame laws" {
  let owner = analytic_execution_owner(
    "\"analytic\":{\"partition_by\":[]," +
    "\"order_by\":[{\"id\":\"asc\"}],\"frame\":{\"start\":{" +
    "\"following\":2},\"end\":{\"following\":3}},\"functions\":{" +
    "\"items\":{\"fn\":\"array_agg\",\"field\":\"amount\"," +
    "\"max_items\":3},\"lowest\":{\"fn\":\"min\"," +
    "\"field\":\"amount\"},\"n\":{\"fn\":\"count\"," +
    "\"field\":\"amount\"}}}",
  )
  let table = evaluate_rows(
    row_kernel(owner, 0),
    analytic_execution_input(owner),
    5,
    { remaining: 100000, max_frames: 100, },
    row_output(),
  ).unwrap()
  assert_eq(table.names, ["amount", "group", "id", "items", "lowest", "n"])
  assert_true(table.rows[4][4] is Null)
  assert_true(table.rows[4][5] is Number(0))
  guard table.rows[4][3] is Captured(@admitted.Array(items)) else {
    fail("empty array aggregate expected")
  }
  assert_eq(@admitted.element_count(items), 0)
}

///|
test "analytic count indices preserve partitions and clipped frames" {
  let owner = analytic_execution_owner(
    "\"analytic\":{\"partition_by\":[\"group\"]," +
    "\"order_by\":[{\"id\":\"asc\"}],\"frame\":{\"start\":{" +
    "\"preceding\":1},\"end\":{\"following\":1}},\"functions\":{" +
    "\"all\":{\"fn\":\"count\"},\"present\":{" +
    "\"fn\":\"count\",\"field\":\"amount\"}}}",
  )
  let table = evaluate_rows(
    row_kernel(owner, 0),
    analytic_execution_input(owner),
    5,
    { remaining: 100000, max_frames: 100, },
    row_output(),
  ).unwrap()
  assert_eq(table.names, ["all", "amount", "group", "id", "present"])
  for
    (row, all, present) in [
      (0, 3.0, 3.0),
      (1, 2.0, 1.0),
      (2, 2.0, 2.0),
      (3, 2.0, 1.0),
      (4, 2.0, 2.0),
    ] {
    assert_true(table.rows[row][0] is Number(value) && value == all)
    assert_true(table.rows[row][4] is Number(value) && value == present)
  }
}

///|
test "analytic authored collection ceilings fail atomically" {
  let run = (max_items : Int32) => {
    let owner = analytic_execution_owner(
      "\"analytic\":{\"partition_by\":[\"group\"]," +
      "\"order_by\":[{\"id\":\"asc\"}],\"frame\":{\"start\":" +
      "\"unbounded_preceding\",\"end\":\"current_row\"}," +
      "\"functions\":{\"items\":{\"fn\":\"array_agg\"," +
      "\"field\":\"amount\",\"max_items\":" +
      max_items.to_string() +
      "}}}",
    )
    evaluate_rows(
      row_kernel(owner, 0),
      analytic_execution_input(owner),
      5,
      { remaining: 100000, max_frames: 100, },
      row_output(),
    )
  }
  assert_true(run(2) is Err(AggregateArrayItemsLimit(actual=3L, limit=2L)))
  let table = run(3).unwrap()
  assert_eq(table.names, ["amount", "group", "id", "items"])
  assert_eq(table.rows.length(), 5)
  assert_true(
    table.rows
    .iter()
    .any(row => {
      row[2] is Number(5.0) &&
      row[3] is Captured(@admitted.Array(items)) &&
      @admitted.element_count(items) == 3
    }),
  )
}

///|
test "analytic aggregate execution has an exact control boundary" {
  let owner = analytic_execution_owner(
    "\"analytic\":{\"partition_by\":[\"group\"]," +
    "\"order_by\":[{\"id\":\"asc\"}],\"frame\":{\"start\":" +
    "\"unbounded_preceding\",\"end\":\"current_row\"}," +
    "\"functions\":{\"n\":{\"fn\":\"count\"," +
    "\"field\":\"amount\"}}}",
  )
  let control = { remaining: 100000, max_frames: 100, }
  ignore(
    evaluate_rows(
      row_kernel(owner, 0),
      analytic_execution_input(owner),
      5,
      control,
      row_output(),
    ).unwrap(),
  )
  let used = 100000 - control.remaining
  assert_true(
    evaluate_rows(
      row_kernel(owner, 0),
      analytic_execution_input(owner),
      5,
      { remaining: used, max_frames: 100, },
      row_output(),
    )
    is Ok(_),
  )
  assert_true(
    evaluate_rows(
      row_kernel(owner, 0),
      analytic_execution_input(owner),
      5,
      { remaining: used - 1, max_frames: 100, },
      row_output(),
    )
    is Err(RowLimit),
  )
}

///|
test "analytic collection limits bind exact prepared calls" {
  let owner = analytic_execution_owner(
    "\"analytic\":{\"partition_by\":[]," +
    "\"order_by\":[{\"id\":\"asc\"}],\"frame\":{\"start\":" +
    "\"unbounded_preceding\",\"end\":\"current_row\"}," +
    "\"functions\":{\"items\":{\"fn\":\"array_agg\"," +
    "\"field\":\"amount\",\"max_items\":3},\"text\":{" +
    "\"fn\":\"string_agg\",\"field\":\"group\"," +
    "\"delimiter\":\",\",\"max_bytes\":5}}}",
  )
  let generated = prepare_generated_sequence(
    registered_relation_contracts(),
    prepared_sequence(owner),
    [],
    ["analytic_0"],
    100000,
    10000,
  ).unwrap()
  let items = constrain_generated_aggregate_output(
    generated,
    0,
    "items",
    ArrayItems,
    2L,
  ).unwrap()
  let complete = constrain_generated_aggregate_output(
    items,
    0,
    "text",
    StringBytes,
    4L,
  )
  assert_true(complete is Ok(_))
  assert_true(
    constrain_generated_aggregate_output(generated, 0, "items", ArrayItems, 4L)
    is Err(InputSet),
  )
  assert_true(
    constrain_generated_aggregate_output(generated, 0, "items", StringBytes, 2L)
    is Err(InputSet),
  )
  assert_true(
    constrain_generated_aggregate_output(
      generated,
      0,
      "missing",
      ArrayItems,
      1L,
    )
    is Err(InputSet),
  )
  assert_true(
    constrain_generated_aggregate_output(items, 0, "items", ArrayItems, 1L)
    is Err(InputSet),
  )
  let envelope = constrain_generated_analytic_envelope(
    generated,
    0,
    100L,
    200L,
    50L,
    20L,
    Some(5L),
  ).unwrap()
  assert_true(
    constrain_generated_analytic_envelope(
      envelope,
      0,
      100L,
      200L,
      50L,
      20L,
      Some(5L),
    )
    is Err(InputSet),
  )
  assert_true(
    constrain_generated_analytic_envelope(
      generated,
      1,
      100L,
      200L,
      50L,
      20L,
      Some(5L),
    )
    is Err(InputSet),
  )
}

///|
test "analytic envelope counts omitted frame value references" {
  let owner = analytic_execution_owner(
    "\"analytic\":{\"partition_by\":[\"group\"],\"order_by\":[{\"amount\":\"asc\"}]," +
    "\"functions\":{\"first\":{\"fn\":\"first_value\",\"expr\":\"amount\"}," +
    "\"last\":{\"fn\":\"last_value\",\"expr\":\"amount\"}}}",
  )
  let exact = analytic_test_envelope(10000L, 10000L, 10000L, 10L, 5L)
  assert_true(
    evaluate_rows(
      row_kernel(owner, 0),
      analytic_execution_input(owner),
      5,
      { remaining: 100000, max_frames: 100, },
      row_output(),
      analytic_envelope=Some(exact),
    )
    is Ok(_),
  )
  assert_true(
    evaluate_rows(
      row_kernel(owner, 0),
      analytic_execution_input(owner),
      5,
      { remaining: 100000, max_frames: 100, },
      row_output(),
      analytic_envelope=Some({ ..exact, frame_memberships: 9L, }),
    )
    is Err(AnalyticEnvelope(FrameMemberships)),
  )
}

///|
test "aggregate default frames meter full peer prefixes and entire unordered partitions" {
  let profile = @numeric.builtin_profile()
  let reduction = @numeric.select(
    profile,
    @numeric.member_cid_at(profile, 0).unwrap(),
  ).unwrap()
  for
    (partition, order, total, mean, count, min, cap) in [
      (
        "[\"group\"]",
        "[{\"field\":\"amount\",\"dir\":\"asc\",\"nulls\":\"first\"}]",
        [Number(70), Number(20), Number(10), Null, Number(70)],
        [Number(70.0 / 3.0), Number(20), Number(10), Null, Number(70.0 / 3.0)],
        [Number(3), Number(2), Number(1), Number(1), Number(3)],
        [Number(10), Number(20), Number(10), Null, Number(10)],
        40L,
      ),
      (
        "[\"group\"]",
        "[]",
        [Number(70), Number(20), Number(70), Number(20), Number(70)],
        [
          Number(70.0 / 3.0),
          Number(20),
          Number(70.0 / 3.0),
          Number(20),
          Number(70.0 / 3.0),
        ],
        [Number(3), Number(2), Number(3), Number(2), Number(3)],
        [Number(10), Number(20), Number(10), Number(20), Number(10)],
        52L,
      ),
      (
        "[]",
        "[]",
        Array::make(5, Number(90)),
        Array::make(5, Number(22.5)),
        Array::make(5, Number(5)),
        Array::make(5, Number(10)),
        100L,
      ),
    ] {
    let owner = analytic_execution_owner(
      "\"analytic\":{\"partition_by\":" +
      partition +
      ",\"order_by\":" +
      order +
      ",\"functions\":{\"total\":{\"fn\":\"sum\",\"field\":\"amount\"}," +
      "\"mean\":{\"fn\":\"avg\",\"field\":\"amount\"}," +
      "\"count\":{\"fn\":\"count\"},\"min\":{\"fn\":\"min\",\"field\":\"amount\"}}}",
    )
    let execute = fn(max_memberships) {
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
      evaluate_rows_with_workspace(
        row_kernel(owner, 0),
        analytic_execution_input(owner),
        5,
        { remaining: 100000, max_frames: 100, },
        row_output(),
        row_workspace(100000),
        analytic_envelope=Some(
          analytic_test_envelope(10000L, 10000L, 10000L, max_memberships, 5L),
        ),
        numeric=Some(numeric),
      )
    }
    let table = execute(cap).unwrap()
    for
      (name, expected) in [
        ("total", total),
        ("mean", mean),
        ("count", count),
        ("min", min),
      ] {
      let column = analytic_domain_column(table, name)
      assert_eq(
        table.rows.map(row => object_result_wire(row[column])),
        expected.map(object_result_wire),
      )
    }
    assert_true(execute(cap - 1L) is Err(AnalyticEnvelope(FrameMemberships)))
  }
}
