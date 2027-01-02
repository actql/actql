///|
test "generated composition owns its selection and contexts and reuses no counters" {
  let sequence = prepared_sequence(
    row_owner(
      ",{\"derive\":[{\"old\":\"a\"},{\"a\":\"old + 1\"},{\"total\":\"old + a\"}]},{\"filter\":\"total > 1\"},{\"select\":[\"total\",\"a\"]}",
    ),
  )
  let contexts = [
    ordered_sequence_fragment_context(sequence, 84L),
    sequence_fragment_context(sequence, 2, 2L),
  ]
  let selected = ["select_3"]
  let generated = prepare_generated_sequence(
    registered_relation_contracts(),
    sequence,
    contexts,
    selected,
    100000,
    10000,
  ).unwrap()
  contexts.clear()
  selected[0] = "missing"
  let prefix = select_generated_sequence_prefix(generated, 2).unwrap()
  assert_eq(generated_sequence_step_count(prefix), 3)
  assert_eq(generated_sequence_step_index_at(prefix, 2), Some(2))
  assert_true(generated_sequence_step_index_at(prefix, 3) is None)
  assert_eq(
    completion_preparation_terminal_step(
      generated_completion_preparation(prefix),
    ),
    2,
  )
  assert_true(select_generated_sequence_prefix(generated, 3) is None)
  let suffix = select_generated_sequence_range(generated, 2, 3).unwrap()
  assert_eq(generated_sequence_step_count(suffix), 2)
  assert_eq(generated_sequence_step_index_at(suffix, 0), Some(2))
  assert_eq(generated_sequence_step_index_at(suffix, 1), Some(3))
  assert_true(generated_sequence_step_index_at(suffix, 2) is None)
  assert_true(
    physical_equal(
      generated_sequence_owner(suffix),
      generated_sequence_owner(generated),
    ),
  )
  assert_eq(
    completion_preparation_terminal_step(
      generated_completion_preparation(suffix),
    ),
    3,
  )
  let prefix_range = select_generated_sequence_range(prefix, 1, 2).unwrap()
  assert_eq(generated_sequence_step_count(prefix_range), 2)
  assert_eq(generated_sequence_step_index_at(prefix_range, 0), Some(1))
  assert_eq(generated_sequence_step_index_at(prefix_range, 1), Some(2))
  assert_true(select_generated_sequence_range(prefix, 2, 3) is None)
  assert_true(select_generated_sequence_range(suffix, 2, 3) is None)
  assert_true(select_generated_sequence_range(generated, -1, 2) is None)
  assert_true(select_generated_sequence_range(generated, 3, 2) is None)
  assert_true(select_generated_sequence_range(generated, 0, 4) is None)
  let owner = generated_sequence_owner(generated)
  let narrowed = borrow_generated_task_interval(suffix, owner, 3, 4).unwrap()
  assert_eq(generated_sequence_step_count(narrowed), 1)
  assert_eq(generated_sequence_step_index_at(narrowed, 0), Some(3))
  assert_true(physical_equal(narrowed.contexts, generated.contexts))
  assert_true(borrow_generated_task_interval(suffix, owner, 1, 4) is None)
  let exact = borrow_generated_task_interval(suffix, owner, 2, 4).unwrap()
  assert_true(physical_equal(exact, suffix))
  let foreign = @lower.sequence_owner(
    prepared_sequence(row_owner(",{\"select\":[\"a\"]}")),
  )
  assert_true(borrow_generated_task_interval(suffix, foreign, 2, 4) is None)
  let limits : SequenceExecutionLimits = {
    rows: run_limits(),
    max_work: 100000,
    max_frames: 100,
  }
  assert_true(
    execute_generated_sequence(generated, [], { ..limits, max_work: 0, })
    is Err(_),
  )
  assert_true(execute_generated_sequence(prefix, [], limits) is Err(InputSet))
  assert_true(execute_generated_sequence(suffix, [], limits) is Err(InputSet))
  for _i = 0; _i < 2; _i = _i + 1 {
    let completed = execute_generated_sequence(generated, [], limits).unwrap()
    let output = test_row_output(completed_output(completed, Step(3)).unwrap())
    assert_eq(output.names, ["total", "a"])
    assert_eq(output.rows.length(), 1)
    assert_true(output.rows[0][0] is Number(3.0))
    assert_true(output.rows[0][1] is Number(2.0))
  }
}

///|
test "checked completion uses interval boundary ports without marking a whole sequence" {
  let contract = select_checked_contract(
    "{\"type\":\"number\",\"nullable\":false}",
  )
  let schema = @schema.from_fields(
    [(@schema.Unqualified("value"), contract)],
    max_fields=1,
    max_name_bytes=100,
  ).unwrap()
  let carrier = @carrier.relation(@carrier.typed_rows(schema))
  for
    (program, initial, end, input_count) in [
      (
        "[{\"values\":{\"schema\":{\"value\":{\"type\":\"number\",\"nullable\":false}},\"rows\":[{\"value\":1}]},\"as\":\"seed\"}]",
        None,
        1,
        0,
      ),
      ("[{\"select\":[\"value\"]}]", Some(input_cursor("\"used\"")), 1, 1),
      (
        "[{\"select\":[\"value\"]},{\"select\":[\"value\"]}]",
        Some(input_cursor("\"used\"")),
        2,
        1,
      ),
    ] {
    let checked = @pipeline.check_with_evidence(
      input_cursor(program),
      [
        ("used", @pipeline.CarrierInput(carrier)),
        ("unused", @pipeline.CarrierInput(carrier)),
      ],
      None,
      initial,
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
    let prepared = @lower.bound_preparation(owner)
    let node = @lower.node_at(prepared, 0).unwrap()
    let terminal = @lower.node_at(prepared, end - 1).unwrap()
    let generated = prepare_generated_sequence(
      registered_relation_contracts(),
      prepared_sequence(owner),
      [],
      [@lower.node_id(terminal)],
      100000,
      10000,
    ).unwrap()
    let whole = generated_completion_preparation(generated)
    assert_eq(whole.input_origins.length(), 2)
    let origins = if input_count == 0 { [] } else { [OperationOperand(0, 0)] }
    let checked = generated_task_completion_preparation(
      generated,
      owner,
      origins[:],
    ).unwrap()
    let task = bind_generated_task_completion_inputs(generated, checked, None).unwrap()
    assert_true(task.selected_steps is None)
    let completion = generated_completion_preparation(task)
    let selected = select_generated_sequence_range(generated, 0, end - 1).unwrap()
    let scoped = generated_completion_preparation(selected)
    assert_eq(completion.input_origins.to_owned(), origins)
    assert_eq(scoped.input_origins.to_owned(), origins)
    let read_input = index => {
      let captured = capture_input(
        owner,
        index,
        [input_cursor("{\"value\":1}")],
        max_rows=1,
        run_limits().input_values,
      ).unwrap()
      let read = prepare_supplied_relation_read(owner, index, captured, () => {
        true
      }).unwrap()
      trusted_output_supplied_relation_input(read)
    }
    let inputs = []
    if @lower.node_input_target(node, 0) is Some(@pipeline.Input(index)) {
      inputs.push(read_input(index))
      assert_true(
        start_trusted_output_preparation(
          completion,
          Step(end - 1),
          10,
          100,
          Some([read_input(1 - index)]),
        )
        is Err(ForeignInputs),
      )
    }
    assert_eq(inputs.length(), input_count)
    assert_true(
      start_trusted_output_preparation(
        whole,
        Step(end - 1),
        10,
        100,
        Some(inputs),
      )
      is Err(ForeignInputs),
    )
    assert_true(
      start_trusted_output_preparation(
        completion,
        Step(end - 1),
        10,
        100,
        Some(inputs),
      )
      is Ok(_),
    )
  }
}

///|
test "generated composition rejects incomplete and foreign fragments before execution" {
  let make = fn() {
    prepared_sequence(row_owner(",{\"derive\":{\"x\":\"a + 1\"}}"))
  }
  let sequence = make()
  let contracts = registered_relation_contracts()
  assert_true(
    prepare_generated_sequence(
      contracts,
      sequence,
      [],
      ["derive_1"],
      100000,
      10000,
    )
    is Err(MissingFragmentContext(1)),
  )
  let foreign = sequence_fragment_context(make(), 1, 2L)
  assert_true(
    prepare_generated_sequence(
      contracts,
      sequence,
      [foreign],
      ["derive_1"],
      100000,
      10000,
    )
    is Err(FragmentContext(1, KernelMismatch)),
  )
  let valid = sequence_fragment_context(sequence, 1, 2L)
  assert_true(
    prepare_generated_sequence(
      contracts,
      sequence,
      [valid],
      ["derive_1"],
      100000,
      0,
    )
    is Err(Wiring(Limit)),
  )
  let generated = prepare_generated_sequence(
    contracts,
    sequence,
    [valid],
    ["derive_1"],
    100000,
    10000,
  ).unwrap()
  let completed = execute_generated_sequence(generated, [], {
    rows: run_limits(),
    max_work: 100000,
    max_frames: 100,
  }).unwrap()
  let output = test_row_output(completed_output(completed, Step(1)).unwrap())
  assert_eq(output.rows.length(), 2)
}

///|
test "generated analytic aggregate expressions require their exact fragment" {
  let sequence = prepared_sequence(
    bound_pipeline(
      "[{\"values\":{\"schema\":{\"amount\":{\"type\":\"number\",\"nullable\":false},\"id\":{\"type\":\"number\",\"nullable\":false}},\"rows\":[{\"amount\":0,\"id\":1}]},\"as\":\"seed\"},{\"analytic\":{\"partition_by\":[],\"order_by\":[{\"id\":\"asc\"}],\"frame\":{\"start\":\"unbounded_preceding\",\"end\":\"current_row\"},\"functions\":{\"lowest\":{\"fn\":\"min\",\"expr\":\"10 / amount\",\"filter\":\"amount > 0\"}}}}]",
    ),
  )
  let contracts = registered_relation_contracts()
  assert_true(
    prepare_generated_sequence(
      contracts,
      sequence,
      [],
      ["analytic_1"],
      100000,
      10000,
    )
    is Err(MissingFragmentContext(1)),
  )
  let context = sequence_fragment_context(sequence, 1, 1L)
  assert_true(
    prepare_generated_sequence(
      contracts,
      sequence,
      [context],
      ["analytic_1"],
      100000,
      10000,
    )
    is Ok(_),
  )
}

///|
test "generated row capability inspection rejects other prepared step kinds" {
  let row = input_owner()
  let row_sequence = prepared_sequence(row)
  let row_generated = prepare_generated_sequence(
    registered_relation_contracts(),
    row_sequence,
    [],
    ["select_0"],
    100000,
    10000,
  ).unwrap()
  assert_true(
    generated_sequence_all_row_kernels(row_generated, fn(body) {
      body is @lower.Select(_)
    }),
  )
  assert_false(generated_sequence_all_row_kernels(row_generated, _ => false))

  let values_owner = row_owner("")
  let values_sequence = prepared_sequence(values_owner)
  let values_node = @lower.node_at(@lower.bound_preparation(values_owner), 0).unwrap()
  let values_generated = prepare_generated_sequence(
    registered_relation_contracts(),
    values_sequence,
    [],
    [@lower.node_id(values_node)],
    100000,
    10000,
  ).unwrap()
  assert_false(generated_sequence_all_row_kernels(values_generated, _ => true))
  assert_true(
    generated_sequence_all_steps(values_generated, fn(step) {
      step is @lower.ValuesStep(_)
    }),
  )
  assert_false(generated_sequence_all_steps(values_generated, _ => false))
  let selected = select_generated_sequence_step(values_generated, 0).unwrap()
  assert_eq(generated_sequence_step_count(selected), 1)
  assert_eq(generated_sequence_step_index_at(selected, 0), Some(0))
  assert_true(generated_sequence_step_index_at(selected, 1) is None)
  assert_true(
    generated_sequence_step_at(selected, 0) is Some(@lower.ValuesStep(_)),
  )
  assert_true(
    generated_sequence_all_steps(selected, fn(step) {
      step is @lower.ValuesStep(_)
    }),
  )
  assert_true(select_generated_sequence_step(values_generated, -1) is None)
  assert_true(select_generated_sequence_step(values_generated, 1) is None)
}

///|
test "retained sequence refinement preserves original contexts and does not upgrade an equal owner" {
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
  assert_true(
    physical_equal(
      retain_generated_sequence_refinement(generated, generated).unwrap(),
      generated,
    ),
  )
  let refined = { ..generated, join_ceilings: generated.join_ceilings.copy(), }
  assert_true(
    physical_equal(
      retain_generated_sequence_refinement(generated, refined).unwrap(),
      refined,
    ),
  )
  let copied_contexts = { ..generated, contexts: generated.contexts.copy(), }
  assert_true(
    physical_equal(
      generated_sequence_owner(copied_contexts),
      generated_sequence_owner(generated),
    ),
  )
  assert_true(
    retain_generated_sequence_refinement(generated, copied_contexts) is None,
  )
  let wrong_result = { ..generated, retained_ids: ["derive_1"], }
  assert_true(
    retain_generated_sequence_refinement(generated, wrong_result) is None,
  )
  let selected = select_generated_sequence_step(generated, 1).unwrap()
  assert_true(retain_generated_sequence_refinement(generated, selected) is None)
}
