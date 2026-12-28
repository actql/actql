///|
test "fixed join request binds both captured ports through registered Local selection" {
  let (issuer, acquisition) = query_issuer_fixture()
  let source_owner = @query.query_sequence_owner(acquisition)
  let producer = @pipeline.produced_input(
    @lower.pipeline(@lower.bound_preparation(source_owner)),
    Step(1),
  ).unwrap()
  let checked = @pipeline.check_with_evidence(
    input_cursor(
      "[{\"join\":{\"with\":\"r\",\"kind\":\"inner\",\"max_output_rows\":2,\"on\":[{\"left\":\"id\",\"right\":\"id\"}],\"select\":{\"left\":\"left.id\",\"right\":\"right.id\"}},\"from\":\"l\"}]",
    ),
    [
      ("l", @pipeline.ProducedInput(producer)),
      ("r", @pipeline.ProducedInput(producer)),
    ],
    None,
    None,
    {
      max_steps: 100,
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
      max_work: 10000,
      max_identifier_bytes: 1000,
    }).unwrap(),
    None,
    max_parameters=0,
    max_name_bytes=0,
  ).unwrap()
  let generated = @execution.prepare_generated_sequence(
    registered_relation_contracts(),
    prepared_sequence(receiver),
    [],
    ["join_0"],
    100000,
    10000,
  ).unwrap()
  let attempt = query_issuer_attempt(
    issuer,
    acquisition,
    @mock.BroadWithResidual,
  )
  query_issuer_run(attempt)
  let records = @mock.issue_mock_query_records(attempt, query_material_limits()).unwrap()
  let observation = @mock.capture_mock_query(
    issuer,
    attempt,
    records,
    query_capture_limits(),
  ).unwrap()
  let inputs = [0, 1].map(index => {
    let bound = @mock.bind_captured_query_input(
      issuer, attempt, observation, receiver, index, source_owner,
    ).unwrap()
    @execution.prepare_producer_read(receiver, bound, 100, 1000).unwrap()
  })
  let capacity : @connector.FixedComputeCapacity = {
    contract_cid: "sha256:7d59718b965451d8a19ccf7095b92777ba0cdd8c3bb71f437ab387801fe7271f",
    max_rows: 2,
    max_value_bytes: 100,
    common_fragment: None,
  }
  assert_true(
    @connector.prepare_fixed_compute_request([], capacity)
    is Err(UnsupportedInputShape),
  )
  assert_true(
    @connector.prepare_fixed_compute_request([inputs[0]], capacity)
    is Err(UnsupportedInputShape),
  )
  assert_true(
    @connector.prepare_fixed_compute_request([inputs[1], inputs[0]], capacity)
    is Err(UnsupportedInputShape),
  )
  assert_true(
    @connector.prepare_fixed_compute_request([inputs[0], inputs[0]], capacity)
    is Err(UnsupportedInputShape),
  )
  assert_true(
    @connector.prepare_fixed_compute_request(inputs, {
      ..capacity,
      max_rows: 1,
    })
    is Err(CommonInputRows),
  )
  let short_attempt = @mock.prepare_issued_mock_query_attempt(
    issuer,
    strategy_for(acquisition, @mock.BroadWithResidual),
    [input_cursor("{\"id\":3}")],
    1,
  ).unwrap()
  query_issuer_run(short_attempt)
  let short_records = @mock.issue_mock_query_records(
    short_attempt,
    query_material_limits(),
  ).unwrap()
  let short_observation = @mock.capture_mock_query(
    issuer,
    short_attempt,
    short_records,
    query_capture_limits(),
  ).unwrap()
  let short = @execution.prepare_producer_read(
    receiver,
    @mock.bind_captured_query_input(
      issuer, short_attempt, short_observation, receiver, 0, source_owner,
    ).unwrap(),
    100,
    1000,
  ).unwrap()
  // The first input fits; checking only it would miss the second input's limit.
  assert_true(
    @connector.prepare_fixed_compute_request([short, inputs[1]], {
      ..capacity,
      max_rows: 1,
    })
    is Err(CommonInputRows),
  )
  let foreign_owner = typed_receiver(source_owner, "[{\"select\":[\"id\"]}]")
  let foreign = @execution.prepare_producer_read(
    foreign_owner,
    @mock.bind_captured_query_input(
      issuer, attempt, observation, foreign_owner, 0, source_owner,
    ).unwrap(),
    100,
    1000,
  ).unwrap()
  assert_true(
    @connector.prepare_fixed_compute_request([inputs[0], foreign], capacity)
    is Err(ForeignPreparation),
  )
  let request = @connector.prepare_fixed_compute_request(inputs, capacity).unwrap()
  assert_true(
    physical_equal(@connector.fixed_compute_request_owner(request), receiver),
  )
  assert_eq(@connector.fixed_compute_request_input_count(request), 2)
  let request_inputs = @connector.fixed_compute_request_inputs(request)
  assert_eq(request_inputs.length(), 2)
  for index in 0..<2 {
    assert_true(
      @execution.fixed_relation_read_same(
        request_inputs[index],
        @execution.fixed_completed_relation_read(inputs[index]),
      ),
    )
  }
  assert_true(@connector.fixed_compute_request_input(request, -1) is None)
  assert_true(@connector.fixed_compute_request_input(request, 2) is None)
  let right = inputs[1]
  inputs[1] = inputs[0]
  assert_true(
    physical_equal(
      @execution.fixed_relation_read_completed(
        @connector.fixed_compute_request_input(request, 1).unwrap(),
      ).unwrap(),
      right,
    ),
  )
  inputs[1] = right
  let tables = ["left_input", "right_input"]
  let native_query = @duckdb.compile_fixed_inner_join(
    receiver,
    "main",
    tables,
    native_compile_limits(),
  ).unwrap()
  tables[1] = "substituted"
  let validation_limits : @execution.FixedJoinValidationLimits = {
    max_rows: 2,
    max_work: 10000,
    max_entries: 100,
  }
  let native_inputs = @duckdb.prepare_fixed_relation_join_inputs(
    native_query,
    inputs.map(@execution.fixed_completed_relation_read),
    validation_limits,
    2,
    10000,
  ).unwrap()
  assert_eq(@duckdb.fixed_join_import_count(native_inputs), 2)
  assert_eq(
    @duckdb.fixed_import_create_sql(
      @duckdb.fixed_join_import_at(native_inputs, 1).unwrap(),
    ),
    "CREATE TEMP TABLE \"right_input\" (\"id\" DOUBLE NOT NULL, \"__actql_input_ordinal\" BIGINT NOT NULL)",
  )
  assert_true(@duckdb.fixed_join_import_at(native_inputs, 2) is None)
  assert_true(@duckdb.fixed_join_inputs_available(native_inputs))
  let profile = @duckdb.native_inner_join_profile(native_query)
  let validated = @execution.validate_fixed_relation_join_inputs(
    receiver,
    profile,
    inputs.map(@execution.fixed_completed_relation_read),
    validation_limits,
  ).unwrap()
  assert_true(
    @execution.fixed_relation_join_validation_matches(
      validated,
      receiver,
      profile,
      inputs.map(@execution.fixed_completed_relation_read),
    ),
  )
  assert_false(
    @execution.fixed_relation_join_validation_matches(
      validated,
      receiver,
      profile,
      [inputs[1], inputs[0]].map(@execution.fixed_completed_relation_read),
    ),
  )
  let another_query = @duckdb.compile_fixed_inner_join(
    receiver,
    "main",
    ["left_input", "right_input"],
    native_compile_limits(),
  ).unwrap()
  assert_false(
    @execution.fixed_relation_join_validation_matches(
      validated,
      receiver,
      @duckdb.native_inner_join_profile(another_query),
      inputs.map(@execution.fixed_completed_relation_read),
    ),
  )
  let (work, peak) = @execution.fixed_join_validation_usage(
    @duckdb.validate_fixed_join_preflight(native_inputs).unwrap(),
  )
  assert_true(work > 0 && peak > 0)
  assert_true(
    (@duckdb.prepare_fixed_relation_join_inputs(
      native_query,
      inputs.map(@execution.fixed_completed_relation_read),
      { ..validation_limits, max_work: work, max_entries: peak, },
      2,
      10000,
    ).unwrap()
    |> @duckdb.validate_fixed_join_preflight)
    is Ok(_),
  )
  assert_true(
    (@duckdb.prepare_fixed_relation_join_inputs(
      native_query,
      inputs.map(@execution.fixed_completed_relation_read),
      { ..validation_limits, max_work: work - 1, },
      2,
      10000,
    ).unwrap()
    |> @duckdb.validate_fixed_join_preflight)
    is Err(RowLimit),
  )
  assert_true(
    (@duckdb.prepare_fixed_relation_join_inputs(
      native_query,
      inputs.map(@execution.fixed_completed_relation_read),
      { ..validation_limits, max_entries: peak - 1, },
      2,
      10000,
    ).unwrap()
    |> @duckdb.validate_fixed_join_preflight)
    is Err(RowLimit),
  )
  assert_true(
    @duckdb.prepare_fixed_relation_join_inputs(
      native_query,
      inputs.map(@execution.fixed_completed_relation_read),
      validation_limits,
      1,
      10000,
    )
    is Err(Import(Limit)),
  )
  assert_true(
    @duckdb.prepare_fixed_relation_join_inputs(
      native_query,
      [inputs[1], inputs[0]].map(@execution.fixed_completed_relation_read),
      validation_limits,
      2,
      10000,
    )
    is Err(Validation(InputMismatch)),
  )
  let registry = @connector.prepare_capability_registry(
    [
      { name: "local", acquisition: false, fixed_compute: true, effect: false, },
      {
        name: "duckdb",
        acquisition: false,
        fixed_compute: true,
        effect: false,
      },
    ],
    2,
    20,
  ).unwrap()
  let quantities : @connector.QueryQuantities = {
    transfer_bytes: None,
    retained_bytes: None,
    money_units: None,
  }
  let candidate = @local_connector.local_fixed_compute_candidate(
    @connector.capability_registration_at(registry, 0).unwrap(),
    request,
    generated,
    [{ work_slots: [0, 1, 2, 3, 4], milliseconds: Some(10L), }],
    quantities,
    100,
  ).unwrap()
  let native_compute = @duckdb.prepare_fixed_join_compute(native_inputs, 2).unwrap()
  assert_eq(@duckdb.fixed_compute_import_count(native_compute), 2)
  assert_true(@duckdb.fixed_compute_import(native_compute, 2) is None)
  let native_candidate = @duckdb_compute.duckdb_bound_compute_candidate(
    @connector.capability_registration_at(registry, 1).unwrap(),
    request,
    native_compute,
    [{ work_slots: [0, 1, 2, 3, 4, 5, 6, 7], milliseconds: Some(1L), }],
    quantities,
    100,
  ).unwrap()
  guard @connector.choose_fixed_compute_candidate(
      registry,
      request,
      [
        @connector.prepared_compute_candidate(candidate),
        @connector.prepared_compute_candidate(native_candidate),
      ],
      None,
      100,
    ).unwrap()
    is Proposed(native_choice) else {
    abort("native join candidate")
  }
  let native_transport : FixedComputeTestTransport = { settled: None, }
  let native_attempt = @duckdb_compute.start_duckdb_compute_attempt(
    native_choice,
    native_candidate,
    @execution.generated_completion_preparation(generated),
    fixed_compute_attempt_limits(),
    current => {
      native_transport.settled is Some(expected) &&
      physical_equal(current, expected)
    },
  ).unwrap()
  @duckdb_compute.begin_duckdb_compute_result(native_attempt, [
    ("left", @duckdb.Float64),
    ("right", @duckdb.Float64),
  ]).unwrap()
  for bits in ["[\"4008000000000000\"]", "[\"4000000000000000\"]"] {
    @duckdb_compute.receive_duckdb_compute_chunk(native_attempt, 1, [
      input_cursor(bits),
      input_cursor(bits),
    ]).unwrap()
  }
  @duckdb_compute.finish_duckdb_compute_result(native_attempt).unwrap()
  native_transport.settled = Some(native_attempt)
  let native_output = @duckdb_compute.complete_duckdb_compute_attempt(
    native_attempt,
  ).unwrap()
  for (row, expected) in [(0, 3.0), (1, 2.0)] {
    for column in 0..<2 {
      assert_true(
        @execution.completed_cell(native_output, row, column) is Some(Number(v)) &&
        v == expected,
      )
    }
  }
  let supplied_live = Ref(true)
  let captured = @execution.capture_input(
    receiver,
    1,
    [input_cursor("{\"id\":3}"), input_cursor("{\"id\":2}")],
    max_rows=2,
    fixed_compute_attempt_limits().retention,
  ).unwrap()
  let supplied = @execution.prepare_supplied_relation_read(
    receiver,
    1,
    captured,
    () => supplied_live.val,
  ).unwrap()
  let mixed_inputs = [
    request_inputs[0],
    @execution.fixed_supplied_relation_read(supplied),
  ]
  let mixed_request = @connector.prepare_fixed_compute_request_with_inputs(
    receiver, mixed_inputs, capacity,
  ).unwrap()
  let mixed_preparation = @duckdb_compute.prepare_duckdb_dispatch_candidate(
    registry,
    @connector.capability_registration_at(registry, 1).unwrap(),
    mixed_request,
    native_compile_limits(),
    validation_limits,
    None,
    100,
  ).unwrap()
  let selected = @duckdb_compute.bind_duckdb_dispatch_candidate(
    mixed_preparation,
  ).unwrap()
  let mixed_candidate = @duckdb_compute.duckdb_selected_compute_candidate(
    selected,
  )
  let mixed_choice = @duckdb_compute.duckdb_selected_compute_choice(selected)
  let mixed = @connector.fixed_compute_choice_payload(
    mixed_choice, mixed_candidate,
  ).unwrap()
  let imported_supplied = @duckdb.fixed_compute_import(mixed, 1).unwrap()
  assert_true(
    @duckdb.fixed_import_parameter(imported_supplied, 0, 0).bind(
      @duckdb.physical_parameter_binding,
    )
    is Ok(@duckdb.BindDouble(3.0)),
  )
  let mixed_attempt = @duckdb_compute.start_duckdb_compute_attempt(
    mixed_choice,
    mixed_candidate,
    @execution.generated_completion_preparation(generated),
    fixed_compute_attempt_limits(),
    _ => true,
  ).unwrap()
  @duckdb_compute.begin_duckdb_compute_result(mixed_attempt, [
    ("left", @duckdb.Float64),
    ("right", @duckdb.Float64),
  ]).unwrap()
  @duckdb_compute.receive_duckdb_compute_chunk(mixed_attempt, 1, [
    input_cursor("[\"4008000000000000\"]"),
    input_cursor("[\"4008000000000000\"]"),
  ]).unwrap()
  @duckdb_compute.finish_duckdb_compute_result(mixed_attempt).unwrap()
  let mixed_output = @duckdb_compute.complete_duckdb_compute_attempt(
    mixed_attempt,
  ).unwrap()
  assert_true(
    @execution.completed_output_matches_fixed_inputs(
      mixed_output,
      None,
      mixed_inputs,
    ),
  )
  supplied_live.val = false
  assert_true(
    @duckdb.fixed_import_parameter(imported_supplied, 0, 0)
    is Err(InputUnavailable),
  )
  assert_true(
    @duckdb_compute.start_duckdb_compute_attempt(
      mixed_choice,
      mixed_candidate,
      @execution.generated_completion_preparation(generated),
      fixed_compute_attempt_limits(),
      _ => true,
    )
    is Err(ForeignPreparation),
  )
  let unfinished = @duckdb_compute.start_duckdb_compute_attempt(
    native_choice,
    native_candidate,
    @execution.generated_completion_preparation(generated),
    fixed_compute_attempt_limits(),
    _ => true,
  ).unwrap()
  @duckdb_compute.begin_duckdb_compute_result(unfinished, [
    ("left", @duckdb.Float64),
    ("right", @duckdb.Float64),
  ]).unwrap()
  // A lower selected join ceiling is enforced at chunk admission, not after
  // a later count. The two inputs remain independently admitted at two rows.
  let bounded = @duckdb.prepare_fixed_join_compute(native_inputs, 1).unwrap()
  let limits = fixed_compute_attempt_limits()
  let receiving = @duckdb.prepare_fixed_compute_receiving(
    bounded,
    [("left", @duckdb.Float64), ("right", @duckdb.Float64)],
    limits.physical,
    limits.retention,
    limits.metadata_work,
  ).unwrap()
  assert_true(
    @duckdb.receive_fixed_compute_chunk(receiving, 2, [
      input_cursor("[\"4008000000000000\",\"4000000000000000\"]"),
      input_cursor("[\"4008000000000000\",\"4000000000000000\"]"),
    ])
    is Err(Physical(RowLimit)),
  )
  assert_true(
    @duckdb.finish_fixed_compute_receiving(receiving) is Err(InvalidState),
  )
  assert_true(
    @duckdb_compute.duckdb_fixed_compute_candidate(
      @connector.capability_registration_at(registry, 1).unwrap(),
      request,
      "input",
      native_compile_limits(),
      [],
      quantities,
      100,
    )
    is Err(Request(UnsupportedInputShape)),
  )
  guard @connector.choose_fixed_compute_candidate(
      registry,
      request,
      [@connector.prepared_compute_candidate(candidate)],
      None,
      100,
    ).unwrap()
    is Proposed(choice) else {
    abort("Local join candidate")
  }
  let measurement : @execution.FixedInputGuardMeasureLimits = {
    max_work: 1000,
    max_bytes: 1000,
    max_nodes: 1000,
    max_depth: 100,
  }
  let completed = @local_connector.execute_local_fixed_compute(
    choice,
    candidate,
    compute_test_limits(),
    measurement~,
  ).unwrap()
  let output = @execution.completed_output(completed, Step(0)).unwrap()
  assert_eq(@execution.completed_row_count(output), 2)
  for (row, expected) in [(0, 3.0), (1, 2.0)] {
    for column in 0..<2 {
      assert_true(
        @execution.completed_cell(output, row, column) is Some(Number(v)) &&
        v == expected,
      )
    }
  }
  @mock.close_mock_query_issuer(issuer)
  assert_true(
    @duckdb_compute.finish_duckdb_compute_result(unfinished)
    is Err(Receiving(InputUnavailable)),
  )
  assert_true(
    @duckdb_compute.complete_duckdb_compute_attempt(unfinished)
    is Err(InvalidState),
  )
  assert_true(
    @duckdb_compute.start_duckdb_compute_attempt(
      native_choice,
      native_candidate,
      @execution.generated_completion_preparation(generated),
      fixed_compute_attempt_limits(),
      _ => true,
    )
    is Err(ForeignPreparation),
  )
  assert_false(@duckdb.fixed_join_inputs_available(native_inputs))
  assert_false(
    @execution.fixed_relation_join_validation_matches(
      validated,
      receiver,
      profile,
      inputs.map(@execution.fixed_completed_relation_read),
    ),
  )
  assert_true(
    @connector.prepare_fixed_compute_request(inputs, capacity)
    is Err(InputUnavailable),
  )
  assert_true(
    @local_connector.execute_local_fixed_compute(
      choice,
      candidate,
      compute_test_limits(),
      measurement~,
    )
    is Err(Guard(ForeignInput)),
  )
  let downstream_owner = typed_receiver(
    receiver,
    "[{\"select\":[\"left\"]}]",
    target=Step(0),
  )
  assert_true(
    @execution.bind_completed_input(downstream_owner, 0, receiver, output)
    is Ok(_),
  )
  let native_bound = @execution.bind_completed_input(
    downstream_owner, 0, receiver, native_output,
  ).unwrap()
  let downstream = @execution.execute_generated_sequence(
    compute_test_sequence(downstream_owner),
    [],
    compute_test_limits(),
    produced=[native_bound],
  ).unwrap()
  assert_eq(
    @execution.completed_row_count(
      @execution.completed_output(downstream, Step(0)).unwrap(),
    ),
    2,
  )
  @duckdb_compute.close_duckdb_compute_attempt(native_attempt)
  assert_true(
    @execution.bind_completed_input(
      downstream_owner, 0, receiver, native_output,
    )
    is Err(_),
  )
  assert_eq(
    @execution.completed_row_count(
      @execution.completed_output(downstream, Step(0)).unwrap(),
    ),
    2,
  )
}

///|
test "placed File JOIN enforces the signed row ceiling independently of wire bytes" {
  let (_, source) = query_issuer_fixture()
  let join =
    #|[{"join":{"with":"prior","kind":"inner","cardinality":"one_to_one","on":[{"left":"id","right":"id"}],"select":{"id":"left.id","right_id":"right.id","copy_id":"left.id"}}}]
  let owner = typed_receiver(@query.query_sequence_owner(source), join)
  let profile = @lower.join_kernel_profile(
    @lower.prepare_join_kernel(owner, 0, 100, 10000).unwrap(),
  )
  let rows = 1001
  let row_wires = Array::makei(rows, index => {
    "{\"id\":" + (rows - index).to_string() + "}"
  })
  let wire_bytes = @utf8.encode("[" + row_wires.join(",") + "]").length()
  let captured = @execution.capture_input(
    owner,
    0,
    row_wires.map(input_cursor),
    max_rows=rows,
    {
      max_nodes: 10000,
      max_text_bytes: 10000,
      max_depth: 10,
      max_work: 100000,
    },
  ).unwrap()
  let read = @execution.prepare_supplied_relation_read(owner, 0, captured, () => {
    true
  }).unwrap()
  let inputs = [@execution.fixed_supplied_relation_read(read)]
  let quote = @native_remote_standard.native_remote_standard_transfer_source_capacity(
    @native_remote_standard.native_remote_placed_file_decoder_limits(
      rows, wire_bytes,
    ),
  ).unwrap()
  let budget = @remote.prepare_remote_dispatch_budget(
    quote.retained_bytes,
    quote.execution_bytes,
  ).unwrap()
  let placed = @native_remote_standard.native_remote_retained_compute_limits(
    Some(rows),
    rows,
    budget,
  ).unwrap()
  let limits = placed.join_validation
  assert_eq(limits.max_rows, rows)
  assert_true(
    placed.accepts_input(wire_bytes.to_int64(), wire_bytes.to_int64()),
  )
  assert_false(
    placed.accepts_input(
      (wire_bytes + 1).to_int64(),
      (wire_bytes + 1).to_int64(),
    ),
  )
  let validation = @execution.validate_fixed_relation_join_inputs(
    owner, profile, inputs, limits,
  ).unwrap()
  let (work, entries) = @execution.fixed_join_validation_usage(validation)
  assert_true(work > wire_bytes)
  assert_true(work <= limits.max_work && entries <= limits.max_entries)
  // The same Dispatch and comparison allowance admit the original shape.
  // One fewer permitted row refuses it before spending comparison work.
  assert_true(
    @native_remote_standard.native_remote_retained_compute_limits(
      Some(rows - 1),
      rows,
      budget,
    )
    is None,
  )
  assert_true(
    @execution.validate_fixed_relation_join_inputs(owner, profile, inputs, {
      ..limits,
      max_rows: rows - 1,
    })
    is Err(RowLimit),
  )
  assert_true(
    @execution.validate_fixed_relation_join_inputs(owner, profile, inputs, {
      ..limits,
      max_work: work - 1,
    })
    is Err(RowLimit),
  )

  // The checked JOIN output carries three cells per row. Keep the same row,
  // decoder and validation requirements while spending the independently
  // admitted physical-result cell ceiling on the existing receiver.
  let schema = @lower.preparation_schema_at(
    @lower.bound_preparation(owner),
    @pipeline.Step(0),
  ).unwrap()
  let fields = [
    ("id", @duckdb.Float64),
    ("right_id", @duckdb.Float64),
    ("copy_id", @duckdb.Float64),
  ]
  let expected_cells = rows * fields.length()
  let prefix_rows = rows - 1
  let prefix_batch_rows = 250
  let float_one = "\"3ff0000000000000\""
  let prefix = input_cursor(
    "[" + Array::make(prefix_batch_rows, float_one).join(",") + "]",
  )
  let last = input_cursor("[" + float_one + "]")
  for max_cells in [expected_cells - 1, expected_cells] {
    // The existing Dispatch memory projection owns 256 bytes per cell slot.
    let cell_budget = @remote.prepare_remote_dispatch_budget(
      quote.retained_bytes,
      max_cells.to_int64() * 256L,
    ).unwrap()
    let cell_case = @native_remote_standard.native_remote_retained_compute_limits(
      Some(rows),
      rows,
      cell_budget,
    ).unwrap()
    assert_eq(cell_case.cell_entries, max_cells)
    assert_eq(cell_case.join_validation.max_rows, rows)
    assert_true(
      cell_case.accepts_input(wire_bytes.to_int64(), wire_bytes.to_int64()),
    )
    assert_true(
      @execution.validate_fixed_relation_join_inputs(
        owner,
        profile,
        inputs,
        cell_case.join_validation,
      )
      is Ok(_),
    )
    let physical = @duckdb.prepare_physical_result(
      schema,
      fields,
      {
        max_rows: cell_case.join_validation.max_rows,
        max_cells: cell_case.cell_entries,
        max_nodes: expected_cells,
        max_text_bytes: 0,
      },
      1000,
    ).unwrap()
    for _ in 0..<(prefix_rows / prefix_batch_rows) {
      assert_true(
        @duckdb.admit_physical_chunk(
          physical,
          prefix_batch_rows,
          Array::make(fields.length(), prefix),
        )
        is Ok(_),
      )
    }
    let final_chunk = @duckdb.admit_physical_chunk(
      physical,
      1,
      Array::make(fields.length(), last),
    )
    if max_cells < expected_cells {
      assert_true(final_chunk is Err(CellLimit))
      assert_eq(@duckdb.physical_result_usage(physical).0, prefix_rows)
      assert_eq(
        @duckdb.physical_result_usage(physical).1,
        prefix_rows * fields.length(),
      )
    } else {
      assert_true(final_chunk is Ok(_))
      assert_eq(@duckdb.physical_result_usage(physical).0, rows)
      assert_eq(@duckdb.physical_result_usage(physical).1, expected_cells)
    }
  }
}
