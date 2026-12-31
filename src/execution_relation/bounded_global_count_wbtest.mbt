///|
fn bounded_global_count_fixture(
  rows : String,
  keyed~ : Bool = false,
  count_if~ : Bool = false,
  unused_payload~ : Bool = false,
  unused_text~ : Bool = false,
  text_key~ : Bool = false,
  admitted_source~ : Bool = false,
  malformed_raw_text~ : Bool = false,
  input_values~ : ValueLimits = run_limits().input_values,
  output_values~ : ValueLimits = run_limits().output_values,
  max_work~ : Int32 = 100,
  max_entries~ : Int32 = 100,
  name_bytes~ : Int32 = 10000,
  input_name~ : String = "id",
  count_name~ : String = "n",
  output_funding~ : ((Int64, Int64) -> Result[Unit, WorkspaceGrowthIssue])? = None,
  prepaid_operation_slots~ : Int32? = None,
) -> (@bounded.Control, BoundedGlobalCountExecution, CompletedOutput) raise {
  let schema = if count_if {
    "{\"flag\":{\"type\":\"boolean\",\"nullable\":true}}"
  } else if unused_payload {
    "{\"id\":{\"type\":\"number\",\"nullable\":true},\"payload\":{\"type\":\"array\",\"nullable\":false,\"items\":{\"type\":\"number\",\"nullable\":false}}}"
  } else if unused_text {
    "{\"id\":{\"type\":\"number\",\"nullable\":true},\"payload\":{\"type\":\"string\",\"nullable\":false}}"
  } else if text_key {
    "{\"id\":{\"type\":\"string\",\"nullable\":false}}"
  } else {
    "{\"id\":{\"type\":\"number\",\"nullable\":true}}"
  }
  let source_text = ("[{\"values\":{\"schema\":" +
  schema +
  ",\"rows\":" +
  rows +
  "},\"as\":\"seed\"}]").replace_all(old="\"id\"", new="\"" + input_name + "\"")
  let source_owner = bound_pipeline(source_text)
  let source_generated = prepare_generated_sequence(
    registered_relation_contracts(),
    prepared_sequence(source_owner),
    [],
    ["values_0"],
    100000,
    10000,
  ).unwrap()
  let source = if admitted_source {
    let active = start_bounded_values(
      @bounded.control(),
      source_generated,
      1,
      run_limits().input_values,
      run_limits().output_values,
      100000,
      0,
      100,
      10000,
    ).unwrap()
    let mut completed : CompletedOutput? = None
    for _ in 0..<10000 {
      if completed is None {
        match advance_bounded_values(active, 1).unwrap() {
          BoundedValuesContinue(..) => ()
          BoundedValuesComplete(output, ..) => completed = Some(output)
          _ => fail("bounded source Values did not complete")
        }
      }
    }
    assert_true(cleanup_bounded_values(active).unwrap())
    let output = completed.unwrap()
    assert_true(output.table is Some(AdmittedTable(_)))
    output
  } else {
    completed_output(
      execute_generated_sequence(source_generated, [], compute_test_limits()).unwrap(),
      @pipeline.Step(0),
    ).unwrap()
  }
  if malformed_raw_text {
    guard source.table is Some(RowTable(table)) else {
      fail("expected raw RowTable source")
    }
    table.rows[0][0] = Text(String::from_array([(0xd800).unsafe_to_char()]))
  }
  let producer = @pipeline.produced_input(
    @lower.pipeline(@lower.bound_preparation(source_owner)),
    @pipeline.Step(0),
  ).unwrap()
  let group_text = if count_if {
    "[{\"from\":\"seed\",\"group\":{\"by\":[],\"aggregates\":{\"hits\":{\"fn\":\"count_if\",\"field\":\"flag\"},\"n\":{\"fn\":\"count\"}}}}]"
  } else if keyed {
    "[{\"from\":\"seed\",\"group\":{\"by\":[\"id\"],\"aggregates\":{\"n\":{\"fn\":\"count\"},\"present\":{\"fn\":\"count\",\"field\":\"id\"}}}}]"
  } else {
    "[{\"from\":\"seed\",\"group\":{\"by\":[],\"aggregates\":{\"n\":{\"fn\":\"count\"},\"present\":{\"fn\":\"count\",\"field\":\"id\"}}}}]"
  }
  let group_text = group_text
    .replace_all(old="\"id\"", new="\"" + input_name + "\"")
    .replace_all(old="\"n\"", new="\"" + count_name + "\"")
  let checked = @pipeline.check_with_evidence(
    input_cursor(group_text),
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
  let generated = prepare_generated_sequence(
    registered_relation_contracts(),
    prepared_sequence(receiver),
    [],
    ["group_0"],
    100000,
    10000,
  ).unwrap()
  let generated = match output_funding {
    Some(reserve) =>
      bind_generated_workspace_growth(
        generated,
        compute_test_limits(),
        536870912L,
        _ => Ok(()),
        meter_retained_outputs=true,
        reserve_retained=Some(reserve),
        prepaid_operation_slots~,
      ).unwrap()
    None => generated
  }
  let read = prepare_producer_read(
    receiver,
    bind_completed_input(receiver, 0, source_owner, source).unwrap(),
    100,
    10000,
  ).unwrap()
  let control = @bounded.control()
  let execution = start_bounded_global_count(
    control,
    generated,
    trusted_output_relation_input(read),
    if keyed {
      3
    } else {
      1
    },
    input_values,
    output_values,
    max_work,
    100,
    max_entries,
    name_bytes,
  ).unwrap()
  (control, execution, source)
}

///|
test "bounded global count reads null fields once at quantum one" {
  let (_, execution, source) = bounded_global_count_fixture(
    "[{\"id\":null},{\"id\":1},{\"id\":1}]",
  )
  let mut complete : CompletedOutput? = None
  let mut polls = 0
  let mut previous_work = 0L
  while complete is None && polls < 100 {
    polls += 1
    match advance_bounded_global_count(execution, 1).unwrap() {
      BoundedGlobalCountContinue(work=next, ..) => {
        assert_true(next - previous_work <= 1L)
        previous_work = next
      }
      BoundedGlobalCountComplete(output, work=next, ..) => {
        assert_true(next - previous_work <= 1L)
        previous_work = next
        complete = Some(output)
      }
      _ => fail("bounded global count did not complete")
    }
  }
  guard complete is Some(output) else { fail("global count did not progress") }
  assert_true(polls > 3)
  assert_eq(completed_row_count(output), 1)
  assert_true(completed_cell(output, 0, 0) is Some(Number(3)))
  assert_true(completed_cell(output, 0, 1) is Some(Number(2)))
  assert_true(cleanup_bounded_global_count(execution).unwrap())
  assert_true(completed_output_available(source))
}

///|
test "bounded global count stops after work without publishing" {
  let (control, execution, source) = bounded_global_count_fixture(
    "[{\"id\":null},{\"id\":1},{\"id\":1}]",
  )
  assert_true(
    advance_bounded_global_count(execution, 1).unwrap()
    is BoundedGlobalCountContinue(..),
  )
  assert_true(@bounded.request_cancel(control))
  assert_true(
    advance_bounded_global_count(execution, 1).unwrap()
    is BoundedGlobalCountStopped(_, ..),
  )
  assert_true(cleanup_bounded_global_count(execution).unwrap())
  assert_true(completed_output_available(source))
}

///|
test "bounded keyed count sorts and groups at quantum one" {
  let (_, execution, source) = bounded_global_count_fixture(
    "[{\"id\":1},{\"id\":null},{\"id\":1}]",
    keyed=true,
    max_work=1000,
  )
  let mut complete : CompletedOutput? = None
  let mut polls = 0
  let mut previous_work = 0L
  while complete is None && polls < 1000 {
    polls += 1
    match advance_bounded_global_count(execution, 1).unwrap() {
      BoundedGlobalCountContinue(work=next, ..) => {
        assert_true(next - previous_work <= 1L)
        previous_work = next
      }
      BoundedGlobalCountComplete(output, work=next, ..) => {
        assert_true(next - previous_work <= 1L)
        previous_work = next
        complete = Some(output)
      }
      _ => fail("bounded keyed count did not complete")
    }
  }
  guard complete is Some(output) else { fail("keyed count did not progress") }
  // Resumed preparation adds two target scans, one equality scan, three
  // phase transitions, ten schema characters, three names and one finish.
  let completion_steps = 3L * 7L + 3L + (2L + 1L + 7L) + 3L + 1L
  // Metadata: input=4, key=4, aggregates=4+13, outputs=7+4+11.
  // Five fixed comparisons save three polls each, two equal terms one more.
  let metadata_steps = 4L + 4L + 4L + 13L + 7L + 4L + 11L
  assert_eq(previous_work, 46L + metadata_steps + completion_steps)
  assert_true(polls > 20)
  assert_eq(completed_row_count(output), 2)
  assert_true(completed_cell(output, 0, 0) is Some(Null))
  assert_true(completed_cell(output, 0, 1) is Some(Number(1)))
  assert_true(completed_cell(output, 0, 2) is Some(Number(0)))
  assert_true(completed_cell(output, 1, 0) is Some(Number(1)))
  assert_true(completed_cell(output, 1, 1) is Some(Number(2)))
  assert_true(completed_cell(output, 1, 2) is Some(Number(2)))
  assert_true(cleanup_bounded_global_count(execution).unwrap())
  assert_true(completed_output_available(source))
}

///|
test "bounded keyed count funds two indexes before creating either array" {
  let rows = "[{\"id\":1},{\"id\":null},{\"id\":1}]"
  let exact = execution_capacity_inventory_add(0L, CursorRootSlots, 3L, 2).unwrap()
  for limit in [exact, exact - 1L] {
    let requests = []
    let active : Ref[BoundedGlobalCountExecution?] = Ref(None)
    let mut constructed_before_funding = false
    let (control, execution, source) = bounded_global_count_fixture(
      rows,
      keyed=true,
      max_work=1000,
      prepaid_operation_slots=Some(12),
      output_funding=Some((bytes, _) => {
        constructed_before_funding = constructed_before_funding ||
          active.val.unwrap().state.sort_execution is Some(_)
        requests.push(bytes)
        if bytes <= limit {
          Ok(())
        } else {
          Err(WorkspaceBudgetUnavailable)
        }
      }),
    )
    active.val = Some(execution)
    let index_workspace = execution.state.index_workspace.unwrap()
    let mut advanced = advance_bounded_global_count(execution, 1).unwrap()
    for _ in 0..<1000 {
      if !(advanced is BoundedGlobalCountContinue(..)) ||
        execution.state.sort_execution is Some(_) {
        break
      }
      advanced = advance_bounded_global_count(execution, 1).unwrap()
    }
    if limit == exact {
      assert_true(advanced is BoundedGlobalCountContinue(..))
      assert_true(execution.state.sort_execution is Some(_))
      assert_eq(index_workspace.live, 6)
      assert_true(@bounded.request_cancel(control))
      assert_true(
        advance_bounded_global_count(execution, 1).unwrap()
        is BoundedGlobalCountStopped(_, ..),
      )
    } else {
      assert_true(advanced is BoundedGlobalCountFailed(Rows(RowLimit), ..))
      assert_true(execution.state.sort_execution is None)
      assert_eq(index_workspace.live, 0)
    }
    assert_false(constructed_before_funding)
    assert_eq(requests[requests.length() - 1], exact)
    assert_true(cleanup_bounded_global_count(execution).unwrap())
    assert_eq(index_workspace.live, 0)
    assert_true(completed_output_available(source))
  }
}

///|
test "bounded keyed count cancels at a numeric sort boundary" {
  let (control, execution, source) = bounded_global_count_fixture(
    "[{\"id\":1},{\"id\":null},{\"id\":1}]",
    keyed=true,
    max_work=1000,
  )
  let mut comparing = false
  let mut work = 0L
  for _ in 0..<200 {
    if !comparing {
      match advance_bounded_global_count(execution, 1).unwrap() {
        BoundedGlobalCountContinue(work=next, ..) => {
          assert_true(next > work && next - work <= 1L)
          work = next
          comparing = execution.state.phase is SortRows &&
            execution.state.sort_execution is Some(_) &&
            execution.state.sort_execution.unwrap().reported_work > 0L
        }
        _ => fail("keyed count ended before a child comparison")
      }
    }
  }
  assert_true(comparing)
  assert_true(execution.state.port_preparation is None)
  let sort = execution.state.sort_execution.unwrap()
  assert_false(bounded_index_sort_stopped(sort))
  assert_false(execution.accepted.val)
  assert_true(execution.state.rows.val is None)
  assert_true(@bounded.request_cancel(control))
  assert_true(
    advance_bounded_global_count(execution, 1).unwrap()
    is BoundedGlobalCountStopped(@bounded.Cancelled, work=stopped, ..) &&
    stopped == work,
  )
  assert_false(bounded_index_sort_stopped(sort))
  assert_true(cleanup_bounded_global_count(execution).unwrap())
  assert_false(cleanup_bounded_global_count(execution).unwrap())
  assert_true(bounded_index_sort_stopped(sort))
  assert_false(cleanup_bounded_index_sort(sort))
  assert_true(execution.state.sort_execution is None)
  assert_eq(execution.state.workspace.live, 0)
  assert_true(execution.state.output is None)
  assert_true(execution.state.rows.val is None)
  assert_false(execution.state.live.val)
  assert_false(execution.accepted.val)
  assert_true(completed_output_available(source))
}

///|
test "bounded keyed count cancels inside a text comparison" {
  let (control, execution, source) = bounded_global_count_fixture(
    "[{\"id\":\"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"},{\"id\":\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\"},{\"id\":\"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"}]",
    keyed=true,
    text_key=true,
    max_work=1000,
  )
  let mut comparing = false
  let mut work = 0L
  for _ in 0..<200 {
    if !comparing {
      match advance_bounded_global_count(execution, 1).unwrap() {
        BoundedGlobalCountContinue(work=next, ..) => {
          assert_true(next > work && next - work <= 1L)
          work = next
          comparing = execution.state.phase is SortRows &&
            execution.state.sort_execution is Some(_) &&
            execution.state.comparison.phase >= 0
        }
        _ => fail("keyed count ended before a child comparison")
      }
    }
  }
  assert_true(comparing)
  assert_true(execution.state.port_preparation is None)
  let sort = execution.state.sort_execution.unwrap()
  assert_false(bounded_index_sort_stopped(sort))
  assert_false(execution.accepted.val)
  assert_true(execution.state.rows.val is None)
  assert_true(@bounded.request_cancel(control))
  assert_true(
    advance_bounded_global_count(execution, 1).unwrap()
    is BoundedGlobalCountStopped(@bounded.Cancelled, work=stopped, ..) &&
    stopped == work,
  )
  assert_false(bounded_index_sort_stopped(sort))
  assert_true(cleanup_bounded_global_count(execution).unwrap())
  assert_false(cleanup_bounded_global_count(execution).unwrap())
  assert_true(bounded_index_sort_stopped(sort))
  assert_false(cleanup_bounded_index_sort(sort))
  assert_true(execution.state.sort_execution is None)
  assert_eq(execution.state.workspace.live, 0)
  assert_true(execution.state.output is None)
  assert_true(execution.state.rows.val is None)
  assert_false(execution.state.live.val)
  assert_false(execution.accepted.val)
  assert_true(completed_output_available(source))
}

///|
test "bounded keyed count admits exact work and workspace limits" {
  let rows = "[{\"id\":1},{\"id\":null},{\"id\":1}]"
  // One key, two counters and three output fields occupy 12 fixed slots.
  // The three-row sort adds six slots; each output row reuses three slots.
  let (_, exact, source) = bounded_global_count_fixture(
    rows,
    keyed=true,
    max_work=68,
    max_entries=18,
  )
  let mut completed = false
  for _ in 0..<1000 {
    if !completed {
      match advance_bounded_global_count(exact, 1).unwrap() {
        BoundedGlobalCountContinue(..) => ()
        BoundedGlobalCountComplete(output, ..) => {
          assert_eq(completed_row_count(output), 2)
          completed = true
        }
        _ => fail("exact keyed count budget rejected")
      }
    }
  }
  assert_true(completed)
  assert_true(cleanup_bounded_global_count(exact).unwrap())
  assert_true(completed_output_available(source))

  for (work, entries) in [(67, 18), (70, 17)] {
    let (_, one_short, source) = bounded_global_count_fixture(
      rows,
      keyed=true,
      max_work=work,
      max_entries=entries,
    )
    let mut rejected = false
    for _ in 0..<1000 {
      if !rejected {
        match advance_bounded_global_count(one_short, 1).unwrap() {
          BoundedGlobalCountContinue(..) => ()
          BoundedGlobalCountFailed(Rows(RowLimit), ..) => rejected = true
          _ =>
            fail(
              "one-short keyed count budget accepted for work " +
              work.to_string() +
              " and entries " +
              entries.to_string(),
            )
        }
      }
    }
    assert_true(rejected)
    assert_true(cleanup_bounded_global_count(one_short).unwrap())
    assert_true(completed_output_available(source))
  }
}

///|
fn unused_count_payload_rows(count : Int32) -> String {
  let mut payload = "["
  for index in 0..<count {
    if index > 0 {
      payload = payload + ","
    }
    payload = payload + "1"
  }
  "[{\"id\":1,\"payload\":" + payload + "]}]"
}

///|
fn unused_count_text_rows(count : Int32) -> String {
  let mut payload = ""
  for _ in 0..<count {
    payload = payload + "aaaaaaaaaaaaaaaa"
  }
  "[{\"id\":1,\"payload\":\"" + payload + "\"}]"
}

///|
fn long_count_key_rows(count : Int32) -> String {
  let mut key = ""
  for _ in 0..<count {
    key = key + "aaaaaaaaaaaaaaaa"
  }
  "[{\"id\":\"" + key + "\"}]"
}

///|
test "bounded count stops inside an unused nested input value" {
  let (control, execution, source) = bounded_global_count_fixture(
    unused_count_payload_rows(256),
    unused_payload=true,
    max_work=1000,
    max_entries=1000,
  )
  let mut previous_work = 0L
  for _ in 0..<100 {
    match advance_bounded_global_count(execution, 1).unwrap() {
      BoundedGlobalCountContinue(work~, ..) => {
        assert_eq(work - previous_work, 1L)
        previous_work = work
      }
      _ => fail("nested input finished before cancellation")
    }
  }
  assert_true(@bounded.request_cancel(control))
  assert_true(
    advance_bounded_global_count(execution, 1).unwrap()
    is BoundedGlobalCountStopped(_, ..),
  )
  assert_true(cleanup_bounded_global_count(execution).unwrap())
  assert_true(completed_output_available(source))
}

///|
test "bounded count preserves exact nested input value charges" {
  // One row, id and array nodes, and 256 element nodes: 259 nodes.
  // The id and payload names add 2 + 7 UTF-8 bytes, hence 268 work.
  let exact : ValueLimits = {
    ..run_limits().input_values,
    max_nodes: 259,
    max_text_bytes: 9,
    max_work: 268,
  }
  for
    (nodes, work, should_complete) in [
      (259, 268, true),
      (258, 268, false),
      (259, 267, false),
    ] {
    let input_values : ValueLimits = {
      ..exact,
      max_nodes: nodes,
      max_work: work,
    }
    let (_, execution, source) = bounded_global_count_fixture(
      unused_count_payload_rows(256),
      unused_payload=true,
      input_values~,
      max_work=1000,
      max_entries=1000,
    )
    let mut terminal = false
    for _ in 0..<1000 {
      if !terminal {
        match advance_bounded_global_count(execution, 1).unwrap() {
          BoundedGlobalCountContinue(..) => ()
          BoundedGlobalCountComplete(output, ..) => {
            assert_true(should_complete)
            assert_eq(completed_row_count(output), 1)
            terminal = true
          }
          BoundedGlobalCountFailed(InputLimit, ..) => {
            assert_false(should_complete)
            terminal = true
          }
          _ => fail("nested count ended with another result")
        }
      }
    }
    assert_true(terminal)
    assert_true(cleanup_bounded_global_count(execution).unwrap())
    assert_true(completed_output_available(source))
  }
}

///|
test "bounded count steps a long unused text cell and preserves its budget" {
  let rows = unused_count_text_rows(256)
  let exact : ValueLimits = {
    ..run_limits().input_values,
    max_nodes: 3,
    max_text_bytes: 4105,
    max_work: 4108,
  }
  for
    (bytes, work, should_complete) in [
      (4105, 4108, true),
      (4104, 4108, false),
      (4105, 4107, false),
    ] {
    let input_values : ValueLimits = {
      ..exact,
      max_text_bytes: bytes,
      max_work: work,
    }
    let (_, execution, source) = bounded_global_count_fixture(
      rows,
      unused_text=true,
      input_values~,
      max_work=1000,
      max_entries=100,
    )
    let mut terminal = false
    let mut previous_work = 0L
    for _ in 0..<300 {
      if !terminal {
        match advance_bounded_global_count(execution, 1).unwrap() {
          BoundedGlobalCountContinue(work~, ..) => {
            assert_true(work - previous_work <= 1L)
            previous_work = work
          }
          BoundedGlobalCountComplete(output, work~, ..) => {
            assert_true(should_complete)
            assert_true(work - previous_work <= 1L)
            assert_eq(completed_row_count(output), 1)
            terminal = true
          }
          BoundedGlobalCountFailed(InputLimit, ..) => {
            assert_false(should_complete)
            terminal = true
          }
          _ => fail("long text count ended with another result")
        }
      }
    }
    assert_true(terminal)
    assert_true(cleanup_bounded_global_count(execution).unwrap())
    assert_true(completed_output_available(source))
  }
}

///|
test "bounded count stops while measuring a long unused text cell" {
  let (control, execution, source) = bounded_global_count_fixture(
    unused_count_text_rows(256),
    unused_text=true,
    max_work=1000,
  )
  let mut previous_work = 0L
  for _ in 0..<35 {
    match advance_bounded_global_count(execution, 1).unwrap() {
      BoundedGlobalCountContinue(work~, ..) => {
        assert_eq(work - previous_work, 1L)
        previous_work = work
      }
      _ => fail("long text input finished before cancellation")
    }
  }
  assert_true(@bounded.request_cancel(control))
  assert_true(
    advance_bounded_global_count(execution, 1).unwrap()
    is BoundedGlobalCountStopped(_, ..),
  )
  assert_true(cleanup_bounded_global_count(execution).unwrap())
  assert_true(completed_output_available(source))
}

///|
test "bounded count charges a long output key in resumed steps" {
  let output_values : ValueLimits = {
    ..run_limits().output_values,
    max_nodes: 4,
    max_text_bytes: 4106,
    max_work: 4110,
  }
  let mut short_work = 0L
  for (length, expected_long) in [(1, false), (256, true)] {
    let (_, execution, source) = bounded_global_count_fixture(
      long_count_key_rows(length),
      keyed=true,
      text_key=true,
      admitted_source=true,
      output_values~,
      max_work=1000,
    )
    let mut complete = false
    let mut final_work = 0L
    for _ in 0..<400 {
      if !complete {
        match advance_bounded_global_count(execution, 1).unwrap() {
          BoundedGlobalCountContinue(work~, ..) => final_work = work
          BoundedGlobalCountComplete(output, work~, ..) => {
            final_work = work
            assert_eq(completed_row_count(output), 1)
            complete = true
          }
          _ => fail("long keyed count did not complete")
        }
      }
    }
    assert_true(complete)
    if expected_long {
      // The extra 64 input chunks and 64 output chunks are separate work.
      assert_eq(final_work - short_work, 128L)
    } else {
      short_work = final_work
    }
    assert_true(cleanup_bounded_global_count(execution).unwrap())
    assert_true(completed_output_available(source))
  }
  for
    (nodes, bytes, work) in [(3, 4106, 4110), (4, 4105, 4110), (4, 4106, 4109)] {
    let one_short : ValueLimits = {
      ..output_values,
      max_nodes: nodes,
      max_text_bytes: bytes,
      max_work: work,
    }
    let (_, execution, source) = bounded_global_count_fixture(
      long_count_key_rows(256),
      keyed=true,
      text_key=true,
      admitted_source=true,
      output_values=one_short,
      max_work=1000,
    )
    let mut rejected = false
    for _ in 0..<400 {
      if !rejected {
        match advance_bounded_global_count(execution, 1).unwrap() {
          BoundedGlobalCountContinue(..) => ()
          BoundedGlobalCountFailed(Capture(CaptureLimit), ..) => rejected = true
          _ => fail("one-short output key budget accepted")
        }
      }
    }
    assert_true(rejected)
    assert_true(cleanup_bounded_global_count(execution).unwrap())
    assert_true(completed_output_available(source))
  }
  // Twelve metadata slots, one retained sort index, and three output cells.
  for (entries, should_complete) in [(16, true), (15, false)] {
    let (_, execution, source) = bounded_global_count_fixture(
      long_count_key_rows(256),
      keyed=true,
      text_key=true,
      admitted_source=true,
      output_values~,
      max_work=1000,
      max_entries=entries,
    )
    let mut terminal = false
    for _ in 0..<400 {
      if !terminal {
        match advance_bounded_global_count(execution, 1).unwrap() {
          BoundedGlobalCountContinue(..) => ()
          BoundedGlobalCountComplete(_, ..) => {
            assert_true(should_complete)
            terminal = true
          }
          BoundedGlobalCountFailed(Rows(RowLimit), ..) => {
            assert_false(should_complete)
            terminal = true
          }
          _ => fail("long output key workspace ended unexpectedly")
        }
      }
    }
    assert_true(terminal)
    assert_true(cleanup_bounded_global_count(execution).unwrap())
    assert_true(completed_output_available(source))
  }
}

///|
test "bounded count stops inside long output key measurement" {
  let (control, execution, source) = bounded_global_count_fixture(
    long_count_key_rows(256),
    keyed=true,
    text_key=true,
    admitted_source=true,
    max_work=1000,
  )
  let mut reached_output = false
  for _ in 0..<300 {
    if !reached_output {
      match advance_bounded_global_count(execution, 1).unwrap() {
        BoundedGlobalCountContinue(..) =>
          reached_output = bounded_global_count_measuring_output(execution)
        _ => fail("long output completed before cancellation")
      }
    }
  }
  assert_true(reached_output)
  assert_true(@bounded.request_cancel(control))
  assert_true(
    advance_bounded_global_count(execution, 1).unwrap()
    is BoundedGlobalCountStopped(_, ..),
  )
  assert_true(cleanup_bounded_global_count(execution).unwrap())
  assert_true(completed_output_available(source))
}

///|
test "raw row table count output recheck stops between text chunks" {
  let (control, execution, source) = bounded_global_count_fixture(
    long_count_key_rows(256),
    keyed=true,
    text_key=true,
    max_work=1000,
  )
  let mut reached_recheck = false
  for _ in 0..<300 {
    if !reached_recheck {
      match advance_bounded_global_count(execution, 1).unwrap() {
        BoundedGlobalCountContinue(..) =>
          reached_recheck = bounded_global_count_rechecking_output(execution)
        _ => fail("raw text completed before stepped output recheck")
      }
    }
  }
  assert_true(reached_recheck)
  // Advance the node check and one TextUnits chunk before cancelling.
  for _ in 0..<2 {
    assert_true(
      advance_bounded_global_count(execution, 1).unwrap()
      is BoundedGlobalCountContinue(..),
    )
  }
  assert_true(bounded_global_count_rechecking_output(execution))
  assert_false(execution.accepted.val)
  assert_true(execution.state.rows.val is None)
  assert_true(
    execution.state.output is Some(output) && output.buffer.rows.is_empty(),
  )
  assert_true(execution.state.output_pending is None)
  assert_true(@bounded.request_cancel(control))
  assert_true(
    advance_bounded_global_count(execution, 1).unwrap()
    is BoundedGlobalCountStopped(_, ..),
  )
  assert_true(cleanup_bounded_global_count(execution).unwrap())
  assert_false(execution.accepted.val)
  assert_true(execution.state.rows.val is None)
  assert_true(execution.state.output is None)
  assert_true(execution.state.output_recheck is None)
  assert_true(execution.state.output_measure is None)
  assert_true(execution.state.output_pending is None)
  assert_true(execution.state.output_row.is_empty())
  assert_eq(execution.state.workspace.live, 0)
  assert_true(completed_output_available(source))
}

///|
test "raw row table count output completes after bounded recheck" {
  let output_values : ValueLimits = {
    ..run_limits().output_values,
    max_nodes: 4,
    max_text_bytes: 4106,
    max_work: 4110,
  }
  for (bytes, should_complete) in [(4106, true), (4105, false)] {
    let (_, execution, source) = bounded_global_count_fixture(
      long_count_key_rows(256),
      keyed=true,
      text_key=true,
      max_work=1000,
      output_values={ ..output_values, max_text_bytes: bytes, },
    )
    let mut terminal = false
    for _ in 0..<400 {
      if !terminal {
        match advance_bounded_global_count(execution, 1).unwrap() {
          BoundedGlobalCountContinue(..) => ()
          BoundedGlobalCountComplete(output, ..) => {
            assert_true(should_complete)
            guard completed_cell(output, 0, 0) is Some(Text(value)) else {
              fail("raw output key missing")
            }
            assert_eq(value.length(), 4096)
            assert_eq(completed_row_count(output), 1)
            terminal = true
          }
          BoundedGlobalCountFailed(Capture(CaptureLimit), ..) => {
            assert_false(should_complete)
            terminal = true
          }
          _ => fail("raw output key ended unexpectedly")
        }
      }
    }
    assert_true(terminal)
    assert_true(cleanup_bounded_global_count(execution).unwrap())
    assert_true(completed_output_available(source))
  }
}

///|
test "raw row table text still requires well-formed Unicode admission" {
  let (_, execution, source) = bounded_global_count_fixture(
    long_count_key_rows(1),
    keyed=true,
    text_key=true,
    malformed_raw_text=true,
  )
  let mut failed = false
  for _ in 0..<100 {
    if !failed {
      match advance_bounded_global_count(execution, 1).unwrap() {
        BoundedGlobalCountContinue(..) => ()
        BoundedGlobalCountFailed(Rows(InvalidRows), ..) => failed = true
        // Invalid UTF-16 is rejected during input-byte admission, before
        // output capture can publish it.
        BoundedGlobalCountFailed(InputLimit, ..) => failed = true
        _ => fail("malformed raw text escaped admission")
      }
    }
  }
  assert_true(failed)
  assert_true(cleanup_bounded_global_count(execution).unwrap())
  assert_true(completed_output_available(source))
}

///|
test "bounded global count admits exact work and workspace limits" {
  // Input name (3), aggregate names and field (12), output names (8),
  // three input rows (3), three count rows (9), and output cells (2).
  let rows = "[{\"id\":null},{\"id\":1},{\"id\":1}]"
  let (_, exact, _) = bounded_global_count_fixture(
    rows,
    max_work=37,
    max_entries=12,
  )
  let mut completed = false
  for _ in 0..<100 {
    if !completed {
      match advance_bounded_global_count(exact, 1).unwrap() {
        BoundedGlobalCountContinue(..) => ()
        BoundedGlobalCountComplete(output, ..) => {
          assert_eq(completed_row_count(output), 1)
          completed = true
        }
        _ => fail("exact global count budget rejected")
      }
    }
  }
  assert_true(completed)
  assert_true(cleanup_bounded_global_count(exact).unwrap())

  for (work, entries) in [(36, 12), (37, 11)] {
    let (_, one_short, source) = bounded_global_count_fixture(
      rows,
      max_work=work,
      max_entries=entries,
    )
    let mut rejected = false
    for _ in 0..<100 {
      if !rejected {
        match advance_bounded_global_count(one_short, 1).unwrap() {
          BoundedGlobalCountContinue(..) => ()
          BoundedGlobalCountFailed(Rows(RowLimit), ..) => rejected = true
          _ => fail("one-short global count budget accepted")
        }
      }
    }
    assert_true(rejected)
    assert_true(cleanup_bounded_global_count(one_short).unwrap())
    assert_true(completed_output_available(source))
  }
}

///|
test "bounded count_if admits exact work and workspace limits" {
  // UTF-8 names: flag twice, hits twice, and n twice = 18 units.
  // Resolution (3), input rows (3), row/call visits (9), output (2) = 17.
  let rows = "[{\"flag\":true},{\"flag\":false},{\"flag\":null}]"
  let (_, exact, source) = bounded_global_count_fixture(
    rows,
    count_if=true,
    max_work=35,
    max_entries=12,
  )
  let mut completed = false
  for _ in 0..<100 {
    if !completed {
      match advance_bounded_global_count(exact, 1).unwrap() {
        BoundedGlobalCountContinue(..) => ()
        BoundedGlobalCountComplete(output, ..) => {
          assert_true(completed_cell(output, 0, 0) is Some(Number(1)))
          assert_true(completed_cell(output, 0, 1) is Some(Number(3)))
          completed = true
        }
        _ => fail("exact count_if budget rejected")
      }
    }
  }
  assert_true(completed)
  assert_true(cleanup_bounded_global_count(exact).unwrap())
  assert_true(completed_output_available(source))

  for (work, entries) in [(34, 12), (35, 11)] {
    let (_, one_short, source) = bounded_global_count_fixture(
      rows,
      count_if=true,
      max_work=work,
      max_entries=entries,
    )
    let mut rejected = false
    for _ in 0..<100 {
      if !rejected {
        match advance_bounded_global_count(one_short, 1).unwrap() {
          BoundedGlobalCountContinue(..) => ()
          BoundedGlobalCountFailed(Rows(RowLimit), ..) => rejected = true
          _ => fail("one-short count_if budget accepted")
        }
      }
    }
    assert_true(rejected)
    assert_true(cleanup_bounded_global_count(one_short).unwrap())
    assert_true(completed_output_available(source))
  }
}

///|
test "direct count-if retains nullable Boolean results and input quota after scalar quoting" {
  for refuse in [false, true] {
    let input = {
      ..run_limits().input_values,
      max_nodes: if refuse {
        1
      } else {
        run_limits().input_values.max_nodes
      },
    }
    let (_, active, original) = bounded_global_count_fixture(
      "[{\"flag\":null},{\"flag\":true},{\"flag\":false},{\"flag\":true}]",
      count_if=true,
      input_values=input,
      max_work=1000,
    )
    let mut done = false
    let mut previous = 0L
    for _ in 0..<1000 {
      if !done {
        match advance_bounded_global_count(active, 1).unwrap() {
          BoundedGlobalCountContinue(work~, ..) => {
            assert_true(work >= previous && work - previous <= 1L)
            previous = work
          }
          BoundedGlobalCountComplete(output, ..) => {
            assert_false(refuse)
            assert_eq(completed_row_count(output), 1)
            assert_true(completed_cell(output, 0, 0) is Some(Number(2)))
            assert_true(completed_cell(output, 0, 1) is Some(Number(4)))
            done = true
          }
          BoundedGlobalCountFailed(InputLimit, ..) => {
            assert_true(refuse)
            done = true
          }
          _ => fail("direct count-if did not reach its original outcome")
        }
      }
    }
    assert_true(done)
    assert_true(cleanup_bounded_global_count(active).unwrap())
    assert_true(completed_output_available(original))
  }
}

///|
test "COUNT funds the complete measured row before transfer and preserves refusal custody" {
  for empty in [false, true] {
    for (refuse, close) in [(false, false), (true, false), (false, true)] {
      let calls = Ref(0)
      let before_transfer = Ref(true)
      let active : Ref[BoundedGlobalCountExecution?] = Ref(None)
      let (_, execution, source) = bounded_global_count_fixture(
        if empty {
          "[]"
        } else {
          "[{\"id\":null},{\"id\":1},{\"id\":1}]"
        },
        max_work=1000,
        output_funding=Some((retained, execution) => {
          calls.val += 1
          before_transfer.val = before_transfer.val &&
            retained > 0L &&
            execution >= retained &&
            active.val
            .map(value => {
              value.state.output_row.length() == 2 &&
              value.state.output
              .map(output => {
                output.buffer.rows.is_empty() && output.buffer.budget.nodes > 0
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
      )
      active.val = Some(execution)
      let mut done = false
      for _ in 0..<1000 {
        if !done {
          match advance_bounded_global_count(execution, 1).unwrap() {
            BoundedGlobalCountContinue(..) => ()
            BoundedGlobalCountComplete(output, ..) => {
              assert_false(refuse || close)
              assert_eq(completed_row_count(output), 1)
              assert_true(
                match completed_cell(output, 0, 0) {
                  Some(Number(n)) => n == (if empty { 0.0 } else { 3.0 })
                  _ => false
                },
              )
              assert_true(
                match completed_cell(output, 0, 1) {
                  Some(Number(n)) => n == (if empty { 0.0 } else { 2.0 })
                  _ => false
                },
              )
              done = true
            }
            BoundedGlobalCountFailed(Capture(CaptureLimit), ..) => {
              assert_true(refuse || close)
              done = true
            }
            _ =>
              fail("COUNT did not retain the original output funding outcome")
          }
        }
      }
      assert_true(done)
      assert_true(calls.val > 0 && calls.val <= 2)
      assert_true(before_transfer.val)
      assert_true(cleanup_bounded_global_count(execution).unwrap())
      assert_true(completed_output_available(source))
    }
  }
}
