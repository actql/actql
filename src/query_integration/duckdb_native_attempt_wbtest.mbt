///|
fn native_candidate_fixture(
  ceiling~ : Int32 = 100,
  rows~ : Int32 = 2,
  filter~ : String = "id > $minimum",
  supplied~ : String = "{\"minimum\":1}",
  catalog~ : @environment.SourceRequestContracts? = None,
) -> (
  @connector.CapabilityRegistry,
  @planning.QueryRequirement,
  @duckdb_query.DuckDBQueryPreparation,
) raise {
  let parameter = filter.contains("$minimum")
  let declarations = if parameter {
    ",\"params\":{\"minimum\":{\"type\":\"number\",\"nullable\":false}}"
  } else {
    ""
  }
  let program = "{\"version\":\"actql/0.1\",\"id\":\"p\"" +
    declarations +
    ",\"stages\":[{\"id\":\"a\",\"inputs\":{\"remote\":{\"connector\":\"crm/main\",\"resource\":\"r\"}},\"steps\":[{\"filter\":\"" +
    filter +
    "\",\"as\":\"filtered\"},{\"select\":[\"id\"],\"as\":\"captured\"}],\"results\":{\"r\":{\"from\":\"captured\",\"fields\":[\"id\"]}}}],\"results\":{\"out\":{\"from\":{\"stage\":\"a\",\"result\":\"r\"}}}}"
  let checked = query_checked_program_fixture(
    program_text=Some(program),
    parameter_json=if parameter { supplied } else { "{}" },
    catalog~,
  )
  let requirement = @planning.prepare_query_requirement(
    @planning.prepare_query_material(
      query_checked_sequence(checked),
      query_material_limits(),
    ).unwrap(),
    @program_check.source_identity(checked),
    { max_rows: rows, max_value_bytes: ceiling, },
    query_material_limits(),
  ).unwrap()
  let registry = @connector.prepare_capability_registry(
    [{ name: "duckdb", acquisition: true, fixed_compute: true, effect: false, }],
    1,
    6,
  ).unwrap()
  (
    registry,
    requirement,
    @duckdb_query.prepare_duckdb_query(
      requirement,
      "main",
      "records",
      10,
      native_compile_limits(),
    ).unwrap(),
  )
}

///|
fn native_selected_attempt(
  rows~ : Int32 = 2,
) -> @duckdb_query.DuckDBNativeAttempt raise {
  let (registry, requirement, prepared) = native_candidate_fixture(rows~)
  let candidate = @duckdb_query.duckdb_native_candidate(
    @connector.capability_registration_at(registry, 0).unwrap(),
    prepared,
    [{ work_slots: [0, 1, 2, 3, 4, 5, 6], milliseconds: Some(10L), }],
    { transfer_bytes: None, retained_bytes: None, money_units: None, },
    100,
  ).unwrap()
  guard @planning.choose_acquisition_candidate(
      registry,
      requirement,
      [@planning.prepared_acquisition_candidate(candidate)],
      None,
      100,
    ).unwrap()
    is Proposed(choice) else {
    abort("fixture selection")
  }
  @duckdb_query.prepare_duckdb_native_attempt(
    choice,
    candidate,
    { max_rows: 5, max_cells: 5, max_nodes: 5, max_text_bytes: 0, },
    100,
    native_demand_physical(),
  ).unwrap()
}

///|
fn native_attempt_receive_fixture(
  attempt : @duckdb_query.DuckDBNativeAttempt,
) -> Unit {
  @duckdb_query.admit_duckdb_native_metadata(
    attempt,
    1,
    [("table_type", @duckdb.Varchar)],
    [input_cursor("[\"BASE TABLE\"]")],
  ).unwrap()
  let port = @duckdb_query.begin_duckdb_native_receipt(attempt, [
    ("id", @duckdb.Float64),
  ]).unwrap()
  @duckdb_query.accept_duckdb_native_chunk(attempt, port, 2, [
    input_cursor("[\"4008000000000000\",\"4000000000000000\"]"),
  ]).unwrap()
  @duckdb_query.finish_duckdb_native_receipt(attempt, port).unwrap()
}

///|
fn native_attempt_wire() -> @execution.RowWireLimits {
  {
    max_columns: 1,
    max_order_work: 100,
    max_bytes: 47,
    max_nodes: 12,
    max_depth: 10,
  }
}

///|
test "native selected attempt keeps the output guard and exact receipt owner" {
  let limited = native_selected_attempt(rows=1)
  @duckdb_query.admit_duckdb_native_metadata(
    limited,
    1,
    [("table_type", @duckdb.Varchar)],
    [input_cursor("[\"BASE TABLE\"]")],
  ).unwrap()
  let scan = @duckdb_query.begin_duckdb_native_receipt(limited, [
    ("id", @duckdb.Float64),
  ]).unwrap()
  assert_true(
    @duckdb_query.accept_duckdb_native_chunk(limited, scan, 3, [
      input_cursor(
        "[\"4008000000000000\",\"3ff0000000000\",\"4000000000000000\"]",
      ),
    ])
    is Err(Receiving(Values(_))),
  )
  // A malformed received scalar makes the attempt terminal.
  assert_true(
    @duckdb_query.finish_duckdb_native_receipt(limited, scan)
    is Err(InvalidState),
  )
  let limited = native_selected_attempt(rows=1)
  @duckdb_query.admit_duckdb_native_metadata(
    limited,
    1,
    [("table_type", @duckdb.Varchar)],
    [input_cursor("[\"BASE TABLE\"]")],
  ).unwrap()
  let output = @duckdb_query.begin_duckdb_native_receipt(limited, [
    ("id", @duckdb.Float64),
  ]).unwrap()
  @duckdb_query.accept_duckdb_native_chunk(limited, output, 2, [
    input_cursor("[\"4008000000000000\",\"4000000000000000\"]"),
  ]).unwrap()
  assert_true(
    @duckdb_query.finish_duckdb_native_receipt(limited, output)
    is Err(Receiving(Guard(_, _, _))),
  )
  assert_true(
    @duckdb_query.settle_duckdb_native_transport(limited) is Err(InvalidState),
  )
  let first = native_selected_attempt()
  let second = native_selected_attempt()
  for attempt in [first, second] {
    @duckdb_query.admit_duckdb_native_metadata(
      attempt,
      1,
      [("table_type", @duckdb.Varchar)],
      [input_cursor("[\"BASE TABLE\"]")],
    ).unwrap()
  }
  let port = @duckdb_query.begin_duckdb_native_receipt(first, [
    ("id", @duckdb.Float64),
  ]).unwrap()
  assert_true(
    @duckdb_query.accept_duckdb_native_chunk(second, port, 0, [
      input_cursor("[]"),
    ])
    is Err(Receiving(ForeignReceipt)),
  )
  @duckdb_query.accept_duckdb_native_chunk(first, port, 0, [input_cursor("[]")]).unwrap()
  @duckdb_query.finish_duckdb_native_receipt(first, port).unwrap()
  assert_true(
    @duckdb_query.begin_duckdb_native_receipt(second, [("id", @duckdb.Float64)])
    is Err(InvalidState),
  )
}

///|
test "native and broad candidates share comparison with their respective acquisition costs" {
  let (registry, requirement, prepared) = native_candidate_fixture()
  let registration = @connector.capability_registration_at(registry, 0).unwrap()
  let quantities : @connector.QueryQuantities = {
    transfer_bytes: None,
    retained_bytes: None,
    money_units: None,
  }
  let native_slots = [0, 1, 2, 3, 4, 5, 6]
  let native = @duckdb_query.duckdb_native_candidate(
    registration,
    prepared,
    [{ work_slots: native_slots, milliseconds: Some(10L), }],
    quantities,
    100,
  ).unwrap()
  let broad = @duckdb_query.duckdb_broad_candidate(
    registration,
    prepared,
    [{ work_slots: [0, 1, 2, 3, 4, 5, 6, 7], milliseconds: Some(20L), }],
    quantities,
    100,
  ).unwrap()
  for
    candidates in [
      [
        @planning.prepared_acquisition_candidate(native),
        @planning.prepared_acquisition_candidate(broad),
      ],
      [
        @planning.prepared_acquisition_candidate(broad),
        @planning.prepared_acquisition_candidate(native),
      ],
    ] {
    guard @planning.choose_acquisition_candidate(
        registry,
        requirement,
        candidates,
        None,
        100,
      ).unwrap()
      is Proposed(choice) else {
      abort("expected native")
    }
    assert_true(@planning.acquisition_choice_payload(choice, native) is Some(_))
    assert_true(@planning.acquisition_choice_payload(choice, broad) is None)
    let other = @duckdb_query.duckdb_native_candidate(
      registration,
      prepared,
      [{ work_slots: native_slots, milliseconds: Some(10L), }],
      quantities,
      100,
    ).unwrap()
    assert_true(
      @duckdb_query.prepare_duckdb_native_attempt(
        choice,
        other,
        { max_rows: 5, max_cells: 5, max_nodes: 5, max_text_bytes: 0, },
        100,
        native_demand_physical(),
      )
      is Err(ForeignChoice),
    )
  }
  for omitted in native_slots {
    let slots = native_slots.filter(slot => slot != omitted)
    let unknown = @duckdb_query.duckdb_native_candidate(
      registration,
      prepared,
      [{ work_slots: slots, milliseconds: Some(1L), }],
      quantities,
      100,
    ).unwrap()
    assert_true(
      @planning.choose_acquisition_candidate(
        registry,
        requirement,
        [
          @planning.prepared_acquisition_candidate(unknown),
          @planning.prepared_acquisition_candidate(broad),
        ],
        None,
        100,
      )
      is Ok(Deferred),
    )
  }
  assert_true(
    @duckdb_query.duckdb_native_candidate(
      registration,
      prepared,
      [
        { work_slots: native_slots, milliseconds: Some(10L), },
        { work_slots: [2], milliseconds: Some(1L), },
      ],
      quantities,
      100,
    )
    is Err(Planning(Cost(DuplicateSlot(2)))),
  )
  let (tiny_registry, _, tiny) = native_candidate_fixture(ceiling=4)
  assert_true(
    @duckdb_query.duckdb_native_candidate(
      @connector.capability_registration_at(tiny_registry, 0).unwrap(),
      tiny,
      [],
      quantities,
      100,
    )
    is Err(Unsupported(RootGuard(UnsupportedCeiling))),
  )
  assert_true(@duckdb_query.duckdb_native_work_at(2) is Some(NativeTransfer))
  assert_true(@duckdb_query.duckdb_native_work_at(5) is Some(Retention))
  assert_true(@duckdb_query.duckdb_native_work_at(7) is None)
}

///|
test "native acquisition checks the canonical comparison operand before selection" {
  let quantities : @connector.QueryQuantities = {
    transfer_bytes: None,
    retained_bytes: None,
    money_units: None,
  }
  for digits in ["12345678", "123456789"] {
    let supplied = "{\"minimum\":" + digits + "}"
    for filter in ["id > $minimum", "id > " + digits] {
      for ceiling in [8, 9, 24, 25] {
        let (registry, requirement, prepared) = native_candidate_fixture(
          ceiling~,
          filter~,
          supplied~,
        )
        let registration = @connector.capability_registration_at(registry, 0).unwrap()
        let broad = @duckdb_query.duckdb_broad_candidate(
          registration,
          prepared,
          [{ work_slots: [0, 1, 2, 3, 4, 5, 6, 7], milliseconds: Some(20L), }],
          quantities,
          100,
        ).unwrap()
        let native = @duckdb_query.duckdb_native_candidate(
          registration,
          prepared,
          [{ work_slots: [0, 1, 2, 3, 4, 5, 6], milliseconds: Some(10L), }],
          quantities,
          100,
        )
        let candidates = [@planning.prepared_acquisition_candidate(broad)]
        let needs_broad = ceiling < 25
        if needs_broad {
          assert_true(native is Err(Unsupported(RootGuard(UnsupportedCeiling))))
        } else {
          candidates.push(
            @planning.prepared_acquisition_candidate(native.unwrap()),
          )
        }
        guard @planning.choose_acquisition_candidate(
            registry,
            requirement,
            candidates,
            None,
            100,
          ).unwrap()
          is Proposed(choice) else {
          abort("expected an eligible acquisition candidate")
        }
        assert_eq(
          @planning.acquisition_choice_payload(choice, broad) is Some(_),
          needs_broad,
        )
      }
    }
  }
}

///|
test "selected native attempt measures exact receipts only after settlement and cancellation is terminal" {
  let attempt = native_selected_attempt()
  native_attempt_receive_fixture(attempt)
  @duckdb_query.settle_duckdb_native_transport(attempt).unwrap()
  let measured = @duckdb_query.measure_duckdb_native_attempt(
    attempt,
    native_attempt_wire(),
    5,
    47,
  ).unwrap()
  assert_true(
    @duckdb_query.duckdb_native_measurement_matches(measured, attempt),
  )
  let (_, output_bytes, output_nodes, output_rows) = @duckdb_query.duckdb_native_measured_receipt(
    measured,
  )
  assert_eq((output_bytes, output_nodes, output_rows), (19, 5, 2))
  assert_false(
    @duckdb_query.duckdb_native_measurement_matches(
      measured,
      native_selected_attempt(),
    ),
  )
  @duckdb_query.abort_duckdb_native_attempt(attempt)
  assert_false(
    @duckdb_query.duckdb_native_measurement_matches(measured, attempt),
  )
  assert_true(
    @duckdb_query.settle_duckdb_native_transport(attempt) is Err(InvalidState),
  )
  for received in [false, true] {
    let early = native_selected_attempt()
    if received {
      native_attempt_receive_fixture(early)
    }
    assert_true(
      @duckdb_query.measure_duckdb_native_attempt(
        early,
        native_attempt_wire(),
        5,
        47,
      )
      is Err(InvalidState),
    )
    assert_true(
      @duckdb_query.settle_duckdb_native_transport(early) is Err(InvalidState),
    )
  }
}

///|
test "native attempt measurement exhaustion cannot be retried as a successful attempt" {
  for
    (nodes, bytes, received_rows, received_bytes) in [
      (4, 19, 2, 19),
      (5, 18, 2, 19),
      (5, 19, 1, 19),
      (5, 19, 2, 18),
    ] {
    let attempt = native_selected_attempt()
    native_attempt_receive_fixture(attempt)
    @duckdb_query.settle_duckdb_native_transport(attempt).unwrap()
    let wire = { ..native_attempt_wire(), max_nodes: nodes, max_bytes: bytes, }
    assert_true(
      @duckdb_query.measure_duckdb_native_attempt(
        attempt, wire, received_rows, received_bytes,
      )
      is Err(Receipts(_)),
    )
    assert_true(
      @duckdb_query.measure_duckdb_native_attempt(
        attempt,
        native_attempt_wire(),
        5,
        47,
      )
      is Err(InvalidState),
    )
  }
}
