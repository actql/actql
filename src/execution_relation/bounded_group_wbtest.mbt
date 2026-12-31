///|
fn bounded_group_fixture(
  rows : String,
  max_work~ : Int32 = 1000,
  max_entries~ : Int32 = 1000,
) -> (@bounded.Control, BoundedGroupExecution, CompletedOutput) raise {
  let (control, execution, source) = bounded_group_start(
    rows,
    "{\"m\":{\"fn\":\"max\",\"field\":\"k\"}}",
    false,
    max_work~,
    max_entries~,
  )
  (control, execution.unwrap(), source)
}

///|
fn bounded_group_start(
  rows : String,
  aggregates : String,
  fragment : Bool,
  max_work~ : Int32 = 1000,
  max_entries~ : Int32 = 1000,
) -> (
  @bounded.Control,
  Result[BoundedGroupExecution, BoundedGroupIssue],
  CompletedOutput,
) raise {
  bounded_relation_start(
    "{\"k\":{\"type\":\"number\",\"nullable\":false}}",
    rows,
    "\"group\":{\"by\":[\"k\"],\"aggregates\":" + aggregates + "}",
    "group_0",
    fragment,
    max_work~,
    max_entries~,
  )
}

///|
fn bounded_relation_start(
  schema : String,
  rows : String,
  operation : String,
  retained : String,
  fragment : Bool,
  max_output_rows~ : Int32 = 10,
  max_work~ : Int32 = 1000,
  max_entries~ : Int32 = 1000,
  name_bytes~ : Int32 = 10000,
  constrain~ : (GeneratedSequence) -> GeneratedSequence = generated => generated,
  numeric~ : NumericAggregateExecution? = None,
  input_live~ : Ref[Bool]? = None,
) -> (
  @bounded.Control,
  Result[BoundedGroupExecution, BoundedGroupIssue],
  CompletedOutput,
) raise {
  let source_owner = bound_pipeline(
    "[{\"values\":{\"schema\":" +
    schema +
    ",\"rows\":" +
    rows +
    "},\"as\":\"seed\"}]",
  )
  let source_generated = prepare_generated_sequence(
    registered_relation_contracts(),
    prepared_sequence(source_owner),
    [],
    ["values_0"],
    100000,
    10000,
  ).unwrap()
  let source = completed_output(
    execute_generated_sequence(source_generated, [], compute_test_limits()).unwrap(),
    @pipeline.Step(0),
  ).unwrap()
  let source = match input_live {
    Some(live) => restrict_completed_output(source, () => live.val)
    None => source
  }
  let producer = @pipeline.produced_input(
    @lower.pipeline(@lower.bound_preparation(source_owner)),
    @pipeline.Step(0),
  ).unwrap()
  let checked = @pipeline.check_with_evidence(
    input_cursor("[{\"from\":\"seed\"," + operation + "}]"),
    [("seed", @pipeline.ProducedInput(producer))],
    None,
    None,
    {
      max_steps: 10,
      max_work: 100000,
      max_text_bytes: 10000,
      max_nodes: 1000,
      max_tokens: 1000,
      max_depth: 100,
    },
  ).unwrap()
  let receiver = @lower.bind_parameters(
    @lower.prepare(checked, {
      max_nodes: 100,
      max_references: 100,
      max_work: 100000,
      max_identifier_bytes: 1000,
    }).unwrap(),
    None,
    max_parameters=0,
    max_name_bytes=0,
  ).unwrap()
  let sequence = prepared_sequence(receiver)
  let generated = prepare_generated_sequence(
    registered_relation_contracts(),
    sequence,
    if fragment {
      [sequence_fragment_context(sequence, 0, 10L)]
    } else {
      []
    },
    [retained],
    100000,
    10000,
  ).unwrap()
  let generated = constrain(generated)
  let read = prepare_producer_read(
    receiver,
    bind_completed_input(receiver, 0, source_owner, source).unwrap(),
    100,
    10000,
  ).unwrap()
  let control = @bounded.control()
  let execution = start_bounded_group_execution(
    control,
    generated,
    trusted_output_relation_input(read),
    max_output_rows,
    run_limits().input_values,
    run_limits().output_values,
    run_limits().input_values,
    max_work,
    100,
    max_entries,
    name_bytes,
    numeric~,
  )
  (control, execution, source)
}

///|
fn drive_bounded_group(execution : BoundedGroupExecution) -> BoundedGroupPoll {
  for _ in 0..<10000 {
    match advance_bounded_group_execution(execution, 1) {
      Ok(BoundedGroupContinue(..)) => ()
      Ok(poll) => return poll
      Err(_) =>
        return BoundedGroupFailed(InvalidExecution, progress=0L, work=0L)
    }
  }
  BoundedGroupFailed(InvalidExecution, progress=0L, work=0L)
}

///|
fn bounded_group_handoff_fixture(count : Int32) -> BoundedGroupExecution raise {
  let limits : ValueLimits = {
    max_nodes: 10 * count,
    max_text_bytes: 10 * count,
    max_depth: 4,
    max_work: 100 * count,
  }
  let number = select_checked_contract(
    "{\"type\":\"number\",\"nullable\":false}",
  )
  let schema = @schema.from_fields(
    [(@schema.Unqualified("k"), number)],
    max_fields=1,
    max_name_bytes=10,
  ).unwrap()
  let program =
    #|[{"group":{"by":["k"],"aggregates":{"m":{"fn":"max","field":"k"}}}}]
  let pipeline = @pipeline.check(
    input_cursor(program),
    [("seed", schema)],
    None,
    Some(input_cursor("\"seed\"")),
    {
      max_steps: 10,
      max_work: 10000,
      max_text_bytes: 10000,
      max_nodes: 1000,
      max_tokens: 1000,
      max_depth: 100,
    },
  ).unwrap()
  let owner = @lower.bind_parameters(
    @lower.prepare(pipeline, {
      max_nodes: 100,
      max_references: 100,
      max_work: 1000,
      max_identifier_bytes: 100,
    }).unwrap(),
    None,
    max_parameters=0,
    max_name_bytes=0,
  ).unwrap()
  let rows = Array::makei(count, index => {
    let key = count - index - 1
    let row =
      $|{"k":\{key}}
    input_cursor(row)
  })
  let captured = capture_input(owner, 0, rows, max_rows=count, limits).unwrap()
  let read = prepare_supplied_relation_read(owner, 0, captured, () => true).unwrap()
  let generated = prepare_generated_sequence(
    registered_relation_contracts(),
    prepared_sequence(owner),
    [],
    ["group_0"],
    10000,
    1000,
  ).unwrap()
  start_bounded_group_execution(
    @bounded.control(),
    generated,
    trusted_output_supplied_relation_input(read),
    count,
    limits,
    limits,
    limits,
    400 * count,
    100,
    20 * count,
    10000,
  ).unwrap()
}

///|
test "bounded group hands off one row at a time at scale" {
  // Descending input saves three polls per merge comparison (4932 or 64608)
  // and per adjacent pair. Peak slots and row handoffs are unchanged.
  for
    (count, expected_work, expected_peak) in [
      (1000, 40071L, 5011),
      (10000, 480083L, 50011),
    ] {
    let execution = bounded_group_handoff_fixture(count)
    let mut result : CompletedOutput? = None
    let mut staged = 0
    let mut emitted = 0
    let mut work = 0L
    while result is None && work < (400 * count).to_int64() {
      let before = execution.state.pending.val is Some(_)
      let poll = advance_bounded_group_execution(execution, 1).unwrap()
      let after = execution.state.pending.val is Some(_)
      if !before && after {
        staged += 1
      } else if before && !after {
        emitted += 1
      }
      let next = match poll {
        BoundedGroupContinue(work~, ..) => work
        BoundedGroupComplete(output, work~, ..) => {
          result = Some(output)
          work
        }
        _ => fail("bounded grouping ended before completion")
      }
      assert_eq(next - work, 1L)
      work = next
    }
    let output = result.unwrap()
    assert_eq((staged, emitted), (count, count))
    assert_eq(work, expected_work)
    assert_eq(execution.state.workspace.peak, expected_peak)
    assert_eq(completed_row_count(output), count)
    for row in 0..<count {
      for column in 0..<2 {
        assert_true(
          completed_cell(output, row, column) is Some(Number(value)) &&
          value == row.to_double(),
        )
      }
    }
    assert_true(cleanup_bounded_group_execution(execution).unwrap())
    assert_eq(execution.state.workspace.live, 0)
  }
}

///|
test "bounded group rechecks raw text output across cancellable steps" {
  let mut key = ""
  for _ in 0..<256 {
    key = key + "aaaaaaaaaaaaaaaa"
  }
  let schema = "{\"k\":{\"type\":\"string\",\"nullable\":false}}"
  let rows = "[{\"k\":\"" + key + "\"}]"
  let operation = "\"group\":{\"by\":[\"k\"],\"aggregates\":{\"m\":{\"fn\":\"max\",\"field\":\"k\"}}}"
  let (control, started, source) = bounded_relation_start(
    schema, rows, operation, "group_0", false,
  )
  let execution = started.unwrap()
  let mut rechecking = false
  for _ in 0..<300 {
    if !rechecking {
      match advance_bounded_group_execution(execution, 1).unwrap() {
        BoundedGroupContinue(..) =>
          rechecking = bounded_group_rechecking_output(execution)
        _ => fail("raw group text completed before output recheck")
      }
    }
  }
  assert_true(rechecking)
  // Advance the node check and one TextUnits chunk before cancelling.
  for _ in 0..<2 {
    assert_true(
      advance_bounded_group_execution(execution, 1).unwrap()
      is BoundedGroupContinue(..),
    )
  }
  assert_true(bounded_group_rechecking_output(execution))
  assert_false(execution.accepted.val)
  assert_true(execution.state.rows.val is None)
  assert_true(
    execution.state.output is Some(output) && output.buffer.rows.is_empty(),
  )
  assert_true(execution.state.output_pending is None)
  assert_true(@bounded.request_cancel(control))
  assert_true(
    advance_bounded_group_execution(execution, 1).unwrap()
    is BoundedGroupStopped(_, ..),
  )
  assert_true(cleanup_bounded_group_execution(execution).unwrap())
  assert_false(execution.accepted.val)
  assert_true(execution.state.rows.val is None)
  assert_true(execution.state.output is None)
  assert_true(execution.state.output_recheck is None)
  assert_true(execution.state.output_measure is None)
  assert_true(execution.state.output_pending is None)
  assert_true(execution.state.output_row.is_empty())
  assert_eq(execution.state.workspace.live, 0)
  assert_true(completed_output_available(source))
  let (_, started, source) = bounded_relation_start(
    schema, rows, operation, "group_0", false,
  )
  let execution = started.unwrap()
  guard drive_bounded_group(execution) is BoundedGroupComplete(output, ..) &&
    completed_cell(output, 0, 0) is Some(Text(group_key)) &&
    completed_cell(output, 0, 1) is Some(Text(maximum)) else {
    fail("raw group output was not published")
  }
  assert_eq(group_key, key)
  assert_eq(maximum, key)
  assert_true(cleanup_bounded_group_execution(execution).unwrap())
  assert_true(completed_output_available(source))
}

///|
test "bounded group admits exact work and rejects one unit short" {
  // One input row charge (1); names: input k (2), key k (2), aggregate m
  // (2) and its field k (2), output k and m (4); stable order: one term,
  // one row check and one index (3); one group boundary (1); one group (1);
  // one max contributor (1); no comparison; two output cells (2).
  let exact_work = 21
  let (_, exact, source) = bounded_group_fixture(
    "[{\"k\":1}]",
    max_work=exact_work,
  )
  match drive_bounded_group(exact) {
    BoundedGroupComplete(output, ..) =>
      assert_eq(completed_row_count(output), 1)
    _ => fail("exact group work rejected")
  }
  assert_true(cleanup_bounded_group_execution(exact).unwrap())
  let (_, short, _) = bounded_group_fixture(
    "[{\"k\":1}]",
    max_work=exact_work - 1,
  )
  match drive_bounded_group(short) {
    BoundedGroupFailed(Rows(RowLimit), ..) => ()
    _ => fail("one-short group work accepted")
  }
  assert_true(cleanup_bounded_group_execution(short).unwrap())
  assert_true(completed_output_available(source))
}

///|
fn check_bounded_group_evaluation_stop(
  control : @bounded.Control,
  execution : BoundedGroupExecution,
  source : CompletedOutput,
) -> Unit raise {
  // Name preparation also reports positive work. Observe a charged kernel
  // advance after input charging instead of cancelling after a fixed poll count.
  let mut evaluating = false
  let mut work = 0L
  for _ in 0..<1000 {
    if !evaluating {
      let in_evaluation = execution.state.phase is Evaluate &&
        execution.state.evaluation is Some(_)
      let remaining = execution.state.control.remaining
      match advance_bounded_group_execution(execution, 1).unwrap() {
        BoundedGroupContinue(work=next, ..) => {
          assert_true(next > work && next - work <= 1L)
          work = next
          evaluating = in_evaluation &&
            execution.state.phase is Evaluate &&
            execution.state.evaluation is Some(_) &&
            execution.state.control.remaining < remaining
        }
        _ => fail("group owner ended before charged kernel work")
      }
    }
  }
  assert_true(evaluating)
  assert_true(execution.state.port_preparation is None)
  assert_false(execution.accepted.val)
  assert_true(execution.state.rows.val is None)
  assert_true(@bounded.request_cancel(control))
  assert_true(
    advance_bounded_group_execution(execution, 1).unwrap()
    is BoundedGroupStopped(@bounded.Cancelled, work=stopped, ..) &&
    stopped == work,
  )
  assert_true(cleanup_bounded_group_execution(execution).unwrap())
  assert_false(cleanup_bounded_group_execution(execution).unwrap())
  assert_true(execution.state.evaluation is None)
  assert_eq(execution.state.workspace.live, 0)
  assert_true(execution.state.output is None)
  assert_true(execution.state.rows.val is None)
  assert_false(execution.state.live.val)
  assert_false(execution.accepted.val)
  assert_true(completed_output_available(source))
}

///|
test "bounded group stops after positive work without publishing" {
  let (control, execution, source) = bounded_group_fixture(
    "[{\"k\":3},{\"k\":1},{\"k\":3},{\"k\":2}]",
  )
  check_bounded_group_evaluation_stop(control, execution, source)
}

///|
/// Total work across quantum-one advances, or None on any non-completion or
/// any advance that pays more than its quantum. Poll work is cumulative.
fn bounded_group_total_work(execution : BoundedGroupExecution) -> Int64? {
  let mut previous = 0L
  for _ in 0..<10000 {
    match advance_bounded_group_execution(execution, 1) {
      Ok(BoundedGroupContinue(work~, ..)) => {
        if work - previous > 1L {
          return None
        }
        previous = work
      }
      Ok(BoundedGroupComplete(_, work~, ..)) =>
        return if work - previous > 1L { None } else { Some(work) }
      _ => return None
    }
  }
  None
}

///|
let bounded_group_filtered : String = "{\"m\":{\"fn\":\"max\",\"expr\":\"10 / k\",\"filter\":\"k > 0\"}}"

///|
test "bounded group evaluates filtered expression aggregates within exact work" {
  // Shared parts (21): one input row charge (1); names: input k, key k,
  // aggregate m, output k and m (10); stable order (3); one group boundary
  // and one group (2); contributor row entry (1); filter snapshot entry and
  // name byte (2); two output cells (2). Each `field op literal` frame costs
  // 7. A filtered-out row adds only its filter frame (28). An accepted row
  // adds both frames, its argument snapshot (2), one ordered index, one
  // permutation copy and one max contributor (3): 21 + 14 + 5 = 40.
  for case in [("[{\"k\":0}]", 28), ("[{\"k\":2}]", 40)] {
    let (rows, exact_work) = case
    let (_, measured, source) = bounded_group_start(
      rows, bounded_group_filtered, true,
    )
    let measured = measured.unwrap()
    // Every quantum-one advance pays at most one kernel step.
    assert_true(bounded_group_total_work(measured) is Some(_))
    assert_true(cleanup_bounded_group_execution(measured).unwrap())
    let (_, exact, _) = bounded_group_start(
      rows,
      bounded_group_filtered,
      true,
      max_work=exact_work,
    )
    let exact = exact.unwrap()
    match drive_bounded_group(exact) {
      BoundedGroupComplete(output, ..) =>
        assert_eq(completed_row_count(output), 1)
      _ => fail("exact filtered group work rejected")
    }
    assert_true(cleanup_bounded_group_execution(exact).unwrap())
    let (_, short, _) = bounded_group_start(
      rows,
      bounded_group_filtered,
      true,
      max_work=exact_work - 1,
    )
    let short = short.unwrap()
    match drive_bounded_group(short) {
      BoundedGroupFailed(Rows(RowLimit), ..) => ()
      _ => fail("one-short filtered group work accepted")
    }
    assert_true(cleanup_bounded_group_execution(short).unwrap())
    assert_true(completed_output_available(source))
  }
}

///|
test "bounded group stops a filtered aggregate after positive work" {
  let (control, execution, source) = bounded_group_start(
    "[{\"k\":3},{\"k\":1},{\"k\":3},{\"k\":2}]", bounded_group_filtered, true,
  )
  check_bounded_group_evaluation_stop(control, execution.unwrap(), source)
}

///|
let bounded_pivot_schema : String = "{\"id\":{\"type\":\"number\",\"nullable\":false},\"status\":{\"type\":\"string\",\"nullable\":true},\"amount\":{\"type\":\"number\",\"nullable\":true}}"

///|
let bounded_pivot_max : String = "\"pivot\":{\"index\":[\"id\"],\"column\":\"status\",\"values\":[\"open\"],\"value\":\"amount\",\"aggregate\":\"max\"}"

///|
test "bounded pivot admits exact work and rejects one unit short" {
  // One input row charge (1); input names id, status and amount (17);
  // index and axis metadata (2); index id, pivot column status and value
  // amount (17); axis open (4); output id and open (8); stable order (3);
  // one group boundary (1); identity group order (1); one group row (1);
  // one max member without comparison (1); two output cells (2).
  let exact_work = 58
  let rows = "[{\"id\":1,\"status\":\"open\",\"amount\":5}]"
  let (_, measured, source) = bounded_relation_start(
    bounded_pivot_schema, rows, bounded_pivot_max, "pivot_0", false,
  )
  let measured = measured.unwrap()
  assert_true(bounded_group_total_work(measured) is Some(_))
  assert_true(cleanup_bounded_group_execution(measured).unwrap())
  let (_, exact, _) = bounded_relation_start(
    bounded_pivot_schema,
    rows,
    bounded_pivot_max,
    "pivot_0",
    false,
    max_work=exact_work,
  )
  let exact = exact.unwrap()
  match drive_bounded_group(exact) {
    BoundedGroupComplete(output, ..) =>
      assert_eq(completed_row_count(output), 1)
    _ => fail("exact pivot work rejected")
  }
  assert_true(cleanup_bounded_group_execution(exact).unwrap())
  let (_, short, _) = bounded_relation_start(
    bounded_pivot_schema,
    rows,
    bounded_pivot_max,
    "pivot_0",
    false,
    max_work=exact_work - 1,
  )
  let short = short.unwrap()
  match drive_bounded_group(short) {
    BoundedGroupFailed(Rows(RowLimit), ..) => ()
    _ => fail("one-short pivot work accepted")
  }
  assert_true(cleanup_bounded_group_execution(short).unwrap())
  assert_true(completed_output_available(source))
}

///|
test "bounded pivot stops after positive work without publishing" {
  let (control, execution, source) = bounded_relation_start(
    bounded_pivot_schema, "[{\"id\":2,\"status\":\"open\",\"amount\":5},{\"id\":1,\"status\":\"open\",\"amount\":7},{\"id\":2,\"status\":\"open\",\"amount\":9}]",
    bounded_pivot_max, "pivot_0", false,
  )
  check_bounded_group_evaluation_stop(control, execution.unwrap(), source)
}

///|
test "bounded group enforces the selected array item ceiling" {
  let aggregate = "{\"items\":{\"fn\":\"array_agg\",\"field\":\"k\",\"max_items\":5,\"order_by\":[{\"k\":\"asc\"}]}}"
  let rows = "[{\"k\":1},{\"k\":1}]"
  let limited = (maximum : Int64) => {
    (generated : GeneratedSequence) => {
      constrain_generated_aggregate_output(
        generated,
        0,
        "items",
        ArrayItems,
        maximum,
      ).unwrap()
    }
  }
  let (_, unconstrained, _) = bounded_group_start(rows, aggregate, false)
  let unconstrained = unconstrained.unwrap()
  // The authored max_items applies without a selected ceiling.
  assert_true(drive_bounded_group(unconstrained) is BoundedGroupComplete(_, ..))
  assert_true(cleanup_bounded_group_execution(unconstrained).unwrap())
  let (_, fits, _) = bounded_relation_start(
    "{\"k\":{\"type\":\"number\",\"nullable\":false}}",
    rows,
    "\"group\":{\"by\":[\"k\"],\"aggregates\":" + aggregate + "}",
    "group_0",
    false,
    constrain=limited(2L),
  )
  let fits = fits.unwrap()
  guard drive_bounded_group(fits) is BoundedGroupComplete(output, ..) &&
    completed_cell(output, 0, 0) is Some(Captured(@admitted.Array(items))) else {
    fail("array aggregate expected at the selected ceiling")
  }
  assert_eq(completed_row_count(output), 1)
  assert_eq(@admitted.element_count(items), 2)
  assert_true(cleanup_bounded_group_execution(fits).unwrap())
  let (_, exceeds, source) = bounded_relation_start(
    "{\"k\":{\"type\":\"number\",\"nullable\":false}}",
    rows,
    "\"group\":{\"by\":[\"k\"],\"aggregates\":" + aggregate + "}",
    "group_0",
    false,
    constrain=limited(1L),
  )
  let exceeds = exceeds.unwrap()
  assert_true(
    drive_bounded_group(exceeds)
    is BoundedGroupFailed(
      Rows(AggregateArrayItemsLimit(actual=2L, limit=1L)),
      ..
    ),
  )
  assert_true(cleanup_bounded_group_execution(exceeds).unwrap())
  assert_true(completed_output_available(source))
}

///|
let bounded_analytic_schema : String = "{\"id\":{\"type\":\"number\",\"nullable\":false},\"amount\":{\"type\":\"number\",\"nullable\":true}}"

///|
let bounded_analytic_operation : String = "\"analytic\":{\"partition_by\":[],\"order_by\":[{\"id\":\"asc\"}],\"frame\":{\"start\":\"unbounded_preceding\",\"end\":\"current_row\"},\"functions\":{\"n\":{\"fn\":\"count\",\"field\":\"amount\"},\"position\":{\"fn\":\"row_number\"}}}"

///|
test "bounded analytic matches row order and counts through the kernel" {
  let (_, started, source) = bounded_relation_start(
    bounded_analytic_schema, "[{\"id\":2,\"amount\":5},{\"id\":1,\"amount\":null},{\"id\":3,\"amount\":7}]",
    bounded_analytic_operation, "analytic_0", false,
  )
  let execution = started.unwrap()
  match drive_bounded_group(execution) {
    BoundedGroupComplete(output, ..) => {
      assert_eq(completed_row_count(output), 3)
      let names = Array::makei(completed_column_count(output), index => {
        completed_column_name(output, index).unwrap()
      })
      let n = names.search("n").unwrap()
      let position = names.search("position").unwrap()
      // Source order is kept; id 1 sorts first and has a NULL amount.
      assert_true(completed_cell(output, 0, position) is Some(Number(2)))
      assert_true(completed_cell(output, 0, n) is Some(Number(1)))
      assert_true(completed_cell(output, 1, position) is Some(Number(1)))
      assert_true(completed_cell(output, 1, n) is Some(Number(0)))
      assert_true(completed_cell(output, 2, n) is Some(Number(2)))
    }
    _ => fail("bounded analytic did not complete")
  }
  assert_true(cleanup_bounded_group_execution(execution).unwrap())
  assert_true(completed_output_available(source))
}

///|
test "bounded analytic stops after positive work without publishing" {
  let (control, started, source) = bounded_relation_start(
    bounded_analytic_schema, "[{\"id\":2,\"amount\":5},{\"id\":1,\"amount\":null},{\"id\":3,\"amount\":7}]",
    bounded_analytic_operation, "analytic_0", false,
  )
  check_bounded_group_evaluation_stop(control, started.unwrap(), source)
}

///|
test "bounded analytic admits exact work and rejects one unit short" {
  // Kernel input row charge (1); input names id and amount (10); order_by id
  // resolved as a peer and a position term (4); stable order (3); one
  // position entry (1); one failure-order source (1); call name position
  // (8); output names amount, id and position (16); one output row entry and
  // three cells (4); three kernel output cells (3). Total 51.
  let exact_work = 51
  let rows = "[{\"id\":1,\"amount\":5}]"
  let operation = "\"analytic\":{\"partition_by\":[],\"order_by\":[{\"id\":\"asc\"}],\"functions\":{\"position\":{\"fn\":\"row_number\"}}}"
  let (_, exact, _) = bounded_relation_start(
    bounded_analytic_schema,
    rows,
    operation,
    "analytic_0",
    false,
    max_work=exact_work,
  )
  let exact = exact.unwrap()
  match drive_bounded_group(exact) {
    BoundedGroupComplete(output, ..) =>
      assert_eq(completed_row_count(output), 1)
    _ => fail("exact analytic work rejected")
  }
  assert_true(cleanup_bounded_group_execution(exact).unwrap())
  let (_, short, _) = bounded_relation_start(
    bounded_analytic_schema,
    rows,
    operation,
    "analytic_0",
    false,
    max_work=exact_work - 1,
  )
  let short = short.unwrap()
  match drive_bounded_group(short) {
    BoundedGroupFailed(Rows(RowLimit), ..) => ()
    _ => fail("one-short analytic work accepted")
  }
  assert_true(cleanup_bounded_group_execution(short).unwrap())
}

///|
fn bounded_group_output_funding_case(pivot : Bool) -> Unit raise {
  for (refuse, close) in [(false, false), (true, false), (false, true)] {
    let calls = Ref(0)
    let before_transfer = Ref(true)
    let active : Ref[BoundedGroupExecution?] = Ref(None)
    let (_, execution, source) = bounded_relation_start(
      if pivot {
        bounded_pivot_schema
      } else {
        "{\"k\":{\"type\":\"number\",\"nullable\":false}}"
      },
      if pivot {
        "[{\"id\":1,\"status\":\"open\",\"amount\":5}]"
      } else {
        "[{\"k\":1}]"
      },
      if pivot {
        bounded_pivot_max
      } else {
        "\"group\":{\"by\":[\"k\"],\"aggregates\":{\"m\":{\"fn\":\"max\",\"field\":\"k\"}}}"
      },
      if pivot {
        "pivot_0"
      } else {
        "group_0"
      },
      false,
      constrain=generated => {
        bind_generated_workspace_growth(
          generated,
          compute_test_limits(),
          536870912L,
          _ => Ok(()),
          meter_retained_outputs=true,
          reserve_retained=Some((retained, execution) => {
            calls.val += 1
            before_transfer.val = before_transfer.val &&
              retained > 0L &&
              execution >= retained &&
              active.val
              .map(value => {
                value.state.output_row.length() == 2 &&
                value.state.output
                .map(output => {
                  output.buffer.rows.is_empty() &&
                  output.buffer.budget.nodes > 0
                })
                .unwrap_or(false)
              })
              .unwrap_or(false)
            if close {
              active.val
              .bind(value => value.state.output)
              .map(output => cancel_admitted_output(output) |> ignore)
              |> ignore
            }
            if refuse {
              Err(WorkspaceBudgetUnavailable)
            } else {
              Ok(())
            }
          }),
        ).unwrap()
      },
    )
    let execution = execution.unwrap()
    active.val = Some(execution)
    let mut done = false
    let mut accepted = None
    for _ in 0..<1000 {
      if !done {
        match advance_bounded_group_execution(execution, 1).unwrap() {
          BoundedGroupContinue(..) => ()
          BoundedGroupComplete(output, ..) => {
            assert_false(refuse || close)
            assert_eq(completed_row_count(output), 1)
            assert_true(completed_cell(output, 0, 0) is Some(Number(1)))
            accepted = Some(output)
            done = true
          }
          BoundedGroupFailed(Capture(CaptureLimit), ..) => {
            assert_true(refuse || close)
            assert_true(execution.state.rows.val is None)
            done = true
          }
          _ => fail("group output lost its original funding outcome")
        }
      }
    }
    assert_true(done && calls.val > 0 && before_transfer.val)
    assert_true(cleanup_bounded_group_execution(execution).unwrap())
    if accepted is Some(output) {
      assert_true(completed_output_available(output))
    }
    assert_true(completed_output_available(source))
  }
}

///|
test "group output funds original measured rows before transfer and keeps refusal or close custody" {
  bounded_group_output_funding_case(false)
}

///|
test "pivot output funds original measured rows before transfer and keeps refusal or close custody" {
  bounded_group_output_funding_case(true)
}

///|
fn bounded_number_group_workspace_fixture(
  max_entries : Int32,
  rows~ : String? = None,
  counts~ : Bool = false,
  input_live~ : Ref[Bool]? = None,
) -> (@bounded.Control, BoundedGroupExecution, CompletedOutput) raise {
  let profile = @numeric.builtin_profile()
  let reduction = @numeric.select(
    profile,
    @numeric.member_cid_at(profile, 0).unwrap(),
  ).unwrap()
  let numeric = numeric_aggregate_execution((
    _,
    name,
    _,
    contributors,
    expected_count,
    max_work,
  ) => {
    let operation = match name {
      "average" => @numeric.Average
      "total" => @numeric.Sum
      _ => return None
    }
    Some(
      @numeric.execute(
        reduction, operation, contributors, expected_count, max_work,
      ),
    )
  })
  let quoted : Ref[ExecutionCapacity?] = Ref(None)
  let (control, execution, source) = bounded_relation_start(
    "{\"bucket\":{\"type\":\"string\",\"nullable\":false},\"n\":{\"type\":\"number\",\"nullable\":true}}",
    rows.unwrap_or(
      "[{\"bucket\":{\"literal\":\"a\"},\"n\":1},{\"bucket\":{\"literal\":\"a\"},\"n\":3},{\"bucket\":{\"literal\":\"b\"},\"n\":null}]",
    ),
    "\"group\":{\"by\":[\"bucket\"],\"aggregates\":{\"average\":{\"fn\":\"avg\",\"field\":\"n\"},\"total\":{\"fn\":\"sum\",\"field\":\"n\"}" +
    (if counts { ",\"rows\":{\"fn\":\"count\"}" } else { "" }) +
    "}}",
    "group_0",
    false,
    max_work=10000,
    max_entries~,
    constrain=generated => {
      quoted.val = generated_bounded_sequence_capacity(
        generated,
        compute_test_limits(),
        {
          max_work: 100000,
          max_nodes: 10000,
          max_bytes: 10000,
          max_depth: 100,
        },
      )
      generated
    },
    numeric=Some(numeric),
    input_live~,
  )
  // This functional constructor uses the exact generated quote, not a Host or
  // Run grant. Its complete logical footprint fits the runtime's same 512 MiB.
  assert_true(quoted.val.unwrap().execution_bytes <= 536870912L)
  (control, execution.unwrap(), source)
}

///|
test "direct Number group preserves actual workspace exact and one-short refusal" {
  let (_, baseline, source) = bounded_number_group_workspace_fixture(10000)
  guard drive_bounded_group(baseline) is BoundedGroupComplete(output, ..) else {
    fail("bounded direct Number group did not complete")
  }
  assert_eq(completed_row_count(output), 2)
  assert_eq(completed_column_count(output), 3)
  for index, name in ["average", "bucket", "total"] {
    assert_eq(completed_column_name(output, index), Some(name))
  }
  assert_true(completed_cell(output, 0, 1) is Some(Text("a")))
  assert_true(completed_cell(output, 0, 0) is Some(Number(2)))
  assert_true(completed_cell(output, 0, 2) is Some(Number(4)))
  assert_true(completed_cell(output, 1, 1) is Some(Text("b")))
  assert_true(completed_cell(output, 1, 0) is Some(Null))
  assert_true(completed_cell(output, 1, 2) is Some(Null))
  let peak = baseline.state.workspace.peak
  assert_true(peak > 0)
  assert_true(cleanup_bounded_group_execution(baseline).unwrap())
  assert_eq(baseline.state.workspace.live, 0)
  assert_true(completed_output_available(source))
  for (maximum, accepted) in [(peak, true), (peak - 1, false)] {
    let (_, execution, input) = bounded_number_group_workspace_fixture(maximum)
    match drive_bounded_group(execution) {
      BoundedGroupComplete(output, ..) => {
        assert_true(accepted)
        assert_eq(completed_row_count(output), 2)
      }
      BoundedGroupFailed(Rows(RowLimit), ..) => assert_false(accepted)
      _ => fail("direct Number group changed its original workspace refusal")
    }
    assert_true(cleanup_bounded_group_execution(execution).unwrap())
    assert_eq(execution.state.workspace.live, 0)
    assert_true(completed_output_available(input))
  }
}

///|
test "direct Number group preserves empty and NULL keyed constructor semantics" {
  for
    (rows, count) in [
      ("[]", 0),
      ("[{\"bucket\":{\"literal\":\"a\"},\"n\":null}]", 1),
    ] {
    let (_, execution, input) = bounded_number_group_workspace_fixture(
      10000,
      rows=Some(rows),
    )
    guard drive_bounded_group(execution) is BoundedGroupComplete(output, ..) else {
      fail("direct Number group changed empty/NULL constructor semantics")
    }
    assert_eq(completed_row_count(output), count)
    if count == 1 {
      assert_eq(completed_column_count(output), 3)
      for index, name in ["average", "bucket", "total"] {
        assert_eq(completed_column_name(output, index), Some(name))
      }
      assert_true(completed_cell(output, 0, 1) is Some(Text("a")))
      assert_true(completed_cell(output, 0, 0) is Some(Null))
      assert_true(completed_cell(output, 0, 2) is Some(Null))
    }
    assert_true(cleanup_bounded_group_execution(execution).unwrap())
    assert_eq(execution.state.workspace.live, 0)
    assert_true(completed_output_available(input))
  }
}

///|
test "mixed numeric group retains row multiplicity NULL semantics and exact workspace refusal" {
  let (_, baseline, source) = bounded_number_group_workspace_fixture(
    10000,
    counts=true,
  )
  guard drive_bounded_group(baseline) is BoundedGroupComplete(output, ..) else {
    fail("mixed numeric group did not complete")
  }
  assert_eq(completed_row_count(output), 2)
  for index, name in ["average", "bucket", "rows", "total"] {
    assert_eq(completed_column_name(output, index), Some(name))
  }
  assert_true(completed_cell(output, 0, 0) is Some(Number(2)))
  assert_true(completed_cell(output, 0, 1) is Some(Text("a")))
  assert_true(completed_cell(output, 0, 2) is Some(Number(2)))
  assert_true(completed_cell(output, 0, 3) is Some(Number(4)))
  assert_true(completed_cell(output, 1, 0) is Some(Null))
  assert_true(completed_cell(output, 1, 1) is Some(Text("b")))
  assert_true(completed_cell(output, 1, 2) is Some(Number(1)))
  assert_true(completed_cell(output, 1, 3) is Some(Null))
  let peak = baseline.state.workspace.peak
  assert_true(peak > 0)
  assert_true(cleanup_bounded_group_execution(baseline).unwrap())
  assert_eq(baseline.state.workspace.live, 0)
  assert_true(completed_output_available(source))
  for (maximum, accepted) in [(peak, true), (peak - 1, false)] {
    let (_, execution, input) = bounded_number_group_workspace_fixture(
      maximum,
      counts=true,
    )
    match drive_bounded_group(execution) {
      BoundedGroupComplete(output, ..) => {
        assert_true(accepted)
        assert_eq(completed_row_count(output), 2)
        assert_true(completed_cell(output, 1, 2) is Some(Number(1)))
      }
      BoundedGroupFailed(Rows(RowLimit), ..) => assert_false(accepted)
      _ => fail("mixed group changed its exact workspace refusal")
    }
    assert_true(cleanup_bounded_group_execution(execution).unwrap())
    assert_eq(execution.state.workspace.live, 0)
    assert_true(completed_output_available(input))
  }
}

///|
test "mixed numeric group stops on cancellation or its same borrowed source losing currentness" {
  let (control, cancelled, original) = bounded_number_group_workspace_fixture(
    10000,
    counts=true,
  )
  check_bounded_group_evaluation_stop(control, cancelled, original)
  let live = Ref(true)
  let (_, execution, input) = bounded_number_group_workspace_fixture(
    10000,
    counts=true,
    input_live=Some(live),
  )
  assert_true(
    advance_bounded_group_execution(execution, 1).unwrap()
    is BoundedGroupContinue(work~, ..) &&
    work > 0L,
  )
  live.val = false
  assert_true(
    drive_bounded_group(execution) is BoundedGroupFailed(InvalidExecution, ..),
  )
  assert_false(execution.accepted.val)
  assert_true(execution.state.rows.val is None)
  assert_true(cleanup_bounded_group_execution(execution).unwrap())
  assert_eq(execution.state.workspace.live, 0)
  assert_false(completed_output_available(input))
  live.val = true
  assert_true(completed_output_available(input))
}
