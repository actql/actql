///|
fn bounded_join_fixture(
  left_rows~ : String = "[{\"id\":1,\"v\":10}]",
  right_rows~ : String = "[{\"id\":1,\"v\":20}]",
  kind~ : String = "inner",
  options~ : String = "",
  key_type~ : String = "number",
  value_type~ : String = "number",
  max_work~ : Int32 = 100000,
  max_entries~ : Int32 = 1000,
  output_nodes~ : Int32 = 1000,
  output_values~ : ValueLimits = run_limits().output_values,
  name_bytes~ : Int32 = 10000,
  right_name~ : String = "r",
  key_name~ : String = "id",
  reserve~ : ((Int64) -> Result[Unit, WorkspaceGrowthIssue])? = None,
  left_current~ : (() -> Bool)? = None,
  right_current~ : (() -> Bool)? = None,
  supplied_right~ : Bool = false,
  synchronous_join~ : Bool = false,
  prefix_with_later_input~ : Bool = false,
  join_keys~ : String = "[{\"left\":\"id\",\"right\":\"id\"}]",
) -> (@bounded.Control, BoundedJoinExecution, Array[ProducerRead]) raise {
  let schema = "{\"id\":{\"type\":\"" +
    key_type +
    "\",\"nullable\":true},\"v\":{\"type\":\"" +
    value_type +
    "\",\"nullable\":false}}"
  let schema = schema.replace_all(old="\"id\"", new="\"" + key_name + "\"")
  let left_rows = left_rows.replace_all(
    old="\"id\"",
    new="\"" + key_name + "\"",
  )
  let right_rows = right_rows.replace_all(
    old="\"id\"",
    new="\"" + key_name + "\"",
  )
  let (left_owner, left_output) = bounded_cross_source(schema, left_rows)
  let (right_owner, right_output) = bounded_cross_source(schema, right_rows)
  let left_output = match left_current {
    None => left_output
    Some(current) => restrict_completed_output(left_output, current)
  }
  let right_output = match right_current {
    None => right_output
    Some(current) => restrict_completed_output(right_output, current)
  }
  let producer = fn(owner) {
    @pipeline.produced_input(
      @lower.pipeline(@lower.bound_preparation(owner)),
      @pipeline.Step(0),
    ).unwrap()
  }
  let projection = if kind == "semi" || kind == "anti" {
    "{\"k\":\"left.id\",\"l\":\"left.v\"}"
  } else {
    "{\"k\":\"left.id\",\"l\":\"left.v\",\"" + right_name + "\":\"right.v\"}"
  }
  let pipeline_wire = "[{\"from\":\"l\",\"join\":{\"with\":\"r\",\"kind\":\"" +
    kind +
    "\",\"on\":" +
    join_keys +
    "," +
    "\"select\":" +
    projection +
    options +
    "}}]"
  let inputs = [
    ("l", @pipeline.ProducedInput(producer(left_owner))),
    ("r", @pipeline.ProducedInput(producer(right_owner))),
  ]
  let program = if prefix_with_later_input {
    inputs.push(("later", @pipeline.ProducedInput(producer(right_owner))))
    pipeline_wire.unsafe_substring(start=0, end=pipeline_wire.length() - 1) +
    ",{\"from\":\"later\",\"select\":[\"id\"]}]"
  } else {
    pipeline_wire
  }
  let checked = @pipeline.check_with_evidence(
    input_cursor(
      program
      .replace_all(old="\"id\"", new="\"" + key_name + "\"")
      .replace_all(old="left.id", new="left." + key_name),
    ),
    inputs,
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
    [if prefix_with_later_input { "select_1" } else { "join_0" }],
    100000,
    10000,
  ).unwrap()
  let generated = if prefix_with_later_input {
    assert_eq(
      @lower.preparation_input_count(@lower.bound_preparation(receiver)),
      3,
    )
    select_generated_sequence_prefix(generated, 0).unwrap()
  } else {
    generated
  }
  let generated = match reserve {
    Some(reserve) =>
      bind_generated_workspace_growth(
        generated,
        { rows: run_limits(), max_work, max_frames: 100, },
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
  let right_input = if supplied_right {
    let rows = capture_input(
      receiver,
      1,
      @decode.elements(input_cursor(right_rows)).unwrap(),
      max_rows=100,
      run_limits().input_values,
    ).unwrap()
    let read = prepare_supplied_relation_read(
      receiver,
      1,
      rows,
      right_current.unwrap_or(() => true),
      synchronous_join~,
    ).unwrap()
    trusted_output_supplied_relation_input(read)
  } else {
    trusted_output_relation_input(right)
  }
  let execution = start_bounded_join(
    control,
    generated,
    trusted_output_relation_input(left),
    right_input,
    100,
    run_limits().input_values,
    { ..output_values, max_nodes: output_nodes, },
    max_work,
    100,
    max_entries,
    name_bytes,
  ).unwrap()
  (control, execution, [left, right])
}

///|
fn finish_bounded_join_test(
  execution : BoundedJoinExecution,
  quantum~ : Int32 = 1,
  from_work~ : Int64 = 0L,
) -> Result[CompletedOutput, BoundedJoinIssue] raise {
  let mut previous_work = from_work
  for _ in 0..<100000 {
    match advance_bounded_join(execution, quantum).unwrap() {
      BoundedJoinContinue(work~, ..) => {
        assert_true(work > previous_work)
        assert_true(work - previous_work <= quantum.to_int64())
        previous_work = work
      }
      BoundedJoinComplete(output, work~, ..) => {
        assert_true(work - previous_work <= quantum.to_int64())
        return Ok(output)
      }
      BoundedJoinFailed(issue, ..) => return Err(issue)
      _ => fail("unexpected join stop")
    }
  }
  fail("join did not terminate within its finite fixture bound")
}

///|
test "a singleton Join prefix borrows only its two original ports" {
  let (_, execution, _) = bounded_join_fixture(prefix_with_later_input=true)
  let output = finish_bounded_join_test(execution).unwrap()
  assert_eq(completed_row_count(output), 1)
  let row = Array::makei(3, column => completed_cell(output, 0, column).unwrap())
  assert_true(
    join_numeric_rows_equal([row], [[Number(1), Number(10), Number(20)]]),
  )
  assert_true(cleanup_bounded_join(execution).unwrap())
}

///|
test "bounded joins preserve pair order and null extension at every quantum" {
  for quantum in [1, 7, 128] {
    for
      (kind, expected) in [
        (
          "inner",
          [
            [Number(1), Number(10), Number(20)],
            [Number(1), Number(10), Number(21)],
            [Number(1), Number(11), Number(20)],
            [Number(1), Number(11), Number(21)],
          ],
        ),
        (
          "left",
          [
            [Number(1), Number(10), Number(20)],
            [Number(1), Number(10), Number(21)],
            [Null, Number(12), Null],
            [Number(1), Number(11), Number(20)],
            [Number(1), Number(11), Number(21)],
          ],
        ),
        (
          "full",
          [
            [Number(1), Number(10), Number(20)],
            [Number(1), Number(10), Number(21)],
            [Null, Number(12), Null],
            [Number(1), Number(11), Number(20)],
            [Number(1), Number(11), Number(21)],
            [Null, Null, Number(22)],
            [Null, Null, Number(23)],
          ],
        ),
        ("semi", [[Number(1), Number(10)], [Number(1), Number(11)]]),
        ("anti", [[Null, Number(12)]]),
      ] {
      let (_, execution, reads) = bounded_join_fixture(
        left_rows="[{\"id\":1,\"v\":10},{\"id\":null,\"v\":12},{\"id\":1,\"v\":11}]",
        right_rows="[{\"id\":1,\"v\":20},{\"id\":null,\"v\":22},{\"id\":1,\"v\":21},{\"id\":2,\"v\":23}]",
        kind~,
      )
      let output = finish_bounded_join_test(execution, quantum~).unwrap()
      let rows = Array::makei(completed_row_count(output), row => {
        Array::makei(expected[0].length(), column => {
          completed_cell(output, row, column).unwrap()
        })
      })
      assert_true(join_numeric_rows_equal(rows, expected))
      assert_true(cleanup_bounded_join(execution).unwrap())
      assert_eq(execution.state.workspace.live, 0)
      assert_true(producer_read_available(reads[0]))
      assert_true(producer_read_available(reads[1]))
    }
  }
}

///|
test "bounded join validates empty sides and preserves obligation priority" {
  for
    (left, right, options, expected) in [
      (
        "[]",
        "[{\"id\":1,\"v\":20},{\"id\":1,\"v\":21}]",
        ",\"cardinality\":\"many_to_one\"",
        JoinDuplicateKey(false, 1, 0),
      ),
      (
        "[{\"id\":2,\"v\":10},{\"id\":2,\"v\":11}]",
        "[{\"id\":null,\"v\":20}]",
        ",\"cardinality\":\"one_to_one\",\"null_key\":\"fail\"",
        JoinDuplicateKey(true, 1, 0),
      ),
      (
        "[{\"id\":2,\"v\":10},{\"id\":2,\"v\":11},{\"id\":null,\"v\":12}]",
        "[]",
        ",\"cardinality\":\"one_to_one\",\"null_key\":\"fail\"",
        JoinNullKey(true, 2, 0),
      ),
    ] {
    let (_, execution, _) = bounded_join_fixture(
      left_rows=left,
      right_rows=right,
      options~,
    )
    guard finish_bounded_join_test(execution) is Err(Rows(actual)) else {
      fail("join obligation was not enforced")
    }
    match (actual, expected) {
      (JoinDuplicateKey(a, b, c), JoinDuplicateKey(x, y, z))
      | (JoinNullKey(a, b, c), JoinNullKey(x, y, z)) =>
        assert_eq((a, b, c), (x, y, z))
      _ => fail("wrong join obligation")
    }
    assert_true(cleanup_bounded_join(execution).unwrap())
    assert_eq(execution.state.workspace.live, 0)
  }
}

///|
test "bounded join cancels during private index construction and output" {
  for phase in [0, 1, 2] {
    let (control, execution, reads) = bounded_join_fixture()
    let state = execution.state
    let mut reached = false
    for _ in 0..<1000 {
      if !reached {
        assert_true(
          advance_bounded_join(execution, 1).unwrap() is BoundedJoinContinue(..),
        )
        reached = if phase == 0 {
          state.pairs.sorter is Some(_)
        } else if phase == 1 {
          state.pairs.phase is SearchRight
        } else {
          state.phase is ChargeCell
        }
      }
    }
    assert_true(reached)
    assert_true(@bounded.request_cancel(control))
    assert_true(
      advance_bounded_join(execution, 1).unwrap() is BoundedJoinStopped(_, ..),
    )
    assert_true(state.rows.val is None)
    assert_true(cleanup_bounded_join(execution).unwrap())
    assert_eq(state.workspace.live, 0)
    assert_true(producer_read_available(reads[0]))
    assert_true(producer_read_available(reads[1]))
  }
}

///|
test "bounded join output node admission rejects before completion" {
  // One row object and three scalar cells require four value nodes.
  for limit in [3, 4] {
    let (_, execution, _) = bounded_join_fixture(output_nodes=limit)
    let result = finish_bounded_join_test(execution)
    if limit == 4 {
      assert_eq(completed_row_count(result.unwrap()), 1)
    } else {
      assert_true(result is Err(Capture(CaptureLimit)))
      assert_true(execution.state.rows.val is None)
    }
    assert_true(cleanup_bounded_join(execution).unwrap())
    assert_eq(execution.state.workspace.live, 0)
  }
}

///|
test "empty bounded join has independent exact work and workspace limits" {
  // Two input-end checks, six key lookup units, six projected-name units,
  // eleven projected-source units, and six pair-state transitions.
  let work = 2 + 6 + 6 + 11 + 6
  // Two base slots, the immutable source root/header/fields (5), three key
  // slots, and three slots per projected field. Empty inputs cache no Text.
  let workspace = 2 + 5 + 3 + 3 * 3
  for
    (work_limit, workspace_limit, succeeds) in [
      (work, workspace, true),
      (work - 1, workspace, false),
      (work, workspace - 1, false),
    ] {
    let (_, execution, _) = bounded_join_fixture(
      left_rows="[]",
      right_rows="[]",
      max_work=work_limit,
      max_entries=workspace_limit,
    )
    let result = finish_bounded_join_test(execution)
    if succeeds {
      assert_eq(completed_row_count(result.unwrap()), 0)
      assert_eq(execution.state.control.remaining, 0)
      assert_eq(execution.state.workspace.peak, workspace)
    } else {
      assert_true(result is Err(Rows(RowLimit)))
      assert_true(execution.state.rows.val is None)
    }
    assert_true(cleanup_bounded_join(execution).unwrap())
    assert_eq(execution.state.workspace.live, 0)
  }
}

///|
test "bounded join reserves overlapping output and index workspace" {
  // Base (2), immutable source (5), key mapping/order (3), projection (9), NULL flags
  // (2), retained right index (1), row handles (2), three cells (3), and
  // the two live value/name measurement frames (2).
  let exact = 2 + 5 + 3 + 9 + 2 + 1 + 2 + 3 + 2
  for metered in [false, true] {
    for limit in [exact - 1, exact] {
      let (_, execution, _) = bounded_join_fixture(
        max_entries=limit,
        reserve=if metered { Some(_ => Ok(())) } else { None },
      )
      let result = finish_bounded_join_test(execution)
      if limit == exact {
        assert_eq(completed_row_count(result.unwrap()), 1)
        assert_eq(execution.state.workspace.peak, exact)
      } else {
        assert_true(result is Err(Rows(RowLimit)))
        assert_true(execution.state.rows.val is None)
      }
      assert_true(cleanup_bounded_join(execution).unwrap())
      assert_eq(execution.state.workspace.live, 0)
      if metered {
        assert_eq(execution.state.workspace.growth.unwrap().slots, 0)
      }
    }
  }
}

///|
test "bounded join yields within a long equal text key comparison" {
  let prefix = "x".repeat(256)
  let row = "[{\"id\":\"" + prefix + "\",\"v\":10}]"
  let (control, execution, reads) = bounded_join_fixture(
    left_rows=row,
    right_rows=row,
    key_type="string",
  )
  let mut reached = false
  for _ in 0..<10000 {
    if !reached {
      assert_true(
        advance_bounded_join(execution, 1).unwrap() is BoundedJoinContinue(..),
      )
      let comparison = execution.state.pairs.comparison
      reached = comparison.phase == 3 && comparison.offset == 64
    }
  }
  assert_true(reached)
  assert_true(@bounded.request_cancel(control))
  assert_true(
    advance_bounded_join(execution, 1).unwrap() is BoundedJoinStopped(_, ..),
  )
  assert_true(execution.state.rows.val is None)
  assert_true(cleanup_bounded_join(execution).unwrap())
  assert_eq(execution.state.workspace.live, 0)
  assert_true(producer_read_available(reads[0]))
  assert_true(producer_read_available(reads[1]))
}

///|
test "bounded right join preserves authored right major order and original bindings" {
  for quantum in [1, 7, 128] {
    let (_, execution, reads) = bounded_join_fixture(
      left_rows="[{\"id\":1,\"v\":10},{\"id\":null,\"v\":12},{\"id\":1,\"v\":11}]",
      right_rows="[{\"id\":1,\"v\":20},{\"id\":null,\"v\":22},{\"id\":1,\"v\":21},{\"id\":2,\"v\":23}]",
      kind="right",
    )
    let expected = [
      [Number(1), Number(10), Number(20)],
      [Number(1), Number(11), Number(20)],
      [Null, Null, Number(22)],
      [Number(1), Number(10), Number(21)],
      [Number(1), Number(11), Number(21)],
      [Null, Null, Number(23)],
    ]
    let output = finish_bounded_join_test(execution, quantum~).unwrap()
    let rows = Array::makei(completed_row_count(output), row => {
      Array::makei(3, column => completed_cell(output, row, column).unwrap())
    })
    assert_true(join_numeric_rows_equal(rows, expected))
    assert_true(cleanup_bounded_join(execution).unwrap())
    assert_eq(execution.state.workspace.live, 0)
    assert_true(producer_read_available(reads[0]))
    assert_true(producer_read_available(reads[1]))
  }
}

///|
test "bounded right join keeps authored cardinality and null error sides" {
  for
    (left, right, options, expected_side, null_error) in [
      (
        "[]", "[{\"id\":1,\"v\":20},{\"id\":1,\"v\":21}]", ",\"cardinality\":\"many_to_one\"",
        false, false,
      ),
      (
        "[{\"id\":1,\"v\":10},{\"id\":1,\"v\":11}]", "[]", ",\"cardinality\":\"one_to_many\"",
        true, false,
      ),
      ("[]", "[{\"id\":null,\"v\":20}]", ",\"null_key\":\"fail\"", false, true),
    ] {
    let (_, execution, _) = bounded_join_fixture(
      left_rows=left,
      right_rows=right,
      options~,
      kind="right",
    )
    match finish_bounded_join_test(execution) {
      Err(Rows(JoinDuplicateKey(side, 1, 0))) => {
        assert_eq(side, expected_side)
        assert_false(null_error)
      }
      Err(Rows(JoinNullKey(side, 0, 0))) => {
        assert_eq(side, expected_side)
        assert_true(null_error)
      }
      _ => fail("right join lost authored-side validation")
    }
    assert_true(cleanup_bounded_join(execution).unwrap())
    assert_eq(execution.state.workspace.live, 0)
  }
}
