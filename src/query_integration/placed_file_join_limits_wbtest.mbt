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
