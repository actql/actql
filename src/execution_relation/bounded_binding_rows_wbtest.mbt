///|
fn bounded_binding_rows_source(
  rows : String,
  id_nullable~ : Bool = false,
  distinct~ : Bool = false,
  unused_payload~ : Bool = false,
  wide_input~ : Bool = false,
  top_k_source~ : Bool = false,
  top_k_by_source~ : Bool = false,
) -> (@lower.BoundPrepared, CompletedOutput) raise {
  let extra = if wide_input {
    Array::makei(8, index => {
      ",\"extra" +
      index.to_string() +
      "\":{\"type\":\"number\",\"nullable\":false}"
    }).join("")
  } else {
    ""
  }
  let text = "[{\"values\":{\"schema\":{\"id\":{\"type\":\"number\",\"nullable\":" +
    (if id_nullable { "true" } else { "false" }) +
    (if unused_payload {
      "},\"payload\":{\"type\":\"array\",\"nullable\":false,\"items\":{\"type\":\"number\",\"nullable\":false}}}"
    } else if top_k_by_source {
      "},\"group\":{\"type\":\"string\",\"nullable\":true},\"score\":{\"type\":\"number\",\"nullable\":false}}"
    } else if distinct {
      "},\"tag\":{\"type\":\"string\",\"nullable\":true}}"
    } else {
      "},\"left\":{\"type\":\"vector\",\"dimensions\":2,\"nullable\":false},\"right\":{\"type\":\"vector\",\"dimensions\":2,\"nullable\":false}" +
      extra +
      "}"
    }) +
    ",\"rows\":" +
    rows +
    "},\"as\":\"seed\"}]"
  let text = if top_k_source || top_k_by_source {
    text.replace(
      old="\"as\":\"seed\"}]",
      new="\"as\":\"rows\"},{\"from\":\"rows\",\"assert_rows\":{\"unique_by\":[\"id\"]},\"as\":\"seed\"}]",
    )
  } else {
    text
  }
  let owner = bound_pipeline(text)
  let sequence = prepared_sequence(owner)
  let output_step = if top_k_source || top_k_by_source { 1 } else { 0 }
  let nodes = Array::makei(output_step + 1, index => {
    @lower.node_id(
      @lower.node_at(@lower.bound_preparation(owner), index).unwrap(),
    )
  })
  let generated = prepare_generated_sequence(
    registered_relation_contracts(),
    sequence,
    [],
    nodes,
    100000,
    10000,
  ).unwrap()
  let completed = execute_generated_sequence(
    generated,
    [],
    compute_test_limits(),
  ).unwrap()
  (owner, completed_output(completed, @pipeline.Step(output_step)).unwrap())
}

///|
fn bounded_binding_rows_receiver(
  source_owner : @lower.BoundPrepared,
  metadata_operation~ : String? = None,
  metadata_max_depth~ : Int32 = 100,
  source_step~ : Int32 = 0,
  following_step~ : Bool = false,
  filter~ : Bool = false,
  assert_all~ : Bool = false,
  assert_unique~ : Bool = false,
  unique_text~ : Bool = false,
  select~ : Bool = false,
  select_name~ : String? = None,
  rename~ : Bool = false,
  drop~ : Bool = false,
  take~ : Bool = false,
  top_k~ : Bool = false,
  top_k_by~ : Bool = false,
  top_k_by_empty~ : Bool = false,
  sort~ : Bool = false,
  sort_empty~ : Bool = false,
  distinct~ : Bool = false,
  dedupe~ : Bool = false,
  distinct_keyed~ : Bool = false,
  derive_scalar~ : Bool = false,
  derive_name~ : String = "next",
  derive_text~ : Bool = false,
  compare_text~ : Bool = false,
  membership_text~ : Bool = false,
) -> @lower.BoundPrepared {
  let producer = @pipeline.produced_input(
    @lower.pipeline(@lower.bound_preparation(source_owner)),
    @pipeline.Step(source_step),
  ).unwrap()
  let checked = @pipeline.check_with_evidence(
    input_cursor(
      "[" +
      (if metadata_operation is Some(operation) {
        operation
      } else if dedupe {
        "{\"dedupe_rows\":{\"by\":[\"id\"],\"order_by\":[{\"tag\":\"desc\"}]},\"from\":\"rows\",\"as\":\"derived\"}"
      } else if distinct_keyed {
        "{\"distinct\":[\"id\"],\"from\":\"rows\",\"as\":\"derived\"}"
      } else if distinct {
        "{\"distinct\":true,\"from\":\"rows\",\"as\":\"derived\"}"
      } else if top_k {
        "{\"top_k\":{\"k\":1,\"by\":[{\"id\":\"desc\"}]},\"from\":\"rows\",\"as\":\"derived\"}"
      } else if top_k_by {
        "{\"top_k_by\":{\"partition_by\":[\"group\"],\"k\":1," +
        "\"by\":[{\"score\":\"desc\"}]},\"from\":\"rows\",\"as\":\"derived\"}"
      } else if top_k_by_empty {
        "{\"top_k_by\":{\"partition_by\":[],\"k\":2," +
        "\"by\":[{\"score\":\"desc\"}]},\"from\":\"rows\",\"as\":\"derived\"}"
      } else if take {
        "{\"take\":{\"count\":1,\"offset\":1},\"from\":\"rows\",\"as\":\"derived\"}"
      } else if sort || sort_empty {
        "{\"sort\":" +
        (if sort_empty { "[]" } else { "[{\"id\":\"desc\"}]" }) +
        ",\"from\":\"rows\",\"as\":\"derived\"}"
      } else if assert_all {
        "{\"assert_rows\":{\"where\":\"id > 0\"},\"from\":\"rows\",\"as\":\"derived\"}"
      } else if assert_unique {
        "{\"assert_rows\":{\"unique_by\":[\"" +
        (if unique_text { "tag" } else { "id" }) +
        "\"]},\"from\":\"rows\",\"as\":\"derived\"}"
      } else if select {
        "{\"select\":" +
        (match select_name {
          Some(name) => "[\"" + name + "\"]"
          None => "[\"right\",\"id\"]"
        }) +
        ",\"from\":\"rows\",\"as\":\"derived\"}"
      } else if rename {
        "{\"rename\":{\"left\":\"alias\"},\"from\":\"rows\",\"as\":\"derived\"}"
      } else if drop {
        "{\"drop\":[\"left\"],\"from\":\"rows\",\"as\":\"derived\"}"
      } else if membership_text {
        "{\"filter\":\"tag IN ('" +
        String::make(256, 'g') +
        "','" +
        String::make(256, 'g') +
        "')\",\"from\":\"rows\",\"as\":\"derived\"}"
      } else if compare_text {
        "{\"filter\":{\"eq\":[{\"field\":\"tag\"},{\"literal\":\"" +
        String::make(256, 'g') +
        "\"}]},\"from\":\"rows\",\"as\":\"derived\"}"
      } else if filter {
        "{\"filter\":\"id > 1\",\"from\":\"rows\",\"as\":\"derived\"}"
      } else if derive_scalar {
        "{\"derive\":{\"" +
        derive_name +
        "\":\"id + 1\"},\"from\":\"rows\",\"as\":\"derived\"}"
      } else if derive_text {
        "{\"derive\":{\"copy\":{\"field\":\"tag\"}},\"from\":\"rows\",\"as\":\"derived\"}"
      } else {
        "{\"derive\":{\"score\":{\"vector_score\":{\"left\":{\"field\":\"left\"},\"right\":{\"field\":\"right\"},\"metric\":\"dot\"}},\"joined\":{\"vector_concat\":[{\"field\":\"right\"},{\"field\":\"left\"}]}},\"from\":\"rows\",\"as\":\"derived\"}"
      }) +
      (if following_step {
        ",{\"select\":[\"score\"],\"from\":\"derived\"}"
      } else {
        ""
      }) +
      "]",
    ),
    [("rows", @pipeline.ProducedInput(producer))],
    None,
    None,
    {
      max_steps: 10,
      max_work: 10000,
      max_text_bytes: 10000,
      max_nodes: 1000,
      max_tokens: 1000,
      max_depth: metadata_max_depth,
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
    max_name_bytes=0,
    expression_profiles={ text_time: false, veca: true, },
  ).unwrap()
}

///|
fn bounded_binding_rows_fixture(
  rows : String,
  following_step~ : Bool = false,
  filter~ : Bool = false,
  assert_all~ : Bool = false,
  assert_unique~ : Bool = false,
  unique_text~ : Bool = false,
  select~ : Bool = false,
  rename~ : Bool = false,
  drop~ : Bool = false,
  take~ : Bool = false,
  top_k~ : Bool = false,
  top_k_by~ : Bool = false,
  top_k_by_empty~ : Bool = false,
  sort~ : Bool = false,
  sort_empty~ : Bool = false,
  distinct~ : Bool = false,
  dedupe~ : Bool = false,
  distinct_keyed~ : Bool = false,
  unused_payload~ : Bool = false,
  wide_input~ : Bool = false,
  derive_scalar~ : Bool = false,
  derive_text~ : Bool = false,
  compare_text~ : Bool = false,
  membership_text~ : Bool = false,
  id_nullable~ : Bool = false,
  input_limits~ : ValueLimits? = None,
  max_work~ : Int32 = 100000,
  max_entries~ : Int32 = 10000,
  max_frames~ : Int32 = 100,
  fragment_rows~ : Int64 = 2L,
  logical_limits~ : LogicalLimits? = None,
  constrain~ : ((GeneratedSequence) -> GeneratedSequence)? = None,
  source_current~ : ((@bounded.Control) -> Bool)? = None,
) -> (@bounded.Control, BoundedBindingRowsExecution, ProducerRead) raise {
  let (source_owner, source) = bounded_binding_rows_source(
    rows,
    id_nullable~,
    distinct=distinct ||
      distinct_keyed ||
      dedupe ||
      unique_text ||
      derive_text ||
      compare_text ||
      membership_text,
    unused_payload~,
    wide_input~,
    top_k_source=top_k,
    top_k_by_source=top_k_by || top_k_by_empty,
  )
  let receiver = bounded_binding_rows_receiver(
    source_owner,
    source_step=if top_k || top_k_by || top_k_by_empty { 1 } else { 0 },
    following_step~,
    filter~,
    assert_all~,
    assert_unique~,
    unique_text~,
    select~,
    rename~,
    drop~,
    take~,
    top_k~,
    top_k_by~,
    top_k_by_empty~,
    sort~,
    sort_empty~,
    distinct~,
    dedupe~,
    distinct_keyed~,
    derive_scalar~,
    derive_text~,
    compare_text~,
    membership_text~,
  )
  let sequence = prepared_sequence(receiver)
  let first = @lower.node_at(@lower.bound_preparation(receiver), 0).unwrap()
  let generated = prepare_generated_sequence(
    registered_relation_contracts(),
    sequence,
    if select ||
      rename ||
      drop ||
      assert_unique ||
      take ||
      top_k ||
      top_k_by ||
      top_k_by_empty ||
      sort ||
      sort_empty ||
      distinct ||
      dedupe ||
      distinct_keyed {
      []
    } else {
      let context = sequence_fragment_context(sequence, 0, fragment_rows)
      [
        match logical_limits {
          None => context
          Some(limits) =>
            prepare_fragment_runtime_context(
              context.fragment,
              limits,
              context.physical,
            ).unwrap()
        },
      ]
    },
    [@lower.node_id(first)],
    100000,
    10000,
  ).unwrap()
  let generated = if following_step {
    select_generated_sequence_step(generated, 0).unwrap()
  } else {
    generated
  }
  let generated = match constrain {
    Some(constrain) => constrain(generated)
    None => generated
  }
  let control = @bounded.control()
  let source = match source_current {
    None => source
    Some(current) => restrict_completed_output(source, () => current(control))
  }
  let bound = bind_completed_input(receiver, 0, source_owner, source).unwrap()
  let input = prepare_producer_read(receiver, bound, 100, 10000).unwrap()
  let execution = start_bounded_binding_rows(
    control,
    generated,
    input,
    100,
    input_limits.unwrap_or_else(() => run_limits().input_values),
    run_limits().output_values,
    max_work,
    max_frames,
    max_entries,
    10000,
  ).unwrap()
  (control, execution, input)
}

///|
test "bounded distinct preserves first occurrence and null equality" {
  let (_, execution, input) = bounded_binding_rows_fixture(
    "[{\"id\":2,\"tag\":\"b\"},{\"id\":1,\"tag\":\"a\"},{\"id\":2,\"tag\":\"b\"},{\"id\":null,\"tag\":null},{\"id\":null,\"tag\":null}]",
    distinct=true,
    id_nullable=true,
  )
  let mut advances = 0
  let mut completed : CompletedOutput? = None
  while completed is None && advances < 1000 {
    advances += 1
    match advance_bounded_binding_rows(execution, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsComplete(output, ..) => completed = Some(output)
      BoundedBindingRowsFailed(_, ..) => fail("bounded distinct failed")
      BoundedBindingRowsStopped(_, ..) => fail("bounded distinct stopped")
    }
  }
  guard completed is Some(output) else {
    fail("bounded distinct did not finish")
  }
  assert_true(advances > 5)
  assert_eq(completed_row_count(output), 3)
  assert_true(completed_cell(output, 0, 0) is Some(Number(2.0)))
  assert_true(completed_cell(output, 1, 0) is Some(Number(1.0)))
  assert_true(completed_cell(output, 2, 0) is Some(Null))
  assert_true(producer_read_available(input))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
}

///|
test "bounded dedupe selects authored winners in typed key order" {
  let (_, execution, input) = bounded_binding_rows_fixture(
    "[{\"id\":2,\"tag\":\"a\"},{\"id\":1,\"tag\":\"b\"},{\"id\":2,\"tag\":\"c\"},{\"id\":null,\"tag\":\"d\"},{\"id\":null,\"tag\":\"e\"}]",
    dedupe=true,
    id_nullable=true,
  )
  let mut completed : CompletedOutput? = None
  let mut advances = 0
  while completed is None && advances < 2000 {
    advances += 1
    match advance_bounded_binding_rows(execution, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsComplete(output, ..) => completed = Some(output)
      _ => fail("bounded dedupe failed")
    }
  }
  guard completed is Some(output) else { fail("bounded dedupe did not finish") }
  assert_true(advances > 5)
  assert_eq(completed_row_count(output), 3)
  assert_true(completed_cell(output, 0, 0) is Some(Null))
  assert_true(completed_cell(output, 0, 1) is Some(Text("e")))
  assert_true(completed_cell(output, 1, 0) is Some(Number(1.0)))
  assert_true(completed_cell(output, 1, 1) is Some(Text("b")))
  assert_true(completed_cell(output, 2, 0) is Some(Number(2.0)))
  assert_true(completed_cell(output, 2, 1) is Some(Text("c")))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  assert_true(producer_read_available(input))
}

///|
test "bounded dedupe rejects an unresolved authored top tie" {
  let (_, execution, input) = bounded_binding_rows_fixture(
    "[{\"id\":1,\"tag\":\"b\"},{\"id\":1,\"tag\":\"b\"}]",
    dedupe=true,
  )
  let mut failed = false
  for _ in 0..<1000 {
    if failed {
      break
    }
    match advance_bounded_binding_rows(execution, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsFailed(Rows(DedupeTopTie(0, 1)), ..) => failed = true
      _ => fail("bounded dedupe tie had another outcome")
    }
  }
  assert_true(failed)
  assert_true(bounded_binding_rows_cleanup_pending(execution))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  assert_true(producer_read_available(input))
}

///|
test "bounded dedupe cancels after progress without publishing output" {
  let (control, execution, input) = bounded_binding_rows_fixture(
    "[{\"id\":2,\"tag\":\"a\"},{\"id\":1,\"tag\":\"b\"},{\"id\":2,\"tag\":\"c\"}]",
    dedupe=true,
  )
  for _ in 0..<12 {
    assert_true(
      advance_bounded_binding_rows(execution, 1)
      is Ok(BoundedBindingRowsContinue(..)),
    )
  }
  assert_true(@bounded.request_cancel(control))
  assert_true(
    advance_bounded_binding_rows(execution, 1)
    is Ok(BoundedBindingRowsStopped(@bounded.Cancelled, ..)),
  )
  assert_true(bounded_binding_rows_cleanup_pending(execution))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  assert_true(producer_read_available(input))
}

///|
test "bounded dedupe admits exact and one-short resource budgets" {
  let rows = "[{\"id\":2,\"tag\":\"a\"},{\"id\":1,\"tag\":\"b\"}]"
  // The two typed terms, their retained order view, two merge indices, and
  // two output rows peak at 16 live structural slots. Input admission,
  // term preparation, merge, representative marking, and output use 36
  // control units for these two scalar rows, including the first mark.
  for workspace in [16, 15] {
    let (_, execution, _) = bounded_binding_rows_fixture(
      rows,
      dedupe=true,
      max_entries=workspace,
    )
    let mut done = false
    for _ in 0..<1000 {
      match advance_bounded_binding_rows(execution, 1).unwrap() {
        BoundedBindingRowsContinue(..) => ()
        BoundedBindingRowsComplete(output, ..) => {
          assert_eq(workspace, 16)
          assert_eq(completed_row_count(output), 2)
          done = true
          break
        }
        BoundedBindingRowsFailed(Rows(RowLimit), ..) => {
          assert_eq(workspace, 15)
          done = true
          break
        }
        _ => fail("dedupe workspace had another outcome")
      }
    }
    assert_true(done)
    assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  }
  for work in [36, 35] {
    let (_, execution, _) = bounded_binding_rows_fixture(
      rows,
      dedupe=true,
      max_work=work,
    )
    let mut done = false
    for _ in 0..<1000 {
      match advance_bounded_binding_rows(execution, 1).unwrap() {
        BoundedBindingRowsContinue(..) => ()
        BoundedBindingRowsComplete(output, ..) => {
          assert_eq(work, 36)
          assert_eq(completed_row_count(output), 2)
          done = true
          break
        }
        BoundedBindingRowsFailed(Rows(RowLimit), ..) => {
          assert_eq(work, 35)
          done = true
          break
        }
        _ => fail("dedupe work had another outcome")
      }
    }
    assert_true(done)
    assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  }
}

///|
test "bounded keyed distinct compares only projected fields" {
  let (_, execution, input) = bounded_binding_rows_fixture(
    "[{\"id\":2,\"tag\":\"a\"},{\"id\":1,\"tag\":\"b\"},{\"id\":2,\"tag\":\"c\"},{\"id\":null,\"tag\":\"d\"},{\"id\":null,\"tag\":\"e\"}]",
    distinct_keyed=true,
    id_nullable=true,
  )
  let mut completed : CompletedOutput? = None
  for _ in 0..<1000 {
    if completed is Some(_) {
      break
    }
    match advance_bounded_binding_rows(execution, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsComplete(output, ..) => completed = Some(output)
      _ => fail("bounded keyed distinct failed")
    }
  }
  guard completed is Some(output) else { fail("keyed distinct did not finish") }
  assert_eq(completed_row_count(output), 3)
  assert_eq(completed_column_count(output), 1)
  assert_true(completed_cell(output, 0, 0) is Some(Number(2.0)))
  assert_true(completed_cell(output, 1, 0) is Some(Number(1.0)))
  assert_true(completed_cell(output, 2, 0) is Some(Null))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  assert_true(producer_read_available(input))
}

///|
test "bounded distinct cancels during index work without output" {
  let (control, execution, input) = bounded_binding_rows_fixture(
    "[{\"id\":2,\"tag\":\"b\"},{\"id\":1,\"tag\":\"a\"},{\"id\":2,\"tag\":\"b\"},{\"id\":null,\"tag\":null}]",
    distinct=true,
    id_nullable=true,
  )
  for _ in 0..<12 {
    assert_true(
      advance_bounded_binding_rows(execution, 1)
      is Ok(BoundedBindingRowsContinue(..)),
    )
  }
  assert_true(@bounded.request_cancel(control))
  assert_true(
    advance_bounded_binding_rows(execution, 1)
    is Ok(BoundedBindingRowsStopped(@bounded.Cancelled, ..)),
  )
  assert_true(bounded_binding_rows_cleanup_pending(execution))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  assert_true(producer_read_available(input))
}

///|
test "bounded distinct admits exact and one-short structural workspace" {
  let rows = "[{\"id\":2,\"tag\":\"b\"},{\"id\":1,\"tag\":\"a\"}]"
  // Eight metadata slots overlap with two terms and two index arrays.
  // After sorting, the keep bitmap replaces one index array.
  let (_, accepted, accepted_input) = bounded_binding_rows_fixture(
    rows,
    distinct=true,
    max_entries=14,
  )
  let mut completed = false
  for _ in 0..<1000 {
    if completed {
      break
    }
    match advance_bounded_binding_rows(accepted, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsComplete(output, ..) => {
        assert_eq(completed_row_count(output), 2)
        completed = true
      }
      _ => fail("exact distinct workspace rejected")
    }
  }
  assert_true(completed)
  assert_true(cleanup_bounded_binding_rows(accepted).unwrap())
  assert_true(producer_read_available(accepted_input))
  let (_, rejected, rejected_input) = bounded_binding_rows_fixture(
    rows,
    distinct=true,
    max_entries=13,
  )
  let mut failed = false
  for _ in 0..<1000 {
    if failed {
      break
    }
    match advance_bounded_binding_rows(rejected, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsFailed(Rows(RowLimit), ..) => failed = true
      _ => fail("one-short distinct workspace had another outcome")
    }
  }
  assert_true(failed)
  assert_true(cleanup_bounded_binding_rows(rejected).unwrap())
  assert_true(producer_read_available(rejected_input))
}

///|
test "bounded distinct admits exact and one-short control work" {
  let rows = "[{\"id\":2,\"tag\":\"b\"},{\"id\":1,\"tag\":\"a\"}]"
  // Two distinct terms and two rows account for 31 control units across
  // input admission, indexed ordering, marking, and output construction.
  for budget in [31, 30] {
    let (_, execution, input) = bounded_binding_rows_fixture(
      rows,
      distinct=true,
      max_work=budget,
      max_entries=14,
    )
    let mut done = false
    for _ in 0..<1000 {
      if done {
        break
      }
      match advance_bounded_binding_rows(execution, 1).unwrap() {
        BoundedBindingRowsContinue(..) => ()
        BoundedBindingRowsComplete(output, ..) => {
          assert_eq(budget, 31)
          assert_eq(completed_row_count(output), 2)
          assert_eq(completed_column_count(output), 2)
          done = true
        }
        BoundedBindingRowsFailed(Rows(RowLimit), ..) => {
          assert_eq(budget, 30)
          assert_true(bounded_binding_rows_cleanup_pending(execution))
          done = true
        }
        _ => fail("distinct control-work boundary had another outcome")
      }
    }
    assert_true(done)
    assert_true(cleanup_bounded_binding_rows(execution).unwrap())
    assert_true(producer_read_available(input))
  }
}

///|
test "bounded keyed distinct admits exact and one-short control work" {
  let rows = "[{\"id\":2,\"tag\":\"b\"},{\"id\":1,\"tag\":\"a\"}]"
  // The keyed projection retains one output field and one sort term;
  // input admission still covers both source fields.
  for budget in [24, 23] {
    let (_, execution, input) = bounded_binding_rows_fixture(
      rows,
      distinct_keyed=true,
      max_work=budget,
    )
    let mut done = false
    for _ in 0..<1000 {
      if done {
        break
      }
      match advance_bounded_binding_rows(execution, 1).unwrap() {
        BoundedBindingRowsContinue(..) => ()
        BoundedBindingRowsComplete(output, ..) => {
          assert_eq(budget, 24)
          assert_eq(completed_row_count(output), 2)
          assert_eq(completed_column_count(output), 1)
          done = true
        }
        BoundedBindingRowsFailed(Rows(RowLimit), ..) => {
          assert_eq(budget, 23)
          assert_true(bounded_binding_rows_cleanup_pending(execution))
          done = true
        }
        _ => fail("keyed distinct control-work boundary had another outcome")
      }
    }
    assert_true(done)
    assert_true(cleanup_bounded_binding_rows(execution).unwrap())
    assert_true(producer_read_available(input))
  }
}

///|
test "bounded keyed distinct admits exact and one-short workspace" {
  let rows = "[{\"id\":2,\"tag\":\"b\"},{\"id\":1,\"tag\":\"a\"}]"
  // Eight metadata slots overlap with one key term and two sort indices;
  // the keep bitmap replaces an index array after ordering.
  for slots in [11, 10] {
    let (_, execution, input) = bounded_binding_rows_fixture(
      rows,
      distinct_keyed=true,
      max_work=24,
      max_entries=slots,
    )
    let mut done = false
    for _ in 0..<1000 {
      if done {
        break
      }
      match advance_bounded_binding_rows(execution, 1).unwrap() {
        BoundedBindingRowsContinue(..) => ()
        BoundedBindingRowsComplete(output, ..) => {
          assert_eq(slots, 11)
          assert_eq(completed_row_count(output), 2)
          assert_eq(completed_column_count(output), 1)
          done = true
        }
        BoundedBindingRowsFailed(Rows(RowLimit), ..) => {
          assert_eq(slots, 10)
          assert_true(bounded_binding_rows_cleanup_pending(execution))
          done = true
        }
        _ => fail("keyed distinct workspace boundary had another outcome")
      }
    }
    assert_true(done)
    assert_true(cleanup_bounded_binding_rows(execution).unwrap())
    assert_true(producer_read_available(input))
  }
}

///|
test "bounded selected sort preserves stable ties across advance sizes" {
  for quantum in [1, 64] {
    let (_, execution, input) = bounded_binding_rows_fixture(
      "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":3,\"left\":[2,1],\"right\":[4,3]},{\"id\":3,\"left\":[5,6],\"right\":[7,8]},{\"id\":2,\"left\":[9,10],\"right\":[11,12]}]",
      sort=true,
    )
    let mut advances = 0
    let mut completed : CompletedOutput? = None
    while completed is None && advances < 1000 {
      advances += 1
      match advance_bounded_binding_rows(execution, quantum).unwrap() {
        BoundedBindingRowsContinue(..) => ()
        BoundedBindingRowsComplete(output, ..) => completed = Some(output)
        BoundedBindingRowsFailed(_, ..) => fail("selected sort failed")
        BoundedBindingRowsStopped(_, ..) => fail("selected sort stopped")
      }
    }
    guard completed is Some(output) else {
      fail("selected sort did not finish")
    }
    if quantum == 1 {
      assert_true(advances > 4)
    }
    assert_eq(completed_row_count(output), 4)
    assert_true(completed_cell(output, 0, 0) is Some(Number(3.0)))
    assert_true(completed_cell(output, 1, 0) is Some(Number(3.0)))
    assert_true(completed_cell(output, 2, 0) is Some(Number(2.0)))
    assert_true(completed_cell(output, 3, 0) is Some(Number(1.0)))
    guard completed_cell(output, 0, 1)
      is Some(Captured(@admitted.Vector(first))) &&
      completed_cell(output, 1, 1) is Some(Captured(@admitted.Vector(second))) else {
      fail("stable tie vectors")
    }
    assert_eq(@admitted.elements(first), [2.0, 1.0])
    assert_eq(@admitted.elements(second), [5.0, 6.0])
    assert_true(producer_read_available(input))
    assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  }
}

///|
test "stable sort operand reuse still checks the producer for each cell" {
  let available = Ref(true)
  let checks = Ref(0)
  let (_, _, input) = bounded_binding_rows_fixture(
    "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]}]",
    sort=true,
    source_current=Some(_ => {
      checks.val += 1
      available.val
    }),
  )
  let read = stable_binding_sort_reader(CompletedBindingInput(input))
  checks.val = 0
  assert_true(read(0, 0) is Some(Number(1.0)))
  assert_true(read(1, 0) is Some(Number(2.0)))
  available.val = false
  assert_true(read(0, 0) is None)
  assert_true(read(1, 0) is None)
  available.val = true
  assert_true(read(1, 0) is Some(Number(2.0)))
  assert_true(read(0, 0) is Some(Number(1.0)))
  assert_eq(checks.val, 6)
}

///|
test "bounded selected sort cancels after work without publishing rows" {
  let (control, execution, input) = bounded_binding_rows_fixture(
    "[{\"id\":3,\"left\":[1,2],\"right\":[3,4]},{\"id\":1,\"left\":[2,1],\"right\":[4,3]},{\"id\":2,\"left\":[5,6],\"right\":[7,8]}]",
    sort=true,
  )
  for _ in 0..<20 {
    assert_true(
      advance_bounded_binding_rows(execution, 1)
      is Ok(BoundedBindingRowsContinue(..)),
    )
  }
  assert_true(@bounded.request_cancel(control))
  assert_true(
    advance_bounded_binding_rows(execution, 1)
    is Ok(BoundedBindingRowsStopped(@bounded.Cancelled, ..)),
  )
  assert_true(bounded_binding_rows_cleanup_pending(execution))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  assert_true(producer_read_available(input))
}

///|
test "bounded selected sort admits its exact workspace peak" {
  let rows = "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]}]"
  // The retained typed view and schema metadata overlap with the two merge
  // indices. Later, one index and both three-cell row arrays are live.
  let (_, execution, input) = bounded_binding_rows_fixture(
    rows,
    sort=true,
    max_entries=21,
  )
  let mut completed = false
  let mut advances = 0
  while !completed && advances < 1000 {
    advances += 1
    match advance_bounded_binding_rows(execution, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsComplete(output, ..) => {
        assert_eq(completed_row_count(output), 2)
        assert_true(completed_cell(output, 0, 0) is Some(Number(2.0)))
        assert_true(completed_cell(output, 1, 0) is Some(Number(1.0)))
        completed = true
      }
      _ => fail("exact sort workspace boundary failed")
    }
  }
  assert_true(completed)
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  assert_true(producer_read_available(input))
}

///|
test "bounded selected sort rejects a workspace one entry short" {
  let rows = "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]}]"
  let (_, execution, input) = bounded_binding_rows_fixture(
    rows,
    sort=true,
    max_entries=20,
  )
  let mut failed = false
  let mut advances = 0
  while !failed && advances < 1000 {
    advances += 1
    match advance_bounded_binding_rows(execution, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsFailed(Rows(RowLimit), ..) => failed = true
      _ => fail("one-short sort workspace boundary had another outcome")
    }
  }
  assert_true(failed)
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  assert_true(producer_read_available(input))
}

///|
test "bounded managed sort preserves an explicit one-short entry cap" {
  let calls = Ref(0)
  let (_, execution, input) = bounded_binding_rows_fixture(
    "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]}]",
    sort=true,
    max_entries=20,
    constrain=Some(generated => {
      let limits = {
        ..compute_test_limits(),
        rows: { ..run_limits(), operation_entries: 20, },
      }
      bind_generated_workspace_growth(generated, limits, 1000000L, _ => {
        calls.val += 1
        Ok(())
      }).unwrap()
    }),
  )
  let mut failed = false
  for _ in 0..<1000 {
    match advance_bounded_binding_rows(execution, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsFailed(Rows(RowLimit), ..) => {
        failed = true
        break
      }
      _ => fail("growth must not authorize an extra explicit entry")
    }
  }
  assert_true(failed)
  assert_eq(calls.val, 0)
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  assert_true(producer_read_available(input))
}

///|
test "bounded managed sort funds additional live index backing before allocation" {
  // The same two-row sort has an independently established peak of 21 slots.
  // Twenty are already funded; the last CursorRootSlot costs 256 model bytes.
  for (available, succeeds) in [(256L, true), (255L, false)] {
    let requested : Array[Int64] = []
    let (_, execution, input) = bounded_binding_rows_fixture(
      "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]}]",
      sort=true,
      max_entries=21,
      constrain=Some(generated => {
        let limits = {
          ..compute_test_limits(),
          rows: { ..run_limits(), operation_entries: 20, },
        }
        bind_generated_workspace_growth(generated, limits, 1000000L, bytes => {
          requested.push(bytes)
          if bytes <= available {
            Ok(())
          } else {
            Err(WorkspaceUnavailable)
          }
        }).unwrap()
      }),
    )
    let mut terminal = false
    for _ in 0..<1000 {
      match advance_bounded_binding_rows(execution, 1).unwrap() {
        BoundedBindingRowsContinue(..) => ()
        BoundedBindingRowsComplete(output, ..) if succeeds => {
          assert_eq(completed_row_count(output), 2)
          terminal = true
          break
        }
        BoundedBindingRowsFailed(Rows(RowLimit), ..) if !succeeds => {
          terminal = true
          break
        }
        _ =>
          fail("managed index backing must respect its actual growth refusal")
      }
    }
    assert_true(terminal)
    assert_eq(requested, [256L])
    assert_true(cleanup_bounded_binding_rows(execution).unwrap())
    assert_true(producer_read_available(input))
  }
}

///|
test "bounded selected sort has an exact control-work boundary" {
  for quantum in [1, 64] {
    let rows = "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]}]"
    // Independent control sum: input row open/close 4, schema names 14,
    // sort-row admission 2, key name 3, charged sorter steps 7, comparison 1,
    // output row starts 2, and copied fields 6.
    let (_, accepted, input) = bounded_binding_rows_fixture(
      rows,
      sort=true,
      max_work=39,
    )
    let mut completed = false
    while !completed {
      match advance_bounded_binding_rows(accepted, quantum).unwrap() {
        BoundedBindingRowsContinue(..) => ()
        BoundedBindingRowsComplete(output, ..) => {
          assert_eq(completed_row_count(output), 2)
          completed = true
        }
        _ => fail("exact sort work failed")
      }
    }
    assert_true(producer_read_available(input))
    assert_true(cleanup_bounded_binding_rows(accepted).unwrap())

    let (_, rejected, input) = bounded_binding_rows_fixture(
      rows,
      sort=true,
      max_work=38,
    )
    let mut failed = false
    while !failed {
      match advance_bounded_binding_rows(rejected, quantum).unwrap() {
        BoundedBindingRowsContinue(..) => ()
        BoundedBindingRowsFailed(Rows(RowLimit), ..) => failed = true
        BoundedBindingRowsComplete(_, ..) =>
          fail("one-short sort work completed")
        _ => fail("one-short sort work had another outcome")
      }
    }
    assert_true(producer_read_available(input))
    assert_true(cleanup_bounded_binding_rows(rejected).unwrap())
  }
}

///|
test "bounded global top-k admits exact work and workspace" {
  let rows = "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]}]"
  // Two input rows, schema names, sort admission, the merge comparison,
  // and one three-field output require 35 control units. Metadata, two
  // merge indices, and the checked output row peak at 21 workspace slots.
  for
    (work, entries, accepted) in [
      (35, 21, true),
      (34, 21, false),
      (35, 20, false),
    ] {
    let (_, execution, input) = bounded_binding_rows_fixture(
      rows,
      top_k=true,
      max_work=work,
      max_entries=entries,
    )
    let mut terminal = false
    let mut polls = 0
    while !terminal && polls < 1000 {
      polls += 1
      match advance_bounded_binding_rows(execution, 1).unwrap() {
        BoundedBindingRowsContinue(..) => ()
        BoundedBindingRowsComplete(output, ..) => {
          assert_true(accepted)
          assert_eq(completed_row_count(output), 1)
          assert_true(completed_cell(output, 0, 0) is Some(Number(2.0)))
          terminal = true
        }
        BoundedBindingRowsFailed(Rows(RowLimit), ..) => {
          assert_false(accepted)
          terminal = true
        }
        _ => fail("unexpected global top-k resource outcome")
      }
    }
    assert_true(terminal)
    assert_true(cleanup_bounded_binding_rows(execution).unwrap())
    assert_true(producer_read_available(input))
  }
}

///|
test "bounded global top-k stops before publishing partial output" {
  let (control, execution, input) = bounded_binding_rows_fixture(
    "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]}]",
    top_k=true,
  )
  for _ in 0..<20 {
    assert_true(
      advance_bounded_binding_rows(execution, 1)
      is Ok(BoundedBindingRowsContinue(..)),
    )
  }
  assert_true(@bounded.request_cancel(control))
  assert_true(
    advance_bounded_binding_rows(execution, 1)
    is Ok(BoundedBindingRowsStopped(@bounded.Cancelled, ..)),
  )
  assert_true(bounded_binding_rows_cleanup_pending(execution))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  assert_true(producer_read_available(input))
}

///|
test "bounded partitioned top-k selects each nullable partition and reclaims" {
  let rows = "[{\"id\":1,\"group\":\"b\",\"score\":1}," +
    "{\"id\":2,\"group\":\"a\",\"score\":3}," +
    "{\"id\":3,\"group\":\"b\",\"score\":2}," +
    "{\"id\":4,\"group\":\"a\",\"score\":1}," +
    "{\"id\":5,\"group\":null,\"score\":4}," +
    "{\"id\":6,\"group\":null,\"score\":1}]"
  let (_, execution, input) = bounded_binding_rows_fixture(rows, top_k_by=true)
  let mut completed : CompletedOutput? = None
  let mut polls = 0
  while completed is None && polls < 2000 {
    polls += 1
    match advance_bounded_binding_rows(execution, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsComplete(output, ..) => completed = Some(output)
      _ => fail("partitioned top-k failed")
    }
  }
  guard completed is Some(output) else {
    fail("partitioned top-k did not finish")
  }
  assert_eq(completed_row_count(output), 3)
  assert_eq(completed_column_name(output, 1), Some("id"))
  assert_true(completed_cell(output, 0, 1) is Some(Number(5.0)))
  assert_true(completed_cell(output, 1, 1) is Some(Number(2.0)))
  assert_true(completed_cell(output, 2, 1) is Some(Number(3.0)))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  assert_true(producer_read_available(input))

  let (_, global, input) = bounded_binding_rows_fixture(
    rows,
    top_k_by_empty=true,
  )
  let mut global_output : CompletedOutput? = None
  let mut polls = 0
  while global_output is None && polls < 2000 {
    polls += 1
    match advance_bounded_binding_rows(global, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsComplete(output, ..) => global_output = Some(output)
      _ => fail("empty-partition top-k failed")
    }
  }
  guard global_output is Some(output) else {
    fail("empty-partition top-k did not finish")
  }
  assert_eq(completed_row_count(output), 2)
  assert_true(completed_cell(output, 0, 1) is Some(Number(5.0)))
  assert_true(completed_cell(output, 1, 1) is Some(Number(2.0)))
  assert_true(cleanup_bounded_binding_rows(global).unwrap())
  assert_true(producer_read_available(input))

  let (control, cancelled, input) = bounded_binding_rows_fixture(
    rows,
    top_k_by=true,
  )
  for _ in 0..<20 {
    assert_true(
      advance_bounded_binding_rows(cancelled, 1)
      is Ok(BoundedBindingRowsContinue(..)),
    )
  }
  assert_true(@bounded.request_cancel(control))
  assert_true(
    advance_bounded_binding_rows(cancelled, 1)
    is Ok(BoundedBindingRowsStopped(@bounded.Cancelled, ..)),
  )
  assert_true(cleanup_bounded_binding_rows(cancelled).unwrap())
  assert_true(producer_read_available(input))
}

///|
test "bounded partitioned top-k admits exact work and workspace" {
  let rows = "[{\"id\":1,\"group\":\"a\",\"score\":1}," +
    "{\"id\":2,\"group\":\"a\",\"score\":2}]"
  // Fixed corpus: two rows, three columns, one partition term and one sort
  // term. The expected ceiling is not computed from the run's used budget.
  for
    (work, slots, should_complete) in [
      (56, 23, true),
      (55, 23, false),
      (56, 22, false),
    ] {
    let (_, execution, input) = bounded_binding_rows_fixture(
      rows,
      top_k_by=true,
      max_work=work,
      max_entries=slots,
    )
    let mut terminal = false
    for _ in 0..<1000 {
      if !terminal {
        match advance_bounded_binding_rows(execution, 1).unwrap() {
          BoundedBindingRowsContinue(..) => ()
          BoundedBindingRowsComplete(output, ..) => {
            assert_true(should_complete)
            assert_eq(completed_row_count(output), 1)
            assert_true(completed_cell(output, 0, 1) is Some(Number(2.0)))
            terminal = true
          }
          BoundedBindingRowsFailed(Rows(RowLimit), ..) => {
            assert_false(should_complete)
            terminal = true
          }
          _ => fail("partitioned top-k resource boundary changed")
        }
      }
    }
    assert_true(terminal)
    assert_true(cleanup_bounded_binding_rows(execution).unwrap())
    assert_true(producer_read_available(input))
  }
}

///|
test "partitioned top-k yields inside a long text comparison" {
  let prefix = "x".repeat(400)
  let rows = "[{\"id\":1,\"group\":\"" +
    prefix +
    "a\",\"score\":1},{\"id\":2,\"group\":\"" +
    prefix +
    "b\",\"score\":2}]"
  let (control, cancelled, input) = bounded_binding_rows_fixture(
    rows,
    top_k_by=true,
  )
  let mut previous_work = 0L
  // The two equal 400-unit prefixes require far more than 800 quantum-one
  // resumes; the fixed metadata and output phases alone cannot do so.
  for _ in 0..<800 {
    match advance_bounded_binding_rows(cancelled, 1).unwrap() {
      BoundedBindingRowsContinue(work~, ..) => {
        assert_true(work - previous_work <= 1L)
        previous_work = work
      }
      _ => fail("long key completed before the comparison yielded")
    }
  }
  assert_true(@bounded.request_cancel(control))
  assert_true(
    advance_bounded_binding_rows(cancelled, 1).unwrap()
    is BoundedBindingRowsStopped(@bounded.Cancelled, ..),
  )
  assert_true(cleanup_bounded_binding_rows(cancelled).unwrap())
  assert_true(producer_read_available(input))

  let (_, completed, input) = bounded_binding_rows_fixture(rows, top_k_by=true)
  let mut output : CompletedOutput? = None
  for _ in 0..<5000 {
    if output is Some(_) {
      break
    }
    match advance_bounded_binding_rows(completed, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsComplete(value, ..) => output = Some(value)
      _ => fail("long key did not complete")
    }
  }
  guard output is Some(value) else { fail("long key did not terminate") }
  assert_eq(completed_row_count(value), 2)
  assert_true(completed_cell(value, 0, 1) is Some(Number(1.0)))
  assert_true(completed_cell(value, 1, 1) is Some(Number(2.0)))
  assert_true(cleanup_bounded_binding_rows(completed).unwrap())
  assert_true(producer_read_available(input))
}

///|
test "bounded text comparison charge uses exact UTF-8 bytes" {
  let exact : ControlBudget = { remaining: 6, max_frames: 1, }
  let text = "é😀"
  assert_true(bounded_text_charge_step(exact, text, 0) is Ok(1))
  assert_eq(exact.remaining, 4)
  assert_true(bounded_text_charge_step(exact, text, 1) is Ok(3))
  assert_eq(exact.remaining, 0)

  let short : ControlBudget = { remaining: 5, max_frames: 1, }
  assert_true(bounded_text_charge_step(short, text, 0) is Ok(1))
  assert_true(bounded_text_charge_step(short, text, 1) is Err(Limit))
  assert_eq(short.remaining, 3)
}

///|
test "bounded text cursor admits a scalar before bytewise charging" {
  let exact : ControlBudget = { remaining: 4, max_frames: 1, }
  let cursor : BoundedTextCharge = { offset: 0, next: 0, remaining: 0, }
  for index in 0..<4 {
    let before = exact.remaining
    assert_eq(
      advance_bounded_text_charge(cursor, exact, "𠮷").unwrap(),
      index == 3,
    )
    assert_eq(before - exact.remaining, 1)
  }
  assert_eq(cursor.offset, 2)
  let short : ControlBudget = { remaining: 3, max_frames: 1, }
  reset_bounded_text_charge(cursor)
  assert_true(advance_bounded_text_charge(cursor, short, "𠮷") is Err(Limit))
  assert_eq(short.remaining, 3)
  assert_eq(cursor.offset, 0)
}

///|
test "bounded selected sort charges the same work when cancelled inside a batch" {
  let rows = "[{\"id\":2,\"left\":[1,2],\"right\":[3,4]}," +
    "{\"id\":1,\"left\":[1,2],\"right\":[3,4]}]"
  for quantum in [1, 64] {
    let armed = Ref(false)
    let (_, execution, input) = bounded_binding_rows_fixture(
      rows,
      sort=true,
      source_current=Some(control => {
        if armed.val {
          @bounded.request_cancel(control) |> ignore
        }
        true
      }),
    )
    let mut before = 0L
    for _ in 0..<1000 {
      if execution.state.phase is SortRows {
        break
      }
      match advance_bounded_binding_rows(execution, 1).unwrap() {
        BoundedBindingRowsContinue(work~, ..) => before = work
        _ => fail("sort stopped before its first index step")
      }
    }
    assert_true(execution.state.phase is SortRows)
    // Cancel through the real input observation inside the index advance.
    armed.val = true
    match advance_bounded_binding_rows(execution, quantum).unwrap() {
      BoundedBindingRowsStopped(@bounded.Cancelled, work~, ..) =>
        assert_eq(work - before, 1L)
      _ => fail("sort did not stop before publishing")
    }
    armed.val = false
    assert_true(cleanup_bounded_binding_rows(execution).unwrap())
    assert_true(producer_read_available(input))
  }
}

///|
test "bounded selected empty sort reuses the input order" {
  let (_, execution, input) = bounded_binding_rows_fixture(
    "[{\"id\":3,\"left\":[1,2],\"right\":[3,4]},{\"id\":1,\"left\":[2,1],\"right\":[4,3]},{\"id\":2,\"left\":[5,6],\"right\":[7,8]}]",
    sort_empty=true,
  )
  let mut completed : CompletedOutput? = None
  let mut advances = 0
  while completed is None && advances < 1000 {
    advances += 1
    match advance_bounded_binding_rows(execution, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsComplete(output, ..) => completed = Some(output)
      _ => fail("empty sort failed")
    }
  }
  guard completed is Some(output) else { fail("empty sort did not finish") }
  assert_eq(completed_row_count(output), 3)
  assert_true(completed_cell(output, 0, 0) is Some(Number(3.0)))
  assert_true(completed_cell(output, 1, 0) is Some(Number(1.0)))
  assert_true(completed_cell(output, 2, 0) is Some(Number(2.0)))
  assert_true(producer_read_available(input))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
}

///|
test "bounded selected empty sort admits exact work and workspace" {
  let rows = "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]}]"
  // Work: input row open/close 4, schema names 14, sort-row admission 2,
  // identity indices 2, output row starts 2, copied fields 6.
  // Workspace: metadata 12, identity indices 2, two three-cell row arrays 6.
  let (_, accepted, input) = bounded_binding_rows_fixture(
    rows,
    sort_empty=true,
    max_work=30,
    max_entries=20,
  )
  let mut completed = false
  while !completed {
    match advance_bounded_binding_rows(accepted, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsComplete(output, ..) => {
        assert_eq(completed_row_count(output), 2)
        completed = true
      }
      _ => fail("exact empty sort resources failed")
    }
  }
  assert_true(producer_read_available(input))
  assert_true(cleanup_bounded_binding_rows(accepted).unwrap())

  for (work, slots) in [(29, 20), (30, 19)] {
    let (_, rejected, input) = bounded_binding_rows_fixture(
      rows,
      sort_empty=true,
      max_work=work,
      max_entries=slots,
    )
    let mut failed = false
    while !failed {
      match advance_bounded_binding_rows(rejected, 1).unwrap() {
        BoundedBindingRowsContinue(..) => ()
        BoundedBindingRowsFailed(Rows(RowLimit), ..) => failed = true
        BoundedBindingRowsComplete(_, ..) =>
          fail("one-short empty sort resources completed")
        _ => fail("one-short empty sort resources had another outcome")
      }
    }
    assert_true(producer_read_available(input))
    assert_true(cleanup_bounded_binding_rows(rejected).unwrap())
  }
}

///|
test "bounded selected empty sort uses linear charged advances" {
  let visits = []
  for count in [8, 32] {
    let rows = "[" +
      Array::makei(count, index => {
        "{\"id\":" + index.to_string() + ",\"left\":[1,2],\"right\":[3,4]}"
      }).join(",") +
      "]"
    let (_, execution, _) = bounded_binding_rows_fixture(rows, sort_empty=true)
    let mut advances = 0
    let mut completed : CompletedOutput? = None
    while completed is None && advances < 1000 {
      advances += 1
      match advance_bounded_binding_rows(execution, 1).unwrap() {
        BoundedBindingRowsContinue(..) => ()
        BoundedBindingRowsComplete(output, ..) => completed = Some(output)
        _ => fail("empty sort scaling failed")
      }
    }
    guard completed is Some(output) else { fail("empty sort did not finish") }
    assert_eq(completed_row_count(output), count)
    visits.push(advances)
    assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  }
  assert_true(visits[1] < visits[0] * 5)
}

///|
fn bounded_binding_rows_ordered_context(
  sequence : @lower.PreparedSequence,
  rows~ : Int64 = 2L,
) -> FragmentRuntimeContext raise {
  guard @lower.sequence_step(sequence, 0) is Some(@lower.RowStep(kernel)) else {
    fail("ordered row kernel")
  }
  let references = @lower.prepare_ordered_references(kernel, {
    max_references: 100,
    max_pointer_bytes: 10000,
    max_work: 100000,
    max_frames: 100,
  }).unwrap()
  let contract = admit_ordered_contract(
    registered_relation_contracts(),
    registered_ordered(),
    registry_limits(),
  ).unwrap()
  let params = prepare_ordered_params(contract, references)
  let ordered = prepare_ordered_limits(
    params,
    {
      max_input_rows: rows,
      max_value_bytes: 1000L,
      max_live_value_bytes: 10000L,
      max_work: 100000L,
    },
    10L,
    1000L,
  ).unwrap()
  let pipeline = @lower.prepare_fragment_pipeline(sequence, 0, {
    max_roots: 100,
    max_pointer_bytes: 10000,
    max_work: 100000,
  }).unwrap()
  let request = @lower.prepare_fragment_request(
    pipeline,
    10L,
    1000L,
    row_limits=Some(ordered.limits),
  ).unwrap()
  prepare_runtime_fragment(
    request,
    test_fragment_contract(),
    material_demands(),
    registry_limits(),
    ordered.limits,
    ordered=Some(ordered.params.contract),
  ).unwrap()
}

///|
fn bounded_binding_rows_ordered_fixture() -> (
  BoundedBindingRowsExecution,
  ProducerRead,
) raise {
  let source_owner = row_owner("")
  let source_sequence = prepared_sequence(source_owner)
  let source_generated = prepare_generated_sequence(
    registered_relation_contracts(),
    source_sequence,
    [],
    ["values_0"],
    100000,
    10000,
  ).unwrap()
  let source = completed_output(
    execute_generated_sequence(source_generated, [], compute_test_limits()).unwrap(),
    @pipeline.Step(0),
  ).unwrap()
  let producer = @pipeline.produced_input(
    @lower.pipeline(@lower.bound_preparation(source_owner)),
    @pipeline.Step(0),
  ).unwrap()
  let checked = @pipeline.check_with_evidence(
    input_cursor(
      "[{\"derive\":[{\"old\":\"a\"},{\"next\":\"old + b\"}],\"from\":\"rows\"}]",
    ),
    [("rows", @pipeline.ProducedInput(producer))],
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
  let sequence = prepared_sequence(receiver)
  let generated = prepare_generated_sequence(
    registered_relation_contracts(),
    sequence,
    [bounded_binding_rows_ordered_context(sequence)],
    ["derive_0"],
    100000,
    10000,
  ).unwrap()
  let bound = bind_completed_input(receiver, 0, source_owner, source).unwrap()
  let input = prepare_producer_read(receiver, bound, 100, 10000).unwrap()
  let execution = start_bounded_binding_rows(
    @bounded.control(),
    generated,
    input,
    100,
    run_limits().input_values,
    run_limits().output_values,
    100000,
    100,
    10000,
    10000,
  ).unwrap()
  (execution, input)
}

///|
fn bounded_binding_rows_keyed_take_fixture(
  max_work : Int32,
  max_entries~ : Int32 = 10000,
  long_text~ : Bool = false,
  long_text_selected~ : Bool = false,
  output_limits~ : ValueLimits? = None,
) -> (BoundedBindingRowsExecution, ProducerRead) raise {
  let source_owner = take_key_owner("[{\"sort\":[]}]")
  let source_sequence = prepared_sequence(source_owner)
  let source_generated = prepare_generated_sequence(
    registered_relation_contracts(),
    source_sequence,
    [],
    ["sort_0"],
    100000,
    10000,
  ).unwrap()
  let captured = capture_input(
    source_owner,
    0,
    [
      input_cursor(
        "{\"n\":3,\"s\":\"" +
        (if long_text {
          Array::make(256, "aaaaaaaaaaaaaaaa").join("")
        } else {
          "third"
        }) +
        "\"}",
      ),
      input_cursor(
        "{\"n\":1,\"s\":\"" +
        (if long_text_selected {
          Array::make(256, "aaaaaaaaaaaaaaaa").join("")
        } else {
          "first"
        }) +
        "\"}",
      ),
      input_cursor("{\"n\":2,\"s\":\"second\"}"),
    ],
    max_rows=3,
    run_limits().input_values,
  ).unwrap()
  let source = completed_output(
    execute_generated_sequence(
      source_generated,
      [captured],
      compute_test_limits(),
    ).unwrap(),
    @pipeline.Step(0),
  ).unwrap()
  let producer = @pipeline.produced_input(
    @lower.pipeline(@lower.bound_preparation(source_owner)),
    @pipeline.Step(0),
  ).unwrap()
  let receiver = sort_input_owner(
    @pipeline.ProducedInput(producer),
    "[{\"take\":1}]",
  )
  let sequence = prepared_sequence(receiver)
  guard @lower.node_at(@lower.bound_preparation(receiver), 0) is Some(node) &&
    @lower.order_node_id(node) is Some(_) else {
    fail("take requires an inherited key-completion sort")
  }
  let generated = prepare_generated_sequence(
    registered_relation_contracts(),
    sequence,
    [],
    ["limit_0"],
    100000,
    10000,
  ).unwrap()
  let bound = bind_completed_input(receiver, 0, source_owner, source).unwrap()
  let input = prepare_producer_read(receiver, bound, 100, 10000).unwrap()
  let execution = start_bounded_binding_rows(
    @bounded.control(),
    generated,
    input,
    100,
    run_limits().input_values,
    output_limits.unwrap_or_else(() => run_limits().output_values),
    max_work,
    100,
    max_entries,
    10000,
  ).unwrap()
  (execution, input)
}

///|
test "bounded binding rows resume vector expressions and complete exactly" {
  let (_, execution, input) = bounded_binding_rows_fixture(
    "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]}]",
  )
  let mut advances = 0
  let mut completed : CompletedOutput? = None
  while completed is None {
    advances += 1
    match advance_bounded_binding_rows(execution, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsComplete(output, ..) => completed = Some(output)
      BoundedBindingRowsFailed(_, ..) => fail("unexpected failure")
      BoundedBindingRowsStopped(_, ..) => fail("unexpected stop")
    }
  }
  assert_true(advances > 10)
  let output = completed.unwrap()
  assert_eq(completed_row_count(output), 2)
  assert_eq(completed_column_count(output), 5)
  assert_eq(
    Array::makei(5, column => completed_column_name(output, column).unwrap()),
    ["id", "joined", "left", "right", "score"],
  )
  assert_true(completed_cell(output, 0, 4) is Some(Number(11.0)))
  assert_true(completed_cell(output, 1, 4) is Some(Number(11.0)))
  guard completed_cell(output, 0, 1) is Some(Captured(@admitted.Vector(joined))) else {
    fail("expected joined vector")
  }
  assert_eq(@admitted.elements(joined), [3.0, 4.0, 1.0, 2.0])
  assert_true(producer_read_available(input))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  assert_false(bounded_binding_rows_cleanup_pending(execution))
}

///|
test "bounded vector expressions admit exact work and workspace" {
  let rows = "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]}]"
  // The two-row fixture executes both dot score and concatenation through the
  // selected derive path. Its control boundary is138: the old160 minus two
  // obsolete snapshot scans of id/left/right (2+4+5 UTF-8 bytes per row).
  // Input occurrences, actual lookups, expression transitions and output names
  // keep their full charges. The
  // simultaneous metadata, retained roots, and vector scratch peak at 34.
  for
    (limit_work, slots, accepted) in [
      (138, 34, true),
      (137, 34, false),
      (138, 33, false),
    ] {
    let (_, execution, _) = bounded_binding_rows_fixture(
      rows,
      max_work=limit_work,
      max_entries=slots,
    )
    let mut done = false
    let mut polls = 0
    while !done && polls < 1000 {
      polls += 1
      match advance_bounded_binding_rows(execution, 1).unwrap() {
        BoundedBindingRowsContinue(..) => ()
        BoundedBindingRowsComplete(output, ..) => {
          assert_true(accepted)
          assert_eq(completed_row_count(output), 2)
          assert_true(completed_cell(output, 0, 4) is Some(Number(11.0)))
          guard completed_cell(output, 0, 1)
            is Some(Captured(@admitted.Vector(joined))) else {
            fail("expected concatenated vector")
          }
          assert_eq(@admitted.elements(joined), [3.0, 4.0, 1.0, 2.0])
          done = true
        }
        BoundedBindingRowsFailed(Rows(RowLimit), ..) => {
          assert_false(accepted)
          assert_true(bounded_binding_rows_cleanup_pending(execution))
          done = true
        }
        _ => fail("unexpected vector boundary outcome")
      }
    }
    assert_true(done)
    assert_true(cleanup_bounded_binding_rows(execution).unwrap())
    assert_false(bounded_binding_rows_cleanup_pending(execution))
  }
}

///|
test "bounded binding rows cancel without publishing partial output" {
  let (control, execution, input) = bounded_binding_rows_fixture(
    "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]}]",
  )
  let mut private_row_completed = false
  for _ in 0..<1000 {
    match advance_bounded_binding_rows(execution, 1) {
      Ok(BoundedBindingRowsContinue(progress~, ..)) =>
        if progress > 0L {
          private_row_completed = true
          break
        }
      _ => fail("vector expression completed before cancellation")
    }
  }
  assert_true(private_row_completed)
  assert_true(@bounded.request_cancel(control))
  assert_true(
    advance_bounded_binding_rows(execution, 1)
    is Ok(BoundedBindingRowsStopped(@bounded.Cancelled, ..)),
  )
  assert_true(producer_read_available(input))
  assert_true(bounded_binding_rows_cleanup_pending(execution))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  assert_false(bounded_binding_rows_cleanup_pending(execution))
  assert_true(producer_read_available(input))
}

///|
test "bounded selected assertion preserves rows and rejects a later failure" {
  let rows = "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]}]"
  let (_, accepted, source) = bounded_binding_rows_fixture(
    rows,
    assert_all=true,
  )
  let mut completed : CompletedOutput? = None
  let mut advances = 0
  while completed is None && advances < 1000 {
    advances += 1
    match advance_bounded_binding_rows(accepted, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsComplete(output, ..) => completed = Some(output)
      _ => fail("valid assertion failed")
    }
  }
  guard completed is Some(output) else { fail("assertion did not finish") }
  assert_eq(completed_row_count(output), 2)
  assert_true(completed_cell(output, 0, 0) is Some(Number(1.0)))
  assert_true(completed_cell(output, 1, 0) is Some(Number(2.0)))
  assert_true(producer_read_available(source))
  assert_true(cleanup_bounded_binding_rows(accepted).unwrap())

  let (_, rejected, rejected_input) = bounded_binding_rows_fixture(
    "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":-1,\"left\":[2,1],\"right\":[4,3]}]",
    assert_all=true,
  )
  let mut failed = false
  let mut failure_advances = 0
  while !failed && failure_advances < 1000 {
    failure_advances += 1
    match advance_bounded_binding_rows(rejected, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsFailed(Rows(AssertionPredicate(1)), ..) => failed = true
      BoundedBindingRowsComplete(_, ..) =>
        fail("failed assertion published rows")
      _ => fail("assertion reported the wrong failure")
    }
  }
  assert_true(failed)
  assert_true(bounded_binding_rows_cleanup_pending(rejected))
  assert_true(producer_read_available(rejected_input))
  assert_true(cleanup_bounded_binding_rows(rejected).unwrap())
}

///|
test "bounded selected assertion cancels without publishing rows" {
  let (control, execution, input) = bounded_binding_rows_fixture(
    "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]}]",
    assert_all=true,
  )
  for _ in 0..<20 {
    assert_true(
      advance_bounded_binding_rows(execution, 1)
      is Ok(BoundedBindingRowsContinue(..)),
    )
  }
  assert_true(@bounded.request_cancel(control))
  assert_true(
    advance_bounded_binding_rows(execution, 1)
    is Ok(BoundedBindingRowsStopped(@bounded.Cancelled, ..)),
  )
  assert_true(bounded_binding_rows_cleanup_pending(execution))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  assert_true(producer_read_available(input))
}

///|
test "bounded selected assertion admits its exact input boundary" {
  let (_, execution, input) = bounded_binding_rows_fixture(
    "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]}]",
    assert_all=true,
    input_limits=Some({
      max_nodes: 16,
      max_text_bytes: 22,
      max_depth: 3,
      max_work: 38,
    }),
  )
  let mut completed = false
  let mut advances = 0
  while !completed && advances < 1000 {
    advances += 1
    match advance_bounded_binding_rows(execution, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsComplete(output, ..) => {
        assert_eq(completed_row_count(output), 2)
        completed = true
      }
      _ => fail("exact assertion input boundary failed")
    }
  }
  assert_true(completed)
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  assert_true(producer_read_available(input))
}

///|
fn verify_selected_assertion_resources(
  unique : Bool,
  exact_work : Int32,
  exact_slots : Int32,
) -> Unit raise {
  let rows = "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]}]"
  for
    (work, slots, should_complete) in [
      (exact_work, exact_slots, true),
      (exact_work - 1, exact_slots, false),
      (exact_work, exact_slots - 1, false),
    ] {
    let (_, execution, input) = bounded_binding_rows_fixture(
      rows,
      assert_all=!unique,
      assert_unique=unique,
      max_work=work,
      max_entries=slots,
    )
    let mut terminal = false
    let mut advances = 0
    while !terminal && advances < 1000 {
      advances += 1
      match advance_bounded_binding_rows(execution, 1).unwrap() {
        BoundedBindingRowsContinue(..) => ()
        BoundedBindingRowsComplete(output, ..) => {
          assert_true(should_complete)
          assert_eq(completed_row_count(output), 2)
          terminal = true
        }
        BoundedBindingRowsFailed(Rows(RowLimit), ..) => {
          assert_false(should_complete)
          terminal = true
        }
        _ => fail("assertion resource boundary had another outcome")
      }
    }
    assert_true(terminal)
    assert_true(bounded_binding_rows_cleanup_pending(execution))
    assert_true(cleanup_bounded_binding_rows(execution).unwrap())
    assert_true(producer_read_available(input))
  }
}

///|
test "bounded selected where assertion admits exact work and workspace" {
  // Two row starts (2), six shared snapshot entries (6), two predicate
  // evaluations (18), and six output names (22) cost 48. Snapshot aliases
  // retain checked names without traversing their 22 UTF-8 bytes again.
  // Nine metadata slots overlap two retained roots and three slots each for
  // snapshot, output row, and checked row, giving a peak of 20.
  verify_selected_assertion_resources(false, 48, 20)
}

///|
test "bounded selected unique assertion admits exact work and workspace" {
  // The two-row key/index/comparison path costs 17 control units. Two row
  // starts and six output field names cost another 24, for 41 total.
  // Ten metadata slots overlap six output and checked-row slots at peak.
  verify_selected_assertion_resources(true, 41, 16)
}

///|
test "bounded selected assertion rejects an input one node short" {
  let (_, execution, input) = bounded_binding_rows_fixture(
    "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]}]",
    assert_all=true,
    input_limits=Some({
      max_nodes: 15,
      max_text_bytes: 22,
      max_depth: 3,
      max_work: 38,
    }),
  )
  let mut failed = false
  let mut advances = 0
  while !failed && advances < 1000 {
    advances += 1
    match advance_bounded_binding_rows(execution, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsFailed(InputLimit, ..) => failed = true
      _ => fail("one-short assertion input boundary had another outcome")
    }
  }
  assert_true(failed)
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  assert_true(producer_read_available(input))
}

///|
test "selected binding rows stop within a larger checked sequence" {
  let (control, execution, input) = bounded_binding_rows_fixture(
    "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]}]",
    following_step=true,
  )
  assert_true(
    advance_bounded_binding_rows(execution, 1)
    is Ok(BoundedBindingRowsContinue(..)),
  )
  assert_true(@bounded.request_cancel(control))
  assert_true(
    advance_bounded_binding_rows(execution, 1)
    is Ok(BoundedBindingRowsStopped(@bounded.Cancelled, ..)),
  )
  assert_true(bounded_binding_rows_cleanup_pending(execution))
  assert_true(producer_read_available(input))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  assert_false(bounded_binding_rows_cleanup_pending(execution))
}

///|
test "bounded selected filter evaluates demanded rows once" {
  let (_, execution, input) = bounded_binding_rows_fixture(
    "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]}]",
    filter=true,
  )
  let mut advances = 0
  let mut completed : CompletedOutput? = None
  while completed is None {
    advances += 1
    match advance_bounded_binding_rows(execution, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsComplete(output, ..) => completed = Some(output)
      BoundedBindingRowsFailed(_, ..) => fail("unexpected filter failure")
      BoundedBindingRowsStopped(_, ..) => fail("unexpected filter stop")
    }
  }
  assert_true(advances > 6)
  let output = completed.unwrap()
  assert_eq(completed_row_count(output), 1)
  assert_true(completed_cell(output, 0, 0) is Some(Number(2.0)))
  assert_true(producer_read_available(input))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
}

///|
test "bounded selected unique assertion preserves distinct input order" {
  let (_, execution, input) = bounded_binding_rows_fixture(
    "[{\"id\":2,\"left\":[1,2],\"right\":[3,4]},{\"id\":1,\"left\":[2,1],\"right\":[4,3]}]",
    assert_unique=true,
  )
  let mut completed : CompletedOutput? = None
  let mut advances = 0
  while completed is None && advances < 1000 {
    advances += 1
    match advance_bounded_binding_rows(execution, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsComplete(output, ..) => completed = Some(output)
      _ => fail("unexpected unique assertion failure")
    }
  }
  guard completed is Some(output) else { fail("assertion did not complete") }
  assert_true(advances > 10)
  assert_eq(completed_row_count(output), 2)
  assert_true(completed_cell(output, 0, 0) is Some(Number(2.0)))
  assert_true(completed_cell(output, 1, 0) is Some(Number(1.0)))
  assert_true(producer_read_available(input))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
}

///|
test "bounded selected unique assertion rejects duplicates before output" {
  let (_, execution, input) = bounded_binding_rows_fixture(
    "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":1,\"left\":[2,1],\"right\":[4,3]}]",
    assert_unique=true,
  )
  let mut failed = false
  let mut advances = 0
  while !failed && advances < 1000 {
    advances += 1
    match advance_bounded_binding_rows(execution, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsFailed(Rows(AssertionDuplicate(0, 1)), ..) =>
        failed = true
      _ => fail("unexpected unique assertion outcome")
    }
  }
  assert_true(failed)
  assert_true(bounded_binding_rows_cleanup_pending(execution))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  assert_true(producer_read_available(input))
}

///|
test "bounded distinct yields and stops during adjacent long-key comparison" {
  let key = "x".repeat(256)
  let rows = "[{\"id\":1,\"tag\":\"" +
    key +
    "\"},{\"id\":1,\"tag\":\"" +
    key +
    "\"}]"
  let (control, execution, input) = bounded_binding_rows_fixture(
    rows,
    distinct=true,
  )
  let mut comparing = false
  for _ in 0..<3000 {
    assert_true(
      advance_bounded_binding_rows(execution, 1)
      is Ok(BoundedBindingRowsContinue(..)),
    )
    let (phase, comparison, term) = bounded_binding_rows_comparison_state(
      execution,
    )
    if phase is MarkDistinct && comparison >= 1 && term == 1 {
      comparing = true
      break
    }
  }
  assert_true(comparing)
  assert_true(@bounded.request_cancel(control))
  assert_true(
    advance_bounded_binding_rows(execution, 1)
    is Ok(BoundedBindingRowsStopped(@bounded.Cancelled, ..)),
  )
  assert_true(bounded_binding_rows_cleanup_pending(execution))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  assert_true(producer_read_available(input))

  let (_, completed, completed_input) = bounded_binding_rows_fixture(
    rows,
    distinct=true,
  )
  let mut output : CompletedOutput? = None
  for _ in 0..<4000 {
    if output is Some(_) {
      break
    }
    match advance_bounded_binding_rows(completed, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsComplete(value, ..) => output = Some(value)
      _ => fail("long-key distinct failed")
    }
  }
  guard output is Some(value) else { fail("long-key distinct did not finish") }
  assert_eq(completed_row_count(value), 1)
  assert_true(cleanup_bounded_binding_rows(completed).unwrap())
  assert_true(producer_read_available(completed_input))
}

///|
test "bounded unique assertion yields and stops during long text equality" {
  let key = "x".repeat(256)
  let rows = "[{\"id\":1,\"tag\":\"" +
    key +
    "\"},{\"id\":2,\"tag\":\"" +
    key +
    "\"}]"
  let (control, execution, input) = bounded_binding_rows_fixture(
    rows,
    assert_unique=true,
    unique_text=true,
  )
  let mut comparing = false
  for _ in 0..<3000 {
    assert_true(
      advance_bounded_binding_rows(execution, 1)
      is Ok(BoundedBindingRowsContinue(..)),
    )
    let (phase, comparison, _) = bounded_binding_rows_comparison_state(
      execution,
    )
    if phase is CheckUniquePairs && comparison >= 1 {
      comparing = true
      break
    }
  }
  assert_true(comparing)
  assert_true(@bounded.request_cancel(control))
  assert_true(
    advance_bounded_binding_rows(execution, 1)
    is Ok(BoundedBindingRowsStopped(@bounded.Cancelled, ..)),
  )
  assert_true(bounded_binding_rows_cleanup_pending(execution))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  assert_true(producer_read_available(input))

  let (_, rejected, rejected_input) = bounded_binding_rows_fixture(
    rows,
    assert_unique=true,
    unique_text=true,
  )
  let mut failed = false
  for _ in 0..<4000 {
    if failed {
      break
    }
    match advance_bounded_binding_rows(rejected, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsFailed(Rows(AssertionDuplicate(0, 1)), ..) =>
        failed = true
      BoundedBindingRowsComplete(_, ..) =>
        fail("duplicate long key published output")
      _ => fail("long-key unique assertion failed differently")
    }
  }
  assert_true(failed)
  assert_true(cleanup_bounded_binding_rows(rejected).unwrap())
  assert_true(producer_read_available(rejected_input))
}

///|
test "bounded selected unique assertion rejects a nullable NULL key" {
  let (_, execution, input) = bounded_binding_rows_fixture(
    "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":null,\"left\":[2,1],\"right\":[4,3]}]",
    assert_unique=true,
    id_nullable=true,
  )
  let mut failed = false
  let mut advances = 0
  while !failed && advances < 1000 {
    advances += 1
    match advance_bounded_binding_rows(execution, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsFailed(Rows(AssertionNullKey(1, 0)), ..) =>
        failed = true
      _ => fail("unexpected nullable unique assertion outcome")
    }
  }
  assert_true(failed)
  assert_true(bounded_binding_rows_cleanup_pending(execution))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  assert_true(producer_read_available(input))
}

///|
test "bounded selected unique assertion accepts empty input" {
  let (_, execution, input) = bounded_binding_rows_fixture(
    "[]",
    assert_unique=true,
  )
  let mut completed : CompletedOutput? = None
  let mut advances = 0
  while completed is None && advances < 1000 {
    advances += 1
    match advance_bounded_binding_rows(execution, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsComplete(output, ..) => completed = Some(output)
      _ => fail("unexpected empty unique assertion failure")
    }
  }
  guard completed is Some(output) else {
    fail("empty assertion did not complete")
  }
  assert_eq(completed_row_count(output), 0)
  assert_true(producer_read_available(input))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
}

///|
test "bounded selected unique assertion cancels during key validation" {
  let (control, execution, input) = bounded_binding_rows_fixture(
    "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]}]",
    assert_unique=true,
  )
  for _ in 0..<2 {
    assert_true(
      advance_bounded_binding_rows(execution, 1)
      is Ok(BoundedBindingRowsContinue(..)),
    )
  }
  assert_true(@bounded.request_cancel(control))
  assert_true(
    advance_bounded_binding_rows(execution, 1)
    is Ok(BoundedBindingRowsStopped(@bounded.Cancelled, ..)),
  )
  assert_true(bounded_binding_rows_cleanup_pending(execution))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  assert_true(producer_read_available(input))
}

///|
test "bounded selected unique assertion cancels during index sorting" {
  let rows = "[" +
    Array::makei(32, index => {
      "{\"id\":" + index.to_string() + ",\"left\":[1,2],\"right\":[3,4]}"
    }).join(",") +
    "]"
  let (control, execution, input) = bounded_binding_rows_fixture(
    rows,
    assert_unique=true,
  )
  // One key preparation, 32 NULL checks, sort setup, and six sort steps.
  for _ in 0..<40 {
    assert_true(
      advance_bounded_binding_rows(execution, 1)
      is Ok(BoundedBindingRowsContinue(..)),
    )
  }
  assert_true(@bounded.request_cancel(control))
  assert_true(
    advance_bounded_binding_rows(execution, 1)
    is Ok(BoundedBindingRowsStopped(@bounded.Cancelled, ..)),
  )
  assert_true(bounded_binding_rows_cleanup_pending(execution))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  assert_true(producer_read_available(input))
}

///|
test "bounded selected unique assertion reclaims a failed child sort" {
  let rows = "[" +
    Array::makei(32, index => {
      "{\"id\":" + index.to_string() + ",\"left\":[1,2],\"right\":[3,4]}"
    }).join(",") +
    "]"
  let (_, execution, input) = bounded_binding_rows_fixture(
    rows,
    assert_unique=true,
    max_work=45,
  )
  let mut failed = false
  let mut advances = 0
  while !failed && advances < 1000 {
    advances += 1
    match advance_bounded_binding_rows(execution, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsFailed(Rows(RowLimit), ..) => failed = true
      _ => fail("unexpected unique sort work outcome")
    }
  }
  assert_true(failed)
  assert_true(bounded_binding_rows_cleanup_pending(execution))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  assert_true(producer_read_available(input))
}

///|
test "bounded selected unique assertion has exact workspace peak" {
  let rows = "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]}]"
  // Ten retained metadata entries, one key order, four merge-index slots,
  // then six output-row and checked-value slots at the later peak.
  let (_, accepted, accepted_input) = bounded_binding_rows_fixture(
    rows,
    assert_unique=true,
    max_entries=16,
  )
  let mut completed = false
  let mut advances = 0
  while !completed && advances < 1000 {
    advances += 1
    match advance_bounded_binding_rows(accepted, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsComplete(output, ..) => {
        assert_eq(completed_row_count(output), 2)
        completed = true
      }
      _ => fail("exact unique workspace boundary failed")
    }
  }
  assert_true(completed)
  assert_true(cleanup_bounded_binding_rows(accepted).unwrap())
  assert_true(producer_read_available(accepted_input))
  let (_, rejected, rejected_input) = bounded_binding_rows_fixture(
    rows,
    assert_unique=true,
    max_entries=15,
  )
  let mut failed = false
  advances = 0
  while !failed && advances < 1000 {
    advances += 1
    match advance_bounded_binding_rows(rejected, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsFailed(Rows(RowLimit), ..) => failed = true
      _ => fail("one-short unique workspace boundary had another outcome")
    }
  }
  assert_true(failed)
  assert_true(cleanup_bounded_binding_rows(rejected).unwrap())
  assert_true(producer_read_available(rejected_input))
}

///|
test "bounded selected filter cancels before publication" {
  let (control, execution, input) = bounded_binding_rows_fixture(
    "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]}]",
    filter=true,
  )
  for _ in 0..<15 {
    assert_true(
      advance_bounded_binding_rows(execution, 1)
      is Ok(BoundedBindingRowsContinue(..)),
    )
  }
  assert_true(@bounded.request_cancel(control))
  assert_true(
    advance_bounded_binding_rows(execution, 1)
    is Ok(BoundedBindingRowsStopped(@bounded.Cancelled, ..)),
  )
  assert_true(bounded_binding_rows_cleanup_pending(execution))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  assert_true(producer_read_available(input))
}

///|
test "bounded selected derive admits exact work and workspace" {
  let rows = "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]}]"
  // Two input and row-opening charges, six shared snapshot field charges,
  // two eight-unit scalar expression evaluations, and 30 output-name bytes
  // give 56 control units. Snapshot aliases do not traverse name bytes again.
  // The structural peak is 12 metadata slots plus 15 overlapping retained/row/
  // expression slots.
  for
    (work, slots, accepted) in [
      (56, 27, true),
      (55, 27, false),
      (56, 26, false),
    ] {
    let (_, execution, input) = bounded_binding_rows_fixture(
      rows,
      derive_scalar=true,
      max_work=work,
      max_entries=slots,
    )
    let mut finished = false
    let mut polls = 0
    while !finished && polls < 1000 {
      polls += 1
      match advance_bounded_binding_rows(execution, 1).unwrap() {
        BoundedBindingRowsContinue(..) => ()
        BoundedBindingRowsComplete(output, ..) => {
          assert_true(accepted)
          assert_eq(completed_row_count(output), 2)
          assert_eq(completed_column_name(output, 2), Some("next"))
          assert_true(completed_cell(output, 0, 2) is Some(Number(2.0)))
          assert_true(completed_cell(output, 1, 2) is Some(Number(3.0)))
          finished = true
        }
        BoundedBindingRowsFailed(Rows(RowLimit), ..) => {
          assert_false(accepted)
          assert_true(bounded_binding_rows_cleanup_pending(execution))
          finished = true
        }
        _ => fail("unexpected derive outcome")
      }
    }
    assert_true(finished)
    assert_true(producer_read_available(input))
    assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  }
}

///|
test "bounded selected derive admits exact input and rejects one-short" {
  let rows = "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]}]"
  // Each input row owns one object, three field values, and four vector
  // components. Both rows therefore require exactly 16 input value nodes.
  for (nodes, accepted) in [(16, true), (15, false)] {
    let (_, execution, input) = bounded_binding_rows_fixture(
      rows,
      derive_scalar=true,
      input_limits=Some({
        max_nodes: nodes,
        max_text_bytes: 22,
        max_depth: 3,
        max_work: 38,
      }),
    )
    let mut finished = false
    let mut polls = 0
    while !finished && polls < 1000 {
      polls += 1
      match advance_bounded_binding_rows(execution, 1).unwrap() {
        BoundedBindingRowsContinue(..) => ()
        BoundedBindingRowsComplete(output, ..) => {
          assert_true(accepted)
          assert_eq(completed_row_count(output), 2)
          finished = true
        }
        BoundedBindingRowsFailed(InputLimit, ..) => {
          assert_false(accepted)
          assert_true(bounded_binding_rows_cleanup_pending(execution))
          finished = true
        }
        _ => fail("derive input boundary had another outcome")
      }
    }
    assert_true(finished)
    assert_true(producer_read_available(input))
    assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  }
}

///|
test "bounded selected derive stops after work without publication" {
  let (control, execution, input) = bounded_binding_rows_fixture(
    "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]}]",
    derive_scalar=true,
  )
  for _ in 0..<15 {
    assert_true(
      advance_bounded_binding_rows(execution, 1)
      is Ok(BoundedBindingRowsContinue(..)),
    )
  }
  assert_true(@bounded.request_cancel(control))
  assert_true(
    advance_bounded_binding_rows(execution, 1)
    is Ok(BoundedBindingRowsStopped(@bounded.Cancelled, ..)),
  )
  assert_true(bounded_binding_rows_cleanup_pending(execution))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  assert_true(producer_read_available(input))
}

///|
test "bounded selected filter admits exact work and workspace" {
  let rows = "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]}]"
  // The fixed two-row comparison costs 37 control units: the original 59
  // less 22 name bytes no longer traversed by shared snapshot entries.
  // Metadata, retained roots, predicate scratch, and row views peak at 20.
  let (_, accepted, input) = bounded_binding_rows_fixture(
    rows,
    filter=true,
    max_work=37,
    max_entries=20,
  )
  let mut completed = false
  let mut advances = 0
  while !completed && advances < 500 {
    advances += 1
    match advance_bounded_binding_rows(accepted, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsComplete(output, ..) => {
        assert_eq(completed_row_count(output), 1)
        assert_true(completed_cell(output, 0, 0) is Some(Number(2.0)))
        completed = true
      }
      _ => fail("exact selected filter resources failed")
    }
  }
  assert_true(completed)
  assert_true(producer_read_available(input))
  assert_true(cleanup_bounded_binding_rows(accepted).unwrap())

  for (work, slots) in [(36, 20), (37, 19)] {
    let (_, rejected, input) = bounded_binding_rows_fixture(
      rows,
      filter=true,
      max_work=work,
      max_entries=slots,
    )
    let mut failed = false
    let mut polls = 0
    while !failed && polls < 500 {
      polls += 1
      match advance_bounded_binding_rows(rejected, 1).unwrap() {
        BoundedBindingRowsContinue(..) => ()
        BoundedBindingRowsFailed(Rows(RowLimit), ..) => failed = true
        BoundedBindingRowsComplete(_, ..) =>
          fail("one-short selected filter resources completed")
        _ => fail("one-short selected filter had another outcome")
      }
    }
    assert_true(failed)
    assert_true(producer_read_available(input))
    assert_true(bounded_binding_rows_cleanup_pending(rejected))
    assert_true(cleanup_bounded_binding_rows(rejected).unwrap())
  }
}

///|
test "bounded selected filter admits its exact input boundary" {
  let (_, execution, input) = bounded_binding_rows_fixture(
    "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]}]",
    filter=true,
    input_limits=Some({
      max_nodes: 16,
      max_text_bytes: 22,
      max_depth: 3,
      max_work: 38,
    }),
  )
  let mut completed : CompletedOutput? = None
  let mut advances = 0
  while completed is None && advances < 1000 {
    advances += 1
    match advance_bounded_binding_rows(execution, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsComplete(output, ..) => completed = Some(output)
      _ => fail("exact filter input boundary failed")
    }
  }
  guard completed is Some(output) else { fail("filter did not complete") }
  assert_eq(completed_row_count(output), 1)
  assert_true(completed_cell(output, 0, 0) is Some(Number(2.0)))
  assert_true(producer_read_available(input))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
}

///|
test "bounded selected filter rejects an input one node short" {
  let (_, execution, input) = bounded_binding_rows_fixture(
    "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]}]",
    filter=true,
    input_limits=Some({
      max_nodes: 15,
      max_text_bytes: 22,
      max_depth: 3,
      max_work: 38,
    }),
  )
  let mut failed = false
  let mut advances = 0
  while !failed && advances < 1000 {
    advances += 1
    match advance_bounded_binding_rows(execution, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsFailed(InputLimit, ..) => failed = true
      BoundedBindingRowsComplete(_, ..) => fail("short filter input completed")
      _ => fail("short filter input had another outcome")
    }
  }
  assert_true(failed)
  assert_true(producer_read_available(input))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
}

///|
test "bounded selected projection preserves schema order and input admission" {
  let (_, execution, input) = bounded_binding_rows_fixture(
    "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]}]",
    select=true,
  )
  let mut advances = 0
  let mut completed : CompletedOutput? = None
  while completed is None {
    advances += 1
    match advance_bounded_binding_rows(execution, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsComplete(output, ..) => completed = Some(output)
      BoundedBindingRowsFailed(_, ..) => fail("unexpected projection failure")
      BoundedBindingRowsStopped(_, ..) => fail("unexpected projection stop")
    }
  }
  assert_true(advances > 10)
  let output = completed.unwrap()
  assert_eq(completed_row_count(output), 2)
  assert_eq(completed_column_count(output), 2)
  assert_eq(completed_column_name(output, 0), Some("id"))
  assert_eq(completed_column_name(output, 1), Some("right"))
  assert_true(completed_cell(output, 0, 0) is Some(Number(1.0)))
  guard completed_cell(output, 1, 1) is Some(Captured(@admitted.Vector(right))) else {
    fail("expected selected vector")
  }
  assert_eq(@admitted.elements(right), [4.0, 3.0])
  assert_true(producer_read_available(input))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
}

///|
test "bounded selected projection admits exact work and workspace" {
  let rows = "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]}]"
  // Work: two input-row openings, two output-row openings, and the
  // seven UTF-8 output-name bytes charged for each of two rows.
  // Workspace: two selected-field view entries, three input names, two
  // output names, three input ordinals, two selected ordinals, and four
  // slots for one output row plus its checked copy.
  let (_, accepted, input) = bounded_binding_rows_fixture(
    rows,
    select=true,
    max_work=18,
    max_entries=16,
  )
  let mut completed = false
  let mut polls = 0
  while !completed && polls < 500 {
    polls += 1
    match advance_bounded_binding_rows(accepted, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsComplete(output, ..) => {
        assert_eq(completed_row_count(output), 2)
        assert_eq(completed_column_name(output, 0), Some("id"))
        assert_eq(completed_column_name(output, 1), Some("right"))
        completed = true
      }
      _ => fail("exact selected projection resources failed")
    }
  }
  assert_true(completed)
  assert_true(producer_read_available(input))
  assert_true(cleanup_bounded_binding_rows(accepted).unwrap())

  for (work, slots) in [(17, 16), (18, 15)] {
    let (_, rejected, input) = bounded_binding_rows_fixture(
      rows,
      select=true,
      max_work=work,
      max_entries=slots,
    )
    let mut failed = false
    let mut polls = 0
    while !failed && polls < 500 {
      polls += 1
      match advance_bounded_binding_rows(rejected, 1).unwrap() {
        BoundedBindingRowsContinue(..) => ()
        BoundedBindingRowsFailed(Rows(RowLimit), ..) => failed = true
        BoundedBindingRowsComplete(_, ..) =>
          fail("one-short selected projection resources completed")
        _ => fail("one-short selected projection had another outcome")
      }
    }
    assert_true(failed)
    assert_true(producer_read_available(input))
    assert_true(bounded_binding_rows_cleanup_pending(rejected))
    assert_true(cleanup_bounded_binding_rows(rejected).unwrap())
  }
}

///|
fn bounded_projection_source_form_limits(
  rename : Bool,
  work : Int32,
  workspace : Int32,
  accepted : Bool,
) -> Unit raise {
  let rows = "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]}]"
  let (_, execution, input) = bounded_binding_rows_fixture(
    rows,
    rename~,
    drop=!rename,
    max_work=work,
    max_entries=workspace,
  )
  let mut terminated = false
  let mut polls = 0
  while !terminated && polls < 500 {
    polls += 1
    match advance_bounded_binding_rows(execution, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsComplete(output, ..) => {
        assert_true(accepted)
        assert_eq(completed_row_count(output), 2)
        assert_eq(completed_column_count(output), if rename { 3 } else { 2 })
        assert_eq(
          completed_column_name(output, 0),
          Some(if rename { "alias" } else { "id" }),
        )
        terminated = true
      }
      BoundedBindingRowsFailed(Rows(RowLimit), ..) => {
        assert_false(accepted)
        assert_true(bounded_binding_rows_cleanup_pending(execution))
        terminated = true
      }
      _ => fail("projection source form had another outcome")
    }
  }
  assert_true(terminated)
  assert_true(producer_read_available(input))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
}

///|
test "bounded rename admits exact and one-short work and workspace" {
  // Two input and two output row openings, plus two copies of the
  // 12 UTF-8 bytes in alias, id, and right, require 28 control units.
  // Three view entries, three input names, three output names, three
  // input ordinals, three projection ordinals, and six live row entries
  // require 21 structural slots at the peak.
  bounded_projection_source_form_limits(true, 28, 21, true)
  bounded_projection_source_form_limits(true, 27, 21, false)
  bounded_projection_source_form_limits(true, 28, 20, false)
}

///|
test "bounded drop admits exact and one-short work and workspace" {
  // Two input and two output row openings, plus two copies of the
  // seven UTF-8 bytes in id and right, require 18 control units.
  // Two view entries, three input names, two output names, three input
  // ordinals, two projection ordinals, and four live row entries peak at 16.
  bounded_projection_source_form_limits(false, 18, 16, true)
  bounded_projection_source_form_limits(false, 17, 16, false)
  bounded_projection_source_form_limits(false, 18, 15, false)
}

///|
fn bounded_projection_source_form_input_and_cancel(rename : Bool) -> Unit raise {
  let rows = "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]}]"
  // Each of two rows has one object, three field values, and four vector
  // elements: 16 input nodes, independently of the output projection.
  for (nodes, accepted) in [(16, true), (15, false)] {
    let (_, execution, input) = bounded_binding_rows_fixture(
      rows,
      rename~,
      drop=!rename,
      input_limits=Some({
        max_nodes: nodes,
        max_text_bytes: 22,
        max_depth: 3,
        max_work: 38,
      }),
    )
    let mut terminated = false
    let mut polls = 0
    while !terminated && polls < 500 {
      polls += 1
      match advance_bounded_binding_rows(execution, 1).unwrap() {
        BoundedBindingRowsContinue(..) => ()
        BoundedBindingRowsComplete(output, ..) => {
          assert_true(accepted)
          assert_eq(completed_row_count(output), 2)
          terminated = true
        }
        BoundedBindingRowsFailed(InputLimit, ..) => {
          assert_false(accepted)
          terminated = true
        }
        _ => fail("projection input boundary had another outcome")
      }
    }
    assert_true(terminated)
    assert_true(producer_read_available(input))
    assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  }
  let (control, execution, input) = bounded_binding_rows_fixture(
    rows,
    rename~,
    drop=!rename,
  )
  for _ in 0..<12 {
    assert_true(
      advance_bounded_binding_rows(execution, 1)
      is Ok(BoundedBindingRowsContinue(..)),
    )
  }
  assert_true(@bounded.request_cancel(control))
  assert_true(
    advance_bounded_binding_rows(execution, 1)
    is Ok(BoundedBindingRowsStopped(@bounded.Cancelled, ..)),
  )
  assert_true(bounded_binding_rows_cleanup_pending(execution))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  assert_true(producer_read_available(input))
}

///|
test "bounded rename validates exact input and cancels before output" {
  bounded_projection_source_form_input_and_cancel(true)
}

///|
test "bounded drop validates exact input and cancels before output" {
  bounded_projection_source_form_input_and_cancel(false)
}

///|
test "bounded selected projection cancels before publication" {
  let (control, execution, input) = bounded_binding_rows_fixture(
    "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]}]",
    select=true,
  )
  for _ in 0..<12 {
    assert_true(
      advance_bounded_binding_rows(execution, 1)
      is Ok(BoundedBindingRowsContinue(..)),
    )
  }
  assert_true(@bounded.request_cancel(control))
  assert_true(
    advance_bounded_binding_rows(execution, 1)
    is Ok(BoundedBindingRowsStopped(@bounded.Cancelled, ..)),
  )
  assert_true(bounded_binding_rows_cleanup_pending(execution))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  assert_true(producer_read_available(input))
}

///|
test "bounded selected projection rejects an input one node short" {
  let (_, execution, input) = bounded_binding_rows_fixture(
    "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]}]",
    select=true,
    input_limits=Some({
      max_nodes: 15,
      max_text_bytes: 22,
      max_depth: 3,
      max_work: 38,
    }),
  )
  let mut failed = false
  while !failed {
    match advance_bounded_binding_rows(execution, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsFailed(InputLimit, ..) => failed = true
      BoundedBindingRowsComplete(_, ..) => fail("short input completed")
      _ => fail("short input had another outcome")
    }
  }
  assert_true(producer_read_available(input))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
}

///|
test "bounded selected projection admits its exact input boundary" {
  let (_, execution, input) = bounded_binding_rows_fixture(
    "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]}]",
    select=true,
    input_limits=Some({
      max_nodes: 16,
      max_text_bytes: 22,
      max_depth: 3,
      max_work: 38,
    }),
  )
  let mut completed : CompletedOutput? = None
  let mut advances = 0
  while completed is None && advances < 1000 {
    advances += 1
    match advance_bounded_binding_rows(execution, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsComplete(output, ..) => completed = Some(output)
      _ => fail("exact input boundary failed")
    }
  }
  guard completed is Some(output) else { fail("projection did not complete") }
  assert_eq(completed_row_count(output), 2)
  assert_eq(completed_column_count(output), 2)
  assert_true(producer_read_available(input))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
}

///|
test "bounded selected take validates the whole input before offset" {
  let (_, execution, input) = bounded_binding_rows_fixture(
    "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]},{\"id\":3,\"left\":[5,6],\"right\":[7,8]}]",
    take=true,
  )
  let mut advances = 0
  let mut completed : CompletedOutput? = None
  while completed is None {
    advances += 1
    match advance_bounded_binding_rows(execution, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsComplete(output, ..) => completed = Some(output)
      BoundedBindingRowsFailed(_, ..) => fail("unexpected take failure")
      BoundedBindingRowsStopped(_, ..) => fail("unexpected take stop")
    }
  }
  assert_true(advances > 20)
  let output = completed.unwrap()
  assert_eq(completed_row_count(output), 1)
  assert_eq(completed_column_count(output), 3)
  assert_true(completed_cell(output, 0, 0) is Some(Number(2.0)))
  assert_true(producer_read_available(input))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
}

///|
test "bounded selected take rejects input beyond its output range" {
  let (_, execution, input) = bounded_binding_rows_fixture(
    "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]},{\"id\":3,\"left\":[5,6],\"right\":[7,8]}]",
    take=true,
    input_limits=Some({
      max_nodes: 16,
      max_text_bytes: 33,
      max_depth: 3,
      max_work: 57,
    }),
  )
  let mut failed = false
  while !failed {
    match advance_bounded_binding_rows(execution, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsFailed(InputLimit, ..) => failed = true
      BoundedBindingRowsComplete(_, ..) => fail("undemanded output hid input")
      _ => fail("short take input had another outcome")
    }
  }
  assert_true(producer_read_available(input))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
}

///|
test "bounded selected take cancels before its output is public" {
  let (control, execution, input) = bounded_binding_rows_fixture(
    "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]}]",
    take=true,
  )
  for _ in 0..<12 {
    assert_true(
      advance_bounded_binding_rows(execution, 1)
      is Ok(BoundedBindingRowsContinue(..)),
    )
  }
  assert_true(@bounded.request_cancel(control))
  assert_true(
    advance_bounded_binding_rows(execution, 1)
    is Ok(BoundedBindingRowsStopped(@bounded.Cancelled, ..)),
  )
  assert_true(bounded_binding_rows_cleanup_pending(execution))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  assert_true(producer_read_available(input))
}

///|
test "bounded selected take has an exact control-work boundary" {
  let rows = "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]}]"
  // Two whole-input passes, three schema names, then one three-field row.
  // The schema names contain 2 + 4 + 5 UTF-8 bytes.
  let (_, accepted, _) = bounded_binding_rows_fixture(
    rows,
    take=true,
    max_work=22,
  )
  let mut complete = false
  while !complete {
    match advance_bounded_binding_rows(accepted, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsComplete(output, ..) => {
        assert_eq(completed_row_count(output), 1)
        complete = true
      }
      _ => fail("exact take work failed")
    }
  }
  assert_true(cleanup_bounded_binding_rows(accepted).unwrap())

  let (_, rejected, input) = bounded_binding_rows_fixture(
    rows,
    take=true,
    max_work=21,
  )
  let mut failed = false
  while !failed {
    match advance_bounded_binding_rows(rejected, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsFailed(Rows(RowLimit), ..) => failed = true
      BoundedBindingRowsComplete(_, ..) => fail("short take work completed")
      _ => fail("short take work had another outcome")
    }
  }
  assert_true(producer_read_available(input))
  assert_true(cleanup_bounded_binding_rows(rejected).unwrap())
}

///|
test "bounded selected take admits exact unkeyed workspace" {
  let rows = "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]}]"
  // Four three-column metadata views persist. One output row and its
  // checked values overlap them, so the workspace peak is 12 + 3 + 3.
  let (_, accepted, input) = bounded_binding_rows_fixture(
    rows,
    take=true,
    max_entries=18,
  )
  let mut completed = false
  while !completed {
    match advance_bounded_binding_rows(accepted, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsComplete(output, ..) => {
        assert_eq(completed_row_count(output), 1)
        completed = true
      }
      _ => fail("exact unkeyed take workspace failed")
    }
  }
  assert_true(producer_read_available(input))
  assert_true(cleanup_bounded_binding_rows(accepted).unwrap())

  let (_, rejected, input) = bounded_binding_rows_fixture(
    rows,
    take=true,
    max_entries=17,
  )
  let mut failed = false
  while !failed {
    match advance_bounded_binding_rows(rejected, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsFailed(Rows(RowLimit), ..) => failed = true
      BoundedBindingRowsComplete(_, ..) =>
        fail("one-short unkeyed take workspace completed")
      _ => fail("one-short unkeyed take workspace had another outcome")
    }
  }
  assert_true(producer_read_available(input))
  assert_true(cleanup_bounded_binding_rows(rejected).unwrap())
}

///|
test "bounded selected take admits exact key-completion work" {
  // Control: input 6, sort names 4, rows 3, term 2, sort polls 15,
  // comparisons 3, sorted rows 9, output names 4, copied row 3. Nine
  // comparison-continuation steps add physical resume work, not control cost.
  // Completion admission adds 29 physical steps: 16 name scalars (limit_0
  // twice, n and s), seven identity units and six phase/finish transitions.
  // The exact logical control budget remains 49; one-short remains 48.
  let (execution, input) = bounded_binding_rows_keyed_take_fixture(49)
  let mut completed = false
  while !completed {
    match advance_bounded_binding_rows(execution, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsComplete(output, work~, ..) => {
        assert_eq(completed_row_count(output), 1)
        assert_true(completed_cell(output, 0, 0) is Some(Number(1.0)))
        assert_eq(work, 90L)
        completed = true
      }
      _ => fail("exact key-completion work failed")
    }
  }
  assert_true(producer_read_available(input))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())

  let (rejected, input) = bounded_binding_rows_keyed_take_fixture(48)
  let mut failed = false
  while !failed {
    match advance_bounded_binding_rows(rejected, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsFailed(Rows(RowLimit), ..) => failed = true
      BoundedBindingRowsComplete(_, ..) =>
        fail("one-short key-completion work completed")
      _ => fail("one-short key-completion work had another outcome")
    }
  }
  assert_true(producer_read_available(input))
  assert_true(cleanup_bounded_binding_rows(rejected).unwrap())
}

///|
test "bounded selected take bounds key-completion workspace and output overlap" {
  // Metadata 9 and sort indices 6 overlap. After sorting, retained indices 3
  // overlap both output-row slots and both checked-value slots: peak 16.
  let (execution, input) = bounded_binding_rows_keyed_take_fixture(
    100000,
    max_entries=16,
  )
  let mut completed = false
  while !completed {
    match advance_bounded_binding_rows(execution, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsComplete(output, ..) => {
        assert_eq(completed_row_count(output), 1)
        completed = true
      }
      _ => fail("key-completion workspace failed")
    }
  }
  assert_true(producer_read_available(input))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())

  let (rejected, input) = bounded_binding_rows_keyed_take_fixture(
    100000,
    max_entries=15,
  )
  let mut failed = false
  while !failed {
    match advance_bounded_binding_rows(rejected, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsFailed(Rows(RowLimit), ..) => failed = true
      BoundedBindingRowsComplete(_, ..) =>
        fail("one-short key-completion workspace completed")
      _ => fail("one-short key-completion workspace had another outcome")
    }
  }
  assert_true(producer_read_available(input))
  assert_true(cleanup_bounded_binding_rows(rejected).unwrap())
}

///|
test "keyed take stops inside sorted-row value measurement" {
  let (execution, input) = bounded_binding_rows_keyed_take_fixture(
    100000,
    long_text=true,
  )
  let mut measuring = false
  let mut previous_work = 0L
  for _ in 0..<1000 {
    if !measuring {
      match advance_bounded_binding_rows(execution, 1).unwrap() {
        BoundedBindingRowsContinue(work~, ..) => {
          assert_true(work - previous_work <= 1L)
          previous_work = work
        }
        _ => fail("keyed take finished before long value measurement")
      }
      measuring = execution.state.phase is ChargeSortedRows &&
        execution.state.sort_measure is Some(_)
    }
  }
  assert_true(measuring)
  assert_true(@bounded.request_cancel(execution.state.engine))
  assert_true(
    advance_bounded_binding_rows(execution, 1).unwrap()
    is BoundedBindingRowsStopped(_, ..),
  )
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  assert_true(producer_read_available(input))
}

///|
test "keyed take preserves exact charges for a long unselected value" {
  // Three sorted rows use nine nodes and 4,113 text bytes. The selected
  // two-field row adds three nodes and seven text bytes.
  for
    (nodes, text_bytes, work, accepted) in [
      (12, 4120, 4132, true),
      (11, 4120, 4132, false),
      (12, 4119, 4132, false),
      (12, 4120, 4131, false),
    ] {
    let output_limits : ValueLimits = {
      ..run_limits().output_values,
      max_nodes: nodes,
      max_text_bytes: text_bytes,
      max_work: work,
    }
    let (execution, input) = bounded_binding_rows_keyed_take_fixture(
      100000,
      long_text=true,
      output_limits=Some(output_limits),
    )
    let mut terminal = false
    for _ in 0..<1000 {
      if !terminal {
        match advance_bounded_binding_rows(execution, 1).unwrap() {
          BoundedBindingRowsContinue(..) => ()
          BoundedBindingRowsComplete(output, ..) => {
            assert_true(accepted)
            assert_eq(completed_row_count(output), 1)
            assert_true(completed_cell(output, 0, 0) is Some(Number(1.0)))
            terminal = true
          }
          BoundedBindingRowsFailed(Rows(RowLimit), ..) => {
            assert_false(accepted)
            terminal = true
          }
          _ => fail("long keyed take ended with another outcome")
        }
      }
    }
    assert_true(terminal)
    assert_true(cleanup_bounded_binding_rows(execution).unwrap())
    assert_true(producer_read_available(input))
  }
}

///|
test "keyed take stops inside selected output retention" {
  let (execution, input) = bounded_binding_rows_keyed_take_fixture(
    100000,
    long_text_selected=true,
  )
  let mut measuring = false
  let mut previous_work = 0L
  for _ in 0..<1000 {
    if !measuring {
      match advance_bounded_binding_rows(execution, 1).unwrap() {
        BoundedBindingRowsContinue(work~, ..) => {
          assert_true(work - previous_work <= 1L)
          previous_work = work
        }
        _ => fail("keyed take finished before selected retention")
      }
      measuring = execution.state.phase is ChargeOutputRow &&
        !binding_output_measure_idle(execution.state)
    }
  }
  assert_true(measuring)
  assert_true(@bounded.request_cancel(execution.state.engine))
  assert_true(
    advance_bounded_binding_rows(execution, 1).unwrap()
    is BoundedBindingRowsStopped(_, ..),
  )
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  assert_true(producer_read_available(input))
}

///|
test "keyed take stops inside unpublished output capture" {
  let (execution, input) = bounded_binding_rows_keyed_take_fixture(
    100000,
    long_text_selected=true,
  )
  let mut measuring = false
  let mut previous_work = 0L
  for _ in 0..<1000 {
    if !measuring {
      match advance_bounded_binding_rows(execution, 1).unwrap() {
        BoundedBindingRowsContinue(work~, ..) => {
          assert_true(work - previous_work <= 1L)
          previous_work = work
        }
        _ => fail("keyed take finished before output capture")
      }
      measuring = execution.state.phase is ChargeCaptureRow &&
        !binding_output_measure_idle(execution.state)
    }
  }
  assert_true(measuring)
  guard execution.state.output is Some(output) else {
    fail("unpublished output is missing")
  }
  assert_eq(output.buffer.rows.length(), 0)
  assert_true(@bounded.request_cancel(execution.state.engine))
  assert_true(
    advance_bounded_binding_rows(execution, 1).unwrap()
    is BoundedBindingRowsStopped(_, ..),
  )
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  assert_true(producer_read_available(input))
}

///|
test "keyed take retains the selected long value at exact limits" {
  // Three sorted rows use nine nodes and 4,113 text bytes. Retaining the
  // selected long row adds three nodes and 4,098 text bytes.
  for
    (nodes, text_bytes, work, accepted) in [
      (12, 8211, 8223, true),
      (11, 8211, 8223, false),
      (12, 8210, 8223, false),
      (12, 8211, 8222, false),
    ] {
    let output_limits : ValueLimits = {
      ..run_limits().output_values,
      max_nodes: nodes,
      max_text_bytes: text_bytes,
      max_work: work,
    }
    let (execution, input) = bounded_binding_rows_keyed_take_fixture(
      100000,
      long_text_selected=true,
      output_limits=Some(output_limits),
    )
    let mut terminal = false
    for _ in 0..<1000 {
      if !terminal {
        match advance_bounded_binding_rows(execution, 1).unwrap() {
          BoundedBindingRowsContinue(..) => ()
          BoundedBindingRowsComplete(output, ..) => {
            assert_true(accepted)
            assert_eq(completed_row_count(output), 1)
            let text = match completed_cell(output, 0, 1) {
              Some(Text(text)) | Some(Captured(@admitted.Text(text))) => text
              _ => fail("selected long text is missing")
            }
            assert_eq(text, Array::make(256, "aaaaaaaaaaaaaaaa").join(""))
            terminal = true
          }
          BoundedBindingRowsFailed(Rows(RowLimit), ..) => {
            assert_false(accepted)
            terminal = true
          }
          _ => fail("selected long value ended with another outcome")
        }
      }
    }
    assert_true(terminal)
    assert_true(cleanup_bounded_binding_rows(execution).unwrap())
    assert_true(producer_read_available(input))
  }
}

///|
test "stepped output and capture reuse a cursor and release the completed value" {
  let (execution, _) = bounded_binding_rows_keyed_take_fixture(
    100000,
    long_text_selected=true,
  )
  let mut original : SteppedValueMeasure? = None
  let mut output_values = 0
  let mut capture_values = 0
  for _ in 0..<1000 {
    let state = execution.state
    let previous_frame = match state.output_charge_measure {
      Some(cursor) if !cursor.frames.is_empty() =>
        Some(cursor.frames.exact_view())
      _ => None
    }
    match advance_bounded_binding_rows(execution, 1).unwrap() {
      BoundedBindingRowsContinue(..) =>
        if state.output_charge_measure is Some(cursor) {
          match original {
            Some(first) => assert_true(physical_equal(first, cursor))
            None => original = Some(cursor)
          }
          if cursor.frames.is_empty() {
            assert_eq(cursor.frames.capacity(), 1)
            if previous_frame is Some(frames) {
              assert_true(frames[0] is SteppedScalar(0L))
              if state.phase is ChargeOutputRow {
                output_values += 1
              } else if state.phase is ChargeCaptureRow {
                capture_values += 1
              }
            }
          }
        }
      BoundedBindingRowsComplete(output, ..) => {
        assert_eq(completed_row_count(output), 1)
        assert_true(completed_cell(output, 0, 0) is Some(Number(1.0)))
        assert_true(
          completed_cell(output, 0, 1) is Some(Text(value)) &&
          value == String::make(4096, 'a'),
        )
        assert_true(cleanup_bounded_binding_rows(execution).unwrap())
        assert_true(state.output_charge_measure is None)
        assert_eq(original.unwrap().frames.capacity(), 0)
        break
      }
      _ => fail("stepped output failed to complete")
    }
  }
  assert_true(output_values > 0)
  assert_true(capture_values > 0)
  assert_true(execution.state.output_charge_measure is None)
}

///|
test "stopped and refused output cursors are released before another execution" {
  let mut previous : SteppedValueMeasure? = None
  for (cancel, refuse) in [(true, false), (false, true), (false, false)] {
    let (execution, input) = bounded_binding_rows_keyed_take_fixture(
      100000,
      long_text_selected=true,
    )
    let mut terminal = false
    let mut original : SteppedValueMeasure? = None
    let mut frame_before_stop = None
    for _ in 0..<1000 {
      match advance_bounded_binding_rows(execution, 1).unwrap() {
        BoundedBindingRowsContinue(..) =>
          if original is None &&
            execution.state.phase is ChargeOutputRow &&
            execution.state.output_charge_measure is Some(cursor) &&
            !cursor.frames.is_empty() {
            if previous is Some(prior) {
              assert_false(physical_equal(prior, cursor))
            }
            original = Some(cursor)
            if cancel || refuse {
              frame_before_stop = Some(cursor.frames.exact_view())
            }
            if cancel {
              assert_true(@bounded.request_cancel(execution.state.engine))
            }
            if refuse {
              // Exhaust the budget after starting a value so refusal exercises an
              // in-flight cursor, regardless of any earlier rejected phase.
              let budget = execution.state.output_values
              budget.work = budget.limits.max_work
            }
          }
        BoundedBindingRowsStopped(_, ..) => {
          assert_true(cancel)
          terminal = true
          break
        }
        BoundedBindingRowsFailed(Rows(RowLimit), ..) => {
          assert_false(cancel)
          assert_true(refuse)
          terminal = true
          break
        }
        BoundedBindingRowsComplete(output, ..) => {
          assert_false(cancel)
          assert_false(refuse)
          assert_eq(completed_row_count(output), 1)
          terminal = true
          break
        }
        _ => fail("unexpected outcome during output measurement")
      }
    }
    assert_true(terminal)
    guard original is Some(cursor) else {
      fail("the execution ended before starting its output measurement")
    }
    assert_true(cleanup_bounded_binding_rows(execution).unwrap())
    assert_true(execution.state.output_charge_measure is None)
    assert_eq(execution.state.workspace.live, 0)
    assert_eq(cursor.frames.capacity(), 0)
    if frame_before_stop is Some(frames) {
      assert_true(frames[0] is SteppedScalar(0L))
    }
    assert_true(producer_read_available(input))
    previous = Some(cursor)
  }
}

///|
test "keyed take reserves overlapping long output capture workspace" {
  // Nine metadata slots, three retained sort ordinals, two output cells,
  // two checked cells and two unpublished capture cells overlap at the
  // peak. During the second cell, its cursor replaces that cell's slot.
  for (slots, accepted) in [(18, true), (17, false)] {
    let (execution, input) = bounded_binding_rows_keyed_take_fixture(
      100000,
      max_entries=slots,
      long_text_selected=true,
    )
    let mut terminal = false
    for _ in 0..<1000 {
      if !terminal {
        match advance_bounded_binding_rows(execution, 1).unwrap() {
          BoundedBindingRowsContinue(..) => ()
          BoundedBindingRowsComplete(output, ..) => {
            assert_true(accepted)
            assert_eq(completed_row_count(output), 1)
            terminal = true
          }
          BoundedBindingRowsFailed(Rows(RowLimit), ..) => {
            assert_false(accepted)
            terminal = true
          }
          _ => fail("long output workspace ended with another outcome")
        }
      }
    }
    assert_true(terminal)
    assert_true(cleanup_bounded_binding_rows(execution).unwrap())
    assert_true(producer_read_available(input))
  }
}

///|
test "bounded selected take with offset beyond input completes empty" {
  let (_, execution, input) = bounded_binding_rows_fixture(
    "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]}]",
    take=true,
  )
  let mut completed : CompletedOutput? = None
  while completed is None {
    match advance_bounded_binding_rows(execution, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsComplete(output, ..) => completed = Some(output)
      _ => fail("empty take failed")
    }
  }
  assert_eq(completed_row_count(completed.unwrap()), 0)
  assert_true(producer_read_available(input))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
}

///|
test "bounded binding input reuses one cursor without retaining prior values" {
  let (_, execution, input) = bounded_binding_rows_fixture(
    "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]}]",
  )
  let mut original : SteppedValueMeasure? = None
  let mut cells = 0
  let mut retained = false
  for _ in 0..<1000 {
    guard advance_bounded_binding_rows(execution, 1).unwrap()
      is BoundedBindingRowsContinue(..) else {
      fail("input charge finished without its retention boundary")
    }
    let state = execution.state
    if state.phase is ChargeInput {
      if state.charge_measure is Some(cursor) {
        match original {
          None => original = Some(cursor)
          Some(first) => {
            assert_true(physical_equal(first, cursor))
            assert_true(physical_equal(first.frames, cursor.frames))
          }
        }
        if cursor.frames.is_empty() {
          cells = Int32::max(cells, state.charge_row * 3 + state.charge_column)
        }
      }
    } else if state.phase is RetainInputs {
      assert_true(state.charge_measure is None)
      assert_true(original.unwrap().frames.is_empty())
      assert_eq(cells, 6)
      assert_eq(state.input_values.nodes, 16)
      assert_eq(state.input_values.text, 22)
      assert_eq(state.input_values.work, 38)
      retained = true
      break
    }
  }
  assert_true(retained)
  let mut completed = false
  for _ in 0..<1000 {
    match advance_bounded_binding_rows(execution, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsComplete(output, ..) => {
        assert_eq(completed_row_count(output), 2)
        assert_true(completed_cell(output, 1, 4) is Some(Number(11.0)))
        completed = true
        break
      }
      _ => fail("reused input measure changed the completed result")
    }
  }
  assert_true(completed)
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  assert_true(producer_read_available(input))
}

///|
fn counted_binding_input_fixture(
  descriptions : Array[(Int32, Int32)],
  source_live : Ref[Bool],
  max_entries~ : Int32 = 10000,
  wide_input~ : Bool = true,
  requests~ : Array[(Int64, Int64)] = [],
) -> (@bounded.Control, BoundedBindingRowsExecution, ProducerRead) raise {
  let extra = if wide_input {
    Array::makei(8, index => {
      ",\"extra" + index.to_string() + "\":" + index.to_string()
    }).join("")
  } else {
    ""
  }
  let rows = "[{\"id\":null,\"left\":[1,2],\"right\":[3,4]" +
    extra +
    "},{\"id\":2,\"left\":[2,1],\"right\":[4,3]" +
    extra +
    "}]"
  let (control, execution, input) = bounded_binding_rows_fixture(
    rows,
    filter=true,
    id_nullable=true,
    wide_input~,
    max_entries~,
    source_current=Some(_ => source_live.val),
    constrain=Some(generated => {
      bind_generated_workspace_growth(
        generated,
        compute_test_limits(),
        536870912L,
        _ => Ok(()),
        meter_retained_outputs=true,
        reserve_retained=Some((execution, retained) => {
          requests.push((execution, retained))
          Ok(())
        }),
      ).unwrap()
    }),
  )
  let (session, token) = @bounded.start(
    control,
    execution.state,
    (state, quantum, reader) => {
      bounded_binding_rows_step(
        state,
        quantum,
        reader,
        observe_input=Some(row => descriptions.push((row.row, row.width))),
      )
    },
    cleanup_bounded_binding_rows_state,
    _ => {
      execution.state.live.val = false
      true
    },
  )
  (control, { ..execution, session, token: Some(token), }, input)
}

///|
test "wide binding retention describes each input row once across one-step polls" {
  let descriptions = []
  let requests = []
  let (_, execution, input) = counted_binding_input_fixture(
    descriptions,
    Ref(true),
    requests~,
  )
  let mut resumes = 0
  let mut result = None
  for _ in 0..<2000 {
    let active = execution.state.input_logical
    let described = descriptions.length()
    match advance_bounded_binding_rows(execution, 1).unwrap() {
      BoundedBindingRowsContinue(..) =>
        if active is Some(cursor) {
          resumes += 1
          assert_eq(descriptions.length(), described)
          if execution.state.input_logical is Some(next) {
            assert_true(physical_equal(next.row, cursor.row))
          }
        }
      BoundedBindingRowsComplete(output, progress~, work~) => {
        assert_eq((progress, work), (1L, 531L))
        result = Some(output)
        break
      }
      _ => fail("wide input retention did not complete")
    }
  }
  assert_true(resumes > 2)
  assert_eq(descriptions, [(0, 11), (1, 11)])
  let output = result.unwrap()
  assert_eq(completed_row_count(output), 1)
  assert_eq(completed_column_count(output), 11)
  for index in 0..<8 {
    assert_true(
      completed_cell(output, 0, index) is Some(Number(value)) &&
      value == index.to_double(),
    )
  }
  assert_true(completed_cell(output, 0, 8) is Some(Number(2.0)))
  guard completed_cell(output, 0, 9) is Some(Captured(@admitted.Vector(left))) &&
    completed_cell(output, 0, 10) is Some(Captured(@admitted.Vector(right))) else {
    fail("expected the two retained vectors")
  }
  assert_eq(@admitted.elements(left), [2.0, 1.0])
  assert_eq(@admitted.elements(right), [4.0, 3.0])
  assert_eq(execution.state.workspace.peak, 102)
  assert_eq(requests, [(16384L, 0L), (16384L, 16384L)])
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  assert_true(producer_read_available(input))
}

///|
test "narrow binding retention keeps the single-step row path" {
  let descriptions = []
  let (_, execution, input) = counted_binding_input_fixture(
    descriptions,
    Ref(true),
    wide_input=false,
  )
  let mut result = None
  for _ in 0..<500 {
    match advance_bounded_binding_rows(execution, 1).unwrap() {
      BoundedBindingRowsContinue(..) =>
        assert_true(execution.state.input_logical is None)
      BoundedBindingRowsComplete(output, ..) => {
        result = Some(output)
        break
      }
      _ => fail("narrow input retention did not complete")
    }
  }
  assert_eq(descriptions, [(0, 3), (1, 3)])
  assert_eq(completed_row_count(result.unwrap()), 1)
  assert_true(producer_read_available(input))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
}

///|
test "wide borrowed binding retention stops or rejects before resuming an unavailable input" {
  for cancel in [true, false] {
    let descriptions = []
    let source_live = Ref(true)
    let (control, execution, _) = counted_binding_input_fixture(
      descriptions, source_live,
    )
    for _ in 0..<500 {
      if execution.state.input_logical is Some(_) {
        break
      }
      assert_true(
        advance_bounded_binding_rows(execution, 1).unwrap()
        is BoundedBindingRowsContinue(..),
      )
    }
    assert_true(execution.state.input_logical is Some(_))
    assert_eq(descriptions, [(0, 11)])
    if cancel {
      assert_true(@bounded.request_cancel(control))
    } else {
      source_live.val = false
    }
    let outcome = advance_bounded_binding_rows(execution, 1).unwrap()
    if cancel {
      assert_true(outcome is BoundedBindingRowsStopped(@bounded.Cancelled, ..))
    } else {
      assert_true(outcome is BoundedBindingRowsFailed(InvalidExecution, ..))
    }
    assert_eq(descriptions, [(0, 11)])
    assert_eq(execution.state.input_row, 0)
    assert_true(cleanup_bounded_binding_rows(execution).unwrap())
    assert_true(execution.state.input_logical is None)
    assert_eq(execution.state.workspace.live, 0)
  }
}

///|
test "wide binding retention refuses the same input row one slot below its peak" {
  for limit in [56, 57] {
    let descriptions = []
    let requests = []
    let (control, execution, _) = counted_binding_input_fixture(
      descriptions,
      Ref(true),
      max_entries=limit,
      requests~,
    )
    let mut reached_boundary = false
    for _ in 0..<400 {
      match advance_bounded_binding_rows(execution, 1).unwrap() {
        BoundedBindingRowsContinue(..) =>
          if execution.state.input_row == 2 {
            assert_eq(limit, 57)
            reached_boundary = true
            break
          }
        BoundedBindingRowsFailed(Rows(RowLimit), progress~, work~) => {
          assert_eq(limit, 56)
          assert_true(execution.state.phase is RetainInputs)
          assert_eq(execution.state.input_row, 1)
          assert_eq((progress, work), (0L, 282L))
          reached_boundary = true
          break
        }
        _ => fail("wide input missed its workspace boundary")
      }
    }
    assert_true(reached_boundary)
    assert_eq(descriptions, [(0, 11), (1, 11)])
    assert_eq(execution.state.workspace.peak, limit)
    assert_eq(requests, [])
    if limit == 57 {
      assert_true(@bounded.request_cancel(control))
      assert_true(
        advance_bounded_binding_rows(execution, 1).unwrap()
        is BoundedBindingRowsStopped(@bounded.Cancelled, ..),
      )
    }
    assert_true(cleanup_bounded_binding_rows(execution).unwrap())
    assert_eq(execution.state.workspace.live, 0)
  }
}

///|
test "bounded binding input value admission has an exact boundary" {
  let rows = "[{\"id\":1,\"left\":[1,2],\"right\":[3,4]},{\"id\":2,\"left\":[2,1],\"right\":[4,3]}]"
  // Each row contributes one row node, one number node, two vector nodes,
  // and four vector components. Names contribute 2 + 4 + 5 UTF-8 bytes.
  let exact : ValueLimits = {
    max_nodes: 16,
    max_text_bytes: 22,
    max_depth: 3,
    max_work: 38,
  }
  let (_, accepted, _) = bounded_binding_rows_fixture(
    rows,
    input_limits=Some(exact),
  )
  let mut complete = false
  while !complete {
    match advance_bounded_binding_rows(accepted, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsComplete(output, ..) => {
        assert_eq(completed_row_count(output), 2)
        complete = true
      }
      BoundedBindingRowsFailed(_, ..) => fail("exact input limit failed")
      BoundedBindingRowsStopped(_, ..) => fail("exact input limit stopped")
    }
  }
  assert_true(cleanup_bounded_binding_rows(accepted).unwrap())

  let (_, rejected, input) = bounded_binding_rows_fixture(
    rows,
    input_limits=Some({ ..exact, max_nodes: 15, }),
  )
  let mut failed = false
  while !failed {
    match advance_bounded_binding_rows(rejected, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsFailed(InputLimit, ..) => failed = true
      BoundedBindingRowsComplete(_, ..) => fail("short input limit completed")
      _ => fail("short input limit had another outcome")
    }
  }
  assert_true(producer_read_available(input))
  assert_true(
    advance_bounded_binding_rows(rejected, 1)
    is Err(Execution(@bounded.Terminal)),
  )
  assert_true(cleanup_bounded_binding_rows(rejected).unwrap())
  assert_true(rejected.state.charge_measure is None)
}

///|
fn unused_binding_payload_rows(count : Int32) -> String {
  "[{\"id\":1,\"payload\":[" + Array::make(count, "1").join(",") + "]}]"
}

///|
test "bounded filter can stop inside an unused nested input cell" {
  let (control, execution, input) = bounded_binding_rows_fixture(
    unused_binding_payload_rows(256),
    filter=true,
    unused_payload=true,
    max_entries=1000,
  )
  let mut previous_work = 0L
  for _ in 0..<100 {
    match advance_bounded_binding_rows(execution, 1).unwrap() {
      BoundedBindingRowsContinue(work~, ..) => {
        assert_true(work - previous_work <= 1L)
        previous_work = work
      }
      _ => fail("nested input finished before cancellation")
    }
  }
  assert_true(execution.state.charge_measure is Some(_))
  assert_true(@bounded.request_cancel(control))
  assert_true(
    advance_bounded_binding_rows(execution, 1).unwrap()
    is BoundedBindingRowsStopped(_, ..),
  )
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  assert_true(execution.state.charge_measure is None)
  assert_true(
    advance_bounded_binding_rows(execution, 1)
    is Err(Execution(@bounded.Terminal)),
  )
  assert_true(producer_read_available(input))
}

///|
test "bounded filter preserves exact nested input charges" {
  // The row, id, array and 256 items use 259 nodes. Field names use
  // nine UTF-8 bytes, so their combined logical work is 268.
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
    let limits : ValueLimits = { ..exact, max_nodes: nodes, max_work: work, }
    let (_, execution, input) = bounded_binding_rows_fixture(
      unused_binding_payload_rows(256),
      filter=true,
      unused_payload=true,
      input_limits=Some(limits),
      max_entries=1000,
    )
    let mut terminal = false
    // Admission, logical weight, cell wire measurement and row wire emission
    // each visit the 256 items through continuations. Sixteen polls per item
    // leave finite room for both child and container transitions in each walk.
    for _ in 0..<4096 {
      if !terminal {
        match advance_bounded_binding_rows(execution, 1).unwrap() {
          BoundedBindingRowsContinue(..) => ()
          BoundedBindingRowsComplete(output, ..) => {
            assert_true(should_complete)
            assert_eq(completed_row_count(output), 0)
            terminal = true
          }
          BoundedBindingRowsFailed(InputLimit, ..) => {
            assert_false(should_complete)
            terminal = true
          }
          _ => fail("nested input ended with another result")
        }
      }
    }
    assert_true(terminal)
    assert_true(cleanup_bounded_binding_rows(execution).unwrap())
    assert_true(producer_read_available(input))
  }
}

///|
test "bounded binding rows preserve authored binding dependencies" {
  let (execution, input) = bounded_binding_rows_ordered_fixture()
  let mut completed : CompletedOutput? = None
  while completed is None {
    match advance_bounded_binding_rows(execution, 1).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsComplete(output, ..) => completed = Some(output)
      BoundedBindingRowsFailed(_, ..) => fail("unexpected failure")
      BoundedBindingRowsStopped(_, ..) => fail("unexpected stop")
    }
  }
  let output = completed.unwrap()
  assert_eq(completed_row_count(output), 2)
  assert_eq(
    Array::makei(4, column => completed_column_name(output, column).unwrap()),
    ["a", "b", "next", "old"],
  )
  assert_true(completed_cell(output, 0, 2) is Some(Number(1.0)))
  assert_true(completed_cell(output, 1, 2) is Some(Number(1.0)))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  assert_true(producer_read_available(input))
}

///|
test "bounded selected filter retains more input rows than expression frames" {
  // Admitted input rows stay live until output completes; their roots are
  // bounded by workspace entries, not by the expression frame limit.
  let rows = "[" +
    Array::makei(8, i => {
      "{\"id\":" + (i + 1).to_string() + ",\"left\":[1,0],\"right\":[0,1]}"
    }).join(",") +
    "]"
  let (_, execution, input) = bounded_binding_rows_fixture(
    rows,
    filter=true,
    max_frames=4,
    fragment_rows=8L,
  )
  let mut completed = None
  for _ in 0..<100000 {
    match advance_bounded_binding_rows(execution, 64) {
      Ok(BoundedBindingRowsContinue(..)) => ()
      Ok(BoundedBindingRowsComplete(output, ..)) => {
        completed = Some(output)
        break
      }
      _ => fail("bounded filter did not complete")
    }
  }
  let output = completed.unwrap()
  assert_eq(completed_row_count(output), 7)
  assert_true(completed_cell(output, 0, 0) is Some(Number(2.0)))
  assert_true(completed_cell(output, 6, 0) is Some(Number(8.0)))
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
  assert_true(producer_read_available(input))
}

///|
test "nullable Text DISTINCT funds original output before transfer and preserves refusal and close" {
  for (refuse, close) in [(false, false), (true, false), (false, true)] {
    let calls = Ref(0)
    let before_transfer = Ref(true)
    let active : Ref[BoundedBindingRowsExecution?] = Ref(None)
    let (_, execution, input) = bounded_binding_rows_fixture(
      "[{\"id\":1,\"tag\":\"x\"},{\"id\":1,\"tag\":\"x\"},{\"id\":2,\"tag\":\"x\"},{\"id\":null,\"tag\":null},{\"id\":null,\"tag\":null}]",
      id_nullable=true,
      distinct=true,
      constrain=Some(generated => {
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
                value.state.output
                .map(output => output.buffer.rows.is_empty())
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
      }),
    )
    active.val = Some(execution)
    let mut terminal = false
    for _ in 0..<10000 {
      if terminal {
        break
      }
      match advance_bounded_binding_rows(execution, 1).unwrap() {
        BoundedBindingRowsContinue(..) => ()
        BoundedBindingRowsComplete(output, ..) => {
          assert_false(refuse || close)
          assert_eq(completed_row_count(output), 3)
          assert_true(completed_cell(output, 0, 0) is Some(Number(1.0)))
          assert_true(completed_cell(output, 1, 0) is Some(Number(2.0)))
          assert_true(completed_cell(output, 2, 0) is Some(Null))
          assert_true(completed_cell(output, 2, 1) is Some(Null))
          terminal = true
        }
        BoundedBindingRowsFailed(Capture(CaptureLimit), ..) => {
          assert_true(refuse || close)
          terminal = true
        }
        _ => fail("nullable Text DISTINCT ended with another outcome")
      }
    }
    assert_true(terminal)
    assert_true(calls.val > 0)
    // On the first grow no row has been committed. Later successful rows
    // may grow the same cumulative reservation while earlier outputs remain.
    if refuse || close {
      assert_true(before_transfer.val)
    }
    assert_true(producer_read_available(input))
    assert_true(cleanup_bounded_binding_rows(execution).unwrap())
    assert_true(producer_read_available(input))
  }
}

///|
test "stepped output funds the same retained backing as projection admission" {
  let payload = String::make(256, 'g')
  let (_, execution, _) = bounded_binding_rows_fixture(
    "[{\"id\":2,\"tag\":\"" + payload + "\"}]",
    compare_text=true,
    constrain=Some(generated => {
      bind_generated_workspace_growth(
        generated,
        compute_test_limits(),
        536870912L,
        _ => Ok(()),
        meter_retained_outputs=true,
      ).unwrap()
    }),
  )
  let expected = estimated_row_storage_bytes(2) +
    value_storage_coefficients.integer +
    estimated_text_storage_bytes(payload.length())
  let mut checked = false
  for _ in 0..<10000 {
    match advance_bounded_binding_rows(execution, 1).unwrap() {
      BoundedBindingRowsContinue(..) =>
        if !checked &&
          execution.state.capture_charge_open &&
          execution.state.capture_charge_column == 0 &&
          execution.state.output is Some(output) {
          assert_true(output.buffer.rows.is_empty())
          assert_eq(
            output.buffer.budget.storage_bytes,
            estimated_row_storage_bytes(2),
          )
          checked = true
        }
      BoundedBindingRowsComplete(output, ..) => {
        let growth = execution.state.workspace.growth.unwrap()
        assert_eq(growth.retained_outputs, Some(expected))
        assert_eq(completed_row_count(output), 1)
        assert_true(
          completed_cell(output, 0, 1) is Some(Text(value)) && value == payload,
        )
        break
      }
      _ => fail("stepped output did not transfer")
    }
  }
  assert_true(checked)
  assert_true(cleanup_bounded_binding_rows(execution).unwrap())
}
