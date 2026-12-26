///|
test "range and clear native constructor quote composes onto original Source without issuing a declaration" {
  let original = @execution.execution_capacity(11L, 13L).unwrap()
  let native = @sheets_host.sheets_range_declaration_construction_capacity(
    100, 1, 90, 6, 2000,
  ).unwrap()
  assert_true(@execution.execution_capacity_execution_bytes(native) > 0L)
  let combined = @client_host.compose_installed_source_construction_capacity(
    original,
    [native],
  ).unwrap()
  let peak = @execution.execution_capacity_execution_bytes(native)
  assert_eq(@execution.execution_capacity_retained_bytes(combined), 11L + peak)
  assert_eq(@execution.execution_capacity_execution_bytes(combined), 13L + peak)
  assert_true(
    @sheets_host.sheets_range_declaration_construction_capacity(
      100, 0, 90, 6, 2000,
    )
    is None,
  )
  assert_true(
    @sheets_host.sheets_range_declaration_construction_capacity(
      100, 1, 90, 6, 0,
    )
    is None,
  )
}

///|
test "range Source Reference constructor keeps a distinct Source lifetime from its Reader alternatives" {
  let source = @sheets_host.sheets_range_reference_construction_capacity(32, 4).unwrap()
  assert_true(@execution.execution_capacity_execution_bytes(source) > 0L)
  let grid = @sheets_host.sheets_grid_read_construction_capacity(
    100, 1, 0, 0, 1, 0, 1,
  ).unwrap()
  let reader = @sheets_host.sheets_range_read_construction_capacity(
    100, 1, 0, 0, 1, 0, 1, 200000, 32,
  ).unwrap()
  assert_true(
    @execution.execution_capacity_execution_bytes(reader) >=
    @execution.execution_capacity_execution_bytes(grid),
  )
  assert_true(
    @execution.execution_capacity_retained_bytes(reader) >=
    @execution.execution_capacity_retained_bytes(grid),
  )
  let original = @execution.execution_capacity(11L, 13L).unwrap()
  let joined = @client_host.compose_installed_source_construction_capacity(
    original,
    [source],
  ).unwrap()
  assert_eq(
    @execution.execution_capacity_retained_bytes(joined),
    11L + @execution.execution_capacity_execution_bytes(source),
  )
  assert_true(
    @sheets_host.sheets_range_reference_construction_capacity(0, 4) is None,
  )
  assert_true(
    @sheets_host.sheets_range_read_construction_capacity(
      100, 1, 0, 0, 1, 0, 1, 0, 32,
    )
    is None,
  )
}

///|
test "range and clear driver profiles retain original binding constructor and independent capture peaks" {
  let configuration = "{\"origin\":\"https://sheets.example.test\",\"spreadsheetId\":\"book\",\"range\":{\"sheetId\":7,\"startRow\":2,\"endRow\":4,\"startColumn\":1,\"endColumn\":3},\"columns\":[{\"name\":\"text\",\"type\":\"string\",\"nullable\":false},{\"name\":\"flag\",\"type\":\"boolean\",\"nullable\":true}]}"
  let cid = "sha256:" + "b".repeat(64)
  let limits : @catalog.Limits = {
    max_bytes: 300000,
    max_nodes: 200000,
    max_depth: 32,
    max_cells: 6400,
  }
  let target = @catalog.range_reference(
      "https://sheets.example.test",
      "book",
      { sheet_id: 7, start_row: 2, end_row: 4, start_column: 1, end_column: 3, },
      "sha256:" + "a".repeat(64),
      cid,
      limits,
    )
    .unwrap()
    .stringify()
  let binding = @catalog.admit_range_binding(
    configuration, "sha256:e3b7d39898d2037cffd055b1c51f24c66e616d2bb8ae3d4a34529515c26196ab",
    cid, target, limits,
  ).unwrap()
  let clear = @catalog.admit_clear_range_binding(
    configuration, "sha256:e3b7d39898d2037cffd055b1c51f24c66e616d2bb8ae3d4a34529515c26196ab",
    cid, target, limits,
  ).unwrap()
  let profiles = [
    @sheets_host.sheets_range_construction_profile(
      binding, 100000, 10000, 16, 1000000, 200000, 32,
    ).unwrap(),
    @sheets_host.sheets_clear_construction_profile(
      clear, 100000, 10000, 16, 1000000, 200000, 32,
    ).unwrap(),
  ]
  let captures = [
    @sheets_host.sheets_range_capture_construction_profile(
      binding, 1000000, 100000, 64, 100000, 10000, 16, 2000000, 200000, 32,
    ).unwrap(),
    @sheets_host.sheets_clear_capture_construction_profile(
      clear, 1000000, 100000, 64, 100000, 10000, 16, 2000000, 200000, 32,
    ).unwrap(),
  ]
  for index in 0..<2 {
    assert_eq(profiles[index].length(), 2)
    assert_eq(captures[index].length(), 3)
    assert_true(profiles[index][0].1 is None)
    assert_true(profiles[index][0].2 is Some(_))
    // This native output is the original closed request facts, not an
    // arbitrary forest at the unrelated incoming parser's node ceiling.
    assert_true(profiles[index][0].2.unwrap().max_nodes < limits.max_nodes)
    assert_true(
      @execution.execution_capacity_execution_bytes(profiles[index][0].0) > 0L,
    )
    assert_true(
      @execution.execution_capacity_execution_bytes(captures[index][0]) > 0L,
    )
    // The actual Core composer adds Host projection once to the fresh row.
    // Direct recovery retains that SAME constructor's returned material and
    // outer/inner slots. The conditional fixed-phase proof may cover its
    // private workspace. Clear additionally retains its whole marker envelope.
    let complete = @client_host.installed_standard_create_constructor_capacities(
        Some(profiles[index]),
      ).unwrap()[0]
    assert_true(
      @execution.execution_capacity_execution_bytes(captures[index][1]) <=
      @execution.execution_capacity_execution_bytes(complete) +
      96L +
      (if index == 1 {
        @execution.execution_capacity_execution_bytes(
          @sheets_host.sheets_clear_recovery_marker_capacity(limits.max_depth).unwrap(),
        )
      } else {
        0L
      }),
    )
    assert_true(
      @execution.execution_capacity_retained_bytes(captures[index][1]) >=
      @execution.execution_capacity_retained_bytes(complete) +
      96L +
      (if index == 1 {
        @execution.execution_capacity_execution_bytes(
          @sheets_host.sheets_clear_recovery_marker_capacity(limits.max_depth).unwrap(),
        )
      } else {
        0L
      }),
    )
  }
  // Validate actual native emitted bytes, including escaped/Unicode cells,
  // with the SAME output geometry supplied to the real Core Host composer.
  let value : Json = {
    "rows": [
      { "text": "é\n\"", "flag": true },
      { "text": "😀", "flag": false },
    ],
  }
  let rejected : Json = {
    "rows": [
      { "text": "original", "flag": true },
      { "text": "original", "flag": Json::null() },
    ],
  }
  assert_true(
    @catalog.prepare_range_request(binding, rejected.stringify(), target)
    is Err(_),
  )
  let request = @catalog.prepare_range_request(
    binding,
    value.stringify(),
    target,
  ).unwrap()
  let clear_request = @catalog.prepare_clear_range_request(
    clear, "{}", target, "00000000-0000-4000-8000-000000000000",
  ).unwrap()
  let wires = [
    @catalog.range_request_json(binding, request).unwrap(),
    @catalog.clear_range_request_json(clear, clear_request).unwrap(),
  ]
  for index, wire in wires {
    assert_true(
      @source.parse_json_bytes_preserving(
        @utf8.encode(wire),
        profiles[index][0].2.unwrap(),
      )
      is Ok(_),
    )
  }
  assert_true(
    @sheets_host.sheets_range_construction_profile(
      binding, 0, 10000, 16, 1000000, 200000, 32,
    )
    is None,
  )
  assert_true(
    @sheets_host.sheets_clear_capture_construction_profile(
      clear, 0, 100000, 64, 100000, 10000, 16, 2000000, 200000, 32,
    )
    is None,
  )
  assert_true(
    @sheets_host.sheets_range_installation_construction_capacity(
      configuration.length(),
      2,
      27,
      4,
    )
    is Some(_),
  )
  assert_true(
    @sheets_host.sheets_range_installation_construction_capacity(
      configuration.length(),
      0,
      27,
      4,
    )
    is None,
  )
}

///|
test "two original Command declarations fit their unchanged observed Source quota without normalizing output as input" {
  let columns : Array[Json] = [
    { "name": "text", "type": "string", "nullable": false },
    { "name": "number", "type": "number", "nullable": true },
    { "name": "flag", "type": "boolean", "nullable": true },
  ]
  let range : Json = {
    "sheetId": 7,
    "startRow": 2,
    "endRow": 4,
    "startColumn": 0,
    "endColumn": 3,
  }
  let native = @sheets_host.sheets_range_declaration_construction_capacity(
    @utf8.encode(Json(columns).stringify()).length(),
    3,
    @utf8.encode(range.stringify()).length(),
    10,
    15870,
  ).unwrap()
  // Scalar quantity-only observation at the genuine 5bee before-call seam:
  // the original Source and Effect each retain their own Command constructor;
  // the common representation prefix and other original provider quantities
  // remain co-live. These counts issue no declaration, permission or ACK.
  let original = @execution.execution_capacity(
    134291688L + 668286L + 36792546L,
    134291688L + 668286L + 36792546L,
  ).unwrap()
  let quote = @client_host.compose_installed_source_construction_capacity(
    original,
    [native, native],
  ).unwrap()
  let quota = 536870912L
  assert_true(
    @execution.execution_capacity_retained_bytes(quote) <= quota,
    msg=@execution.execution_capacity_retained_bytes(quote).to_string(),
  )
  let ledger = @resources.create_ledger({
    planning_work: 0,
    attempts: 0,
    holdings: 0,
    transfer_bytes: 0L,
    retained_bytes: quota,
    execution_bytes: quota,
  }).unwrap()
  let reservation = @resources.reserve_capacity(
    ledger,
    @execution.execution_capacity_retained_bytes(quote),
    @execution.execution_capacity_execution_bytes(quote),
  ).unwrap()
  @resources.settle_capacity(ledger, reservation).unwrap()
}

///|
test "closed Command output retains its Host forests separately from native temporary work" {
  let quantity = @sheets_host.sheets_range_declaration_construction_capacity(
    147, 3, 79, 10, 15870,
  ).unwrap()
  let retained = @execution.execution_capacity_retained_bytes(quantity)
  let peak = @execution.execution_capacity_execution_bytes(quantity)
  assert_true(retained > 0L)
  assert_true(retained < peak)
  let selected = @client_host.retained_installed_source_construction_capacity(
    quantity,
  )
  assert_eq(@execution.execution_capacity_retained_bytes(selected), retained)
  assert_eq(@execution.execution_capacity_execution_bytes(selected), retained)
  let before = @client_host.compose_installed_source_construction_capacity(
    @execution.execution_capacity(11L, 13L).unwrap(),
    [quantity],
  ).unwrap()
  let after = @client_host.compose_installed_source_construction_capacity(
    @execution.execution_capacity(11L, 13L).unwrap(),
    [selected],
  ).unwrap()
  assert_eq(@execution.execution_capacity_retained_bytes(before), 11L + peak)
  assert_eq(@execution.execution_capacity_retained_bytes(after), 11L + retained)
}

///|
test "two original range request constructors do not reserve a nonexistent payload normalization" {
  // SAME existing installer body limits and original range schema. The two
  // native request occurrences alone must fit the unchanged Local ceiling;
  // this necessary condition is not full Plan or HTTP/Store admission.
  let metadata : @catalog.RangeConstructionMetadata = {
    columns: 3,
    rows: 2,
    name_units: 14L,
    schema_bytes: 147L,
    identity_units: 142L,
    origin_units: 32,
    spreadsheet_units: 4,
    target_units: 500,
    range: {
      sheet_id: 7,
      start_row: 2,
      end_row: 4,
      start_column: 0,
      end_column: 3,
    },
    limits: {
      max_bytes: 300000,
      max_nodes: 200000,
      max_depth: 32,
      max_cells: 6400,
    },
  }
  for clear in [false, true] {
    let original = @sheets_host.sheets_range_request_capacity(
      metadata, 100000, 10000, 16, clear,
    ).unwrap()
    let pair = @execution.add_execution_capacity(original, original).unwrap()
    let admitted = @client_host.client_local_preparation_initial_limits(
      @client_host.client_local_resource_policy(),
    ).unwrap()
    assert_true(
      @execution.execution_capacity_retained_bytes(pair) <=
      admitted.retained_bytes,
    )
    assert_true(
      @execution.execution_capacity_execution_bytes(pair) <=
      admitted.execution_bytes,
    )
  }
}

///|
test "range recovery does not normalize the whole encoded Preview forest" {
  let metadata : @catalog.RangeConstructionMetadata = {
    columns: 3,
    rows: 2,
    name_units: 14L,
    schema_bytes: 147L,
    identity_units: 142L,
    origin_units: 32,
    spreadsheet_units: 4,
    target_units: 500,
    range: {
      sheet_id: 7,
      start_row: 2,
      end_row: 4,
      start_column: 0,
      end_column: 3,
    },
    limits: {
      max_bytes: 100000,
      max_nodes: 200000,
      max_depth: 32,
      max_cells: 6400,
    },
  }
  let capture = @sheets_host.sheets_range_capture_profile(
      metadata, 1000000, 100000, 64, 100000, 10000, 16, 100000, 200000, 32, false,
    ).unwrap()[0]
  // The whole encoded forest includes payload and JSON String escaping.
  // The original recovery entry is bounded before configuration NFC; only
  // that material enters normalization. Keep every other forest inventory.
  let forest = @canonical.nfc_lf_construction_extent(7004171).unwrap()
  let unrelated = @execution.preparation_retained_capacity([
    {
      record_headers: forest.record_headers,
      reference_slots: forest.reference_slots,
      scalar_words: forest.scalar_words,
      owned_utf16_units: forest.owned_utf16_units,
      owned_wire_bytes: 0L,
    },
  ]).unwrap()
  assert_true(
    @execution.execution_capacity_retained_bytes(capture) <
    @execution.execution_capacity_retained_bytes(unrelated),
    msg=@execution.execution_capacity_retained_bytes(capture).to_string(),
  )
}

///|
fn recovery_guard_test_metadata(
  bytes : Int32,
) -> @catalog.RangeConstructionMetadata {
  {
    columns: 3,
    rows: 2,
    name_units: 14L,
    schema_bytes: 147L,
    identity_units: 142L,
    origin_units: 32,
    spreadsheet_units: 4,
    target_units: 500,
    range: {
      sheet_id: 7,
      start_row: 2,
      end_row: 4,
      start_column: 0,
      end_column: 3,
    },
    limits: {
      max_bytes: bytes,
      max_nodes: 200000,
      max_depth: 32,
      max_cells: 6400,
    },
  }
}

///|
fn recovery_guard_test_nfc(bytes : Int32) -> @execution.ExecutionCapacity {
  let original = @canonical.nfc_lf_construction_extent(bytes).unwrap()
  @execution.preparation_retained_capacity([
    {
      record_headers: original.record_headers,
      reference_slots: original.reference_slots,
      scalar_words: original.scalar_words,
      owned_utf16_units: original.owned_utf16_units,
      owned_wire_bytes: 0L,
    },
  ]).unwrap()
}

///|
test "range recovery retains the independent saved-entry normalization floor" {
  assert_eq(
    @sheets_host.sheets_range_capture_normalization_inputs(
      100000, 2000000, false,
    ),
    (100000, 100000),
  )
  assert_eq(
    @sheets_host.sheets_range_capture_normalization_inputs(
      50000, 2000000, false,
    ),
    (50000, 100000),
  )
}

///|
test "range recovery keeps the larger original binding normalization guard" {
  assert_eq(
    @sheets_host.sheets_range_capture_normalization_inputs(
      300000, 2000000, false,
    ),
    (300000, 100000),
  )
}

///|
test "clear recovery keeps its distinct original normalization envelope" {
  // The unchanged canonical(expected) guard precedes content NFC. Unlike
  // range's saved100000 guard, it uses the actual incoming recovery limits.
  assert_eq(
    @sheets_host.sheets_range_capture_normalization_inputs(
      100000, 2000000, true,
    ),
    (100000, 2000000),
  )
}

///|
test "range native input decoders do not retain impossible container populations" {
  // Necessary lower slice of the actual range fixed quote: binding300000,
  // at least100000 nodes and depth32. No policy ceiling is changed here.
  let one = @execution.preparation_json_input_units(
    300000,
    100000,
    32,
    SourceLiteral,
  ).unwrap()
  let normalized = recovery_guard_test_nfc(300000)
  let inputs = @execution.preparation_retained_capacity([one, one]).unwrap()
  let slice = @execution.add_execution_capacity(inputs, normalized).unwrap()
  let original = @client_host.client_local_preparation_initial_limits(
    @client_host.client_local_resource_policy(),
  ).unwrap()
  assert_true(
    @execution.execution_capacity_retained_bytes(slice) <=
    original.retained_bytes,
    msg=@execution.execution_capacity_retained_bytes(slice).to_string(),
  )
}

///|
test "range capture quotes the actual incoming recovery limits independently from outgoing binding" {
  let metadata = recovery_guard_test_metadata(300000)
  let narrow = @sheets_host.sheets_range_capture_profile(
      metadata, 1000000, 100000, 64, 100000, 10000, 16, 100000, 100000, 32, false,
    ).unwrap()[0]
  let actual = @sheets_host.sheets_range_capture_profile(
      metadata, 1000000, 100000, 64, 100000, 10000, 16, 2000000, 200000, 32, false,
    ).unwrap()[0]
  // Returned material is independent of the incoming decoder bound. The
  // constructor peak is a maximum of phases, not the previous sum of both
  // complete parser workspaces, so an additive delta is no longer its oracle.
  assert_eq(
    @execution.execution_capacity_retained_bytes(actual),
    @execution.execution_capacity_retained_bytes(narrow),
  )
  assert_true(
    @execution.execution_capacity_execution_bytes(actual) >
    @execution.execution_capacity_execution_bytes(narrow),
  )
  for
    (bytes, nodes, depth) in [
      (0, 200000, 32),
      (2000000, 0, 32),
      (2000000, 200000, 0),
    ] {
    assert_true(
      @sheets_host.sheets_range_capture_profile(
        metadata, 1000000, 100000, 64, 100000, 10000, 16, bytes, nodes, depth, false,
      )
      is None,
    )
  }
}

///|
test "range acknowledgement does not construct a target metadata map for every response node" {
  let actual = @sheets_host.sheets_range_response_capacity(2000000, 200000, 32).unwrap()
  let input = @execution.preparation_json_input_units(
    2000000,
    200000,
    32,
    PreservingAdmission,
  ).unwrap()
  let target = @sheets_host.sheets_target_projection_construction(200000, 32).unwrap()
  let writer = @execution.preparation_json_writer_units(64, 3, 1).unwrap()
  let distinct_target = @execution.preparation_retained_capacity([
    input, target, writer,
  ]).unwrap()
  assert_true(
    @execution.execution_capacity_execution_bytes(actual) <
    @execution.execution_capacity_execution_bytes(distinct_target),
  )
  assert_true(
    @execution.execution_capacity_retained_bytes(actual) <
    @execution.execution_capacity_execution_bytes(actual),
  )
}

///|
test "range capture keeps sequential parser and writer peaks out of its returned holding" {
  let actual = @sheets_host.sheets_range_capture_profile(
      recovery_guard_test_metadata(300000),
      1000000,
      100000,
      64,
      100000,
      10000,
      16,
      2000000,
      200000,
      32,
      false,
    ).unwrap()[0]
  let retained = @execution.execution_capacity_retained_bytes(actual)
  let execution = @execution.execution_capacity_execution_bytes(actual)
  println("RANGE_CAPTURE retained=\{retained} execution=\{execution}")
  assert_true(retained < execution)
  let original = @client_host.client_local_preparation_initial_limits(
    @client_host.client_local_resource_policy(),
  ).unwrap()
  // A necessary native member slice, not the complete Compute/HTTP/Store Plan.
  assert_true(execution <= original.execution_bytes, msg=execution.to_string())
}

///|
test "clear capture normalization follows closed original metadata rather than unrelated incoming values" {
  let selected = @sheets_host.sheets_range_capture_profile(
      recovery_guard_test_metadata(300000),
      1000000,
      100000,
      64,
      100000,
      10000,
      16,
      2000000,
      200000,
      32,
      true,
    ).unwrap()[0]
  let original = @client_host.client_local_preparation_initial_limits(
    @client_host.client_local_resource_policy(),
  ).unwrap()
  let execution = @execution.execution_capacity_execution_bytes(selected)
  println("CLEAR_CAPTURE_BASE execution=\{execution}")
  // Necessary native member slice; no full Plan/ordinary acceptance implied.
  assert_true(execution <= original.execution_bytes, msg=execution.to_string())
}

///|
test "range request retains its nominal request and Host facts without keeping parser and writer scratch" {
  let metadata = recovery_guard_test_metadata(300000)
  for clear in [false, true] {
    let original = @sheets_host.sheets_range_request_capacity(
      metadata, 100000, 10000, 16, clear,
    ).unwrap()
    let retained = @execution.execution_capacity_retained_bytes(original)
    let execution = @execution.execution_capacity_execution_bytes(original)
    println(
      "REQUEST_RETURNED clear=\{clear} retained=\{retained} execution=\{execution}",
    )
    assert_true(retained > 0L)
    assert_true(retained < execution)
  }
}

///|
test "range returned holding follows the original closed rectangle while arbitrary failed input still grows the peak" {
  let metadata = recovery_guard_test_metadata(300000)
  for clear in [false, true] {
    let narrow = @sheets_host.sheets_range_request_capacity(
      metadata, 100000, 10000, 16, clear,
    ).unwrap()
    let wide = @sheets_host.sheets_range_request_capacity(
      metadata, 100000, 20000, 16, clear,
    ).unwrap()
    assert_eq(
      @execution.execution_capacity_retained_bytes(wide),
      @execution.execution_capacity_retained_bytes(narrow),
    )
    assert_true(
      @execution.execution_capacity_execution_bytes(wide) >
      @execution.execution_capacity_execution_bytes(narrow),
    )
    let text = @sheets_host.sheets_range_request_capacity(
      metadata, 200000, 10000, 16, clear,
    ).unwrap()
    if clear {
      // Only the empty value is admitted; arbitrary text grows failed-input
      // construction, not successful clear output or its retained request.
      assert_eq(
        @execution.execution_capacity_retained_bytes(text),
        @execution.execution_capacity_retained_bytes(narrow),
      )
    } else {
      // Wire outputs already meet the unchanged outgoing byte ceiling. The
      // original native value is now retained too: successful scalar text can
      // grow within that ceiling, although its closed node inventory cannot.
      assert_true(
        @execution.execution_capacity_retained_bytes(text) >
        @execution.execution_capacity_retained_bytes(narrow),
      )
      let short = @sheets_host.sheets_range_request_capacity(
        metadata, 1000, 10000, 16, false,
      ).unwrap()
      let longer = @sheets_host.sheets_range_request_capacity(
        metadata, 2000, 10000, 16, false,
      ).unwrap()
      assert_true(
        @execution.execution_capacity_retained_bytes(longer) >
        @execution.execution_capacity_retained_bytes(short),
      )
    }
    assert_true(
      @execution.execution_capacity_execution_bytes(text) >
      @execution.execution_capacity_execution_bytes(narrow),
    )
  }
}

///|
test "range Source reader keeps native metadata scratch out of its returned material" {
  let narrow = @sheets_host.sheets_range_read_construction_capacity(
    147, 3, 7, 2, 4, 0, 3, 1000, 32,
  ).unwrap()
  let wide = @sheets_host.sheets_range_read_construction_capacity(
    147, 3, 7, 2, 4, 0, 3, 200000, 32,
  ).unwrap()
  let retained = @execution.execution_capacity_retained_bytes(wide)
  let execution = @execution.execution_capacity_execution_bytes(wide)
  println("READER_NATIVE retained=\{retained} execution=\{execution}")
  assert_true(retained < execution)
  assert_eq(retained, @execution.execution_capacity_retained_bytes(narrow))
  assert_true(execution > @execution.execution_capacity_execution_bytes(narrow))
}

///|
test "range retained metadata bounds only its original expected tree before NFC" {
  let metadata = recovery_guard_test_metadata(300000)
  let range = @sheets_host.sheets_range_capture_profile(
      metadata, 1000000, 100000, 64, 100000, 10000, 16, 2000000, 200000, 32, false,
    ).unwrap()[0]
  let clear = @sheets_host.sheets_range_capture_profile(
      metadata, 1000000, 100000, 64, 100000, 10000, 16, 2000000, 200000, 32, true,
    ).unwrap()[0]
  let required = @execution.execution_capacity_execution_bytes(range)
  let wider = @execution.execution_capacity_execution_bytes(clear)
  println("ORIGINAL_RANGE_METADATA range=\{required} clear=\{wider}")
  // Clear retains the additionally supplied marker tree; range retains none.
  // Both normalize only the same original binding metadata after equality.
  assert_true(required <= wider)
}

///|
test "clear recovery fixed metadata does not reserve maximum range cells as request markers" {
  let wide = recovery_guard_test_metadata(300000)
  let tight = { ..wide, limits: { ..wide.limits, max_cells: 6, }, }
  let fixed_wide = @sheets_host.sheets_range_capture_profile(
      wide, 1000000, 100000, 64, 100000, 10000, 16, 2000000, 200000, 32, true,
    ).unwrap()[0]
  let fixed_tight = @sheets_host.sheets_range_capture_profile(
      tight, 1000000, 100000, 64, 100000, 10000, 16, 2000000, 200000, 32, true,
    ).unwrap()[0]
  // Both bindings admit the same two-by-three rectangle. Marker count is
  // selected by the SAME checked request rows, not this range-cell ceiling.
  assert_eq(
    @execution.execution_capacity_retained_bytes(fixed_wide),
    @execution.execution_capacity_retained_bytes(fixed_tight),
  )
  assert_eq(
    @execution.execution_capacity_execution_bytes(fixed_wide),
    @execution.execution_capacity_execution_bytes(fixed_tight),
  )
}

// Genuine722877b5 fixed prefix and original row fold, without the later
// checked per-row marker envelope. This isolates marker history from older
// parser overquotation; the original displaced fixture remains in Git.

///|
fn previous_clear_capture_profile(
  metadata : @catalog.RangeConstructionMetadata,
  capture_bytes : Int32,
  capture_nodes : Int32,
  capture_depth : Int32,
  input_bytes : Int32,
  input_nodes : Int32,
  input_depth : Int32,
  recovery_bytes : Int32,
  recovery_nodes : Int32,
  recovery_depth : Int32,
  clear : Bool,
) -> Array[@execution.ExecutionCapacity]? {
  if capture_bytes < 1 ||
    capture_nodes < 1 ||
    capture_depth < 1 ||
    recovery_bytes < 1 ||
    recovery_nodes < 1 ||
    recovery_depth < 1 {
    return None
  }
  // Saved recovery serializes complete original Preview/description input,
  // with an additional JSON String layer around native recovery wires. It
  // remains constructor material, separate from C's plaintext/Store custody.
  let wire = 7L * capture_bytes.to_int64() +
    metadata.schema_bytes +
    6L * metadata.target_units.to_int64() +
    1024L
  let nodes = capture_nodes.to_int64() + 4L * metadata.columns.to_int64() + 32L
  if wire > 2147483647L || nodes > 2147483647L {
    return None
  }
  // These are the SAME explicit limits supplied to recover_*_range_requests.
  // The binding's byte limit belongs to outgoing request construction; it
  // does not cap the independent incoming effects/recovery forests.
  let b = Int32::min(wire.to_int(), recovery_bytes)
  let n = Int32::min(nodes.to_int(), recovery_nodes)
  let binding_bytes = Int32::min(wire.to_int(), metadata.limits.max_bytes)
  let (_, entry_bytes) = @sheets_host.sheets_range_capture_normalization_inputs(
    binding_bytes, b, clear,
  )
  guard @sheets_host.sheets_range_recovery_metadata_text_units(metadata)
    is Some(metadata_text_units) else {
    return None
  }
  let fresh_normalization_bytes = Int64::min(
    binding_bytes.to_int64(),
    metadata_text_units,
  ).to_int()
  let cold_normalization_bytes = Int64::min(
    entry_bytes.to_int64(),
    metadata_text_units,
  ).to_int()
  let entry_nodes = Int32::min(n, entry_bytes)
  // Fresh metadata has no Preview values: columns, fixed coordinates, the
  // immutable target and (clear only) the already bounded marker vector.
  // A target JSON node consumes at least one original encoded byte. Its
  // UTF8 input is <=3*the retained original UTF16 units. No new input cap.
  let metadata_nodes = 4L * metadata.columns.to_int64() +
    3L * metadata.target_units.to_int64() +
    64L
  if metadata_nodes > 2147483643L {
    return None
  }
  let metadata_nodes = metadata_nodes.to_int()
  let zero : @execution.PreparationRepresentationUnits = {
    record_headers: 0L,
    reference_slots: 0L,
    scalar_words: 0L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
  guard @execution.preparation_json_input_units(
      b,
      n,
      recovery_depth,
      SourceLiteral,
    )
    is Some(input) &&
    @execution.preparation_native_json_units(b, n, GrowingJson)
    is Some(native_build) &&
    @execution.preparation_native_json_units(b, n, RetainedJson) is Some(native) &&
    @execution.preparation_json_input_units(
      b,
      n,
      recovery_depth,
      NativeParseText,
    )
    is Some(native_text) &&
    (if clear {
      @execution.preparation_json_input_units(
        entry_bytes,
        entry_nodes,
        recovery_depth,
        SourceLiteral,
      )
    } else {
      Some(zero)
    })
    is Some(entry_input) &&
    (if clear {
      @execution.preparation_native_json_units(
        entry_bytes,
        entry_nodes,
        GrowingJson,
      )
    } else {
      Some(zero)
    })
    is Some(entry_build) &&
    (if clear {
      @execution.preparation_native_json_units(
        entry_bytes,
        entry_nodes,
        RetainedJson,
      )
    } else {
      Some(zero)
    })
    is Some(entry) &&
    (if clear {
      @execution.preparation_json_input_units(
        entry_bytes,
        entry_nodes,
        recovery_depth,
        NativeParseText,
      )
    } else {
      Some(zero)
    })
    is Some(entry_text) &&
    @execution.preparation_json_writer_units(
      recovery_bytes,
      metadata_nodes + 4,
      recovery_depth,
    )
    is Some(writer) &&
    @execution.preparation_normalization_units(cold_normalization_bytes)
    is Some((normalization, normalized_text_units)) &&
    @execution.preparation_json_input_units(
      binding_bytes,
      metadata_nodes,
      metadata.limits.max_depth,
      SourceLiteral,
    )
    is Some(metadata_input) &&
    @execution.preparation_native_json_units(
      binding_bytes,
      metadata_nodes,
      GrowingJson,
    )
    is Some(metadata_native) &&
    @execution.preparation_canonical_json_units(
      metadata_nodes,
      metadata.limits.max_depth,
    )
    is Some(metadata_canonical) &&
    @execution.preparation_json_writer_units(
      binding_bytes,
      metadata_nodes + 4,
      metadata.limits.max_depth,
    )
    is Some(metadata_writer) &&
    @execution.preparation_normalization_units(fresh_normalization_bytes)
    is Some((metadata_normalization, metadata_text_units)) &&
    @shape.collection_construction_extent({
      // Entry object/Strings and return holder; Native+Host outer/inner
      // request arrays and currents survive only through actual retirement.
      records: 5L,
      record_references: 5L,
      record_words: 0L,
      reference_arrays: 5L,
      reference_items: 5L,
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: 0L,
      map_entries: 0L,
    })
    is Some(output) &&
    @execution.compose_preparation_representation([
      @execution.preparation_collection_units(output),
      { ..zero, owned_utf16_units: binding_bytes.to_int64() + 128L, },
    ])
    is Some(retained) else {
    return None
  }
  // JSON.stringify's two original input Strings/encodings are caller-owned
  // construction, including the pre-byte-refusal path. They are not retained
  // Native output. Keep the original complete escaped-wire bound here.
  let inputs = {
    ..zero,
    record_headers: 6L,
    owned_utf16_units: 2L * wire,
    owned_wire_bytes: 2L * wire,
  }
  // Both paths normalize only reconstructed original-binding metadata after
  // canonical equality. Clear alone parses the supplied marker document first;
  // range compares its entire wire directly without another supplied tree.
  let normalized = { ..metadata_native, owned_utf16_units: 0L, }
  let metadata_normalized = { ..metadata_native, owned_utf16_units: 0L, }
  // The first range_parse has returned before the second starts. The
  // completed first native tree survives; the second Source check and native
  // constructor are sequential. Both input Strings/encodings and every
  // complete failed-prefix constructor keep their original bounds.
  guard @execution.compose_preparation_representation([inputs, input, native])
    is Some(parse_peak) &&
    @execution.compose_preparation_representation([
      inputs, native, native_build, native_text,
    ])
    is Some(native_parse_peak) &&
    @execution.compose_preparation_representation([
      inputs, native, native, entry_input,
    ])
    is Some(entry_peak) &&
    @execution.compose_preparation_representation([
      inputs, native, native, entry_build, entry_text,
    ])
    is Some(entry_native_peak) &&
    @execution.compose_preparation_representation([
      inputs, native, native, entry, metadata_native, normalized, normalization,
    ])
    is Some(normalize_peak) &&
    @execution.compose_preparation_representation([
      inputs,
      native,
      native,
      entry,
      metadata_native,
      normalized,
      metadata_canonical,
      writer,
      { ..zero, owned_utf16_units: normalized_text_units, },
    ])
    is Some(canonical_peak) &&
    @execution.compose_preparation_representation([
      inputs, native, native, entry, metadata_input, metadata_native,
    ])
    is Some(expected_peak) &&
    @execution.compose_preparation_representation([
      inputs, metadata_input, metadata_native,
    ])
    is Some(metadata_parse_peak) &&
    @execution.compose_preparation_representation([
      inputs, metadata_native, metadata_normalized, metadata_normalization,
    ])
    is Some(metadata_normalize_peak) &&
    @execution.compose_preparation_representation([
      inputs,
      metadata_native,
      metadata_normalized,
      metadata_canonical,
      metadata_writer,
      { ..zero, owned_utf16_units: metadata_text_units, },
    ])
    is Some(metadata_canonical_peak) &&
    @execution.preparation_phase_capacity(retained, [
      [parse_peak],
      [native_parse_peak],
      [entry_peak],
      [entry_native_peak],
      [normalize_peak],
      [canonical_peak],
      [expected_peak],
      [metadata_parse_peak],
      [metadata_normalize_peak],
      [metadata_canonical_peak],
    ])
    is Some(fixed) &&
    @sheets_host.sheets_range_request_capacity(
      metadata, input_bytes, input_nodes, input_depth, clear,
    )
    is Some(row) &&
    @shape.collection_construction_extent({
      records: 0L,
      record_references: 0L,
      record_words: 0L,
      reference_arrays: 0L,
      reference_items: 4L,
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: 0L,
      map_entries: 0L,
    })
    is Some(row_slots) &&
    @execution.preparation_retained_capacity([
      @execution.preparation_collection_units(row_slots),
    ])
    is Some(row_slots) &&
    @execution.add_execution_capacity(row, row_slots) is Some(row) else {
    return None
  }
  // recover_range_requests finishes its input parses and metadata checks
  // before its synchronous per-change prepare_range_request calls. The two
  // complete native input forests and even the full metadata canonical/writer
  // envelope remain co-counted by canonical_peak here. Every returned row
  // stays charged by row.R; only the current request's private constructor
  // scratch is additional to that fixed prefix.
  //
  // Reuse is selected ONLY when this explicit same-owner phase (including
  // the fixed returned holders) fits the already selected complete fixed
  // peak. Otherwise keep the original row quotation unchanged. Clear keeps
  // its old row rate because its marker-history prefixes coexist across rows.
  let row = if clear {
    row
  } else {
    @execution.preparation_cofunded_capacity(fixed, canonical_peak, row)
  }
  guard @execution.preparation_normalization_growth_capacity()
    is Some(effect_id) else {
    return None
  }
  Some([fixed, row, effect_id])
}

///|
test "checked clear marker history retains the complete original per-row envelope" {
  for cells in [6, 64, 6400] {
    let original = recovery_guard_test_metadata(300000)
    let metadata = {
      ..original,
      limits: { ..original.limits, max_cells: cells, },
    }
    let before = previous_clear_capture_profile(
      metadata, 1000000, 100000, 64, 100000, 10000, 16, 2000000, 200000, 32, true,
    ).unwrap()
    let after = @sheets_host.sheets_range_capture_profile(
      metadata, 1000000, 100000, 64, 100000, 10000, 16, 2000000, 200000, 32, true,
    ).unwrap()
    let marker = @sheets_host.sheets_clear_recovery_marker_capacity(
      metadata.limits.max_depth,
    ).unwrap()
    assert_eq(@execution.execution_capacity_retained_bytes(marker), 0L)
    assert_true(@execution.execution_capacity_execution_bytes(marker) > 0L)
    // This comparison does not lower any incoming forest/node/depth guard.
    // The current fixed parser phase is unchanged. Every checked row now
    // retains the whole original marker envelope, including old scratch.
    assert_eq(
      @execution.execution_capacity_retained_bytes(after[0]),
      @execution.execution_capacity_retained_bytes(before[0]),
    )
    assert_true(
      @execution.execution_capacity_execution_bytes(after[0]) +
      cells.to_int64() * @execution.execution_capacity_execution_bytes(marker) >=
      @execution.execution_capacity_execution_bytes(before[0]),
    )
    assert_eq(
      @execution.execution_capacity_retained_bytes(after[1]),
      @execution.execution_capacity_retained_bytes(before[1]) +
      @execution.execution_capacity_execution_bytes(marker),
    )
  }
}

///|
test "range capture keeps original non-marker holdings and its covered row phase" {
  let metadata = recovery_guard_test_metadata(300000)
  let before = previous_clear_capture_profile(
    metadata, 1000000, 100000, 64, 100000, 10000, 16, 2000000, 200000, 32, false,
  ).unwrap()
  let after = @sheets_host.sheets_range_capture_profile(
    metadata, 1000000, 100000, 64, 100000, 10000, 16, 2000000, 200000, 32, false,
  ).unwrap()
  for index in 0..<before.length() {
    assert_eq(
      @execution.execution_capacity_retained_bytes(after[index]),
      @execution.execution_capacity_retained_bytes(before[index]),
    )
    assert_eq(
      @execution.execution_capacity_execution_bytes(after[index]),
      if index == 1 {
        @execution.execution_capacity_retained_bytes(after[index])
      } else {
        @execution.execution_capacity_execution_bytes(before[index])
      },
    )
  }
}

///|
test "range request projection reuses original JSON within one parser-backed phase" {
  let configuration = "{\"origin\":\"https://sheets.example.test\",\"spreadsheetId\":\"book\",\"range\":{\"sheetId\":7,\"startRow\":2,\"endRow\":4,\"startColumn\":1,\"endColumn\":3},\"columns\":[{\"name\":\"text\",\"type\":\"string\",\"nullable\":false},{\"name\":\"flag\",\"type\":\"boolean\",\"nullable\":true}]}"
  let limits : @catalog.Limits = {
    max_bytes: 300000,
    max_nodes: 200000,
    max_depth: 32,
    max_cells: 6400,
  }
  let target = @catalog.range_reference(
      "https://sheets.example.test",
      "book",
      { sheet_id: 7, start_row: 2, end_row: 4, start_column: 1, end_column: 3, },
      "sha256:" + "a".repeat(64),
      "sha256:" + "b".repeat(64),
      limits,
    )
    .unwrap()
    .stringify()
  let binding = @catalog.admit_range_binding(
    configuration,
    "sha256:e3b7d39898d2037cffd055b1c51f24c66e616d2bb8ae3d4a34529515c26196ab",
    "sha256:" + "b".repeat(64),
    target,
    limits,
  ).unwrap()
  let profile = @sheets_host.sheets_range_construction_profile(
    binding, 100000, 10000, 16, 1000000, 200000, 32,
  ).unwrap()
  let native = profile[0].0
  println(
    "RANGE_ORIGINAL_JSON_PHASE retained=\{@execution.execution_capacity_retained_bytes(native)} execution=\{@execution.execution_capacity_execution_bytes(native)}",
  )
  // A bounded local regression ceiling, not a product/Run capacity change.
  // The original phase sum was >64MiB for this fixed two-by-two rectangle.
  assert_true(@execution.execution_capacity_execution_bytes(native) < 67108864L)
  assert_true(@execution.execution_capacity_retained_bytes(native) > 0L)
  assert_true(
    @execution.execution_capacity_execution_bytes(native) >=
    @execution.execution_capacity_retained_bytes(native),
  )
}

///|
test "observed-reader range recipe minimum includes every original physical and constructor holding" {
  let configuration = "{\"origin\":\"https://sheets.example.test\",\"spreadsheetId\":\"book\",\"range\":{\"sheetId\":7,\"startRow\":2,\"endRow\":4,\"startColumn\":1,\"endColumn\":3},\"columns\":[{\"name\":\"text\",\"type\":\"string\",\"nullable\":false},{\"name\":\"flag\",\"type\":\"boolean\",\"nullable\":true}]}"
  let limits : @catalog.Limits = {
    max_bytes: 300000,
    max_nodes: 200000,
    max_depth: 32,
    max_cells: 6400,
  }
  let target = @catalog.range_reference(
      "https://sheets.example.test",
      "book",
      { sheet_id: 7, start_row: 2, end_row: 4, start_column: 1, end_column: 3, },
      "sha256:" + "a".repeat(64),
      "sha256:" + "b".repeat(64),
      limits,
    )
    .unwrap()
    .stringify()
  let binding = @catalog.admit_range_binding(
    configuration,
    "sha256:e3b7d39898d2037cffd055b1c51f24c66e616d2bb8ae3d4a34529515c26196ab",
    "sha256:" + "b".repeat(64),
    target,
    limits,
  ).unwrap()
  let native = @sheets_host.sheets_range_construction_profile(
    binding, 100000, 10000, 16, 2000000, 200000, 32,
  )
  let capture = @sheets_host.sheets_range_capture_construction_profile(
    binding, 1000000, 100000, 64, 100000, 10000, 16, 2000000, 200000, 32,
  )
  // SAME standard Host/Sheets/Ledger bounds. Secret=1 and metadata=0 are
  // deliberate lower bounds for this necessary inequality, not a selected
  // installation, allowance, or ordinary execution claim. Compute/Source,
  // checked effect-id text and fixed Run controls are also excluded here.
  let capacities = @client_host.installed_standard_driver_recipe_capacities(
    native,
    capture,
    1000000,
    100000,
    64,
    100000,
    10000,
    16,
    300000,
    2000000,
    0,
    0,
    false,
    1,
    7,
    16384,
    1000000,
    64,
    4,
    0L,
    response_read_quantum=16384,
  ).unwrap()
  assert_eq(capacities.length(), 6)
  let mut retained = 0L
  let mut execution = 0L
  let mut constructor_workspace = 0L
  for index in 0..<5 {
    let capacity = capacities[index]
    let r = @execution.execution_capacity_retained_bytes(capacity)
    let e = @execution.execution_capacity_execution_bytes(capacity)
    println(
      "OBSERVED_RANGE_RECIPE_MINIMUM slot=\{index} retained=\{r} execution=\{e}",
    )
    retained += r
    if index == 3 {
      // The physical child retains its complete peak, never a Promise/stop
      // inference. Every pure/control returned body remains co-held too.
      execution += e
    } else {
      execution += r
      constructor_workspace = Int64::max(constructor_workspace, e - r)
    }
  }
  execution += constructor_workspace
  println(
    "OBSERVED_RANGE_RECIPE_MINIMUM retained=\{retained} execution=\{execution}",
  )
  let original = @client_host.client_local_preparation_initial_limits(
    @client_host.client_local_resource_policy(),
  ).unwrap()
  // A necessary lower bound only; passing cannot certify a complete Plan.
  assert_true(execution <= original.execution_bytes, msg=execution.to_string())
}
