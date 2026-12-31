///|
fn bounded_append_source(
  rows : String,
  schema~ : String = "{\"id\":{\"type\":\"number\",\"nullable\":false}}",
) -> (@lower.BoundPrepared, CompletedOutput) raise {
  let owner = bound_pipeline(
    "[{\"values\":{\"schema\":" +
    schema +
    ",\"rows\":" +
    rows +
    "},\"as\":\"source\"}]",
  )
  let generated = prepare_generated_sequence(
    registered_relation_contracts(),
    prepared_sequence(owner),
    [],
    ["values_0"],
    10000,
    1000,
  ).unwrap()
  let completed = execute_generated_sequence(
    generated,
    [],
    compute_test_limits(),
  ).unwrap()
  (owner, completed_output(completed, @pipeline.Step(0)).unwrap())
}

///|
fn bounded_append_fixture(
  max_work~ : Int32 = 1000,
  max_entries~ : Int32 = 100,
  left_schema~ : String = "{\"id\":{\"type\":\"number\",\"nullable\":false}}",
  right_schema~ : String = "{\"id\":{\"type\":\"number\",\"nullable\":false}}",
  left_rows~ : String = "[{\"id\":1},{\"id\":2}]",
  right_rows~ : String = "[{\"id\":3}]",
  input_nodes~ : Int32 = 1000,
  name_bytes~ : Int32 = 1000,
  output_values~ : ValueLimits = run_limits().output_values,
  selected~ : Bool = false,
  left_live~ : Ref[Bool]? = None,
  right_live~ : Ref[Bool]? = None,
  reserve~ : ((Int64) -> Result[Unit, WorkspaceGrowthIssue])? = None,
  ceiling~ : Int64? = None,
  supplied~ : ((Array[TrustedOutputInput]) -> Array[TrustedOutputInput])? = None,
) -> (
  @bounded.Control,
  Result[BoundedAppendExecution, BoundedAppendIssue],
  Array[ProducerRead],
) raise {
  let (left_owner, left_output) = bounded_append_source(
    left_rows,
    schema=left_schema,
  )
  let left_output = match left_live {
    Some(live) => restrict_completed_output(left_output, fn() { live.val })
    None => left_output
  }
  let (right_owner, right_output) = bounded_append_source(
    right_rows,
    schema=right_schema,
  )
  let right_output = match right_live {
    Some(live) => restrict_completed_output(right_output, fn() { live.val })
    None => right_output
  }
  let left_producer = @pipeline.produced_input(
    @lower.pipeline(@lower.bound_preparation(left_owner)),
    @pipeline.Step(0),
  ).unwrap()
  let right_producer = @pipeline.produced_input(
    @lower.pipeline(@lower.bound_preparation(right_owner)),
    @pipeline.Step(0),
  ).unwrap()
  let checked = @pipeline.check_with_evidence(
    input_cursor("[{\"from\":\"l\",\"append\":{\"with\":\"r\"}}]"),
    [
      ("l", @pipeline.ProducedInput(left_producer)),
      ("r", @pipeline.ProducedInput(right_producer)),
    ],
    None,
    None,
    {
      max_steps: 10,
      max_work: 10000,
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
      max_work: 1000,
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
    ["append_0"],
    10000,
    1000,
  ).unwrap()
  let generated = if selected {
    select_generated_sequence_step(generated, 0).unwrap()
  } else {
    generated
  }
  let generated = match ceiling {
    Some(value) =>
      constrain_generated_expansion_output(generated, 0, value).unwrap()
    None => generated
  }
  let generated = match reserve {
    Some(reserve) =>
      bind_generated_workspace_growth(
        generated,
        {
          rows: { ..run_limits(), operation_entries: max_entries, },
          max_work,
          max_frames: 100,
        },
        1048576L,
        reserve,
        meter_retained_outputs=true,
      ).unwrap()
    None => generated
  }
  let left = prepare_producer_read(
    receiver,
    bind_completed_input(receiver, 0, left_owner, left_output).unwrap(),
    100,
    10000,
  ).unwrap()
  let right = prepare_producer_read(
    receiver,
    bind_completed_input(receiver, 1, right_owner, right_output).unwrap(),
    100,
    10000,
  ).unwrap()
  let control = @bounded.control()
  let (left_input, right_input) = match supplied {
    None =>
      (
        trusted_output_relation_input(left),
        trusted_output_relation_input(right),
      )
    Some(select) => {
      let reads = [left_rows, right_rows].mapi((index, wire) => {
        let rows = capture_input(
          receiver,
          index,
          @decode.elements(input_cursor(wire)).unwrap(),
          max_rows=3,
          run_limits().input_values,
        ).unwrap()
        trusted_output_supplied_relation_input(
          prepare_supplied_relation_read(receiver, index, rows, () => true).unwrap(),
        )
      })
      let selected = select(reads)
      (selected[0], selected[1])
    }
  }
  let execution = start_bounded_append(
    control,
    generated,
    left_input,
    right_input,
    3,
    {
      max_nodes: input_nodes,
      max_text_bytes: 10000,
      max_depth: 100,
      max_work: 10000,
    },
    output_values,
    max_work,
    100,
    max_entries,
    name_bytes,
  )
  (control, execution, [left, right])
}

///|
test "bounded append accepts the original supplied ports and rejects their exchange" {
  let (_, selected, _) = bounded_append_fixture(supplied=Some(reads => reads))
  let active = selected.unwrap()
  let mut completed = false
  for _ in 0..<1000 {
    match advance_bounded_append(active, 1).unwrap() {
      BoundedAppendContinue(..) => ()
      BoundedAppendComplete(output, ..) => {
        assert_eq(completed_row_count(output), 3)
        for index in 0..<3 {
          assert_eq(
            completed_output_row_wire(output, index, 10000, 1000, 100).unwrap(),
            "{\"id\":" + (index + 1).to_string() + "}",
          )
        }
        completed = true
        break
      }
      _ => fail("the supplied Append must use both original receiving ports")
    }
  }
  assert_true(completed)
  assert_true(cleanup_bounded_append(active).unwrap())
  let (_, exchanged, _) = bounded_append_fixture(
    supplied=Some(reads => [reads[1], reads[0]]),
  )
  assert_true(exchanged is Err(InvalidExecution))
}

///|
test "bounded append enforces its exact output ceiling before constructing rows" {
  let (_, short, inputs) = bounded_append_fixture(ceiling=Some(2L))
  assert_true(short is Err(Rows(RowLimit)))
  for input in inputs {
    assert_true(producer_read_available(input))
  }
  let (_, exact, _) = bounded_append_fixture(ceiling=Some(3L))
  let execution = exact.unwrap()
  let mut complete = false
  for _ in 0..<1000 {
    match advance_bounded_append(execution, 1).unwrap() {
      BoundedAppendContinue(..) => ()
      BoundedAppendComplete(output, ..) => {
        assert_eq(completed_row_count(output), 3)
        complete = true
        break
      }
      _ => fail("exact checked Append ceiling refused")
    }
  }
  assert_true(complete)
  assert_true(cleanup_bounded_append(execution).unwrap())
}

///|
test "bounded append admits both input occurrences cumulatively" {
  let (_, zero, _) = bounded_append_fixture(input_nodes=0)
  let rejected = zero.unwrap()
  let mut failed = false
  for _ in 0..<100 {
    if !failed {
      match advance_bounded_append(rejected, 1).unwrap() {
        BoundedAppendFailed(InputLimit, ..) => failed = true
        BoundedAppendContinue(..) => ()
        _ => fail("zero input budget accepted")
      }
    }
  }
  assert_true(failed)
  assert_true(cleanup_bounded_append(rejected).unwrap())
  let (_, exact, _) = bounded_append_fixture(input_nodes=6)
  let execution = exact.unwrap()
  let mut complete = false
  for _ in 0..<100 {
    if !complete {
      match advance_bounded_append(execution, 1).unwrap() {
        BoundedAppendComplete(_, ..) => complete = true
        BoundedAppendContinue(..) => ()
        _ => fail("exact input budget rejected")
      }
    }
  }
  assert_true(complete)
  assert_true(cleanup_bounded_append(execution).unwrap())
  let (_, short, _) = bounded_append_fixture(input_nodes=5)
  let rejected = short.unwrap()
  failed = false
  for _ in 0..<100 {
    if !failed {
      match advance_bounded_append(rejected, 1).unwrap() {
        BoundedAppendFailed(InputLimit, ..) => failed = true
        BoundedAppendContinue(..) => ()
        _ => fail("one-short input budget accepted")
      }
    }
  }
  assert_true(failed)
  assert_true(cleanup_bounded_append(rejected).unwrap())
}

///|
test "bounded append admits nested input values incrementally" {
  let schema = "{\"id\":{\"type\":\"array\",\"nullable\":false,\"items\":{\"type\":\"number\",\"nullable\":false}}}"
  let (_, exact, _) = bounded_append_fixture(
    left_schema=schema,
    right_schema=schema,
    left_rows="[{\"id\":[1,2]}]",
    right_rows="[{\"id\":[3,4]}]",
    input_nodes=8,
  )
  let execution = exact.unwrap()
  let mut complete = false
  let mut polls = 0
  while !complete && polls < 100 {
    polls += 1
    match advance_bounded_append(execution, 1).unwrap() {
      BoundedAppendComplete(_, ..) => complete = true
      BoundedAppendContinue(..) => ()
      _ => fail("exact nested input budget rejected")
    }
  }
  assert_true(complete)
  assert_true(polls > 10)
  assert_true(cleanup_bounded_append(execution).unwrap())
  let (_, short, _) = bounded_append_fixture(
    left_schema=schema,
    right_schema=schema,
    left_rows="[{\"id\":[1,2]}]",
    right_rows="[{\"id\":[3,4]}]",
    input_nodes=7,
  )
  let rejected = short.unwrap()
  let mut failed = false
  for _ in 0..<100 {
    if !failed {
      match advance_bounded_append(rejected, 1).unwrap() {
        BoundedAppendFailed(InputLimit, ..) => failed = true
        BoundedAppendContinue(..) => ()
        _ => fail("one-short nested input budget accepted")
      }
    }
  }
  assert_true(failed)
  assert_true(cleanup_bounded_append(rejected).unwrap())
}

///|
test "bounded append stops during nested input admission" {
  let schema = "{\"id\":{\"type\":\"array\",\"nullable\":false,\"items\":{\"type\":\"number\",\"nullable\":false}}}"
  let (control, started, inputs) = bounded_append_fixture(
    left_schema=schema,
    right_schema=schema,
    left_rows="[{\"id\":[1,2]}]",
    right_rows="[{\"id\":[3,4]}]",
  )
  let execution = started.unwrap()
  finish_binary_port_fixture(Append(execution)) |> ignore
  for _ in 0..<2 {
    assert_true(
      advance_bounded_append(execution, 1).unwrap() is BoundedAppendContinue(..),
    )
  }
  let scan = bounded_append_state(execution).input_scan
  assert_true(scan.frames.length() > 0)
  assert_true(scan.workspace.live >= scan.frames.length())
  assert_true(@bounded.request_cancel(control))
  assert_true(
    advance_bounded_append(execution, 1).unwrap() is BoundedAppendStopped(_),
  )
  assert_true(cleanup_bounded_append(execution).unwrap())
  assert_eq(scan.frames.length(), 0)
  assert_eq(scan.workspace.live, 0)
  assert_false(cleanup_bounded_append(execution).unwrap())
  assert_eq(scan.workspace.live, 0)
  assert_true(producer_read_available(inputs[0]))
  assert_true(producer_read_available(inputs[1]))
}

///|
test "bounded append drops text and vector scan frames after cancellation" {
  let text_schema = "{\"id\":{\"type\":\"string\",\"nullable\":false}}"
  let object_schema = "{\"id\":{\"type\":\"object\",\"nullable\":false,\"fields\":{\"x\":{\"type\":\"string\",\"nullable\":false}}}}"
  let vector_schema = "{\"id\":{\"type\":\"vector\",\"nullable\":false,\"dimensions\":2}}"
  for
    (schema, rows) in [
      (text_schema, "[{\"id\":{\"literal\":\"long value\"}}]"),
      (object_schema, "[{\"id\":{\"literal\":{\"x\":\"value\"}}}]"),
      (vector_schema, "[{\"id\":{\"literal\":[1,2]}}]"),
    ] {
    let (control, started, inputs) = bounded_append_fixture(
      left_schema=schema,
      right_schema=schema,
      left_rows=rows,
      right_rows=rows,
    )
    let execution = started.unwrap()
    finish_binary_port_fixture(Append(execution)) |> ignore
    for _ in 0..<2 {
      assert_true(
        advance_bounded_append(execution, 1).unwrap()
        is BoundedAppendContinue(..),
      )
    }
    let scan = bounded_append_state(execution).input_scan
    assert_true(scan.frames.length() > 0)
    assert_true(@bounded.request_cancel(control))
    assert_true(
      advance_bounded_append(execution, 1).unwrap()
      is BoundedAppendStopped(@bounded.Cancelled, ..),
    )
    assert_true(cleanup_bounded_append(execution).unwrap())
    assert_eq(scan.frames.length(), 0)
    assert_eq(scan.workspace.live, 0)
    assert_true(producer_read_available(inputs[0]))
    assert_true(producer_read_available(inputs[1]))
  }
}

///|
test "bounded append releases active scan frames on work failure" {
  let schema = "{\"id\":{\"type\":\"array\",\"nullable\":false,\"items\":{\"type\":\"number\",\"nullable\":false}}}"
  let (_, started, _) = bounded_append_fixture(
    max_work=2,
    left_schema=schema,
    right_schema=schema,
    left_rows="[{\"id\":[1,2]}]",
    right_rows="[{\"id\":[3,4]}]",
  )
  let execution = started.unwrap()
  finish_binary_port_fixture(Append(execution)) |> ignore
  for _ in 0..<2 {
    assert_true(
      advance_bounded_append(execution, 1).unwrap() is BoundedAppendContinue(..),
    )
  }
  let scan = bounded_append_state(execution).input_scan
  assert_true(scan.frames.length() > 0)
  assert_true(
    advance_bounded_append(execution, 1).unwrap()
    is BoundedAppendFailed(Rows(RowLimit), ..),
  )
  assert_true(cleanup_bounded_append(execution).unwrap())
  assert_eq(scan.frames.length(), 0)
  assert_eq(scan.workspace.live, 0)
}

///|
test "bounded append releases sibling scan frames on value failure" {
  let schema = "{\"id\":{\"type\":\"array\",\"nullable\":false,\"items\":{\"type\":\"array\",\"nullable\":false,\"items\":{\"type\":\"number\",\"nullable\":false}}}}"
  let (_, started, inputs) = bounded_append_fixture(
    input_nodes=4,
    left_schema=schema,
    right_schema=schema,
    left_rows="[{\"id\":[[1,2],[3,4]]}]",
    right_rows="[{\"id\":[[5,6],[7,8]]}]",
  )
  let execution = started.unwrap()
  finish_binary_port_fixture(Append(execution)) |> ignore
  let scan = bounded_append_state(execution).input_scan
  let mut failed = false
  for _ in 0..<20 {
    if !failed {
      match advance_bounded_append(execution, 1).unwrap() {
        BoundedAppendContinue(..) => ()
        BoundedAppendFailed(InputLimit, ..) => failed = true
        _ => fail("nested value limit did not fail")
      }
    }
  }
  assert_true(failed)
  assert_true(scan.frames.length() > 0)
  assert_true(cleanup_bounded_append(execution).unwrap())
  assert_eq(scan.frames.length(), 0)
  assert_eq(scan.workspace.live, 0)
  assert_true(producer_read_available(inputs[0]))
  assert_true(producer_read_available(inputs[1]))
}

///|
test "binary input scan releases a frame after partial workspace failure" {
  let schema = "{\"id\":{\"type\":\"array\",\"nullable\":false,\"items\":{\"type\":\"number\",\"nullable\":false}}}"
  let (parent_control, started, inputs) = bounded_append_fixture(
    left_schema=schema,
    right_schema=schema,
    left_rows="[{\"id\":[1,2]}]",
    right_rows="[{\"id\":[3,4]}]",
  )
  let execution = started.unwrap()
  let limits = bounded_append_state(execution).input_scan.budget.limits
  let workspace = row_workspace(1)
  let control : ControlBudget = { remaining: 100, max_frames: 10, }
  let scan = binary_binding_input_scan(
    CompletedRelation(inputs[0]),
    CompletedRelation(inputs[1]),
    limits,
    control,
    workspace,
  ).unwrap()
  assert_true(advance_binary_input_scan(scan) is Ok(false))
  assert_true(advance_binary_input_scan(scan) is Err(WorkspaceLimit))
  assert_eq(scan.frames.length(), 1)
  assert_eq(workspace.live, 1)
  cleanup_binary_input_scan(scan)
  assert_eq(scan.frames.length(), 0)
  assert_eq(workspace.live, 0)
  cleanup_binary_input_scan(scan)
  assert_eq(workspace.live, 0)
  assert_true(producer_read_available(inputs[0]))
  assert_true(producer_read_available(inputs[1]))
  assert_true(@bounded.request_cancel(parent_control))
  assert_true(
    advance_bounded_append(execution, 1).unwrap()
    is BoundedAppendStopped(@bounded.Cancelled, ..),
  )
  assert_true(cleanup_bounded_append(execution).unwrap())
}

///|
test "bounded append preserves order across quantum-one resumes" {
  let (_, started, _) = bounded_append_fixture()
  let execution = started.unwrap()
  let mut done = false
  let mut accepted : CompletedOutput? = None
  let mut polls = 0
  let mut progress = 0L
  let mut work = 0L
  while !done && polls < 100 {
    polls += 1
    match advance_bounded_append(execution, 1).unwrap() {
      BoundedAppendContinue(progress=next_progress, work=next_work) => {
        assert_true(next_work - work <= 1L)
        progress = next_progress
        work = next_work
      }
      BoundedAppendComplete(output, progress=next_progress, work=next_work) => {
        assert_true(next_work - work <= 1L)
        progress = next_progress
        work = next_work
        assert_eq(completed_row_count(output), 3)
        assert_true(completed_cell(output, 0, 0) is Some(Number(1)))
        assert_true(completed_cell(output, 1, 0) is Some(Number(2)))
        assert_true(completed_cell(output, 2, 0) is Some(Number(3)))
        accepted = Some(output)
        done = true
      }
      _ => fail("bounded append did not complete")
    }
  }
  assert_true(done)
  assert_eq(progress, 3L)
  assert_true(work > 3L)
  assert_true(cleanup_bounded_append(execution).unwrap())
  guard accepted is Some(output) else { fail("append output was not accepted") }
  assert_eq(completed_row_count(output), 3)
  assert_true(completed_cell(output, 2, 0) is Some(Number(3)))
}

///|
test "bounded append admits independently calculated work and workspace" {
  // One name costs 1 + 2 control units. Three rows cost two units each.
  // Input admission adds 17 row, field and text transitions: 26 total.
  let (_, exact, _) = bounded_append_fixture(max_work=26, max_entries=10)
  let execution = exact.unwrap()
  let mut done = false
  while !done {
    match advance_bounded_append(execution, 1).unwrap() {
      BoundedAppendContinue(..) => ()
      BoundedAppendComplete(_, ..) => done = true
      _ => fail("exact append resource boundary failed")
    }
  }
  assert_true(cleanup_bounded_append(execution).unwrap())
  let (_, short_work, _) = bounded_append_fixture(max_work=25, max_entries=10)
  let rejected_work = short_work.unwrap()
  let mut failed_work = false
  while !failed_work {
    match advance_bounded_append(rejected_work, 1).unwrap() {
      BoundedAppendContinue(..) => ()
      BoundedAppendFailed(Rows(RowLimit), ..) => failed_work = true
      _ => fail("one-short append work had another outcome")
    }
  }
  assert_true(cleanup_bounded_append(rejected_work).unwrap())
  let (_, short_space, _) = bounded_append_fixture(max_work=26, max_entries=9)
  let rejected_space = short_space.unwrap()
  let mut failed_space = false
  while !failed_space {
    match advance_bounded_append(rejected_space, 1).unwrap() {
      BoundedAppendContinue(..) => ()
      BoundedAppendFailed(Rows(RowLimit), ..) => failed_space = true
      _ => fail("one-short append workspace had another outcome")
    }
  }
  assert_true(cleanup_bounded_append(rejected_space).unwrap())
}

///|
test "bounded append stops after row progress and discards partial output" {
  let (control, started, _) = bounded_append_fixture()
  let execution = started.unwrap()
  let mut progressed = false
  while !progressed {
    match advance_bounded_append(execution, 1).unwrap() {
      BoundedAppendContinue(progress~, ..) => progressed = progress > 0L
      _ => fail("append completed before cancellation")
    }
  }
  assert_true(@bounded.request_cancel(control))
  assert_true(
    advance_bounded_append(execution, 1).unwrap() is BoundedAppendStopped(_),
  )
  assert_true(cleanup_bounded_append(execution).unwrap())
}

///|
test "bounded append aligns nullable fields in authored left order" {
  let (_, started, _) = bounded_append_fixture(
    left_schema="{\"id\":{\"type\":\"number\",\"nullable\":false},\"tag\":{\"type\":\"string\",\"nullable\":true}}",
    right_schema="{\"tag\":{\"type\":\"string\",\"nullable\":true},\"id\":{\"type\":\"number\",\"nullable\":false}}",
    left_rows="[{\"id\":1,\"tag\":null}]",
    right_rows="[{\"tag\":{\"literal\":\"right\"},\"id\":2}]",
  )
  let execution = started.unwrap()
  let mut done = false
  while !done {
    match advance_bounded_append(execution, 1).unwrap() {
      BoundedAppendContinue(..) => ()
      BoundedAppendComplete(output, ..) => {
        assert_eq(completed_column_name(output, 0), Some("id"))
        assert_eq(completed_column_name(output, 1), Some("tag"))
        assert_true(completed_cell(output, 0, 0) is Some(Number(1)))
        assert_true(completed_cell(output, 0, 1) is Some(Null))
        assert_true(completed_cell(output, 1, 0) is Some(Number(2)))
        assert_true(completed_cell(output, 1, 1) is Some(Text("right")))
        done = true
      }
      _ => fail("aligned append did not complete")
    }
  }
  assert_true(cleanup_bounded_append(execution).unwrap())
}

///|
test "bounded Append refuses original output funding before persistent row transfer" {
  let requests : Array[Int64] = []
  let (_, started, _) = bounded_append_fixture(
    reserve=Some(bytes => {
      requests.push(bytes)
      Err(WorkspaceUnavailable)
    }),
  )
  let execution = started.unwrap()
  let mut failed = false
  for _ in 0..<1000 {
    if failed {
      break
    }
    match advance_bounded_append(execution, 1).unwrap() {
      BoundedAppendContinue(..) => ()
      BoundedAppendFailed(Capture(CaptureLimit), ..) => failed = true
      _ => fail("unfunded Append output must not complete")
    }
  }
  assert_true(failed)
  assert_eq(requests.length(), 1)
  assert_true(requests[0] > 0L)
  let output = execution.state.output.unwrap()
  assert_true(output.buffer.rows.is_empty())
  assert_true(output.buffer.presence_rows.is_empty())
  assert_eq(output.buffer.budget.retention_funded, 0L)
  assert_true(cleanup_bounded_append(execution).unwrap())
  assert_false(bounded_append_cleanup_pending(execution))
}

///|
test "bounded Append reclaims unaccepted output when its sibling retires during funding" {
  for funding_left in [false, true] {
    for revoke in [false, true] {
      for quantum in [1, 1000] {
        let left_live = Ref(true)
        let right_live = Ref(true)
        let active : Ref[BoundedAppendExecution?] = Ref(None)
        let requests : Array[Int64] = []
        let (_, started, inputs) = bounded_append_fixture(
          left_rows=if funding_left { "[{\"id\":1}]" } else { "[]" },
          right_rows=if funding_left { "[]" } else { "[{\"id\":3}]" },
          left_live=Some(left_live),
          right_live=Some(right_live),
          reserve=Some(bytes => {
            if active.val is Some(running) &&
              running.state.phase is CommitRow &&
              running.state.on_left == funding_left {
              requests.push(bytes)
              if revoke {
                let sibling = if funding_left { right_live } else { left_live }
                sibling.val = false
              }
            }
            Ok(())
          }),
        )
        let execution = started.unwrap()
        active.val = Some(execution)
        let state = execution.state
        let output = state.output.unwrap()
        let mut continued = 0
        let mut terminal = false
        for _ in 0..<1000 {
          match advance_bounded_append(execution, quantum).unwrap() {
            BoundedAppendContinue(..) => continued += 1
            BoundedAppendComplete(completed, progress~, ..) => {
              assert_false(revoke)
              assert_eq(progress, 1L)
              assert_eq(completed_row_count(completed), 1)
              let expected = if funding_left { 1.0 } else { 3.0 }
              assert_true(
                completed_cell(completed, 0, 0) is Some(Number(id)) &&
                id == expected,
              )
              terminal = true
              break
            }
            BoundedAppendFailed(InvalidExecution, ..) => {
              assert_true(revoke)
              // Funding can finish a private row before the next check. Only
              // accepted output can hand a row store to the receiver.
              assert_false(state.accepted.val)
              assert_true(state.rows.val is None)
              terminal = true
              break
            }
            _ => fail("unexpected Append outcome after funding")
          }
        }
        active.val = None
        assert_true(terminal)
        assert_true(requests.length() > 0)
        assert_true(requests[0] > 0L)
        if quantum == 1 {
          assert_true(continued > 0)
        }
        assert_eq(producer_read_available(inputs[0]), funding_left || !revoke)
        assert_eq(producer_read_available(inputs[1]), !funding_left || !revoke)
        assert_true(cleanup_bounded_append(execution).unwrap())
        assert_false(bounded_append_cleanup_pending(execution))
        assert_eq(state.workspace.live, 0)
        assert_true(state.input_scan.frames.is_empty())
        assert_true(state.output is None)
        assert_false(cleanup_bounded_append(execution).unwrap())
        if revoke {
          assert_true(state.rows.val is None)
          assert_true(output.buffer.rows.is_empty())
          assert_true(output.buffer.presence_rows.is_empty())
          assert_false(output.buffer.open)
          assert_false(output.buffer.reading)
          assert_false(state.live.val)
        }
      }
    }
  }
}
