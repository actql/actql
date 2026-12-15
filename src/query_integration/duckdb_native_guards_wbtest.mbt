///|
test "native result measurement preserves exact physical and logical bounds" {
  // Two {id:2} records: 16 bytes, four nodes and four work units.
  for
    (work, bytes, nodes, output_rows, expected) in [
      (4, 16, 4, 2, "success"),
      (3, 16, 4, 2, "work"),
      (4, 15, 4, 2, "bytes"),
      (4, 16, 3, 2, "nodes"),
      (4, 16, 0, 2, "zero remaining nodes"),
      (4, 16, 4, 1, "rows"),
    ] {
    let value = native_receiving_fixture(
      work~,
      bytes~,
      nodes~,
      output_rows~,
      value_bytes=22,
    )
    receiving_metadata(value)
    let native = receiving_result(value)
    @duckdb.accept_native_receipt_chunk(value, native, 2, [
      input_cursor("[\"4000000000000000\",\"4000000000000000\"]"),
    ]).unwrap()
    let result = @duckdb.finish_native_receipt(value, native)
    match expected {
      "success" => {
        result.unwrap()
        assert_true(@duckdb.native_receiving_complete(value))
      }
      "work" =>
        assert_true(result is Err(Guard(NativeResult, 1, -1, MeasurementWork)))
      "rows" =>
        assert_true(result is Err(Guard(NativeResult, 1, -1, OutputRows)))
      "zero remaining nodes" =>
        assert_true(
          result
          is Err(Guard(NativeResult, 0, -1, Measurement(@encode.OutputLimit))),
        )
      _ =>
        assert_true(
          result
          is Err(Guard(NativeResult, 1, -1, Measurement(@encode.OutputLimit))),
        )
    }
    if expected != "success" {
      assert_false(@duckdb.native_receiving_complete(value))
      assert_true(
        @duckdb.finish_native_receipt(value, native) is Err(InvalidState),
      )
    }
  }
}

///|
test "native result rejects a row that exceeds the per-value byte limit" {
  let value = native_receiving_fixture(value_bytes=7)
  receiving_metadata(value)
  let scan = receiving_result(value)
  @duckdb.accept_native_receipt_chunk(value, scan, 1, [
    input_cursor("[\"3ff0000000000000\"]"),
  ]).unwrap()
  assert_true(
    @duckdb.finish_native_receipt(value, scan)
    is Err(Guard(NativeResult, 0, -1, ValueBytes)),
  )
  assert_true(@duckdb.finish_native_receipt(value, scan) is Err(InvalidState))
  assert_true(
    @duckdb.begin_native_receipt(value, @duckdb.NativeResult, [
      ("id", @duckdb.Float64),
    ])
    is Err(InvalidState),
  )
}

///|
test "native result guard failure is independent of transport chunk width" {
  for width in [1, 7, 1000] {
    let value = native_receiving_fixture(value_bytes=8)
    receiving_metadata(value)
    let scan = receiving_result(value)
    let mut start = 0
    while start < 9 {
      let end = (start + width).min(9)
      let mut ids = "["
      for row in start..<end {
        if row != start {
          ids += ","
        }
        ids += if row == 7 {
          "\"4024000000000000\""
        } else {
          "\"3ff0000000000000\""
        }
      }
      let result = @duckdb.accept_native_receipt_chunk(
        value,
        scan,
        end - start,
        [input_cursor(ids + "]")],
      )
      result.unwrap()
      start = end
    }
    assert_true(
      @duckdb.finish_native_receipt(value, scan)
      is Err(Guard(NativeResult, 7, -1, ValueBytes)),
    )
    assert_false(@duckdb.native_receiving_complete(value))
  }
}

///|
test "native guard preparation rejects negative limits but zero is exhaustion not bad configuration" {
  let scan = @duckdb.native_receiving_scan(native_receiving_fixture())
  assert_true(
    @duckdb.prepare_native_receiving(
      scan,
      { max_rows: 10, max_cells: 100, max_nodes: 100, max_text_bytes: 1000, },
      1000,
      { max_value_bytes: 4, max_output_rows: 10, },
      { max_work: 10, max_bytes: 100, max_nodes: -1, max_depth: 0, },
    )
    is Err(InvalidLimits),
  )
  let value = native_receiving_fixture(nodes=0)
  receiving_metadata(value)
  let port = receiving_result(value)
  @duckdb.accept_native_receipt_chunk(value, port, 1, [
    input_cursor("[\"3ff0000000000000\"]"),
  ]).unwrap()
  assert_true(
    @duckdb.finish_native_receipt(value, port)
    is Err(Guard(NativeResult, 0, -1, Measurement(@encode.OutputLimit))),
  )
  let empty = native_receiving_fixture(
    work=0,
    bytes=0,
    nodes=0,
    output_rows=0,
    value_bytes=0,
  )
  receiving_metadata(empty)
  let output_port = @duckdb.begin_native_receipt(empty, @duckdb.NativeResult, [
    ("id", @duckdb.Float64),
  ]).unwrap()
  @duckdb.finish_native_receipt(empty, output_port).unwrap()
  assert_true(@duckdb.native_receiving_complete(empty))
}

///|
test "result value admission precedes guard measurement regardless of chunking" {
  for split in [false, true] {
    let value = native_receiving_fixture(value_bytes=3)
    receiving_metadata(value)
    let port = receiving_result(value)
    let result = if split {
      @duckdb.accept_native_receipt_chunk(value, port, 1, [
        input_cursor("[\"3ff0000000000000\"]"),
      ]).unwrap()
      @duckdb.accept_native_receipt_chunk(value, port, 1, [
        input_cursor("[\"7ff0000000000000\"]"),
      ])
    } else {
      @duckdb.accept_native_receipt_chunk(value, port, 2, [
        input_cursor("[\"3ff0000000000000\",\"7ff0000000000000\"]"),
      ])
    }
    assert_true(result is Err(Values(Cell(1, 0, _))))
    assert_true(@duckdb.finish_native_receipt(value, port) is Err(InvalidState))
  }
}
